## test_combining: every entry a binary holds is declared in
## nim-exec-protocols' registry with whether it can be combined with other
## entry points, and a compile that combines an entry that cannot be
## combined with another stops, naming both.
##
## The fixture (`tests/fixtures/combining/program.nim`) has a `testCase`, a
## fuzz target, an entry of its own declared `combinable = false` (`solo`)
## and `main`, and prints the registry's entries at the end of its compile
## (`ENTRY <name> combinable=<bool> by=<by>`). It is compiled with the real
## Nim in several ways.
##
## Checked:
##
## * `main` alone (no define): one entry, `main`, combinable, declared by
##   `main:`; the program builds and runs.
## * `-d:entrypoint=main,tests`: `tests` (declared where the tests entry is
##   registered) and `main`, both combinable; each runs.
## * A fuzz target alone: the AFL-shape entry is combinable (and builds
##   beside `main`); the libFuzzer harness (`-d:llvmFuzzer`) is declared
##   not combinable and builds alone.
## * The libFuzzer harness with `main` stops the compile at `main:`, and
##   with the tests entry (declared first) at the fuzz target; each message
##   names both entries and both declaring statements, and says the harness
##   needs an executable of its own.
## * An entry of the program's own declared `combinable = false`: alone it
##   builds; with `main` the compile stops naming both. A `combinable` that
##   is neither `true` nor `false` is refused.
## * A non-combinable `tests` entry declared by another library
##   (`tests/fixtures/combining/sole_tests.nim`, below) with nim-entrypoints'
##   tests entry in a test-only build (`-d:entrypoint=tests`), in both
##   import orders: nim-entrypoints first, or the library's `suite` first
##   with `import entrypoints` after it (a late import). With `main` alone,
##   in both orders as well. Each compile stops, the message names both
##   entries and both declaring statements, and no binary is left. Control:
##   the library alone builds, with one note listing `test/1` and one entry.
## * nim-entrypoints with a clispec description of the program's own command
##   line (`cliOwnCommandLine`): one entry, `main`, and the program builds.
##   When the clispec on the path declares `main` itself, the declaration
##   kept is clispec's, the first.
##
## The stand-in library: nim-entrypoints' suite cannot depend on a test
## framework that declares a non-combinable entry (the one such framework is
## a compiler's standard library), so `sole_tests.nim` makes the same
## registry calls such a framework makes (`addProgramEntry`,
## `addProgramProtocol`, `programNote`) from a `suite` template; the
## registry, the compiler and nim-entrypoints are real. Nothing is mocked.

import std/[os, strutils, unittest]

import harness

const
  fixtureDir = testsDir / "fixtures" / "combining"
  fixture = fixtureDir / "program.nim"
  mainBy = "nim-entrypoints' main: (entrypoints)"
  testsBy = "nim-entrypoints' entryPoint \"tests\" (entrypoints)"
  soloBy = "nim-entrypoints' entryPoint \"solo\" (entrypoints)"
  aflBy = "nim-entrypoints' fuzzTarget \"len\" (entrypoints/fuzz)"
  harnessBy = "nim-entrypoints' fuzzTarget \"len\" under -d:llvmFuzzer " &
    "(entrypoints/fuzz)"
  soleBy = "sole_tests' suite (sole_tests)"
  clispecBy = "clispec's cliOwnCommandLine (clispec/program_note)"
  llvmFlags = ["-d:llvmFuzzer", "--noMain", "--app:staticlib"]

proc entryLines(output: string): seq[string] =
  ## The `ENTRY ...` lines a fixture printed while it was compiled.
  for line in output.splitLines():
    if line.startsWith("ENTRY "):
      result.add(line)

proc entryLine(name: string; combinable: bool; by: string): string =
  "ENTRY " & name & " combinable=" & $combinable & " by=" & by

proc writeSource(name, text: string): string =
  let dir = scratchRoot / "combining_src"
  createDir(dir)
  result = dir / (name & ".nim")
  writeFile(result, text)

proc staticLibOf(name: string): string =
  ## nim writes a static library to `-o:` as given, or with the platform's
  ## `lib` prefix and `.a` suffix.
  result = binaryOf(name)
  if not fileExists(result):
    result = scratchRoot / name / ("lib" & name & ".a")

