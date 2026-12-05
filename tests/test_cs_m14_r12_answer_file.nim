## test_cs_m14_r12_answer_file: the tests entry writes its machine answers to
## the file a caller names with `--out=<path>`, and a test-only binary takes
## the entry's arguments bare.
##
## The fixtures (`tests/fixtures/answer/`) are compiled with the real Nim and
## run: `suite.nim` as a test-only binary (`-d:entrypoint=tests`) and as a
## binary that also holds `main` and an entry of its own
## (`-d:entrypoint=main,tests,report`); `ending.nim`,
## whose tests end the process, as a test-only binary; and nim-testutils'
## `mod_units.nim` (unittest2 through this repository's `compat`) as a
## test-only binary and as the build nim-testutils' runner makes
## (`-d:testutils_test_build`).
##
## Checked:
##
## * Test-only binary: `--out=P --list` and `--out=P --list-test-cases` write
##   `entrypoints-tests-list/1` (with `selection`); `--out=P --run-exact=N`
##   writes `entrypoints-tests-result/1` with the test's status and
##   `durationMs` (a test that sleeps 120 ms reports at least that), and a
##   failure's message; `--out=P` alone runs every test and writes every
##   result in the order they ran. Without `--out` the same arguments print
##   for a person (the names on standard output) and write nothing.
## * The binary that also holds `main`: the same answers after
##   `--entrypoint=tests --out=P`; `--entrypoint=list --out=P` writes the
##   `entrypoints/2` document; `--out` given to `main` (after
##   `--entrypoint=main`, or with no selector) reaches `main` unchanged; an
##   entry of the program's own declared `out = true` takes the option too.
## * Refusals: `--out` anywhere but first (or right after the selector)
##   exits 64 and runs nothing, as do the two-word `--out P` and an empty
##   `--out=`; an unwritable path exits 70 and names the path; a
##   `-d:testutils_test_build` binary given `--out` first exits 64, names the
##   define and runs no test; a `--run` that names no test exits 64 and
##   writes no document (control: one that names a test answers).
## * What a caller concludes (`testVerdict`, the caller's table): a test
##   that exits 0 without a result document is not a pass; a document that
##   says `fail` is a failure even with exit code 0 (a test that called
##   `quit(0)`); and the controls: a passing test passes, a failing one fails.
## * unittest2 through `compat`: each test's status, duration and the
##   failure's checkpoint reach the document, and `--run-exact` selects one.
##
## Nothing is mocked: the compiler, std/unittest, unittest2 and nim-testutils
## are the real ones.

import std/[json, os, sets, strutils, unittest]

import harness

const
  fixtures = testsDir / "fixtures" / "answer"
  testutilsFixtures = testsDir / "fixtures" / "testutils"
  compat = repoDir / "compat"
  listed = ["passes", "fails", "sleeps", "a*b", "gen#2", "gen", "gen#3",
    "gen#4", "blk::ok", "blk::bad"]
    ## The suite's tests as `--list` names them: the `testCase`s and the
    ## generated tests in registration order, then the block's (which are
    ## announced when the program starts, after the module's `testCase`s
    ## have been registered; see the fixture).

var built: HashSet[string]

