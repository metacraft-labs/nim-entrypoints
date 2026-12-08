## test_cs_m14_r12_registered_tests: the tests entry takes, lists and runs
## the tests that the metacraft-labs Nim fork's `std/unittest` registers in a
## test-only build (`-d:entrypoint=tests`), and only then; with any other
## `std/unittest` (the stock one, or the fork in a classic build) nothing
## changes.
##
## The fixtures (`tests/fixtures/registered/`) are compiled with the Nim
## that runs this test and run. Which `std/unittest` that Nim has is read
## from a probe program, never assumed: run the suite with the fork's `nim`
## first on `PATH` to run the fork's checks, and with the dev shell's stock
## `nim` to run the stock ones; each run says which it skipped.
##
## Checked with the fork's `std/unittest`:
##
## * the listing holds the registered tests after the entry's own (the
##   `testCase` and the `tests:` block's test), each once, with the
##   qualified names `std/unittest` and the entry both derive;
## * a run of every test runs the block, then the `testCase` and the
##   registered tests; their statuses (a skip with its reason, a failure with
##   its check) and the exit code are the document's; the module's code ran
##   once, before the first test; the suite's own code ran once to list its
##   tests and once for each of them that ran, and its tests read its
##   variable;
## * a batch runs in the order given; an unknown or ambiguous name exits 64
##   having run no test;
## * the person's form lists and runs them; `--list-test-cases` leaves them
##   out (they are not `testCase`s);
## * a `std/unittest` test in a `tests:` block is not registered: it runs
##   where it is declared, as part of the block; a loop of such tests outside
##   a suite compiles and runs each test with its own value;
## * imported after the last `suite`, `entrypoints` is still the one
##   answerer: its document, once, and the test runs once, also in the
##   person's form (where `std/unittest` would answer after the program's
##   code if the tests had not been taken);
## * a `suite` after `main:` stops the compile and names `main:`; the same
##   program built `-d:entrypoint=main,tests` compiles (control);
## * the module that takes the tests is in the test-only binary and in no
##   other build.
##
## Checked with the stock `std/unittest` (as before this change): the same
## programs compile, the listing holds only the entry's own tests, and the
## module that takes registered tests is not in the binary.
##
## Nothing is mocked: the compiler and `std/unittest` are the real ones.

import std/[json, os, sets, strutils, unittest]

import harness

const
  fixtures = testsDir / "fixtures" / "registered"
  takerMarker = "entrypoints/unittest_registered"
    ## The name the module that takes the registered tests gives itself; it
    ## is in a binary exactly when that module is.

var built: HashSet[string]

