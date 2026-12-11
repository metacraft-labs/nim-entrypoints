## test_cs_m14_r12_test_protocol: the tests entry answers the protocol
## `test/2` (`--exec-protocol=test/2 --out=<path> ...`), writing its answer
## to the file the caller names, and a test-only binary takes the entry's
## person arguments bare.
##
## The fixtures (`tests/fixtures/answer/`) are compiled with the real Nim and
## run: `suite.nim` as a test-only binary (`-d:entrypoint=tests`) and as a
## binary that also holds `main` (`-d:entrypoint=main,tests`); `ending.nim`,
## whose tests end the process, as a test-only binary; and nim-testutils'
## `mod_units.nim` (unittest2 through this repository's `compat`) as a
## test-only binary and as the build nim-testutils' runner makes
## (`-d:testutils_test_build`).
##
## Checked:
##
## * `--list` writes `test-list/2`, each test with `name`, `qualified` and
##   `id`, in listing order, whatever the order of the arguments; standard
##   output stays the program's. The person's `--list` prints the ids and
##   qualified names and writes nothing.
## * A run writes `test-result/2`: each test as the listing names it, with
##   its status, `durationMs` (a test that sleeps 120 ms reports at least
##   that) and a failure's message; the process exit code is the document's
##   (1 when a test failed, else 0). Several `--run-exact` are a batch: each
##   test runs once, even when named twice, in the order given; the
##   selected tests of one `tests:` block run together, in the block's
##   order, where the first of them is named, and a block with none
##   selected does not run. With no `--run-exact` every test runs, the
##   blocks' first.
## * The run id and slot: `--run-id=`/`--slot=` and the environment
##   variables reach the test through `testRunId()`/`testSlot()`, the
##   argument winning; the test's environment no longer holds them.
## * The binary that also holds `main` answers `test/2` the same way, and a
##   first `--out=...` there is main's.
## * Refusals (64, nothing run, no document): no `--out`, an empty `--out=`,
##   the two-word `--out P`, an unknown argument, `--list-test-cases`,
##   `--list` with `--run-exact`, `--out` given twice, an empty `--run-id=`,
##   a `--slot` or `EXEC_PROTOCOL_SLOT` that is not a decimal integer; an
##   unwritable path exits 70 and names it; a `-d:testutils_test_build`
##   binary refuses the protocol with 64, names the define and lists no id
##   in its note (control: it runs its tests the classic way).
## * What a caller concludes (`testVerdict`, the caller's table): a test
##   that calls `quit(0)` is written as `fail` and the process exits 1; a
##   test that ends the process without exit procedures (`_exit(0)`) leaves
##   no document, which is not a pass; a document that does not name the
##   test, or has another schema, is no answer; the controls: a passing test
##   passes, a failing one fails.
## * unittest2 through `compat`: each test's status, duration and the
##   failure's checkpoint reach the document, the exit code agrees with it,
##   and `--run-exact` selects one.
## * The id: the note lists `test/2` alone, and `--exec-protocol=test/1`
##   (the earlier test protocol) is an id the binary does not answer: 64,
##   naming `test/2`, nothing run, no file (control: the same arguments
##   under `test/2`).
## * The exit rule: a run whose tests are `pass` and `skip` exits 0 (a
##   unittest2 `skip()`), a `skip` alone exits 0, and only `fail` sets 1.
##   This entry cannot declare a test expected to fail, so it never lists
##   or reports `xfail`; the caller's table still reads `xfail` with exit 0
##   as failed as expected, and `xfail` with exit 1, or `fail` with exit 0,
##   as a failure.
##
## Under a compiler whose `std/unittest` has a test-only mode (the
## metacraft-labs Nim fork's), the test-only build of `suite.nim` holds two
## declarers of the `tests` entry point, nim-entrypoints and that
## `std/unittest` (its `tests:` block's tests), and the compile stops. Each
## case on that build then checks the stop, naming both, and no binary
## left; the build that also holds `main` is classic there and is checked
## as above (`harness`, `unittestHasTestOnlyMode`).
##
## Nothing is mocked: the compiler, std/unittest, unittest2 and nim-testutils
## are the real ones.

import std/[json, os, sets, strutils, unittest]

import harness

