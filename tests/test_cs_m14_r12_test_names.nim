## test_cs_m14_r12_test_names: how the tests entry names a test, and how
## `--run-exact` selects one.
##
## Every test has a qualified name `<package>::<module>::<suite>::<name>`
## (no suite part outside a suite), a short name and an id `#<n>`. The
## package and module are taken at compile time from the module's file:
## the nearest `.nimble` file above it (its `srcDir` left out of the
## module), else a `repro.nim` with `package <name>:`, else the program's own
## name. Names may repeat; a name that selects several tests is refused.
##
## The programs are written by the test and compiled with the real Nim, as a
## test-only binary (`-d:entrypoint=tests`) unless a case says otherwise.
##
## Checked:
##
## * Two `testCase`s with one name, a `testCase` and a block test with one
##   qualified name, and the same name in two modules all compile and are
##   listed, each with its own id. A short name that selects several tests,
##   and a qualified name that does, exit 64 and name every candidate's
##   qualified name and id, through `test/1` (no document) and the person's
##   form; the id, or the qualified name where it is unique, selects one.
## * Selection takes exactly an id, a full qualified name or a short name:
##   a partial qualification, `#0`, an id past the end and an unknown name
##   exit 64 and list the tests. A test whose short name holds `::` is
##   selected by its qualified name or its id, not by its short name.
## * A block test under a `when` branch is listed only when the branch is
##   compiled.
## * Tests registered at run time (`registerTestCase`) with one name are all
##   listed under one qualified name, and selected by id.
## * The package and module: a `.nimble` package with `srcDir = "src"`, a
##   module outside its `srcDir`, a `repro.nim` package, and a program in no
##   package (the program's name). A person is shown a short name, or the
##   qualified name when another test has the same short name.
##
## * Under a compiler whose `std/unittest` has a test-only mode (the
##   metacraft-labs Nim fork's), the programs whose `tests:` blocks hold
##   `std/unittest` tests declare the `tests` entry point twice, and each
##   test-only compile of them stops, naming both (`harness`,
##   `unittestHasTestOnlyMode`); the cases above that build them check that
##   instead.
##
## Nothing is mocked: the compiler is the one running this test.

import std/[json, os, strutils, unittest]

import harness

# `entrypoints` before `std/unittest`; the order does not change the
# program's note.
const header = "import entrypoints\nimport entrypoints/tests\nimport std/unittest\n"

proc program(name, text: string): string =
  ## Writes `text` as `<scratch>/names_src/<name>.nim`.
  let dir = scratchRoot / "names_src"
  createDir(dir)
  result = dir / (name & ".nim")
  writeFile(result, text)

proc qualifiedOf(name, test: string): string =
  ## The qualified name of a test outside a suite in a program `program`
  ## wrote.
  entrypointsPrefix & ".nimcache/test-builds/names_src/" & name & "::" & test

proc compile(source, name: string;
             flags = @["-d:entrypoint=tests"]): RunResult =
  result = compileProgram(source, name, flags, [repoDir / "src"])
  checkpoint(source & " -> " & $result.code & "\n" & result.output &
    result.errors)

proc mustCompile(source, name: string;
                 flags = @["-d:entrypoint=tests"]): string =
  require compile(source, name, flags).code == 0
  binaryOf(name)

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc listing(exe: string): seq[(string, string, string)] =
  ## (name, qualified, id) of each test, from `test/1`'s `--list`.
  let path = answerFile(exe.extractFilename & "_list")
  let r = run(exe, "--exec-protocol=test/1", "--out=" & path, "--list")
  require r.code == 0
  for t in parseJson(readAnswer(path))["tests"]:
    result.add((t["name"].getStr, t["qualified"].getStr, t["id"].getStr))

# Templates, not procedures: `check` marks the running test as failed only
# where it expands inside the test's body; in a procedure it sets the
# process's exit code and the test still reads OK.
template ranOne(exe, test, marker: string) =
  ## `--run-exact=<test>` runs exactly the test that prints `marker`.
  block:
    let path = answerFile(exe.extractFilename & "_one")
    let r = run(exe, "--exec-protocol=test/1", "--out=" & path,
      "--run-exact=" & test)
    check r.code == 0
    check marker in r.output
    check parseJson(readAnswer(path))["tests"].len == 1