# Templates, not procedures: `check` marks the running test as failed only
# where it expands inside the test's body; in a procedure it sets the
# process's exit code and the test still reads OK.
template builds(source, name: string; flags: openArray[string];
                paths: openArray[string]): seq[string] =
  ## Compiles `source`; the entry lines it printed.
  block:
    let r = compileProgram(source, name, flags, paths)
    checkpoint(r.output & r.errors)
    require r.code == 0
    entryLines(r.output & r.errors)

template refused(source, name: string; flags: openArray[string];
                 paths: openArray[string]): string =
  ## Compiles `source` expecting a refusal; the compiler's messages.
  block:
    let r = compileProgram(source, name, flags, paths)
    checkpoint(r.output & r.errors)
    check r.code != 0
    check not fileExists(binaryOf(name))
    check not fileExists(scratchRoot / name / ("lib" & name & ".a"))
    r.output & r.errors

template checkNamesBoth(m, newBy, newName, oldBy, oldName, sole: string) =
  ## The registry's message for a refused combination: the declaration that
  ## stopped the compile, the one before it, their places, and the entry
  ## that needs an executable of its own.
  check (newBy & " declares the entry point '" & newName & "' at ") in m
  check (", but " & oldBy & " already declared the entry point '" &
    oldName & "' at ") in m
  check ("'" & sole & "' (") in m
  check "cannot be combined with any other entry point in one executable" in m
  check "give it an executable of its own" in m

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

