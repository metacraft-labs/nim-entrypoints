## test_cs_m14_r12_protocol_dispatch: `--exec-protocol=<id>` as the first
## argument selects the entry that answers the protocol `id`, in a binary
## with one entry or several; an id `main` answers itself (as clispec's
## command line answers `complete-request/1`) reaches `main` with every
## argument unchanged; any other id exits 64. The note lists exactly the ids
## the binary answers.
##
## The fixture (`tests/fixtures/dispatch/program.nim`) has an entry `echo`
## that answers `x-echo/1`, an entry `plain` that answers none, the tests
## entry (`test/1`), and a `main:` that declares `complete-request/1` under
## `-d:fixtureMainProtocol` (`addMainProtocol`, the hook clispec uses);
## under `-d:fixtureCompEntry` an entry `comp` answers that id as well. Each
## prints the protocol it runs under and its arguments. Small programs the
## test writes check the compile-time refusals.
##
## Checked:
##
## * A binary with several entries: `--exec-protocol=x-echo/1 a b` runs
##   `echo` with `a b` under `x-echo/1`; `--exec-protocol=test/1 ...` runs
##   the tests; `--exec-protocol=complete-request/1 ...` runs `main` with
##   every argument, the protocol argument included; an id the binary does
##   not answer, and a malformed one, exit 64 naming the ids it answers and
##   run nothing. The protocol argument anywhere but first is an ordinary
##   argument (of `main`, or of the entry the selector chose).
## * A binary with one entry: the protocol is answered as in one with
##   several (`echo` alone, the tests alone), bare arguments still reach the
##   entry, and another id exits 64.
## * `main` alone with `addMainProtocol`: the id reaches `main` unchanged,
##   another exits 64. `main` alone without it, and an entry that answers no
##   protocol alone: the note lists nothing and every protocol argument
##   exits 64, saying the binary answers none, before `main` or the entry
##   runs (control: the same binary runs with the argument anywhere but
##   first). None of them holds the run-time selector.
## * The note: each binary's ids, read back with nim-exec-protocols' reader;
##   `main`'s id is listed only when the binary holds `main`, and once when
##   an entry answers it too (the entry then answers).
## * The hook as a library uses it: a macro of another module emits
##   `when declared(addMainProtocol): static: addMainProtocol(...)` into the
##   main module, which imports `entrypoints`; the id is listed and reaches
##   `main`. Control: the same macro in a program without nim-entrypoints
##   compiles to nothing (no note).
## * One note, whatever the order: a library that answers a protocol itself
##   through nim-exec-protocols' registry (`addProgramProtocol`, and a note
##   of its own only when no owner claimed it) adds its id after
##   `import entrypoints`, or before it: either way the binary carries one
##   note listing the id once (also when `addMainProtocol` adds it again),
##   and the id reaches `main`. Before the import, an entry's id (the tests
##   entry's `test/1`) cannot join the note the library already wrote: the
##   compile stops and names the fix (control: the import first builds,
##   one note with both ids). Control: the library alone writes its note.
## * A library that answers its ids at start-up (a test framework that
##   runs its tests when it is initialised, as the metacraft-labs Nim fork's
##   `std/unittest` does in a test-only build) and wrote the note before
##   `import entrypoints`, here after its last `suite`: the compile stops at
##   nim-entrypoints' claim with the registry's message, naming both
##   modules and the fix, since the program would answer `test/1` twice.
##   Control: `import entrypoints` first builds, one note listing `test/1`.
## * Refused at compile time: two entries of one binary that answer one id
##   (control: the same program building either alone), a protocol that is
##   not an id, `addMainProtocol` with a malformed id or after `main:`.
##
## Nothing is mocked: the compiler and the binaries run for real.

import std/[os, sets, strutils, unittest]

import harness

const fixture = testsDir / "fixtures" / "dispatch" / "program.nim"

var built: HashSet[string]