proc build(name, source: string; flags: varargs[string]): string =
  if name notin built:
    let r = compileProgram(source, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc compileFails(name, source: string; flags: varargs[string]): string =
  ## The compiler's output for a program that must not compile.
  let r = compileProgram(source, name, flags, [repoDir / "src"])
  checkpoint(r.output & r.errors)
  check r.code != 0
  r.output & r.errors

proc forkUnittest(): bool =
  ## Whether the Nim that runs this test has the fork's `std/unittest`,
  ## whose test-only build registers tests.
  let probe = scratchRoot / "registered_probe.nim"
  createDir(scratchRoot)
  writeFile(probe, "import std/unittest\necho declared(unittestTakeTests)\n")
  let r = compileProgram(probe, "registered_probe", ["-d:entrypoint=tests"])
  doAssert r.code == 0, r.output & r.errors
  runProgram(binaryOf("registered_probe")).output.strip == "true"

let isFork = forkUnittest()

proc runIt(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc protocol(exe, path: string; args: varargs[string]): RunResult =
  runIt(exe, @["--exec-protocol=test/1", "--out=" & path] & @args)

proc markers(r: RunResult): seq[string] =
  for line in r.output.splitLines:
    if line.startsWith("marker: "):
      result.add(line["marker: ".len .. ^1])

proc inits(r: RunResult): seq[string] =
  for line in r.output.splitLines:
    if line.startsWith("init: "):
      result.add(line["init: ".len .. ^1])

proc initFirst(r: RunResult): bool =
  ## The module's code ran once, all of it before the first test.
  var lastInit, firstMarker = -1
  var i = 0
  for line in r.output.splitLines:
    if line.startsWith("init: "): lastInit = i
    if line.startsWith("marker: ") and firstMarker < 0: firstMarker = i
    inc i
  r.inits == @["top", "end"] and
    (firstMarker < 0 or lastInit < firstMarker)

proc suiteRuns(r: RunResult): int =
  ## How often the suite `math`'s own code ran.
  for line in r.output.splitLines:
    if line == "suite: math":
      inc result

proc q(name: string): string =
  qualifiedIn("registered/program", name)

proc listed(path: string): seq[string] =
  ## `name qualified id` of each test of a `test-list/1` document.
  let doc = parseJson(readAnswer(path))
  doAssert doc["schema"].getStr == "test-list/1"
  for t in doc["tests"]:
    result.add(t["name"].getStr & " | " & t["qualified"].getStr & " | " &
      t["id"].getStr)

proc results(path: string): seq[string] =
  ## `qualified id status` of each test of a `test-result/1` document.
  let doc = parseJson(readAnswer(path))
  doAssert doc["schema"].getStr == "test-result/1"
  for t in doc["tests"]:
    result.add(t["qualified"].getStr & " " & t["id"].getStr & " " &
      t["status"].getStr)

proc program(): string =
  build("rt_program", fixtures / "program.nim", "-d:entrypoint=tests")

suite "test_cs_m14_r12_registered_tests":

  test "the fork's registered tests are listed with the entry's own":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = program()
      check noteIds(exe) == @["test/1"]
      check noteDocuments(exe) == 1
      check binaryHolds("rt_program", takerMarker)
      let path = answerFile("rt_list")
      let r = protocol(exe, path, "--list")
      check r.code == 0
      check r.markers.len == 0
      check listed(path) == @[
        "case one | " & q("case one") & " | #1",
        "in block | " & q("blk::in block") & " | #2",
        "add | " & q("math::add") & " | #3",
        "fails | " & q("math::fails") & " | #4",
        "skips | " & q("math::skips") & " | #5",
        "outside | " & q("outside") & " | #6"]

  test "a run of every test runs the registered tests after the others":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = program()
      let path = answerFile("rt_all")
      let r = protocol(exe, path)
      check r.code == 1
      check results(path) == @[q("blk::in block") & " #2 pass",
        q("case one") & " #1 pass", q("math::add") & " #3 pass",
        q("math::fails") & " #4 fail", q("math::skips") & " #5 skip",
        q("outside") & " #6 pass"]
      check r.markers == @["blk::in block", "case one", "math::add",
        "math::fails", "math::skips", "outside"]
      check r.initFirst
      # Once to list the tests, once for each of the suite's three.
      check r.suiteRuns == 4
      let doc = parseJson(readAnswer(path))
      check "Check failed: factors[0] * factors[1] == 7" in
        doc["tests"][3]["message"].getStr
      check "factors[0] * factors[1] was 6" in
        doc["tests"][3]["message"].getStr
      check doc["tests"][4]["message"].getStr == "not here"
      check testVerdict(r.code, readAnswer(path), q("math::fails")) == vFailed

  test "a batch runs in the order given; a bad name runs no test":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = program()
      var path = answerFile("rt_batch")
      var r = protocol(exe, path, "--run-exact=outside", "--run-exact=#3",
        "--run-exact=case one", "--run-exact=add")
      check r.code == 0
      check results(path) == @[q("outside") & " #6 pass",
        q("math::add") & " #3 pass", q("case one") & " #1 pass"]
      check r.markers == @["outside", "math::add", "case one"]
      check r.initFirst
      # The suite's code ran to list the tests, then once for its test.
      check r.suiteRuns == 2
      path = answerFile("rt_skip")
      r = protocol(exe, path, "--run-exact=" & q("math::skips"))
      check r.code == 0
      check testVerdict(r.code, readAnswer(path), q("math::skips")) == vSkipped
      for bad in ["nope", "#7"]:
        path = answerFile("rt_bad")
        r = protocol(exe, path, "--run-exact=outside", "--run-exact=" & bad)
        check r.code == 64
        check r.markers.len == 0
        check readAnswer(path) == ""
        check "--run-exact=" & bad & ": no test is named so" in r.errors

  test "the person's form lists and runs them":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = program()
      var r = runIt(exe, "--list")
      check r.code == 0
      check r.output.endsWith("#1 " & q("case one") & "\n#2 " &
        q("blk::in block") & "\n#3 " & q("math::add") & "\n#4 " &
        q("math::fails") & "\n#5 " & q("math::skips") & "\n#6 " &
        q("outside") & "\n")
      r = runIt(exe, "--list-test-cases")
      check r.code == 0
      check r.output.endsWith("#1 " & q("case one") & "\n")
      # `--run` selects the registered tests by name, and is a test
      # framework's filter for the block, which it does not match.
      r = runIt(exe, "--run=add")
      check r.code == 0
      check r.markers == @["math::add"]
      r = runIt(exe)
      check r.code == 1
      check r.markers == @["blk::in block", "case one", "math::add",
        "math::fails", "math::skips", "outside"]

  test "a test in a tests: block runs where it is declared":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = program()
      let path = answerFile("rt_block")
      let r = protocol(exe, path, "--run-exact=in block")
      check r.code == 0
      check results(path) == @[q("blk::in block") & " #2 pass"]
      check r.markers == @["blk::in block"]

  test "imported after the last test, the entry is the one answerer":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let exe = build("rt_late", fixtures / "late.nim", "-d:entrypoint=tests")
      check noteIds(exe) == @["test/1"]
      check noteDocuments(exe) == 1
      let path = answerFile("rt_late")
      var r = protocol(exe, path)
      check r.code == 0
      # The entry's document ends with a line break; std/unittest's own
      # answer does not, and does not print the entry's summary.
      check readAnswer(path).endsWith("}\n")
      check results(path) ==
        @[qualifiedIn("registered/late", "late::one") & " #1 pass"]
      check r.markers == @["late::one"]
      check "1 of 1 tests passed" in r.output
      r = runIt(exe)
      check r.code == 0
      check r.markers == @["late::one"]

  test "a loop of tests in a tests: block runs where it is declared":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      # The fork refuses a test in a loop outside a suite where it would
      # register it; a `tests:` block's tests run where they are declared,
      # each with its own value of the loop's variable.
      let exe = build("rt_loop_in_block", fixtures / "program.nim",
        "-d:entrypoint=tests", "-d:fixtureLoopInBlock")
      let path = answerFile("rt_loop_in_block")
      let r = protocol(exe, path)
      check r.code == 1
      check r.markers.len >= 3
      check r.markers[0 .. 2] == @["blk::in block", "loop 0", "loop 1"]

  test "a suite after main: stops the compile":
    if not isFork:
      echo "SKIPPED: this Nim's std/unittest registers no tests"
      skip()
    else:
      let output = compileFails("rt_after_main", fixtures / "program.nim",
        "-d:entrypoint=tests", "-d:fixtureSuiteAfterMain")
      check "std/unittest: this suite is declared after nim-entrypoints' " &
        "main:" in output
      check "so it would never run" in output
      # Control: not a test-only build, so nothing is registered or taken.
      discard build("rt_after_main_classic", fixtures / "program.nim",
        "-d:entrypoint=main,tests", "-d:fixtureSuiteAfterMain")

  test "no other build takes registered tests":
    # The fork in a classic build, or the stock std/unittest in any build:
    # the module that takes registered tests is not compiled.
    discard build("rt_main_tests", fixtures / "program.nim",
      "-d:entrypoint=main,tests")
    check not binaryHolds("rt_main_tests", takerMarker)
    if not isFork:
      let exe = program()
      check not binaryHolds("rt_program", takerMarker)
      check noteIds(exe) == @["test/1"]
      let path = answerFile("rt_stock_list")
      let r = protocol(exe, path, "--list")
      check r.code == 0
      check listed(path) == @["case one | " & q("case one") & " | #1",
        "in block | " & q("blk::in block") & " | #2"]
      # The programs that stop a fork's compile compile with it.
      discard build("rt_late", fixtures / "late.nim", "-d:entrypoint=tests")
      discard build("rt_after_main", fixtures / "program.nim",
        "-d:entrypoint=tests", "-d:fixtureSuiteAfterMain")