suite "test_combining":

  test "main alone: one combinable entry, declared by main:":
    let e = builds(fixture, "cb_main", [], [repoDir / "src"])
    check e == @[entryLine("main", true, mainBy)]
    let r = run(binaryOf("cb_main"))
    check r.code == 0
    check r.output == "COMBINEMARKER main\n"

  test "main and tests: two combinable entries, each runs":
    let e = builds(fixture, "cb_main_tests", ["-d:entrypoint=main,tests"],
      [repoDir / "src"])
    check e == @[entryLine("tests", true, testsBy),
      entryLine("main", true, mainBy)]
    let exe = binaryOf("cb_main_tests")
    check run(exe).output == "COMBINEMARKER main\n"
    let t = run(exe, "--entrypoint=tests")
    check t.code == 0
    check "COMBINEMARKER test" in t.output
    check noteIds(exe) == @["test/1"]

  test "a fuzz target alone: AFL-shape combinable, libFuzzer harness not":
    let afl = builds(fixture, "cb_afl", ["-d:entrypoint=fuzz-len"],
      [repoDir / "src"])
    check afl == @[entryLine("fuzz-len", true, aflBy)]
    let withMain = builds(fixture, "cb_afl_main",
      ["-d:entrypoint=main,fuzz-len"], [repoDir / "src"])
    check withMain == @[entryLine("fuzz-len", true, aflBy),
      entryLine("main", true, mainBy)]
    let h = builds(fixture, "cb_harness", @llvmFlags &
      @["-d:entrypoint=fuzz-len"], [repoDir / "src"])
    check h == @[entryLine("fuzz-len", false, harnessBy)]
    let lib = staticLibOf("cb_harness")
    require fileExists(lib)
    check "LLVMFuzzerTestOneInput" in readFile(lib)

  test "negative: the libFuzzer harness with main stops, naming both":
    let m = refused(fixture, "cb_harness_main", @llvmFlags &
      @["-d:entrypoint=main,fuzz-len"], [repoDir / "src"])
    checkNamesBoth(m, mainBy, "main", harnessBy, "fuzz-len", "fuzz-len")
    check "program.nim(" in m

  test "negative: the libFuzzer harness after the tests entry stops":
    # The tests entry is declared when `entrypoints/tests` is imported, so
    # the harness's own declaration is the one that stops the compile.
    let m = refused(fixture, "cb_harness_tests", @llvmFlags &
      @["-d:entrypoint=main,tests,fuzz-len"], [repoDir / "src"])
    checkNamesBoth(m, harnessBy, "fuzz-len", testsBy, "tests", "fuzz-len")

  test "an entry declared combinable = false: alone it builds, beside main not":
    let e = builds(fixture, "cb_solo", ["-d:entrypoint=solo"],
      [repoDir / "src"])
    check e == @[entryLine("solo", false, soloBy)]
    check run(binaryOf("cb_solo")).output == "COMBINEMARKER solo\n"
    let m = refused(fixture, "cb_solo_main", ["-d:entrypoint=main,solo"],
      [repoDir / "src"])
    checkNamesBoth(m, mainBy, "main", soloBy, "solo", "solo")
    let bad = writeSource("bad_combinable", """
import entrypoints
entryPoint "odd", combinable = maybe:
  echo "ODD"
main:
  echo "MAIN"
""")
    let b = refused(bad, "cb_bad_combinable", [], [repoDir / "src"])
    check "combinable is true or false, got maybe" in b

  # A non-combinable `tests` entry from another library, with
  # nim-entrypoints' entries, in both orders.
  const entrypointsFirst = """
import entrypoints
import entrypoints/tests
import sole_tests
testCase "t1":
  echo "T1"
suite "s":
  echo "SOLE"
main:
  echo "MAIN"
"""
  # The library's `suite` first, `import entrypoints` after it: the late
  # import, which the registry stops at nim-entrypoints' declaration.
  const soleFirst = """
import sole_tests
suite "s":
  echo "SOLE"
import entrypoints
import entrypoints/tests
testCase "t1":
  echo "T1"
main:
  echo "MAIN"
"""

  test "negative: a non-combinable tests entry after nim-entrypoints' stops":
    let src = writeSource("ep_first", entrypointsFirst)
    let m = refused(src, "cb_ep_first", ["-d:entrypoint=tests"],
      [repoDir / "src", fixtureDir])
    checkNamesBoth(m, soleBy, "tests", testsBy, "tests", "tests")
    check "ep_first.nim(6, 7)" in m
    check "src" / "entrypoints" / "tests.nim(" in m

  test "negative: a late import of entrypoints after a non-combinable entry stops":
    let src = writeSource("sole_first", soleFirst)
    let m = refused(src, "cb_sole_first", ["-d:entrypoint=tests"],
      [repoDir / "src", fixtureDir])
    checkNamesBoth(m, testsBy, "tests", soleBy, "tests", "tests")
    check "sole_first.nim(2, 7)" in m

  test "negative: main beside a non-combinable entry stops, either order":
    for (name, text) in [("ep_first_main", entrypointsFirst),
                         ("sole_first_main", soleFirst)]:
      checkpoint(name)
      let src = writeSource(name, text)
      let m = refused(src, "cb_" & name, [], [repoDir / "src", fixtureDir])
      # `main:` is the last declaration in both orders.
      checkNamesBoth(m, mainBy, "main", soleBy, "tests", "tests")

  test "the control: the non-combinable library alone builds":
    let src = writeSource("sole_alone", """
import exec_protocols/registry
import sole_tests
suite "a":
  echo "SOLE a"
suite "b":
  echo "SOLE b"
static:
  for e in programEntries():
    echo "ENTRY ", e.name, " combinable=", e.combinable, " by=", e.by
""")
    let e = builds(src, "cb_sole_alone", ["-d:entrypoint=tests"],
      [fixtureDir])
    check e == @[entryLine("tests", false, soleBy)]
    let exe = binaryOf("cb_sole_alone")
    check noteDocuments(exe) == 1
    check noteIds(exe) == @["test/1"]
    check run(exe).output == "SOLE a\nSOLE b\n"

  test "with clispec's own command line: one entry, main":
    let src = writeSource("with_clispec", """
import entrypoints
import clispec
import clispec/program_note
import exec_protocols/registry

cliProgram(Tool, "tool"):
  flag jobs is int, default = 4

cliOwnCommandLine(Tool)

main:
  let conf = Tool.load()
  echo "MAIN ", conf.jobs

static:
  for e in programEntries():
    echo "ENTRY ", e.name, " combinable=", e.combinable, " by=", e.by
""")
    let e = builds(src, "cb_clispec", [], [repoDir / "src", clispecPath()])
    require e.len == 1
    check e[0].startsWith("ENTRY main combinable=true by=")
    # The clispec on the path may predate its own declaration; when it
    # declares `main`, its declaration comes first and is the one kept.
    let declaresMain = "addProgramEntry" in
      readFile(clispecPath() / "clispec" / "program_note.nim")
    checkpoint("clispec declares main: " & $declaresMain)
    if declaresMain:
      check e[0] == entryLine("main", true, clispecBy)
    else:
      check e[0] == entryLine("main", true, mainBy)
    let exe = binaryOf("cb_clispec")
    check run(exe, "--jobs", "7").output == "MAIN 7\n"
    check noteIds(exe) == @["complete-request/1"]