proc build(name, source: string; flags: varargs[string]): string =
  if name notin built:
    let r = compileProgram(source, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc buildTestutils(name: string; flags: varargs[string]): string =
  if name notin built:
    let r = compileProgram(testutilsFixtures / "mod_units.nim", name, flags,
      @[testutilsPath()] & packagePaths() & @[compat])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc testOnly(): string =
  build("ans_tests", fixtures / "suite.nim", "-d:entrypoint=tests")

proc withMain(): string =
  build("ans_main_tests", fixtures / "suite.nim",
    "-d:entrypoint=main,tests,report")

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc answerOf(path: string): JsonNode =
  let text = readAnswer(path)
  checkpoint("answer: " & text)
  require text.len > 0
  parseJson(text)

proc names(doc: JsonNode): seq[string] =
  for t in doc["tests"]:
    result.add(if t.kind == JString: t.getStr else: t["name"].getStr)

proc resultOf(doc: JsonNode; name: string): JsonNode =
  for t in doc["tests"]:
    if t["name"].getStr == name:
      return t

suite "test_cs_m14_r12_answer_file":

  test "a test-only binary lists to the file --out names":
    let exe = testOnly()
    let path = answerFile("list_all")
    var r = run(exe, "--out=" & path, "--list")
    check r.code == 0
    let doc = answerOf(path)
    check doc["schema"].getStr == "entrypoints-tests-list/1"
    check doc["selection"].getStr == "all"
    check doc.names == @listed
    # standard output is the program's: listing writes nothing there
    check r.output == ""
    let cases = answerFile("list_cases")
    r = run(exe, "--out=" & cases, "--list-test-cases")
    check r.code == 0
    let casesDoc = answerOf(cases)
    check casesDoc["selection"].getStr == "test-cases"
    check casesDoc.names == listed[0 .. ^3]
    # Without --out, the same arguments print for a person, and no file.
    r = run(exe, "--list")
    check r.code == 0
    check r.output == listed.join("\n") & "\n"

  test "a run writes each test's status, duration and failure":
    let exe = testOnly()
    var path = answerFile("run_passes")
    var r = run(exe, "--out=" & path, "--run-exact=passes")
    check r.code == 0
    var doc = answerOf(path)
    check doc["schema"].getStr == "entrypoints-tests-result/1"
    check doc.names == @["passes"]
    check doc["tests"][0]["status"].getStr == "pass"
    check doc["tests"][0]["durationMs"].getInt >= 0
    check not doc["tests"][0].hasKey("message")
    check "ANSWERMARKER passes" in r.output     # the test's own output
    check testVerdict(r.code, readAnswer(path), "passes") == vPassed
    path = answerFile("run_fails")
    r = run(exe, "--out=" & path, "--run-exact=fails")
    check r.code == 1
    doc = answerOf(path)
    check doc["tests"][0]["status"].getStr == "fail"
    check doc["tests"][0]["message"].getStr == "ANSWERMARKER expected failure"
    check testVerdict(r.code, readAnswer(path), "fails") == vFailed
    path = answerFile("run_sleeps")
    r = run(exe, "--out=" & path, "--run-exact=sleeps")
    check r.code == 0
    check answerOf(path)["tests"][0]["durationMs"].getInt >= 120
    # a std/unittest test of a tests: block, by its listed name
    path = answerFile("run_block_ok")
    r = run(exe, "--out=" & path, "--run-exact=blk::ok")
    check r.code == 0
    doc = answerOf(path)
    check doc.names == @["blk::ok"]
    check doc["tests"][0]["status"].getStr == "pass"
    check "ANSWERMARKER blk bad" notin r.output
    path = answerFile("run_block_bad")
    r = run(exe, "--out=" & path, "--run-exact=blk::bad")
    check r.code == 1
    check answerOf(path)["tests"][0]["status"].getStr == "fail"
    check testVerdict(r.code, readAnswer(path), "blk::bad") == vFailed
    # several exact names, in the order they ran
    path = answerFile("run_two")
    r = run(exe, "--out=" & path, "--run-exact=a*b", "--run-exact=gen#3")
    check r.code == 0
    check answerOf(path).names == @["a*b", "gen#3"]
    check "ANSWERMARKER generated 2" in r.output

  test "--out alone runs every test and writes every result":
    let exe = testOnly()
    let path = answerFile("run_all")
    let r = run(exe, "--out=" & path)
    check r.code == 1                       # `fails` and `blk::bad` fail
    let doc = answerOf(path)
    # The block's tests ran when the program started, before the entry ran
    # the testCases: the document is in the order the tests ran.
    check doc.names == listed[^2 .. ^1] & listed[0 .. ^3]
    check doc.resultOf("fails")["status"].getStr == "fail"
    check doc.resultOf("blk::bad")["status"].getStr == "fail"
    check doc.resultOf("passes")["status"].getStr == "pass"
    check doc.resultOf("gen#4")["status"].getStr == "pass"

  test "the binary that also holds main answers after the selector":
    let exe = withMain()
    var path = answerFile("main_list")
    var r = run(exe, "--entrypoint=tests", "--out=" & path, "--list")
    check r.code == 0
    check answerOf(path).names == @listed
    path = answerFile("main_run")
    r = run(exe, "--entrypoint=tests", "--out=" & path, "--run-exact=fails")
    check r.code == 1
    check answerOf(path)["tests"][0]["status"].getStr == "fail"
    # the list of entries, to the file
    path = answerFile("main_entries")
    r = run(exe, "--entrypoint=list", "--out=" & path)
    check r.code == 0
    check r.output == ""
    let entries = answerOf(path)
    check entries["schema"].getStr == "entrypoints/2"
    check entries["selector"].getBool
    check entries["entries"][1]["name"].getStr == "tests"
    # an entry of the program's own that writes a machine answer
    path = answerFile("main_report")
    r = run(exe, "--entrypoint=report", "--out=" & path, "a", "b")
    check r.code == 0
    check answerOf(path) == %*{"schema": "report/1", "args": 2}

  test "--out given to main reaches main unchanged":
    let exe = withMain()
    var r = run(exe, "--entrypoint=main", "--out=x.json", "y")
    check r.code == 0
    check r.output == "ANSWERMARKER main args=@[\"--out=x.json\", \"y\"]\n"
    r = run(exe, "--out=x.json")
    check r.output == "ANSWERMARKER main args=@[\"--out=x.json\"]\n"
    check not fileExists("x.json")
    # in a binary that holds main alone there is no answer option at all
    let plain = build("ans_main_only", fixtures / "suite.nim")
    r = run(plain, "--out=x.json", "--entrypoint=tests")
    check r.output ==
      "ANSWERMARKER main args=@[\"--out=x.json\", \"--entrypoint=tests\"]\n"

  test "negative: --out anywhere but its place exits 64 and runs nothing":
    let exe = testOnly()
    for args in [@["--run-exact=passes", "--out=" & answerFile("late")],
                 @["--out", answerFile("two_words"), "--run-exact=passes"],
                 @["--out=", "--run-exact=passes"],
                 @["--list", "--out=" & answerFile("late_list")]]:
      let r = run(exe, args)
      check r.code == 64
      check "--out" in r.errors
      check "ANSWERMARKER" notin r.output
      check testVerdict(r.code, "", "passes") == vErrored
    check not fileExists(answerFile("late"))
    let multi = withMain()
    for args in [@["--entrypoint=tests", "--run-exact=passes",
                   "--out=" & answerFile("late_multi")],
                 @["--entrypoint=list", "x", "--out=" & answerFile("ll")],
                 @["--entrypoint=report", "a", "--out=" & answerFile("lr")]]:
      let r = run(multi, args)
      check r.code == 64
      check "ANSWERMARKER" notin r.output
    # the control: the same arguments with --out in its place
    let path = answerFile("placed")
    check run(exe, "--out=" & path, "--run-exact=passes").code == 0
    check fileExists(path)

  test "negative: an unwritable answer path exits 70 and names it":
    let exe = testOnly()
    let path = scratchRoot / "no-such-dir" / "answer.json"
    for args in [@["--out=" & path, "--list"],
                 @["--out=" & path, "--run-exact=passes"]]:
      let r = run(exe, args)
      check r.code == 70
      check path in r.errors
      check not fileExists(path)

  test "negative: a --run that names no test exits 64 and writes nothing":
    # `ending.nim` has no tests: block, so the entry knows every test name
    let exe = build("ans_ending", fixtures / "ending.nim",
      "-d:entrypoint=tests")
    let path = answerFile("run_nonesuch")
    let r = run(exe, "--out=" & path, "--run=nonesuch")
    check r.code == 64
    check "no test is named nonesuch" in r.errors
    check not fileExists(path)
    # the control: a --run that names a test answers
    let found = answerFile("run_found")
    check run(exe, "--out=" & found, "--run=pass*").code == 0
    check answerOf(found).names == @["passes"]

  test "a test that ends the process exiting 0 is not a pass":
    let exe = build("ans_ending", fixtures / "ending.nim",
      "-d:entrypoint=tests")
    # quit(0): exit procedures run, and the document names the test `fail`
    var path = answerFile("ending_quits")
    var r = run(exe, "--out=" & path, "--run-exact=quits")
    check r.code == 0
    let doc = answerOf(path)
    check doc["tests"][0]["name"].getStr == "quits"
    check doc["tests"][0]["status"].getStr == "fail"
    check "ended the process" in doc["tests"][0]["message"].getStr
    check testVerdict(r.code, readAnswer(path), "quits") == vFailed
    # _exit(0): nothing runs after the test, and there is no document
    path = answerFile("ending_vanishes")
    r = run(exe, "--out=" & path, "--run-exact=vanishes")
    check r.code == 0
    check "ENDINGMARKER vanishes" in r.output
    check not fileExists(path)
    check testVerdict(r.code, readAnswer(path), "vanishes") == vFailed
    # a document that does not name the test is no answer for it
    check testVerdict(0, """{"schema":"entrypoints-tests-result/1",
      "tests":[{"name":"other","status":"pass","durationMs":1}]}""",
      "vanishes") == vFailed
    # and an unknown schema is no answer
    check testVerdict(0, """{"schema":"entrypoints-tests-result/9",
      "tests":[{"name":"passes","status":"pass","durationMs":1}]}""",
      "passes") == vFailed
    # the control: the passing test of the same binary passes
    path = answerFile("ending_passes")
    r = run(exe, "--out=" & path, "--run-exact=passes")
    check r.code == 0
    check testVerdict(r.code, readAnswer(path), "passes") == vPassed

  test "unittest2 through compat reports to the answer file":
    let exe = buildTestutils("ans_tu_tests", "-d:entrypoint=tests")
    var path = answerFile("tu_list")
    var r = run(exe, "--out=" & path, "--list")
    check r.code == 0
    check answerOf(path).names == @["doubling::two", "doubling::zero",
      "top level", "second block::declared apart"]
    path = answerFile("tu_all")
    r = run(exe, "--out=" & path)
    check r.code == 0
    var doc = answerOf(path)
    check doc.names == @["doubling::two", "doubling::zero", "top level",
      "second block::declared apart"]
    for t in doc["tests"]:
      check t["status"].getStr == "pass"
      check t["durationMs"].getInt >= 0
    path = answerFile("tu_one")
    r = run(exe, "--out=" & path, "--run-exact=top level")
    check r.code == 0
    check answerOf(path).names == @["top level"]
    # a failing unittest2 test: its status and its failed check
    let failing = buildTestutils("ans_tu_fail", "-d:entrypoint=tests",
      "-d:fixtureFail")
    path = answerFile("tu_fail")
    r = run(failing, "--out=" & path, "--run-exact=doubling::wrong")
    check r.code == 1
    doc = answerOf(path)
    check doc.names == @["doubling::wrong"]
    check doc["tests"][0]["status"].getStr == "fail"
    check "double(2) == 5" in doc["tests"][0]["message"].getStr
    check testVerdict(r.code, readAnswer(path), "doubling::wrong") == vFailed

  test "negative: a testutils_test_build binary refuses --out with 64":
    let exe = buildTestutils("ans_tu_runner", "-d:testutils_test_build")
    let path = answerFile("tu_runner")
    let r = run(exe, "--out=" & path, "--list")
    check r.code == 64
    check "-d:testutils_test_build" in r.errors
    check "tests run" notin r.output
    check not fileExists(path)
    # the control: the same binary runs its tests the classic way
    let classic = run(exe)
    check classic.code == 0
    check "4 tests run" in classic.output
