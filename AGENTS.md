# nim-entrypoints - Agent Instructions

A Nim library for alternative entry points into a program's main module. The
program writes its entry in a `main:` block, libraries register more with
`entryPoint "<name>":`, and a binary holds the entries its build names
(`-d:entrypoint=<name>[,<name>...]`; `main` alone by default). Only a binary
with several entries has the run-time selector (`--entrypoint=<name>` as the
first argument); a binary with one takes that entry's arguments bare. An
entry may answer a machine protocol (`protocol = "test/1"`), invoked as
`--exec-protocol=<id>` first, and every binary with a `main:` block carries
the Executable Protocol Note listing the ids it answers. `README.md`
describes the whole library; read it first. The library depends on the
standard library and nim-exec-protocols (`metacraft-labs/nim-exec-protocols`,
the note's writer, reader and protocol ids). clispec
(`metacraft-labs/nim-cli-spec`) is an optional dependency of two modules.

## Commands

- Dev shell: `nix develop` (nim, just, the pre-commit tools, and the
  environment the recipes and tests read: `ENTRYPOINTS_EXEC_PROTOCOLS_PATH`,
  `ENTRYPOINTS_CLISPEC_PATH`,
  `ENTRYPOINTS_TESTUTILS_PATH`, `ENTRYPOINTS_NIM_PATHS`,
  `ENTRYPOINTS_EXTRA_NIM`).
- Test: `just test` (also `nimble test`). The tests compile and run real
  fixture programs, so they take about a minute the first time.
- Lint: `just lint` (`nim check` over the library, the compat modules, the
  fixture and every test, then `nim check --os:windows` and `--os:macosx` over
  the library, again with each `nim` in `ENTRYPOINTS_EXTRA_NIM`, the
  metacraft-labs Nim fork, whose newer standard library differs on Windows;
  lint refuses to run without it).
- Build without running: `just build`.

## Layout

- `src/entrypoints.nim`: the main module. The entry list
  (`enabledEntries`, `multiEntry`, `onlyEntry`), the compile-time registry
  (`registerEntry`, `addEntryNote`, `addEntryMark`, `expectEntryNote`,
  `setEntryProc`, `addMainProtocol`), `entryPoint`, `main:` (closes the
  registry, writes the program's one Executable Protocol Note through
  nim-exec-protocols' registry, which this module claims when imported,
  emits the dispatcher and the `--entrypoint=list` text), the
  run-time selection (`entryCall`, `entryArgs`, `entryProtocol`,
  `selectedEntry`, `entryPrelude`: the protocol argument, then the
  selector) and `writeAnswer`.
- `src/entrypoints/tests.nim`: the `tests` entry: `testCase`,
  `registerTestCase`, `tests:` blocks (procedures the entry runs, in place
  under `-d:testutils_test_build`, or dropped depending on the build), test
  names (`testQualifier`: package and module from the module's file at
  compile time; ids; `--run-exact` resolution and its refusals), the
  protocol `test/1` (`--out`, `--list`, `--run-exact`, `--run-id`/`--slot`
  and their environment variables, `test-list/1`, `test-result/1`, the exit
  code the document gives), the person's form (`--list`,
  `--list-test-cases`, `--run`, `--run-exact`), and
  `-d:entrypointsTest=<name>`, the build for one `testCase` (`testSelected`;
  the others and every `tests:` block expand to nothing, and `main:` refuses
  an unknown name through `expectEntryNote` and a mark).
- `src/entrypoints/unittest_registered.nim`: imported by `main:` only when
  the metacraft-labs Nim fork's `std/unittest` says (its `std/macrocache`
  key `std.unittest.deferred-tests/1`) that the program registers tests in
  a test-only build; it takes them (`unittestTakeTests`) before the
  arguments are read and hands them to the tests entry
  (`addRegisteredTests`), which runs each through `unittestRunTest`.
- `src/entrypoints/fuzz.nim`: `fuzzTarget`, the AFL-shape reader and the
  libFuzzer exports; the helpers `compat/testutils/fuzzing.nim` shares.
- `src/entrypoints/describe.nim` and `src/entrypoints/clispec.nim`: the
  clispec-based modules (`describeProgram`, whose entries answer
  `complete-request/1`, `completion-script/1`, `help-json/1` and
  `config-schema/1` (a JSON Schema, draft 2020-12);
  `cliProgramWithEntryPoint`).
  `entrypoints/clispec` must import clispec's modules one by one
  (`import clispec/[model, dsl, program]`), because a module named `clispec`
  that does `import clispec` imports itself.
- `compat/testutils/`: `moduletests.nim` and `fuzzing.nim`, standing in for
  nim-testutils' modules of the same names when `compat` is searched first
  (Nim searches `--path` directories last-given first).
- `tests/harness.nim`: where the dependencies are, compiling a fixture with the
  compiler that runs the test, running a program with a deadline (its
  streams are files, so a large answer cannot block it), reading a binary's
  note with nim-exec-protocols' reader, and the caller's table of `test/1`
  (`testVerdict`).
- `tests/test_cs_m13_entry_selection.nim` (fixture
  `tests/fixtures/selection/fixture.nim`): a clispec program built with
  every entry and for each entry alone, the list and the note, the
  self-description protocols (the JSON Schema, the 64s), no code of
  unselected entries (marker strings absent from binaries), the selector in
  no help screen, negative controls.