const
  fixtures = testsDir / "fixtures" / "answer"
  testutilsFixtures = testsDir / "fixtures" / "testutils"
  compat = repoDir / "compat"
  shortNames = ["passes", "fails", "sleeps", "a*b", "ids", "gen1", "gen2",
    "ok", "bad"]
    ## The suite's tests as the listing orders them: the `testCase`s and the
    ## generated tests in registration order, then the block's (announced
    ## after the module's `testCase`s; see the fixture).

proc q(name: string): string =
  ## The qualified name of a test of the suite fixture.
  if name in ["ok", "bad"]:
    qualifiedIn("answer/suite", "blk::" & name)
  else:
    qualifiedIn("answer/suite", name)

proc tu(name: string): string =
  ## The qualified name of a test of nim-testutils' `mod_units` fixture.
  qualifiedIn("testutils/mod_units", name)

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
  build("tp_tests", fixtures / "suite.nim", "-d:entrypoint=tests")

var testOnlyStopped: RunResult
var testOnlyTried = false

proc testOnlyStop(): RunResult =
  ## The test-only build of the suite fixture, under a compiler whose
  ## `std/unittest` has the test-only mode, where it stops (compiled once).
  if not testOnlyTried:
    testOnlyStopped = compileProgram(fixtures / "suite.nim", "tp_tests",
      ["-d:entrypoint=tests"], [repoDir / "src"])
    testOnlyTried = true
  checkpoint(testOnlyStopped.output & testOnlyStopped.errors)
  testOnlyStopped

template testOnlyCase(name: string; body: untyped) =
  ## A case on the test-only build of the suite fixture. Its `tests:` block
  ## holds `std/unittest` tests, so under a compiler whose `std/unittest`
  ## has the test-only mode that build stops the compile (`harness`), and
  ## the case checks the stop in place of `body`.
  test name:
    if unittestHasTestOnlyMode():
      checkCombinedTestsStop(testOnlyStop(), "tp_tests")
    else:
      body

proc withMain(): string =
  build("tp_main_tests", fixtures / "suite.nim", "-d:entrypoint=main,tests")