template refusedSelection(exe, test: string): RunResult =
  ## `--run-exact=<test>` that must be refused: 64, no document.
  block:
    let path = answerFile(exe.extractFilename & "_refused")
    let r = run(exe, "--exec-protocol=test/1", "--out=" & path,
      "--run-exact=" & test)
    check r.code == 64
    check not fileExists(path)
    r

suite "test_cs_m14_r12_test_names":

  test "two testCases with one name compile, list and are told apart":
    let src = program("two_cases", header & """
testCase "same":
  echo "NAMEMARKER first"
testCase "other":
  echo "NAMEMARKER other"
testCase "same":
  echo "NAMEMARKER second"
main:
  discard
""")
    let exe = mustCompile(src, "nm_two_cases")
    let same = qualifiedOf("two_cases", "same")
    check listing(exe) == @[("same", same, "#1"),
      ("other", qualifiedOf("two_cases", "other"), "#2"),
      ("same", same, "#3")]
    # the short name and the qualified name both name two tests
    for name in ["same", same]:
      let r = refusedSelection(exe, name)
      check "names 2 tests; select one by its qualified name or its id" in
        r.errors
      check ("\n  " & same & " #1") in r.errors
      check ("\n  " & same & " #3") in r.errors
      check "NAMEMARKER" notin r.output
    # the person's form refuses the same way
    let person = run(exe, "--run-exact=same")
    check person.code == 64
    check "#3" in person.errors
    check "NAMEMARKER" notin person.output
    # the ids select each; a unique short name selects its test
    ranOne(exe, "#1", "NAMEMARKER first")
    ranOne(exe, "#3", "NAMEMARKER second")
    ranOne(exe, "other", "NAMEMARKER other")
    # a person is shown the qualified name and the id of each `same`
    let all = run(exe)
    check ("[OK] " & same & " #1\n") in all.output
    check "[OK] other\n" in all.output

  test "a testCase and a block test may share a qualified name":
    let src = program("mixed", header & """
testCase "s::t":
  echo "NAMEMARKER case"
tests:
  disableParamFiltering()
  suite "s":
    test "t":
      echo "NAMEMARKER block"
main:
  discard
""")
    if unittestHasTestOnlyMode():
      checkCombinedTestsStop(compile(src, "nm_mixed"), "nm_mixed")
    else:
      let exe = mustCompile(src, "nm_mixed")
      let both = qualifiedOf("mixed", "s::t")
      check listing(exe) == @[("s::t", both, "#1"), ("t", both, "#2")]
      let r = refusedSelection(exe, both)
      check ("\n  " & both & " #1") in r.errors
      check ("\n  " & both & " #2") in r.errors
      # the block test's short name is unique; the testCase's short name holds
      # `::`, so it is read as a (partial) qualified name and names nothing
      ranOne(exe, "t", "NAMEMARKER block")
      check "no test is named so" in refusedSelection(exe, "s::t").errors
      ranOne(exe, "#1", "NAMEMARKER case")

  test "the same name in two modules differs by its module":
    discard program("lib_a", header & """
testCase "shared":
  echo "NAMEMARKER lib"
""")
    let main = program("main_a", "import lib_a\n" & header & """
testCase "shared":
  echo "NAMEMARKER main"
main:
  discard
""")
    let exe = mustCompile(main, "nm_modules")
    let libName = qualifiedOf("lib_a", "shared")
    let mainName = qualifiedOf("main_a", "shared")
    check listing(exe) == @[("shared", libName, "#1"),
      ("shared", mainName, "#2")]
    check "names 2 tests" in refusedSelection(exe, "shared").errors
    ranOne(exe, libName, "NAMEMARKER lib")
    ranOne(exe, mainName, "NAMEMARKER main")
    # a person sees the qualified names, which are unique here
    let all = run(exe)
    check ("[OK] " & libName & "\n") in all.output

  test "negative: selection takes an id, a qualified name or a short name, nothing between":
    let src = program("exactly", header & """
testCase "alpha":
  echo "NAMEMARKER alpha"
main:
  discard
""")
    let exe = mustCompile(src, "nm_exactly")
    for test in ["exactly::alpha", "names_src/exactly::alpha", "alp", "#0",
                 "#2", "#01x", "ALPHA", ""]:
      let r = refusedSelection(exe, test)
      check "no test is named so" in r.errors
      check ("\n  " & qualifiedOf("exactly", "alpha") & " #1") in r.errors
      check "NAMEMARKER" notin r.output
    # the controls: each full spelling selects it
    for test in ["#1", "alpha", qualifiedOf("exactly", "alpha")]:
      ranOne(exe, test, "NAMEMARKER alpha")

  test "a block test under a when branch is listed only when compiled":
    let src = program("when_branch", header & """
tests:
  disableParamFiltering()
  when defined(fixtureOn):
    test "w":
      echo "NAMEMARKER w"
  else:
    test "v":
      echo "NAMEMARKER v"
main:
  discard
""")
    if unittestHasTestOnlyMode():
      checkCombinedTestsStop(compile(src, "nm_when_off"), "nm_when_off")
      checkCombinedTestsStop(compile(src, "nm_when_on",
        @["-d:entrypoint=tests", "-d:fixtureOn"]), "nm_when_on")
    else:
      let off = mustCompile(src, "nm_when_off")
      check listing(off) == @[("v", qualifiedOf("when_branch", "v"), "#1")]
      let on = mustCompile(src, "nm_when_on",
        @["-d:entrypoint=tests", "-d:fixtureOn"])
      check listing(on) == @[("w", qualifiedOf("when_branch", "w"), "#1")]
      ranOne(on, "w", "NAMEMARKER w")

  test "tests registered at run time with one name are selected by id":
    let src = program("generated", header & """
proc body(n: int): proc () {.closure.} =
  result = proc () = echo "GENMARKER ", n
for i in 1 .. 3:
  registerTestCase("gen", body(i))
main:
  discard
""")
    let exe = mustCompile(src, "nm_generated")
    let gen = qualifiedOf("generated", "gen")
    check listing(exe) == @[("gen", gen, "#1"), ("gen", gen, "#2"),
      ("gen", gen, "#3")]
    check "names 3 tests" in refusedSelection(exe, "gen").errors
    for i in 1 .. 3:
      ranOne(exe, "#" & $i, "GENMARKER " & $i)

  test "the package and module come from the module's file":
    let root = scratchRoot / "names_pkg"
    # a Nimble package with srcDir = "src"
    let lib = root / "mylib"
    createDir(lib / "src" / "mylib")
    createDir(lib / "tests")
    writeFile(lib / "mylib.nimble",
      "version = \"0.1.0\"\nsrcDir        = \"src\"\n")
    writeFile(lib / "src" / "mylib" / "strings.nim", header & """
testCase "upper":
  echo "PKGMARKER upper"
""")
    let runner = lib / "tests" / "run.nim"
    writeFile(runner, "import ../src/mylib/strings\n" & header & """
testCase "local":
  echo "PKGMARKER local"
main:
  discard
""")
    let exe = mustCompile(runner, "nm_nimble")
    check listing(exe) == @[
      ("upper", "mylib::mylib/strings::upper", "#1"),
      ("local", "mylib::tests/run::local", "#2")]
    # a reprobuild package
    let rroot = root / "rpkg"
    createDir(rroot / "lib")
    writeFile(rroot / "repro.nim",
      "import repro_project_dsl\n\npackage rlib:\n  library rlib\n")
    let rsrc = rroot / "lib" / "a.nim"
    writeFile(rsrc, header & """
testCase "x":
  echo "PKGMARKER x"
main:
  discard
""")
    check listing(mustCompile(rsrc, "nm_repro")) ==
      @[("x", "rlib::lib/a::x", "#1")]
    # a program in no package: the program's own name, and the module's
    # path below the program's directory
    let loose = getTempDir() / ("nim-entrypoints-names-" &
      $getCurrentProcessId())
    createDir(loose / "sub")
    defer: removeDir(loose)
    writeFile(loose / "sub" / "m.nim", header & """
testCase "inner":
  discard
""")
    let prog = loose / "prog.nim"
    writeFile(prog, "import sub/m\n" & header & """
testCase "outer":
  discard
main:
  discard
""")
    check listing(mustCompile(prog, "nm_loose")) == @[
      ("inner", "prog::sub/m::inner", "#1"),
      ("outer", "prog::prog::outer", "#2")]

  test "quotes, backslashes and control characters reach the documents intact":
    let src = program("escapes", header & """
testCase "say \"hi\"\tto C:\\dir":
  raise newException(ValueError, "line one\nline \"two\"\r\x01\x1f\\end")
main:
  discard
""")
    let exe = mustCompile(src, "nm_escapes")
    let name = "say \"hi\"\tto C:\\dir"
    check listing(exe) == @[(name, qualifiedOf("escapes", name), "#1")]
    let path = answerFile("nm_escapes_run")
    let r = run(exe, "--exec-protocol=test/1", "--out=" & path,
      "--run-exact=#1")
    check r.code == 1
    let text = readAnswer(path)
    # JSON holds no raw control character; the one line break ends the file
    for c in text[0 ..< ^1]:
      check c >= ' '
    let t = parseJson(text)["tests"][0]
    check t["name"].getStr == name
    check t["status"].getStr == "fail"
    check t["message"].getStr == "line one\nline \"two\"\r\x01\x1f\\end"

  test "negative: a test with an empty name, an empty part or a NUL cannot be listed":
    for i, (bad, said) in [
        ("\"\"", "tests: a test has an empty name"),
        ("\"a::::b\"", "tests: the test " &
          qualifiedOf("unlistable_1", "a::::b").escape & " has an empty part"),
        ("\"a\\0b\"", "tests: the test name " & "a\0b".escape &
          " holds a line break")]:
      let name = "unlistable_" & $i
      let src = program(name, header & """
testCase "fine":
  echo "NAMEMARKER fine"
registerTestCase(""" & bad & """, proc () = echo "NAMEMARKER bad")
main:
  discard
""")
      let exe = mustCompile(src, "nm_" & name)
      checkpoint(bad)
      # listing names every test or none
      var r = run(exe, "--list")
      check r.code == 70
      check r.output == ""
      check r.errors.startsWith(said)
      let path = answerFile("nm_" & name)
      r = run(exe, "--exec-protocol=test/1", "--out=" & path, "--list")
      check r.code == 70
      check not fileExists(path)
      # a run of every test cannot name it in its result: nothing runs
      r = run(exe, "--exec-protocol=test/1", "--out=" & path)
      check r.code == 70
      check "NAMEMARKER" notin r.output
      check not fileExists(path)
      # it cannot be selected, not even by its id
      let refused = refusedSelection(exe, "#2")
      check "no test is named so" in refused.errors
      check "NAMEMARKER" notin refused.output
      # the control: the other test runs by its name
      ranOne(exe, "fine", "NAMEMARKER fine")

  test "a directory with several .nimble files names the package by the first":
    let root = scratchRoot / "names_pkg" / "two_nimbles"
    createDir(root)
    for name in ["zeta", "alpha", "mid"]:
      writeFile(root / (name & ".nimble"), "version = \"0.1.0\"\n")
    let src = root / "prog.nim"
    writeFile(src, header & """
testCase "t":
  discard
main:
  discard
""")
    check listing(mustCompile(src, "nm_two_nimbles")) ==
      @[("t", "alpha::prog::t", "#1")]

  test "the list for a person names a block's tests outside when, if and case":
    let src = program("conditional", header & """
tests:
  disableParamFiltering()
  test "plain":
    echo "NAMEMARKER plain"
  when true:
    test "underwhen":
      echo "NAMEMARKER underwhen"
  if true:
    test "underif":
      echo "NAMEMARKER underif"
main:
  discard
""")
    let exe = mustCompile(src, "nm_conditional", @["-d:entrypoint=main,tests"])
    let text = run(exe, "--entrypoint=list").output
    check ("\n  " & qualifiedOf("conditional", "plain") & "\n") in text
    # found only when the block runs: not in the list of the binary's entries
    check "underwhen" notin text
    check "underif" notin text
    # the control: the tests entry's own listing names the test under when
    let listed = run(exe, "--entrypoint=tests", "--list").output
    check qualifiedOf("conditional", "underwhen") in listed

  test "negative: a testCase with an empty name stops the compile":
    let src = program("empty_case", header & """
testCase "":
  discard
main:
  discard
""")
    for (name, flags) in [("nm_empty_case", newSeq[string]()),
                          ("nm_empty_case_tests", @["-d:entrypoint=tests"])]:
      let r = compile(src, name, flags)
      check r.code != 0
      check "testCase: a test name is not empty" in r.output & r.errors
      check not fileExists(binaryOf(name))