proc build(name: string; flags: varargs[string]): string =
  if name notin built:
    let r = compileProgram(fixture, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc line(who, proto: string; args: openArray[string]): string =
  "DISPATCHMARKER " & who & " proto=" & proto & " args=" & $(@args) & "\n"

proc writeSource(name, text: string): string =
  let dir = scratchRoot / "dispatch_src"
  createDir(dir)
  result = dir / (name & ".nim")
  writeFile(result, text)

# A template, not a procedure: `check` marks the running test as failed only
# where it expands inside the test's body; in a procedure it sets the
# process's exit code and the test still reads OK.
template refusedSource(source, name: string; flags: varargs[string]): string =
  block:
    let r = compileProgram(source, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    check r.code != 0
    r.output & r.errors

suite "test_cs_m14_r12_protocol_dispatch":

  test "a binary with several entries dispatches the protocol argument":
    let exe = build("dp_multi", "-d:entrypoint=main,echo,plain,tests",
      "-d:fixtureMainProtocol")
    check noteIds(exe) == @["complete-request/1", "test/1", "x-echo/1"]
    var r = run(exe, "--exec-protocol=x-echo/1", "a", "b")
    check r.code == 0
    check r.output == line("echo", "x-echo/1", ["a", "b"])
    # an id main answers itself: every argument reaches main unchanged
    r = run(exe, "--exec-protocol=complete-request/1", "zsh", "w")
    check r.output == line("main", "complete-request/1",
      ["--exec-protocol=complete-request/1", "zsh", "w"])
    # the tests answer test/1
    let path = answerFile("dp_multi_list")
    r = run(exe, "--exec-protocol=test/1", "--out=" & path, "--list")
    check r.code == 0
    check "\"schema\":\"test-list/1\"" in readAnswer(path)
    # without the protocol argument: the selector, then main
    r = run(exe, "--entrypoint=echo", "a")
    check r.output == line("echo", "", ["a"])
    r = run(exe, "--entrypoint=plain", "a")
    check r.output == line("plain", "", ["a"])
    r = run(exe, "a")
    check r.output == line("main", "", ["a"])

  test "the protocol argument anywhere but first is an ordinary argument":
    let exe = build("dp_multi", "-d:entrypoint=main,echo,plain,tests",
      "-d:fixtureMainProtocol")
    var r = run(exe, "x", "--exec-protocol=x-echo/1")
    check r.output == line("main", "", ["x", "--exec-protocol=x-echo/1"])
    r = run(exe, "--entrypoint=plain", "--exec-protocol=x-echo/1")
    check r.output == line("plain", "", ["--exec-protocol=x-echo/1"])
    r = run(exe, "--entrypoint=echo", "--exec-protocol=x-echo/1", "a")
    check r.output == line("echo", "", ["--exec-protocol=x-echo/1", "a"])

  test "negative: an id the binary does not answer exits 64 and runs nothing":
    let exe = build("dp_multi", "-d:entrypoint=main,echo,plain,tests",
      "-d:fixtureMainProtocol")
    for id in ["nope/1", "x-echo/2", "help-json/1", "Bad", "x-echo/01", ""]:
      let r = run(exe, "--exec-protocol=" & id, "a")
      check r.code == 64
      check r.output == ""
      check ("does not answer the protocol '" & id & "'") in r.errors
      check "it answers: test/1, x-echo/1, complete-request/1" in r.errors
    # the control: the same arguments with an id it answers
    check run(exe, "--exec-protocol=x-echo/1", "a").code == 0

  test "a binary with one entry answers its protocol and takes bare arguments":
    let echo = build("dp_echo", "-d:entrypoint=echo")
    check noteIds(echo) == @["x-echo/1"]
    var r = run(echo, "--exec-protocol=x-echo/1", "a")
    check r.output == line("echo", "x-echo/1", ["a"])
    r = run(echo, "a", "--exec-protocol=x-echo/1")
    check r.output == line("echo", "", ["a", "--exec-protocol=x-echo/1"])
    r = run(echo, "--entrypoint=echo")
    check r.output == line("echo", "", ["--entrypoint=echo"])
    r = run(echo, "--exec-protocol=test/1", "--out=x", "--list")
    check r.code == 64
    check r.output == ""
    let tests = build("dp_tests", "-d:entrypoint=tests")
    check noteIds(tests) == @["test/1"]
    r = run(tests, "--exec-protocol=x-echo/1")
    check r.code == 64
    check "it answers: test/1" in r.errors
    # an entry that answers no protocol, alone: no note id, and a protocol
    # argument is refused
    let plain = build("dp_plain", "-d:entrypoint=plain")
    check noteDocuments(plain) == 1
    check noteIds(plain).len == 0
    r = run(plain, "--exec-protocol=x-echo/1", "a")
    check r.code == 64
    check r.output == ""
    check "it answers no protocol" in r.errors
    # the control: anywhere but first it is the entry's argument
    r = run(plain, "a", "--exec-protocol=x-echo/1")
    check r.code == 0
    check r.output == line("plain", "", ["a", "--exec-protocol=x-echo/1"])

  test "main alone answers the ids it declares, and refuses every id without one":
    let withId = build("dp_main_id", "-d:fixtureMainProtocol")
    check noteIds(withId) == @["complete-request/1"]
    var r = run(withId, "--exec-protocol=complete-request/1", "bash", "x")
    check r.code == 0
    check r.output == line("main", "complete-request/1",
      ["--exec-protocol=complete-request/1", "bash", "x"])
    r = run(withId, "--exec-protocol=x-echo/1")
    check r.code == 64
    check "it answers: complete-request/1" in r.errors
    r = run(withId, "a")
    check r.output == line("main", "", ["a"])
    # without it: the note lists nothing, and every protocol argument is
    # refused before main runs
    let plain = build("dp_main")
    check noteDocuments(plain) == 1
    check noteIds(plain).len == 0
    for id in ["complete-request/1", "test/1", "x-echo/1", ""]:
      r = run(plain, "--exec-protocol=" & id, "x")
      check r.code == 64
      check r.output == ""
      check ("does not answer the protocol '" & id & "'; it answers no " &
        "protocol") in r.errors
    # the controls: main runs with the argument anywhere but first, and with
    # none
    r = run(plain, "x", "--exec-protocol=complete-request/1")
    check r.code == 0
    check r.output == line("main", "",
      ["x", "--exec-protocol=complete-request/1"])
    check run(plain).output == line("main", "", [])
    # one entry: the refusal is there, the run-time selector is not
    for exe in ["dp_main", "dp_main_id"]:
      checkpoint(exe)
      check binaryHolds(exe, "refuseUnansweredProtocol")
      check not binaryHolds(exe, "entryPrelude")
      check not binaryHolds(exe, "entryUsageError")

  test "main's id is listed only when the binary holds main":
    let tests = build("dp_tests_mainid", "-d:entrypoint=tests",
      "-d:fixtureMainProtocol")
    check noteIds(tests) == @["test/1"]
    let r = run(tests, "--exec-protocol=complete-request/1")
    check r.code == 64

  test "an entry that answers main's id answers it, listed once":
    let exe = build("dp_comp", "-d:entrypoint=main,comp",
      "-d:fixtureMainProtocol", "-d:fixtureCompEntry")
    check noteIds(exe) == @["complete-request/1"]
    let r = run(exe, "--exec-protocol=complete-request/1", "zsh", "w")
    check r.output == line("comp", "complete-request/1", ["zsh", "w"])
    # the control: without the entry in the binary, main answers it
    let without = build("dp_comp_off", "-d:entrypoint=main,echo",
      "-d:fixtureMainProtocol", "-d:fixtureCompEntry")
    check run(without, "--exec-protocol=complete-request/1", "z").output ==
      line("main", "complete-request/1",
        ["--exec-protocol=complete-request/1", "z"])

  test "negative: protocol declarations a binary cannot hold stop the compile":
    let twice = writeSource("twice", """
import entrypoints
entryPoint "one", protocol = "x-same/1":
  echo "ONE"
entryPoint "two", protocol = "x-same/1":
  echo "TWO"
main:
  echo "MAIN"
""")
    let m = refusedSource(twice, "dp_twice", "-d:entrypoint=main,one,two")
    check "the entries 'one' and 'two' both answer the protocol x-same/1" in m
    # the controls: either one alone builds
    for entry in ["one", "two"]:
      let r = compileProgram(twice, "dp_twice_" & entry,
        ["-d:entrypoint=main," & entry], [repoDir / "src"])
      checkpoint(r.output & r.errors)
      check r.code == 0
    let badId = writeSource("bad_id", """
import entrypoints
entryPoint "one", protocol = "Not An Id":
  echo "ONE"
main:
  echo "MAIN"
""")
    check "'Not An Id' is not a protocol id" in refusedSource(badId,
      "dp_bad_id")
    let badMain = writeSource("bad_main_id", """
import entrypoints
static: addMainProtocol("complete-request")
main:
  echo "MAIN"
""")
    check "addMainProtocol: 'complete-request' is not a protocol id" in
      refusedSource(badMain, "dp_bad_main_id")
    let late = writeSource("late_main_id", """
import entrypoints
main:
  echo "MAIN"
static: addMainProtocol("complete-request/1")
""")
    check "addMainProtocol('complete-request/1') after `main:`" in
      refusedSource(late, "dp_late_main_id")

  test "a library declares main's id through the hook it tests for":
    # The guarded declaration a library could emit into the main module,
    # which imports `entrypoints`: still honoured.
    discard writeSource("ownline_guarded", """
import std/macros
macro ownCommandLine*(): untyped =
  parseStmt("when declared(addMainProtocol):\n" &
    "  static: addMainProtocol(\"complete-request/1\")\n")
""")
    let withEp = writeSource("hook_with", """
import entrypoints
import ownline_guarded
ownCommandLine()
main:
  echo "DISPATCHMARKER main proto=", entryProtocol(), " args=", entryArgs()
""")
    var c = compileProgram(withEp, "dp_hook_with", [], [repoDir / "src"])
    checkpoint(c.output & c.errors)
    require c.code == 0
    let exe = binaryOf("dp_hook_with")
    check noteIds(exe) == @["complete-request/1"]
    var r = run(exe, "--exec-protocol=complete-request/1", "bash", "x")
    check r.code == 0
    check r.output == line("main", "complete-request/1",
      ["--exec-protocol=complete-request/1", "bash", "x"])
    # the control: without nim-entrypoints the guard is false, and the
    # program builds and runs as it is
    let without = writeSource("hook_without", """
import ownline_guarded
ownCommandLine()
echo "DISPATCHMARKER plain"
""")
    c = compileProgram(without, "dp_hook_without", [], [])
    checkpoint(c.output & c.errors)
    require c.code == 0
    check noteDocuments(binaryOf("dp_hook_without")) == 0
    r = run(binaryOf("dp_hook_without"))
    check r.output == "DISPATCHMARKER plain\n"

  # A library that answers a protocol itself, as clispec's own command line
  # does, through nim-exec-protocols' registry: it adds the id to the
  # program's ids, and writes the note itself only when no owner claimed
  # it. nim-entrypoints claims the note when it is imported, so whatever
  # the order of the library's statement and `import entrypoints`, the
  # binary carries one note that lists the id once.
  const ownline = """
import std/macros
import exec_protocols/registry
macro ownCommandLine*(at: untyped): untyped =
  addProgramProtocol("complete-request/1", "ownline's ownCommandLine", at)
  if programNoteOwner() == "":
    result = programNote("ownline's ownCommandLine", programProtocols(), at)
  else:
    result = newStmtList()
"""
  const mainBody = """
main:
  echo "DISPATCHMARKER main proto=", entryProtocol(), " args=", entryArgs()
"""

  # A template, not a procedure: `check` marks the test that runs it as
  # failed only when it expands inside the test's body.
  template checkOneNoteToMain(name: string) =
    let exe = binaryOf(name)
    check noteDocuments(exe) == 1
    check noteIds(exe) == @["complete-request/1"]
    check noteFoundInSection(exe)
    let r1 = run(exe, "--exec-protocol=complete-request/1", "bash", "x")
    check r1.code == 0
    check r1.output == line("main", "complete-request/1",
      ["--exec-protocol=complete-request/1", "bash", "x"])
    let r = run(exe, "--exec-protocol=x-other/1")
    check r.code == 64
    check r.output == ""
    check "it answers: complete-request/1" in r.errors

  test "a library's id added after `import entrypoints`: one note":
    discard writeSource("ownline", ownline)
    let src = writeSource("reg_after", """
import entrypoints
import ownline
ownCommandLine("here")
static: addMainProtocol("complete-request/1")
""" & mainBody)
    let c = compileProgram(src, "dp_reg_after", [], [repoDir / "src"])
    checkpoint(c.output & c.errors)
    require c.code == 0
    checkOneNoteToMain("dp_reg_after")

  test "a library's id added before `import entrypoints`: one note":
    discard writeSource("ownline", ownline)
    let src = writeSource("reg_before", """
import ownline
ownCommandLine("here")
import entrypoints
""" & mainBody)
    let c = compileProgram(src, "dp_reg_before", [], [repoDir / "src"])
    checkpoint(c.output & c.errors)
    require c.code == 0
    checkOneNoteToMain("dp_reg_before")

  test "before `import entrypoints`, an entry's id cannot join the note":
    # The library wrote the note before nim-entrypoints was imported, and
    # the tests entry answers test/1, which that note does not list: the
    # compile stops and names the fix. Control: the same program with the
    # import first builds and lists both ids in one note.
    discard writeSource("ownline", ownline)
    let late = writeSource("reg_before_tests", """
import ownline
ownCommandLine("here")
import entrypoints
import entrypoints/tests
testCase "t1":
  echo "T1"
""" & mainBody)
    let m = refusedSource(late, "dp_reg_before_tests",
      "-d:entrypoint=main,tests")
    check "nim-entrypoints writes this program's Executable Protocol " &
      "Note, listing test/1, complete-request/1, but ownline's " &
      "ownCommandLine already wrote it at " in m
    check "reg_before_tests.nim(2, 16), listing complete-request/1" in m
    check "import entrypoints (or a module that imports it) before " in m
    let first = writeSource("reg_first_tests", """
import entrypoints
import entrypoints/tests
import ownline
ownCommandLine("here")
testCase "t1":
  echo "T1"
""" & mainBody)
    let c = compileProgram(first, "dp_reg_first_tests",
      ["-d:entrypoint=main,tests"], [repoDir / "src"])
    checkpoint(c.output & c.errors)
    require c.code == 0
    let exe = binaryOf("dp_reg_first_tests")
    check noteDocuments(exe) == 1
    check noteIds(exe) == @["complete-request/1", "test/1"]

  # A stand-in for a test framework that answers `test/1` from its own
  # start-up code: imported before any owner claimed the note, it writes
  # the note and tells the registry it answers at start-up
  # (`answersAtStartup`), as the metacraft-labs Nim fork's `std/unittest`
  # does in a test-only build. Its `suite` only runs the body.
  const startupLib = """
import std/macros
import exec_protocols/registry
macro writeStartupNote(at: untyped): untyped =
  if programNoteOwner() == "":
    addProgramProtocol("test/1", "startuplib", at)
    result = programNote("startuplib", programProtocols(), at,
      answersAtStartup = true)
  else:
    result = newStmtList()
writeStartupNote(here)
template suite*(name: string; body: untyped) =
  body
"""

  test "negative: imported after a start-up answerer's last suite, the compile stops":
    discard writeSource("startuplib", startupLib)
    let late = writeSource("startup_late", """
import startuplib
suite "s":
  echo "DISPATCHMARKER suite"
import entrypoints
import entrypoints/tests
testCase "t1":
  echo "T1"
""" & mainBody)
    let m = refusedSource(late, "dp_startup_late", "-d:entrypoint=tests")
    check "nim-entrypoints (entrypoints) answers this program's protocols, " &
      "but startuplib was imported before entrypoints: it already wrote " &
      "the program's Executable Protocol Note at " in m
    check ", listing test/1, and answers test/1 itself when the program " &
      "starts, so the program would have two answerers" in m
    check "import entrypoints (or a module that imports it) before " &
      "startuplib" in m
    check not fileExists(binaryOf("dp_startup_late"))

  test "the control: `import entrypoints` before a start-up answerer, one note":
    discard writeSource("startuplib", startupLib)
    let first = writeSource("startup_first", """
import entrypoints
import entrypoints/tests
import startuplib
suite "s":
  echo "DISPATCHMARKER suite"
testCase "t1":
  echo "T1"
""" & mainBody)
    let c = compileProgram(first, "dp_startup_first",
      ["-d:entrypoint=tests"], [repoDir / "src"])
    checkpoint(c.output & c.errors)
    require c.code == 0
    let exe = binaryOf("dp_startup_first")
    check noteDocuments(exe) == 1
    check noteIds(exe) == @["test/1"]
    check noteFoundInSection(exe)

  test "the control: the library alone writes its own note":
    discard writeSource("ownline", ownline)
    let alone = writeSource("reg_alone", """
import ownline
ownCommandLine("here")
echo "DISPATCHMARKER plain"
""")
    let c = compileProgram(alone, "dp_reg_alone", [], [])
    checkpoint(c.output & c.errors)
    require c.code == 0
    check noteDocuments(binaryOf("dp_reg_alone")) == 1
    check noteIds(binaryOf("dp_reg_alone")) == @["complete-request/1"]