proc runEnv(exe: string; args: seq[string];
            env: openArray[(string, string)] = []): RunResult =
  result = runProgram(exe, args, env = env)
  checkpoint(exe.extractFilename & " " & args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc run(exe: string; args: varargs[string]): RunResult =
  runEnv(exe, @args)

proc protocol(exe, path: string; args: varargs[string]): RunResult =
  ## `exe --exec-protocol=test/2 --out=<path> <args>`.
  run(exe, @["--exec-protocol=test/2", "--out=" & path] & @args)

proc answerOf(path: string): JsonNode =
  let text = readAnswer(path)
  checkpoint("answer: " & text)
  require text.len > 0
  parseJson(text)

proc shorts(doc: JsonNode): seq[string] =
  for t in doc["tests"]:
    result.add(t["name"].getStr)

proc resultOf(doc: JsonNode; name: string): JsonNode =
  for t in doc["tests"]:
    if t["name"].getStr == name:
      return t

suite "test_cs_m14_r12_test_protocol":

  testOnlyCase "--list writes test-list/2 with each test's three names":
    let exe = testOnly()
    let path = answerFile("list_all")
    var r = protocol(exe, path, "--list")
    check r.code == 0
    let doc = answerOf(path)
    check doc["schema"].getStr == "test-list/2"
    check doc.shorts == @shortNames
    for i, t in doc["tests"].getElems:
      check t["qualified"].getStr == q(shortNames[i])
      check t["id"].getStr == "#" & $(i + 1)
      check t.len == 3
    # standard output is the program's: listing writes nothing there
    check r.output == ""
    # the arguments come in any order
    let swapped = answerFile("list_swapped")
    r = run(exe, "--exec-protocol=test/2", "--list", "--out=" & swapped)
    check r.code == 0
    check answerOf(swapped) == doc
    # the person's --list prints, and writes no file
    r = run(exe, "--list")
    check r.code == 0
    var lines: seq[string]
    for i, n in shortNames:
      lines.add("#" & $(i + 1) & " " & q(n))
    check r.output == lines.join("\n") & "\n"
    let ignored = answerFile("person_out")
    r = run(exe, "--out=" & ignored, "--list")
    check r.code == 0
    check not fileExists(ignored)

  testOnlyCase "a run writes each test's status, duration and failure":
    let exe = testOnly()
    var path = answerFile("run_passes")
    var r = protocol(exe, path, "--run-exact=passes")
    check r.code == 0
    var doc = answerOf(path)
    check doc["schema"].getStr == "test-result/2"
    check doc.shorts == @["passes"]
    let t = doc["tests"][0]
    check t["qualified"].getStr == q("passes")
    check t["id"].getStr == "#1"
    check t["status"].getStr == "pass"
    check t["durationMs"].getInt >= 0
    check not t.hasKey("message")
    check "ANSWERMARKER passes" in r.output     # the test's own output
    check testVerdict(r.code, readAnswer(path), q("passes")) == vPassed
    path = answerFile("run_fails")
    r = protocol(exe, path, "--run-exact=fails")
    check r.code == 1
    doc = answerOf(path)
    check doc["tests"][0]["status"].getStr == "fail"
    check doc["tests"][0]["message"].getStr == "ANSWERMARKER expected failure"
    check testVerdict(r.code, readAnswer(path), q("fails")) == vFailed
    path = answerFile("run_sleeps")
    r = protocol(exe, path, "--run-exact=#3")
    check r.code == 0
    check answerOf(path)["tests"][0]["durationMs"].getInt >= 120
    # a std/unittest test of a tests: block, by its short name
    path = answerFile("run_block_ok")
    r = protocol(exe, path, "--run-exact=ok")
    check r.code == 0
    doc = answerOf(path)
    check doc.shorts == @["ok"]
    check doc["tests"][0]["qualified"].getStr == q("ok")
    check doc["tests"][0]["status"].getStr == "pass"
    check "ANSWERMARKER blk bad" notin r.output
    path = answerFile("run_block_bad")
    r = protocol(exe, path, "--run-exact=" & q("bad"))
    check r.code == 1
    check answerOf(path)["tests"][0]["status"].getStr == "fail"
    check testVerdict(r.code, readAnswer(path), q("bad")) == vFailed

  testOnlyCase "several --run-exact are a batch: each test once, in the order given":
    let exe = testOnly()
    let path = answerFile("run_batch")
    let r = protocol(exe, path, "--run-exact=gen2", "--run-exact=a*b",
      "--run-exact=#7", "--run-exact=" & q("a*b"), "--run-exact=ok")
    check r.code == 0
    # in the order given, `gen2` and `a*b` once although each is named
    # twice (by its id and its short name, by its short and qualified name)
    check answerOf(path).shorts == @["gen2", "a*b", "ok"]
    check r.output.count("ANSWERMARKER star") == 1
    check r.output.count("ANSWERMARKER generated 2") == 1
    check r.output.count("ANSWERMARKER blk ok") == 1
    check "ANSWERMARKER generated 1" notin r.output
    check r.output.find("ANSWERMARKER generated 2") <
      r.output.find("ANSWERMARKER star")
    check r.output.find("ANSWERMARKER star") <
      r.output.find("ANSWERMARKER blk ok")
    # a block test named first runs first
    let first = answerFile("run_block_first")
    check protocol(exe, first, "--run-exact=ok", "--run-exact=passes").code == 0
    check answerOf(first).shorts == @["ok", "passes"]
    # the selected tests of one block run in the block's order, which its
    # framework sets
    let inBlock = answerFile("run_block_order")
    check protocol(exe, inBlock, "--run-exact=bad", "--run-exact=ok").code == 1
    check answerOf(inBlock).shorts == @["ok", "bad"]
    # a block with no selected test does not run
    let alone = answerFile("run_no_block")
    let a = protocol(exe, alone, "--run-exact=passes", "--run-exact=gen1")
    check a.code == 0
    check answerOf(alone).shorts == @["passes", "gen1"]
    check "ANSWERMARKER blk" notin a.output

  testOnlyCase "with no --run-exact every test runs, and the exit code is the document's":
    let exe = testOnly()
    let path = answerFile("run_all")
    let r = protocol(exe, path, "--run-id=all")
    check r.code == 1                       # `fails` and `bad` fail
    let doc = answerOf(path)
    check doc.shorts == @["ok", "bad", "passes", "fails", "sleeps", "a*b",
      "ids", "gen1", "gen2"]
    check doc.resultOf("fails")["status"].getStr == "fail"
    check doc.resultOf("bad")["status"].getStr == "fail"
    check doc.resultOf("passes")["status"].getStr == "pass"
    check doc.resultOf("gen2")["status"].getStr == "pass"
    # the control: a run with no failure exits 0
    let good = answerFile("run_good")
    let ok = protocol(exe, good, "--run-exact=passes", "--run-exact=ok")
    check ok.code == 0
    for t in answerOf(good)["tests"]:
      check t["status"].getStr == "pass"

  testOnlyCase "the run id and slot reach the test, the argument winning":
    let exe = testOnly()
    var path = answerFile("ids_args")
    var r = protocol(exe, path, "--run-exact=ids", "--run-id=R1",
      "--slot=3")
    check r.code == 0
    check "ANSWERMARKER ids run=R1 slot=3 env=/\n" in r.output
    # from the environment, which the test then no longer sees
    path = answerFile("ids_env")
    r = runEnv(exe, @["--exec-protocol=test/2", "--out=" & path,
      "--run-exact=ids"], [("EXEC_PROTOCOL_RUN_ID", "E1"),
      ("EXEC_PROTOCOL_SLOT", "7")])
    check r.code == 0
    check "ANSWERMARKER ids run=E1 slot=7 env=/\n" in r.output
    # both: the argument wins
    path = answerFile("ids_both")
    r = runEnv(exe, @["--exec-protocol=test/2", "--out=" & path,
      "--slot=2", "--run-id=A", "--run-exact=ids"],
      [("EXEC_PROTOCOL_RUN_ID", "E1"), ("EXEC_PROTOCOL_SLOT", "7")])
    check "ANSWERMARKER ids run=A slot=2 env=/\n" in r.output
    # neither
    path = answerFile("ids_none")
    r = protocol(exe, path, "--run-exact=ids")
    check "ANSWERMARKER ids run= slot=-1 env=/\n" in r.output
    # the person's form reads neither, and leaves the environment alone
    r = runEnv(exe, @["--run-exact=ids"], [("EXEC_PROTOCOL_RUN_ID", "E1")])
    check "ANSWERMARKER ids run= slot=-1 env=E1/\n" in r.output

  test "the binary that also holds main answers test/2 the same way":
    let exe = withMain()
    var path = answerFile("main_list")
    var r = protocol(exe, path, "--list")
    check r.code == 0
    check answerOf(path).shorts == @shortNames
    path = answerFile("main_run")
    r = protocol(exe, path, "--run-exact=fails")
    check r.code == 1
    check answerOf(path)["tests"][0]["status"].getStr == "fail"
    # a first `--out` is main's, as is any other argument
    r = run(exe, "--out=x.json", "y")
    check r.code == 0
    check r.output == "ANSWERMARKER main args=@[\"--out=x.json\", \"y\"]\n"
    check not fileExists("x.json")
    # the person's form after the selector
    r = run(exe, "--entrypoint=tests", "--run-exact=passes")
    check r.code == 0
    check "[OK] passes" in r.output

  testOnlyCase "negative: arguments test/2 does not define exit 64 and run nothing":
    let exe = testOnly()
    let late = answerFile("late")
    for args in [@["--run-exact=passes"],
                 @["--out=", "--run-exact=passes"],
                 @["--out", late, "--run-exact=passes"],
                 @["--out=" & late, "--bogus"],
                 @["--out=" & late, "--list-test-cases"],
                 @["--out=" & late, "--run=passes"],
                 @["--out=" & late, "--list", "--run-exact=passes"],
                 @["--out=" & late, "--out=" & late, "--list"],
                 @["--out=" & late, "--run-id=", "--list"],
                 @["--out=" & late, "--slot=x", "--list"],
                 @["--out=" & late, "--slot=-1", "--list"],
                 @["--out=" & late, "--run-exact=nonesuch"]]:
      let r = run(exe, @["--exec-protocol=test/2"] & args)
      check r.code == 64
      check r.errors.startsWith("tests: ")
      check "ANSWERMARKER" notin r.output
      check not fileExists(late)
      check testVerdict(r.code, "", q("passes")) == vErrored
    let r = runEnv(exe, @["--exec-protocol=test/2", "--out=" & late,
      "--list"], [("EXEC_PROTOCOL_SLOT", "first")])
    check r.code == 64
    check "EXEC_PROTOCOL_SLOT=first" in r.errors
    check not fileExists(late)
    # the control: the same arguments in their place
    let placed = answerFile("placed")
    check protocol(exe, placed, "--run-exact=passes").code == 0
    check fileExists(placed)

  testOnlyCase "negative: an unwritable answer path exits 70 and names it":
    let exe = testOnly()
    let path = scratchRoot / "no-such-dir" / "answer.json"
    for args in [@["--list"], @["--run-exact=passes"]]:
      let r = protocol(exe, path, args)
      check r.code == 70
      check path in r.errors
      check not fileExists(path)

  test "a test that ends the process is never a pass":
    let exe = build("tp_ending", fixtures / "ending.nim",
      "-d:entrypoint=tests")
    let quits = qualifiedIn("answer/ending", "quits")
    # quit(0): exit procedures run, the document names the test `fail`, and
    # the process exits with the document's code
    var path = answerFile("ending_quits")
    var r = protocol(exe, path, "--run-exact=quits")
    check r.code == 1
    let doc = answerOf(path)
    check doc["tests"][0]["qualified"].getStr == quits
    check doc["tests"][0]["status"].getStr == "fail"
    check "ended the process" in doc["tests"][0]["message"].getStr
    check testVerdict(r.code, readAnswer(path), quits) == vFailed
    # _exit(0): nothing runs after the test, and there is no document
    let vanishes = qualifiedIn("answer/ending", "vanishes")
    path = answerFile("ending_vanishes")
    r = protocol(exe, path, "--run-exact=vanishes")
    check r.code == 0
    check "ENDINGMARKER vanishes" in r.output
    check not fileExists(path)
    check testVerdict(r.code, readAnswer(path), vanishes) == vFailed
    # a document that does not name the test is no answer for it
    check testVerdict(0, """{"schema":"test-result/2",
      "tests":[{"name":"other","qualified":"p::m::other","id":"#9",
      "status":"pass","durationMs":1}]}""", vanishes) == vFailed
    # and an unknown schema is no answer, the earlier test-result/1 too
    let passes = qualifiedIn("answer/ending", "passes")
    check testVerdict(0, """{"schema":"test-result/1",
      "tests":[{"name":"passes","qualified":"""" & passes & """",
      "id":"#3","status":"pass","durationMs":1}]}""", passes) == vFailed
    check testVerdict(0, """{"schema":"test-result/9",
      "tests":[{"name":"passes","qualified":"""" & passes & """",
      "id":"#3","status":"pass","durationMs":1}]}""", passes) == vFailed
    # the control: the passing test of the same binary passes
    path = answerFile("ending_passes")
    r = protocol(exe, path, "--run-exact=passes")
    check r.code == 0
    check testVerdict(r.code, readAnswer(path), passes) == vPassed

  test "unittest2 through compat reports to the answer file":
    let exe = buildTestutils("tp_tu_tests", "-d:entrypoint=tests")
    check noteIds(exe) == @["test/2"]
    let all = @[tu("doubling::two"), tu("doubling::zero"), tu("top level"),
      tu("second block::declared apart")]
    var path = answerFile("tu_list")
    var r = protocol(exe, path, "--list")
    check r.code == 0
    var listed: seq[string]
    for t in answerOf(path)["tests"]:
      listed.add(t["qualified"].getStr)
    check listed == all
    path = answerFile("tu_all")
    r = protocol(exe, path)
    check r.code == 0
    var doc = answerOf(path)
    var ran: seq[string]
    for t in doc["tests"]:
      ran.add(t["qualified"].getStr)
      check t["status"].getStr == "pass"
      check t["durationMs"].getInt >= 0
    check ran == all
    path = answerFile("tu_one")
    r = protocol(exe, path, "--run-exact=top level")
    check r.code == 0
    check answerOf(path).shorts == @["top level"]
    # a failing unittest2 test: its status, its failed check, exit code 1
    let failing = buildTestutils("tp_tu_fail", "-d:entrypoint=tests",
      "-d:fixtureFail")
    path = answerFile("tu_fail")
    r = protocol(failing, path, "--run-exact=wrong")
    check r.code == 1
    doc = answerOf(path)
    check doc.shorts == @["wrong"]
    check doc["tests"][0]["qualified"].getStr == tu("doubling::wrong")
    check doc["tests"][0]["status"].getStr == "fail"
    check "double(2) == 5" in doc["tests"][0]["message"].getStr
    check testVerdict(r.code, readAnswer(path), tu("doubling::wrong")) ==
      vFailed
    # and the whole run of that binary exits 1 too, with the others passing
    path = answerFile("tu_fail_all")
    r = protocol(failing, path)
    check r.code == 1
    check answerOf(path).resultOf("two")["status"].getStr == "pass"

  test "negative: a testutils_test_build binary answers no protocol":
    let exe = buildTestutils("tp_tu_runner", "-d:testutils_test_build")
    check noteDocuments(exe) == 1
    check noteIds(exe).len == 0
    let path = answerFile("tu_runner")
    let r = protocol(exe, path, "--list")
    check r.code == 64
    check "-d:testutils_test_build" in r.errors
    check "tests run" notin r.output
    check not fileExists(path)
    # the control: the same binary runs its tests the classic way
    let classic = run(exe)
    check classic.code == 0
    check "4 tests run" in classic.output

  test "the note lists test/2 alone, and test/1 is an id it does not answer":
    let ending = build("tp_ending", fixtures / "ending.nim",
      "-d:entrypoint=tests")
    for exe in [withMain(), ending]:
      check noteIds(exe) == @["test/2"]
      check "test/1" notin noteIds(exe)
      for args in [@["--list"], @["--run-exact=passes"], @[]]:
        let path = answerFile("old_id_" & exe.extractFilename & "_" &
          $args.len & (if args.len > 0: args[0][2 .. 4] else: ""))
        let r = run(exe, @["--exec-protocol=test/1", "--out=" & path] & args)
        check r.code == 64
        check "does not answer the protocol 'test/1'" in r.errors
        check "it answers: test/2" in r.errors
        check "MARKER" notin r.output        # no test, and not main, ran
        check not fileExists(path)
        check testVerdict(r.code, readAnswer(path), q("passes")) == vErrored
      # the control: the same arguments under test/2 answer
      let path = answerFile("new_id_" & exe.extractFilename)
      let r = protocol(exe, path, "--run-exact=passes")
      check r.code == 0
      check answerOf(path)["schema"].getStr == "test-result/2"

  test "exit 0 when every test is pass or skip; only fail sets 1":
    let exe = buildTestutils("tp_tu_skip", "-d:entrypoint=tests",
      "-d:fixtureSkip")
    let skipped = tu("skipped")
    # every test: the passing ones and the skipped one, exit 0
    var path = answerFile("tu_skip_all")
    var r = protocol(exe, path)
    check r.code == 0
    var doc = answerOf(path)
    check doc.resultOf("skipped")["status"].getStr == "skip"
    check doc.resultOf("two")["status"].getStr == "pass"
    for t in doc["tests"]:
      check t["status"].getStr in ["pass", "skip"]
    check testVerdict(r.code, readAnswer(path), skipped) == vSkipped
    check testVerdict(r.code, readAnswer(path), tu("doubling::two")) ==
      vPassed
    # a skip alone, exit 0
    path = answerFile("tu_skip_one")
    r = protocol(exe, path, "--run-exact=skipped")
    check r.code == 0
    doc = answerOf(path)
    check doc.shorts == @["skipped"]
    check doc["tests"][0]["status"].getStr == "skip"
    # the entry cannot declare an expected failure: no listing member
    # `xfail`, and no result `xfail`, in any of its runs
    path = answerFile("tu_skip_list")
    check protocol(exe, path, "--list").code == 0
    for t in answerOf(path)["tests"]:
      check not t.hasKey("xfail")
    let suiteRun = answerFile("suite_all_statuses")
    discard protocol(withMain(), suiteRun)
    for t in answerOf(suiteRun)["tests"]:
      check t["status"].getStr in ["pass", "fail"]
    # the caller's table for xfail, which other producers write: with exit
    # 0 the test failed as expected; with exit 1, or `fail` with exit 0,
    # the program is at fault and the test failed
    let x = "p::m::x"
    let xfailDoc = """{"schema":"test-result/2","tests":[{"name":"x",
      "qualified":"p::m::x","id":"#1","status":"xfail","durationMs":1}]}"""
    let failDoc = xfailDoc.replace("\"xfail\"", "\"fail\"")
    check testVerdict(0, xfailDoc, x) == vFailedAsExpected
    check testVerdict(1, xfailDoc, x) == vFailed
    check testVerdict(0, failDoc, x) == vFailed
    check testVerdict(1, failDoc, x) == vFailed
