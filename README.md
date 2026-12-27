# nim-entrypoints

A small Nim library that lets one program have several entry points. The
program writes its ordinary entry in a `main:` block; libraries register
further entries: running the program's tests, describing its command line
(shell completion, help as JSON, its configuration keys), fuzz targets, and
whatever else a project wants to run from the same binary or the same source.
Which entries a binary holds is decided when it is compiled: by default
`main` (and the entries a library enables by default, such as
`describeProgram`'s), and a build that names more (`-d:entrypoint=main,tests`)
gets a binary that chooses among them at run time, by the first argument. Entries that a
tool calls (the tests, shell completion, help as JSON) answer machine
protocols, and every binary lists the protocols it answers in a short note
embedded in its file, so a tool learns what a binary answers without running
it.

The library follows [nim-chronicles](https://github.com/status-im/nim-chronicles)'
approach to configuration: compile-time knobs decide which run-time features
exist, and what a program does not use leaves no code in it. An entry whose
library the program does not import is not there; an entry the build does not
name holds no code in the binary, not even its test bodies; and a binary with
one entry has no run-time selector.

```nim
import entrypoints
import entrypoints/tests

testCase "addition":
  doAssert 1 + 1 == 2

main:
  echo "the program"
```

```sh
nim c prog.nim                       # main alone: no test code in the binary
./prog                               # runs main

nim c -d:entrypoint=main,tests prog.nim   # main and the tests
./prog                               # runs main
./prog --entrypoint=tests            # runs the tests
./prog --entrypoint=list             # the entries, for a person

nim c -d:entrypoint=tests prog.nim   # the tests alone; main is not in it
./prog --list                        # the entry's arguments are bare
# how a tool runs one test (the protocol test/2), in either binary:
./prog --exec-protocol=test/2 --out=/tmp/answer.json --run-exact=addition
```

A project usually names its entries in its configuration: in `config.nims`,
`switch("define", "entrypoint=main,tests")` for development builds, and
nothing for a release.

The library needs the standard library and
[nim-exec-protocols](https://github.com/metacraft-labs/nim-exec-protocols),
which writes and reads the note. Two optional modules,
`entrypoints/clispec` and `entrypoints/describe`, work with
[nim-cli-spec](https://github.com/metacraft-labs/nim-cli-spec) (clispec) and
are imported only by programs that use it.

## The pieces

| Module                 | Provides                                                                                                             |
| ---------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `entrypoints`          | `main:`, `entryPoint "<name>":`, `entryArgs()`, `selectedEntry()`, `entryProtocol()`, protocol dispatch and the note |
| `entrypoints/tests`    | the `tests` entry: `testCase`, `tests:` blocks, list / run all / run some by name, the protocol `test/2`             |
| `entrypoints/fuzz`     | `fuzzTarget "<name>":` entries: AFL-style input from a file or standard input, and libFuzzer's exports               |
| `entrypoints/describe` | `describeProgram(Tool)`: the `complete`, `completion`, `help-json` and `config-schema` entries for a clispec program |
| `entrypoints/clispec`  | `cliProgramWithEntryPoint`, `entryPointParameter()`: the run-time selector as a clispec internal parameter           |
| `compat/testutils/`    | drop-in `testutils/moduletests` and `testutils/fuzzing` for sources written for nim-testutils                        |

## Declaring entries

`main:` is the program's ordinary entry. Its body is the body of a procedure,
so its variables are local to it. It closes the registry of entries and emits
the dispatcher, so it comes last in the main module.

`entryPoint "<name>":` registers another entry:

```nim
import entrypoints

entryPoint "version", doc = "print the version and exit":
  echo "1.2.3"

entryPoint "selftest", doc = "check the installation", args = "[--quick]":
  let args = entryArgs()                         # the entry's own arguments
  if "--quick" in args: echo "quick check"
  result = 0                                     # the process's exit code

main:
  echo "the program"
```

- The name matches `[a-z][a-z0-9-]*`. `main` belongs to the `main:` block and
  `list` to the list.
- An entry is in a binary exactly when the build names it in
  `-d:entrypoint=` (below).
- `combinable = false` says the entry cannot share a binary with any other
  entry point; entries are combinable when it is not given
  ([Combining entry points](#combining-entry-points)).
- `protocol = "<id>"` says the entry answers a machine protocol
  ([Protocols](#protocols-and-the-executable-protocol-note)).
- The body is the body of a `proc (): int`: `result`, `return` or `quit` give
  the process's exit code, 0 by default.
- `doc` is the line the list shows; `args` describes the entry's arguments
  for the list.
- A library packages an entry as a template or macro that expands to
  `entryPoint`. `addEntryNote(entry, note)` lets many modules contribute lines
  to one entry's list (every test of every module, for the tests entry).
  `static: enableEntryByDefault(name)`, before the entry is registered, puts
  it in every build that names no entries, beside `main`
  ([Choosing the entries of a binary](#choosing-the-entries-of-a-binary)).
  The entry must be combinable and cannot be `tests`; a call after `main:`
  or after the entry is registered stops the compile. Such a binary takes
  the selector off the arguments once `main:` runs: `entryArgs()` called
  earlier, by an imported module's top-level code, still includes it.

Entries are registered in the order the compiler sees them, in a compile-time
table that is not part of the binary. An `entryPoint` written after `main:` is
a compile-time error that says to move it above.

## Choosing the entries of a binary

**Compile time.** A binary holds the entries its build names, and no code of
any other: an entry it does not name expands to nothing (its body is not even
type-checked, so a library's other entries need not compile for this binary's
target).

- With no define the binary holds `main` alone: no run-time selector, no
  `list` entry, no test code. The one exception is an entry a library
  enables by default (`enableEntryByDefault`, called before it registers the
  entry), for an entry whose only purpose is to be in the program:
  `describeProgram`'s four self-description entries ([Describing a program
  with clispec](#describing-a-program-with-clispec)). A build with no define
  holds those beside `main`, and so has the selector and the `list` entry.
  Any build that names its entries holds exactly those, so
  `-d:entrypoint=main` leaves them out.
- `-d:entrypoint=<name>[,<name>...]` names the entries. `main` runs when no
  entry is selected if it is in the list; a list without `main` names one
  entry. `main:`'s body is skipped when `main` is not in the list.
- `-d:entrypointRuntime=off` is a synonym of `-d:entrypoint=main`.
- A name no entry has stops the compile and lists the registered ones, and so
  do an empty name, `list`, a name given twice and a list of several entries
  without `main`. (Earlier versions had a per-entry `select` knob and an
  `out = true` option; both stop the compile now, with a message that says
  what replaced them.)

**Run time.** Only a binary with more than one entry has a selector. There it
is the _first_ argument: `--entrypoint=<name>` or `--entrypoint <name>`. It is
taken before `main` runs, and the rest of the arguments belong to the entry
(`entryArgs()`); with no selector `main` runs. Since only the first argument
is looked at, the selector cannot collide with a program's own parameters. An
unknown name prints an error naming the binary's entries and exits with code
64 (`EX_USAGE`).

A binary with one entry has no selector: its arguments belong to that entry,
bare. `--entrypoint=tests` given to a binary that holds `main` alone is one of
`main`'s arguments.

`selectedEntry()` returns the entry the process runs.

## Combining entry points

Every entry point says whether it can be combined with other entry points in
one binary. nim-entrypoints declares each entry the binary holds in
nim-exec-protocols' registry (`addProgramEntry`) as it registers it: an
`entryPoint` when it expands, `main` at `main:`. Other libraries declare the
entry points they put in a program in the same registry, so the rule holds
across libraries and names none of them:

- Entries are combinable unless they say otherwise (`combinable = false`). A
  libFuzzer harness (`fuzzTarget` under `-d:llvmFuzzer`) cannot be combined:
  it replaces the program's `main`.
- Two combinable entries of one name are one entry. clispec declares `main`
  for a program's own command line (`cliOwnCommandLine`), and so does
  `main:`; the program has one `main`.
- An entry that cannot be combined must be the binary's only entry point. A
  compile that combines it with another stops where the second of the two is
  declared, in either order, and the message names both entries, the
  libraries and statements that declared them, their places, and the entry
  that needs a binary of its own:

```
prog.nim(22, 3) Error: exec_protocols: nim-entrypoints' main: (entrypoints)
declares the entry point 'main' at prog.nim(22, 3), but nim-entrypoints'
fuzzTarget "len" under -d:llvmFuzzer (entrypoints/fuzz) already declared the
entry point 'fuzz-len' at prog.nim(15, 3): 'fuzz-len' (nim-entrypoints'
fuzzTarget "len" under -d:llvmFuzzer (entrypoints/fuzz)) cannot be combined
with any other entry point in one executable; give it an executable of its
own, one that does not also have the entry point 'main' declared by
nim-entrypoints' main: (entrypoints)
```

(The places are those of the entries' bodies; the compiler writes full
paths.)

A library whose entry point cannot share a binary declares it the same way,
before it adds protocol ids or writes the note:

```nim
import exec_protocols/registry

macro soleEntry*(at: untyped): untyped =
  addProgramEntry("tests", "mylib's soleEntry (mylib)", combinable = false,
    where = at)
  # ... then addProgramProtocol, and programNote when no owner claimed it
```

A program built with nim-entrypoints' entries (`tests` included) and such a
library stops the compile, whichever is imported first.

## Protocols and the Executable Protocol Note

A tool calls a program in ways a person does not: it lists and runs the
program's tests one by one, asks it to complete a shell's command line,
reads its command line as data. Each such way is a **protocol**, with an id
`<name>/<major>` and a short specification of its arguments, its answer and
its exit codes. The ids this library's entries answer:

| id                    | entry                        | what the program does                                                       |
| --------------------- | ---------------------------- | --------------------------------------------------------------------------- |
| `test/2`              | `tests`                      | lists its tests and runs some or all of them, writing the results to a file |
| `complete-request/1`  | `complete` (`describe`)      | answers a shell's completion request                                        |
| `completion-script/1` | `completion` (`describe`)    | prints a shell's completion script                                          |
| `help-json/1`         | `help-json` (`describe`)     | prints its command line as a JSON document                                  |
| `config-schema/1`     | `config-schema` (`describe`) | prints the JSON Schema of its configuration file                            |

Every protocol is invoked the same way, with the protocol argument first:

```sh
prog --exec-protocol=<id> <protocol arguments...>
```

That first argument selects the entry that answers `<id>`
(`entryProtocol()` is then the id and `entryArgs()` the protocol's
arguments), in a binary with one entry or with several. An id the binary
does not answer exits with 64 (`EX_USAGE`) and names the ids it does answer,
in every binary with a `main:` block, also one that answers none: a tool
whose idea of the binary is wrong gets a usage error, never a run of the
program with arguments the program does not expect. Anywhere but first,
`--exec-protocol` is an ordinary argument.

**The note.** A tool must know which protocols a binary answers before it
runs it, and must not run it to find out: the binary may be built for
another machine, be slow, have side effects, or not be trusted. So every
binary whose main module has a `main:` block carries the _Executable
Protocol Note_, a short text in its own file:

```
exec-protocols/1
test/2

```

The first line is the header; each following line is one protocol id; an
empty line ends it. nim-exec-protocols writes it at compile time, in an ELF
note `.note.exec-protocols` (owner `EXECPROTO`; `readelf -n` prints it), the
Mach-O section `__TEXT,__xproto` or the PE section `.xproto`, and reads it
from any binary, whatever language built it:

```nim
import exec_protocols
let found = readExecProtocols("build/prog")
if found.answers("test/2"):
  discard   # run: build/prog --exec-protocol=test/2 --out=<path> ...
```

The note lists the ids of the binary's entries and nothing else: no test
names, docs or paths. `strip` keeps it; removing the section, or packing the
binary, removes it.

**A program's own command line.** A program whose own parser answers a
protocol (clispec does for `complete-request/1`, the completion request of
the program's own command line) adds the id to the program's ids before
`main:`. A library does it through nim-exec-protocols' registry, which works
whether or not the program uses nim-entrypoints; `addMainProtocol` is the
same call for a program that does:

```nim
static: addMainProtocol("complete-request/1")
```

When the binary holds `main`, the id is in its note, and a process started
with `--exec-protocol=complete-request/1` first runs `main` with every
argument unchanged, unless an entry of the binary answers the same id, which
then answers it.

**One note per program.** nim-entrypoints writes the program's one note in
`main:`, and claims it (nim-exec-protocols' `claimNoteOwner`) as soon as it
is imported. A library that answers a protocol itself adds its id with
`addProgramProtocol` and writes a note of its own only when no owner has
claimed it, so a program without nim-entrypoints still has its note:

```nim
import exec_protocols/registry

macro ownCommandLine*(at: untyped): untyped =
  addProgramProtocol("complete-request/1", "mylib's ownCommandLine", at)
  if programNoteOwner() == "":
    result = programNote("mylib's ownCommandLine", programProtocols(), at)
    # ... and refuse an --exec-protocol=<id> the note does not list
  else:
    result = newStmtList()
```

Called after `import entrypoints`, the id joins nim-entrypoints' note. Called
before it, the library writes the note first (the compiler cannot wait for
modules imported later); `main:` then writes nothing more when the binary
answers exactly the ids that note lists, so the program still carries one
note. When the binary would answer more (an entry's id, such as the tests
entry's `test/2`), the compile stops, names the statement that wrote the
note and says to import `entrypoints` before it. A program that imports
nim-entrypoints but has no `main:` block has no note.

**For a person**, `--entrypoint=list` (a binary with more than one entry)
prints the binary's entries as text: each one's doc, protocol, arguments and
notes (the tests' qualified names, for the tests entry).

## Tests

`import entrypoints/tests` provides the `tests` entry.

```nim
import entrypoints
import entrypoints/tests

testCase "addition":                 # passes when the body returns,
  doAssert 1 + 1 == 2                # fails when it raises

tests:                               # a block of a test framework's tests
  suite "strings":
    test "length":
      check "abc".len == 3           # (with unittest2 imported)

main:
  echo "the program"
```

The entry is in a binary when its build names it. A build that does not
(the default) holds none of it: `testCase` and `tests:` expand to nothing.

- `-d:entrypoint=main,tests`: the program and its tests. The entry's
  arguments follow the selector, `prog --entrypoint=tests ...`.
- `-d:entrypoint=tests`: a test-only binary. `main` is not in it, and the
  entry's arguments are the process's, bare: `prog --list`.

The arguments, written for a test-only binary:

- `prog` runs everything; the exit code is 0 only when every selected test
  passed.
- `prog --list` prints each test's id and qualified name, one per line, and
  runs nothing. A `tests:` block's `suite "..."` and `test "..."` calls with
  literal names are found without running it; names under a `when` are
  listed at run time only. `--entrypoint=list` shows them too.
- `prog --list-test-cases` prints only the `testCase` tests, in the same order
  and with the same checks: the tests that `-d:entrypointsTest=<name>` (below)
  can build alone.
- `prog --run=<pattern>` runs the tests whose short or qualified name the
  pattern matches (repeat `--run`; `*` and `?` match; a test framework's
  tests are selected by its own filters, `suite::name` for unittest2).
  Arguments the framework takes itself pass through to it.
- `prog --run-exact=<test>` runs the test that `<test>` names ([Naming a
  test](#naming-a-test)), never read as a pattern: a test named `a*b` runs
  alone, not with `aXb`. A name that selects no test, or several, exits with
  code 64 and says so, and so does `--run-exact` together with `--run`;
  `--run-exact` can be repeated. In a `tests:` block, the entry runs each
  `test "..."` call with a literal name only when it was selected, and a
  `test` call that the listing does not name (its name is not a literal, or
  it is written `unittest2.test`) not at all, rather than hand the name to
  the framework, whose filters are patterns.

### Naming a test

Every test has three spellings:

- its **qualified name**, `<package>::<module>::<suite>::<name>`
  (`calc::math/arith::sums::add`), or `<package>::<module>::<name>` for a
  test outside a suite. The package is the Nimble package that holds the
  test's module: the nearest directory above the module's file that holds a
  `.nimble` file, named as that file is; else one that holds a reprobuild
  `repro.nim`, named as its `package <name>:` is; else the program's own
  name. The module is the file's path below that directory, with `/`
  between directories, without `.nim` and without the package's `srcDir`.
  Both are read when the module is compiled.
- its **short name**, the `<name>` part (`add`);
- its **id**, `#1` for the first test in listing order, `#2` for the next.
  Ids hold within one binary; a rebuild may change them.

Two tests may have the same short name (two libraries' suites in one
program), or even the same qualified name (tests registered in a loop with
`registerTestCase(name, proc)`): the program still compiles and lists them.
`--run-exact=<test>` takes exactly one spelling: an id (`#` and digits), else
a qualified name (it holds `::`), else a short name, and nothing in between.
When it names several tests the program exits with 64 and prints each
candidate's qualified name and id, either of which selects it. No part of a
name may be empty or hold a line break: a `testCase` like that stops the
compile, and a framework's test like that makes listing exit with code 70,
naming it, before it prints or writes anything.

A person is shown a test by its short name, by its qualified name when
another test has the same short name, and with its id as well when the
qualified name repeats.

### The protocol `test/2`

A tool lists and runs a program's tests through the protocol `test/2`, in a
test-only binary and in one that also holds `main` alike:

```sh
prog --exec-protocol=test/2 --out=<path> [--run-id=<id>] [--slot=<n>] [--list | --run-exact=<test>...]
```

The arguments after the first come in any order. `--out=<path>` is required:
the answer goes to that file, written once, whole (a temporary file beside
it, renamed onto it). Standard output and standard error belong to the
tests; the tool captures them as it likes.

- `--list` writes the tests, in listing order:

  ```json
  {
    "schema": "test-list/2",
    "tests": [
      { "name": "add", "qualified": "calc::math/arith::sums::add", "id": "#1" },
      { "name": "add", "qualified": "calc::vector::add", "id": "#2" }
    ]
  }
  ```

- `--run-exact=<test>`, one or more, runs those tests in the order given;
  with neither option, every test runs. Several `--run-exact` are a batch:
  each test runs once, even when two arguments name it. The selected tests
  of one `tests:` block run when that block runs, where the first of them
  is named, in the block's order, because the block's framework runs them;
  a block none of whose tests is selected does not run. The results, in the
  order the tests ran:

  ```json
  {
    "schema": "test-result/2",
    "tests": [
      {
        "name": "add",
        "qualified": "calc::math/arith::sums::add",
        "id": "#1",
        "status": "pass",
        "durationMs": 3
      },
      {
        "name": "add",
        "qualified": "calc::vector::add",
        "id": "#2",
        "status": "fail",
        "durationMs": 5,
        "message": "..."
      }
    ]
  }
  ```

  `status` is `pass`, `fail` or `skip`; `durationMs` is the time the test
  took inside the process; `message` is the failure (for a skip, the reason)
  when there is one. After writing it, the entry ends the process with exit
  code 1 when a test is `fail` and 0 otherwise, so the exit code and the
  document always agree. When a test ends the process with `quit` and exit
  procedures still run, the document is written with that test as `fail`
  and the process exits with 1.

  The protocol also has the status `xfail`, for a test declared expected to
  fail that failed (one so declared that passes is `fail`), with exit code
  0, and a listing member `xfail` holding the declaration's reason. This
  library has no way to declare a test expected to fail, neither for a
  `testCase` nor for a `tests:` block, so its entry never lists `xfail` and
  never reports it.

- `--run-id=<id>` and `--slot=<n>`, or the environment variables
  `EXEC_PROTOCOL_RUN_ID` and `EXEC_PROTOCOL_SLOT` (the argument wins), tell
  the program the run's id and the slot its process runs in. A test reads
  them with `testRunId()` and `testSlot()`; the entry removes the variables
  from the environment, so a program a test starts does not inherit them.
- Anything else exits with 64 and writes nothing: no `--out`, an argument
  the protocol does not define, `--list` with `--run-exact`, a `<test>` that
  names no test or several. A path that cannot be written is named on
  standard error, with exit code 70.

A tool that finds no document, one it cannot read, or one that does not name
the test it ran has no answer, and for a run that is a failure: neither the
exit code nor the file alone makes a pass.

`test/2` replaced the earlier `test/1`, which differed only in lacking
`xfail`. The entry does not answer `test/1`: `--exec-protocol=test/1` is an
id the binary does not answer, so it exits with 64, names the ids the binary
answers on standard error, runs nothing and writes no file.

A `testCase`'s result is its own. A `tests:` block's listed tests are
reported as `fail` when the framework marked the process failed while they
ran, `pass` otherwise; through `compat/testutils/moduletests` unittest2
reports each test's status (skips included), its duration and its failed
checks itself.

### Blocks, and one test per binary

- A `tests:` block becomes a procedure that the entry runs when it runs
  tests (before the `testCase`s when every test runs; see `--run-exact`
  above), and not when it only lists them (so an `import` inside it must
  move out).
- `nim c -d:entrypoint=tests -d:entrypointsTest=<name> prog.nim` builds a
  binary for the `testCase` whose short or qualified name is `<name>`. Every
  other `testCase` expands to nothing (its body is not type-checked and its
  name is not in the binary), and `tests:` blocks leave no code, since a
  framework runs a block's tests together. The binary lists and runs that one
  test. A test's binary therefore stays byte-identical when only another
  test's body changes, as long as its own lines do not move (their numbers
  are in the binary, for stack traces), so a build tool that keys each test's
  run on its binary reruns only the edited test. A name that no `testCase`
  has (a `tests:` block's test included), and a build without the tests
  entry, stop the compile.
- A framework that reads the process's arguments itself sees the selector or
  the protocol arguments as a test filter that nothing matches, so every
  test is skipped and the run passes. Give such a framework `frameworkArgs()`
  instead, or turn its argument reading off. Nim's own `std/unittest` reads
  the arguments itself, so call `disableParamFiltering()` first in the block.
  The metacraft-labs Nim fork's `std/unittest` needs nothing: in a program
  with nim-entrypoints it reads no argument and takes `frameworkArgs()` as
  its filters itself (calling `disableParamFiltering()` there only drops
  those filters). That holds in every build but a test-only one
  (`-d:entrypoint=tests` and no other entry), `-d:entrypoint=main,tests`
  included. In a test-only build the fork's `std/unittest` makes a test
  program of its own: its first `suite` or `test` declares a `tests` entry
  point that cannot be combined, so one in a `tests:` block stops the
  compile, naming both entries
  ([Combining entry points](#combining-entry-points)). Build such a program
  with `main` too, or keep those tests in a program of their own. A binary
  built for one `testCase` (`-d:entrypointsTest=<name>`) drops its `tests:`
  blocks, and with them those tests, so it builds.
  unittest2 needs nothing when it is used through
  `compat/testutils/moduletests` (below), which hands it the entry's
  arguments.

## Fuzz targets

```nim
import entrypoints
import entrypoints/fuzz

fuzzTarget "parser":
  init:                        # optional; once for libFuzzer, each run for AFL
    warmUp()
  discard parse(payload)       # `payload` holds the input bytes

main:
  runTheProgram()
```

The target is the entry `fuzz-parser`, in a binary whose build names it:
`-d:entrypoint=fuzz-parser` (the target alone; `prog [<file>]`) or
`-d:entrypoint=main,fuzz-parser` (`prog --entrypoint=fuzz-parser [<file>]`).
Run, it reads its input from the
file named by its first argument, or from standard input, and runs the body
once on it; an exception the body does not handle is reported and aborts the
process, so a fuzzer sees a crash. Build with
`-d:llvmFuzzer --noMain -d:entrypoint=fuzz-parser` for a libFuzzer harness:
the binary exports `LLVMFuzzerInitialize` and `LLVMFuzzerTestOneInput`, and has
no dispatcher, since libFuzzer supplies the `main`. (`-d:honggfuzz` selects
honggfuzz's use of the same exports.) The harness cannot be combined with
another entry point, so a build that holds it beside `main:` or another
entry stops the compile, naming both
([Combining entry points](#combining-entry-points)).

## Describing a program with clispec

`entrypoints/clispec` declares the run-time selector in a clispec command-line
description as an internal parameter: help never shows it, completion never
offers it, the machine-readable help lists it marked internal, and a command
line that gives it anywhere but first fills the configuration field
`entrypoint`.

```nim
import clispec
import entrypoints
import entrypoints/[clispec, describe]

cliProgramWithEntryPoint(Tool, "tool"):
  boolFlag verbose is bool, help = "Talk more"
  flag jobs is int, default = 4, key = "build.jobs", help = "Parallel jobs"

describeProgram(Tool)

main:
  let conf = Tool.load(entryArgs())
  echo "verbose: ", conf.verbose
```

`describeProgram` registers entries a package build, an installer or an
editor can call on the binary it just built, with the same flags, and
enables them by default: a build with no define holds them beside `main`
(with the run-time selector and the `list` entry), so shell completion works
in the program however it was built. A build that names its entries holds
exactly those: `-d:entrypoint=main` builds `main` alone, and
`-d:entrypoint=main,complete` keeps the completion request and drops the
other three. Each answers a protocol, which the binary's note lists:

| Entry and protocol                                     | Prints                                                                                             |
| ------------------------------------------------------ | -------------------------------------------------------------------------------------------------- |
| `complete` (`complete-request/1`) `<shell> <words...>` | the answer to a completion request; always exit code 0                                             |
| `completion` (`completion-script/1`) `<shell>`         | the shell's completion script, which asks `tool --exec-protocol=complete-request/1` for candidates |
| `help-json` (`help-json/1`) `[<subcommand>...]`        | the `clispec-help/1` document                                                                      |
| `config-schema` (`config-schema/1`)                    | a [JSON Schema](https://json-schema.org/draft/2020-12) (draft 2020-12) of the configuration file   |

So `tool --exec-protocol=completion-script/1 zsh` prints a script that
matches this very binary, and the program's own command line needs no
`completion` or `__complete` words of its own. A person can select the same
entries by name (`tool --entrypoint=help-json run`). Each exits with 64 on
arguments it does not take (a missing or unknown shell, words that name no
command, any argument to `config-schema`), except the completion request,
which gives an empty answer instead, so it never prints an error into a
user's shell.

The configuration schema describes the file's content as data, as editors
and language servers read it for JSON, YAML and TOML files: the keys a file
can supply (the parameters whose `sources` include `file`), dotted keys as
nested objects (`build.jobs` is the property `jobs` of `build`), each with
its `type` (`array` with `items` for a list), its closed value set as `enum`,
its `default` when it can be written as JSON and its help as `description`.
No key is required. When the description names a `configSchema`, that is the
document's `$id`, the file's own top-level `schema` string and `extensions`
table are listed, and every object has `"additionalProperties": false`,
since clispec refuses keys it does not know in such a file.

Clispec is an optional dependency: put its `src` on the Nim path to use these
two modules. `cliProgramWithEntryPoint` takes `cliProgram`'s arguments; a library
that builds a clispec model itself adds the same declaration with
`entryPointParameter()`, a statement for the `cli:` body.

## The idiomatic program

A program whose command line is declared in its project's build description
puts the pieces above together: the build description declares the
executable and its command line, the program imports that description and
`entrypoints`, and `main:` parses. [Reprobuild](https://github.com/metacraft-labs/reprobuild)'s
`repro.nim` is such a description. An `executable` there takes a `cli:`
section in clispec's language, and for each one reprobuild emits an exported
template `<name>CliDescription(generator, T)`, which expands to
`generator(T, "<program>", exported = true):` and the section's body.

Reprobuild's `repro-cmake-dyndep-fragment` is written this way. Its root
`repro.nim` declares, inside its `package reprobuild:` block (lines 649-658
at commit
[`2d2a63cff`](https://github.com/metacraft-labs/reprobuild/blob/2d2a63cffe1094c3dd9380e50e4e747c041ba787/repro.nim#L649-L658)):

```nim
  executable reproCmakeDyndepFragment:
    name: "repro-cmake-dyndep-fragment"
    cli:
      help "Writes the dynamic graph fragment of CMake's module scanner output"
      flag out is string, required = true, valueName = "fragment",
        help = "The repro-dynamic-graph-v1 fragment to write"
      # ... `flag map`, and `pos ddi is seq[string], repeated = true` ...
```

and the program,
[`apps/repro-cmake-dyndep-fragment/repro_cmake_dyndep_fragment.nim`](https://github.com/metacraft-labs/reprobuild/blob/2d2a63cffe1094c3dd9380e50e4e747c041ba787/apps/repro-cmake-dyndep-fragment/repro_cmake_dyndep_fragment.nim)
at the same commit, is in outline:

```nim
import std/[json, os, strutils, tables]
import repro_project_dsl/mode
# ... a static check that repro.nim is compiled in the thin mode ...
import clispec, entrypoints, entrypoints/[clispec, describe]
import ../../repro
from repro_core/paths import extendedPath

reproCmakeDyndepFragmentCliDescription(cliProgramWithEntryPoint, DyndepArgs)

describeProgram(DyndepArgs)

# ... parseCommandLine(), which calls DyndepArgs.load() and prints help or
# clispec's error block, and the code that writes the fragment ...

main:
  let args = parseCommandLine()
  writeFragment(args.out, args.map, args.ddi)
```

What each piece does:

- `import ../../repro` brings in the build description. Imported with no
  mode define, it compiles in the thin mode of reprobuild's DSL, which keeps
  only the `cli:` sections, so the program does not compile the build tool.
- The template call, with `cliProgramWithEntryPoint` as the generator,
  generates the configuration type `DyndepArgs`, its parser, help and
  completion from that section, with the run-time selector declared as an
  internal parameter ([Describing a program with
  clispec](#describing-a-program-with-clispec)).
- `describeProgram(DyndepArgs)` registers the `complete`, `completion`,
  `help-json` and `config-schema` entries, which a build compiles in unless
  it names a list without them. A package build that reads `complete-request/1` in the
  program's note writes the program's shell completion files; each asks
  `--exec-protocol=complete-request/1` for candidates and is byte for byte
  what `--exec-protocol=completion-script/1 <shell>` prints.
- `main:` is the program itself. `DyndepArgs.load()` with no argument parses
  the process's arguments; `DyndepArgs.load(entryArgs())` would drop a
  leading `--entrypoint=main` first.

Built with no define (or with
`-d:entrypoint=main,complete,completion,help-json,config-schema`), the binary
holds `main` and the four self-description entries, `--entrypoint=list` names
those five, and its note lists their four protocols; built with
`-d:entrypoint=main`, it holds `main` alone. The program has no
tests entry; with `import entrypoints/tests` and its `testCase`s or `tests:`
blocks ([Tests](#tests)) and `tests` in the build's list it would gain one,
and its note would list `test/2`, which is how a build tool finds and runs a
program's tests without running the program to ask.

In a reprobuild checkout, `just build` in its dev shell (`nix develop`)
builds the program to `build/bin/repro-cmake-dyndep-fragment`. A
`repro_cmake_dyndep_fragment.nims` beside the program removes the mode define
the rest of reprobuild's tree compiles with, so every compile of the program
imports `repro.nim` thin. Then:

```sh
repro-cmake-dyndep-fragment --out <fragment> --map <map> <ddi>...   # main
repro-cmake-dyndep-fragment --help
repro-cmake-dyndep-fragment --entrypoint=list
repro-cmake-dyndep-fragment --exec-protocol=completion-script/1 bash
```

Reprobuild's `tests/integration/test_cs_m14_idiomatic_program.nim` compiles
the program and checks each of these. At that commit reprobuild builds
against an earlier version of this library, in which a binary held every
registered entry unless its build said otherwise; with this version the
program's build names its entries,
`-d:entrypoint=main,complete,completion,help-json,config-schema`, for the
commands above to reach them, and the protocol argument replaces the
`--entrypoint=` form that version used for the completion scripts. The
program's own `--out` option is `main`'s; `--out` is an argument of the
protocol `test/2` only, after `--exec-protocol=test/2`.

## Sources written for nim-testutils

nim-testutils' `tests:` and `programMain:` (module `testutils/moduletests`) and
its fuzz harness (`testutils/fuzzing`) work through this library, with no change
to the sources that use them. Put this repository's `compat` directory ahead of
nim-testutils on the Nim path. Nim searches `--path` directories last-given
first, so on the command line `compat` comes after nim-testutils:

```sh
nim c --path:<nim-testutils> --path:<nim-entrypoints>/compat prog.nim
```

(In a `config.nims`: `switch("path", ...)` for `compat` after the line that
includes `nimble.paths`.) Nothing in nim-testutils is forked; without the
directory on the path, nothing differs.

- `tests:` is the tests entry's block with unittest2 imported for it, as in
  nim-testutils. A build with no define holds `main` alone and the blocks
  leave no code, as with nim-testutils.
- `-d:testutils_test_build`, which nim-testutils' runner passes, is read as
  `-d:entrypoint=tests`: the blocks stay at module scope and run when the
  program starts, `main` is not in the binary, and the arguments are
  unittest2's own, as the runner passes them. Such a binary answers no
  protocol (its note lists none): given `--exec-protocol=...` first, it
  exits with 64 and names the define.
- `programMain:` defines `proc main` and registers it as the program's `main:`.
- Built with the tests entry named (`-d:entrypoint=tests`, or
  `-d:entrypoint=main,tests` with the program), the binary lists its tests
  with `--list`, runs one with `--run=<suite>::<test>` or `--run-exact=`,
  answers `test/2`, and, with `main`, runs them under `--entrypoint=tests`.
  unittest2 reports each test's status, duration and failed checks to the
  answer file. Import `entrypoints` (or the compat module) before
  `unittest2`, so that the selector and the protocol arguments are not read
  by unittest2 as test filters; the first block notices when they are, and
  stops with an error that says how to fix the order.
- `testutils/fuzzing`: `init:` and `test:` with `payload`, as before: input
  from standard input or a file (AFL), or libFuzzer's exports under
  `-d:llvmFuzzer --noMain`. The WinAFL export `AFLmain` is not provided.

## Development

```sh
nix develop          # nim, just and the pre-commit tools
just test            # the test suite (also: nimble test)
just lint            # nim check over everything, then for Windows and macOS
just build           # compile the tests without running them
```

The tests compile and run real fixture programs with the compiler that runs
them. They need nim-exec-protocols, clispec and, for the nim-testutils test,
nim-testutils with unittest2, stew and results: the dev shell provides them
(`ENTRYPOINTS_EXEC_PROTOCOLS_PATH`, `ENTRYPOINTS_CLISPEC_PATH`,
`ENTRYPOINTS_TESTUTILS_PATH`, `ENTRYPOINTS_NIM_PATHS`), and a missing one
fails the test. Outside the shell, set those variables, or have checkouts of
nim-exec-protocols, nim-cli-spec and nim-testutils beside this one and the
packages in the nimble store.

## License

Apache-2.0. See [LICENSE](LICENSE).