- `tests/test_cs_m13_testutils_compatible.nim` (fixtures in
  `tests/fixtures/testutils/`): real nim-testutils sources built with and
  without `compat` on the path and compared.
- `tests/test_cs_m14_tests_entry_exact_run.nim` (fixtures in
  `tests/fixtures/exact/`): `--run-exact` selects exactly the test a name
  names, for `testCase`s and for unittest2 tests in a `tests:` block,
  refuses an unknown or ambiguous name with 64, and test names fit on one
  line.
- `tests/test_cs_m14_tests_entry_one_test_build.nim` (fixture
  `tests/fixtures/one_test/suite.nim`): a `-d:entrypointsTest=<name>` binary
  holds, lists and runs that test alone; an edit of one test's body leaves
  the other tests' binaries byte-identical; the other bodies are not
  type-checked; unknown, empty and multi-line names and builds without the
  tests entry are refused.
- `tests/test_cs_m14_r12_entry_choice.nim` (fixture
  `tests/fixtures/choice/program.nim`): `main` alone by default, the entry
  list and its refusals (`select =` and `out =` included), the selector only
  with several entries, `--entrypoint=list`, the libFuzzer rule, and the
  note per entry set (after `strip`; absent when the section is removed or
  without nim-entrypoints).
- `tests/test_cs_m14_r12_protocol_dispatch.nim` (fixture
  `tests/fixtures/dispatch/program.nim`): `--exec-protocol=<id>` dispatch in
  binaries with one entry and several, an id passed to `main`
  (`addMainProtocol`, also from another module's macro), a library's id
  added before and after `import entrypoints` through nim-exec-protocols'
  registry (one note), unknown ids (64,
  also in a binary that answers none), and the compile-time refusals.
- `tests/test_cs_m14_r12_registered_tests.nim` (fixtures in
  `tests/fixtures/registered/`): the fork's registered tests listed and run
  by the tests entry (order, batches, refusals, the person's form, a
  `tests:` block's framework test run in place, one answerer when
  `entrypoints` is imported after the last test, a `suite` after `main:`
  refused), and with the stock `std/unittest` nothing changes. Which
  `std/unittest` the running `nim` has is probed: run the suite with the
  fork's `nim` first on `PATH` too.
- `tests/test_cs_m14_r12_test_names.nim`: qualified names, short names and
  ids; repeated names; ambiguous and unknown selections (64 naming the
  candidates); package and module derivation.
- `tests/test_cs_m14_r12_test_protocol.nim` (fixtures in
  `tests/fixtures/answer/`): `test/1`: the two documents, batches, the run
  id and slot, the exit code the document gives, the refusals (64, 70), the
  `-d:testutils_test_build` refusal, unittest2 through `compat`, and what a
  caller concludes (`testVerdict`): no document or `fail` is never a pass.
- `tests/test_suite_lists_agree.nim` keeps the three lists of test modules
  equal: the Justfile's `tests`, the nimble `test` task and `repro.nim`'s
  `entrypointsTests`. A new test module goes into all three lists.

## Rules

- **This repository is public.** Code, comments, docs and commit messages
  explain the library on its own terms. Do not cite or link private
  specifications or private repositories, and do not name machines.
- **A feature that is not used leaves no code.** An entry that is not selected
  expands to nothing (its body is not even type-checked); a knob that is off
  is not compiled. Keep it so: gate code with `when` on `entryEnabled`,
  `multiEntry` and `onlyEntry`, and test it with a marker string
  that must be absent from the binary (see the shrink test).
- **A compile-time procedure called with constants is folded by the
  compiler.** The registry is read by `{.compileTime.}` procedures; one called
  with only constant arguments is evaluated at semantic-check time, before the
  registry is filled. Read the registry in templates or pass non-constants.
- **Compatibility is tested against the real thing.** The compat modules are
  checked against nim-testutils' own sources and unittest2, by comparing
  builds with and without them; do not replace that with a copy of their
  behaviour.
- **The protocols are contracts.** Each protocol id fixes its arguments,
  its answer and its exit codes; within `test-list/1` and `test-result/1`
  members are only added, never renamed or removed. Anything else is a new
  id (`test/2`). The note's format belongs to nim-exec-protocols; this
  library only names the ids.
- **The exit code of an unusable entry selection, a protocol the binary
  does not answer, or arguments a protocol does not define, is 64**
  (`usageExitCode`); an unwritable answer file is 70
  (`answerWriteExitCode`). Under `test/1` standard output belongs to the
  tests: the answer goes to the `--out` file, never to standard output.
- **Tests kill only what they started.** A test that runs a process stops it
  by the pid it got when it started it, never by name or pattern (`pkill`,
  `killall`), and every run has a deadline (`runProgram`).
- **Dependencies are found, never faked.** A missing dependency fails the test
  that needs it with a message that says where to set it.
- Every Nim compile keeps its nimcache inside the checkout (`config.nims`).
  The Justfile passes `--skipParentCfg`, so each recipe names its own
  `--nimcache:` under `.nimcache/`. The tests build fixtures under
  `.nimcache/test-builds/`.
- Commit messages follow Conventional Commits (`type(scope): summary`, under
  72 characters) with a body that says why.
