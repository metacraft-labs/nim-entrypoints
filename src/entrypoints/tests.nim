## entrypoints/tests: the ``tests`` entry. List the program's tests, run all
## of them, or run some by name, and write the answer to a file a tool names.
##
## .. code-block:: nim
##   import entrypoints
##   import entrypoints/tests
##
##   testCase "addition":
##     doAssert 1 + 1 == 2
##
##   tests:                       # a block of a test framework's own tests
##     suite "strings":           # (unittest2, for example)
##       test "length":
##         check "abc".len == 3
##
##   main:
##     echo "the program"
##
## The entry is in a binary when its build names it: ``-d:entrypoint=main,tests``
## (the program and its tests; the entry's arguments follow the selector
## ``--entrypoint=tests``) or ``-d:entrypoint=tests`` (a test-only binary: the
## tests alone, and the entry's arguments are the process's, bare). A build
## that does not name it (the default) holds no code of it: ``testCase`` and
## ``tests:`` expand to nothing. The forms below are written for a test-only
## binary; in a binary that also holds ``main``, put ``--entrypoint=tests``
## first.
##
## * ``prog`` runs every test; the exit code is 0 only when every selected
##   test passed.
## * ``prog --list`` prints the test names, one per line, without running
##   any (also in the entry's notes, see ``entrypoints``).
## * ``prog --list-test-cases`` prints only the names of the ``testCase``
##   tests, in the same order: the tests a ``-d:entrypointsTest=<name>``
##   build (below) can be made for.
## * ``prog --run=<name>`` runs the tests with that name (``--run`` can be
##   repeated; the ``suite::name`` spelling and ``*`` patterns select a
##   framework's tests).
## * ``prog --run-exact=<name>`` runs the test whose name is exactly
##   ``<name>``, as ``--list`` printed it, and never reads it as a pattern: a
##   name that contains ``*`` or ``?`` selects that test alone. A name that
##   ``--list`` does not print is refused with exit code 64
##   (``usageExitCode``), as is ``--run-exact`` together with ``--run``.
##   ``--run-exact`` can be repeated.
##
## The answer file
## ===============
##
## A tool does not read standard output, which belongs to the tests. It
## names a file with ``--out=<path>``, the first argument of a test-only
## binary (``prog --out=<path> --run-exact=<name>``) or the one right after
## the selector (``prog --entrypoint=tests --out=<path> --list``), and the
## entry writes one JSON document there:
##
## * ``--list`` and ``--list-test-cases`` write the names in listing order:
##   ``{"schema":"entrypoints-tests-list/1","selection":"all",
##   "tests":["math::add","loose"]}``; ``selection`` is ``"test-cases"`` for
##   ``--list-test-cases``.
## * A run (``--run-exact``, ``--run``, or every test) writes the tests that
##   ran, in the order they ran:
##   ``{"schema":"entrypoints-tests-result/1","tests":[{"name":"math::add",
##   "status":"pass","durationMs":3},{"name":"math::mul","status":"fail",
##   "durationMs":5,"message":"..."}]}``. ``status`` is ``pass``, ``fail`` or
##   ``skip``; ``durationMs`` is the time the test took inside the process;
##   ``message`` is the failure (or the reason for a skip) when there is one.
##
## The runtime writes the document, never test code. It is written once,
## when the answer is complete: a temporary file beside ``<path>`` renamed
## onto it, so ``<path>`` holds a whole document or nothing. When a test ends
## the process (``quit``) and exit procedures still run, the document is
## written with that test as ``fail``. A path that cannot be written is named
## on standard error and the process exits with 70. ``--out`` anywhere else
## among the entry's arguments, or with no path, exits with 64. A caller that
## finds no document (or one it cannot read) has no answer: for a run, the
## test failed.
##
## Without ``--out`` the entry prints for a person: the names one per line,
## and a line per test as it runs, among whatever the tests print.
##
## Test names
## ==========
##
## Test names fit on one line, so that ``--list`` can print one per line. A
## ``testCase`` name with a line break (``\n`` or ``\r``) stops the compile.
## A ``tests:`` block's names are its framework's, and the compile does not
## refuse them; ``--list`` refuses to list a name with a line break instead,
## naming it on standard error and exiting with code 70
## (``unlistableNameExitCode``) before it prints or writes any name.
##
## Two tests with the same listed name stop the compile, naming both places:
## the ``testCase`` literals and the ``suite "..."`` / ``test "..."`` literals
## of ``tests:`` blocks, of every module of the program (a ``test`` under a
## ``when`` branch that is not compiled is not counted). A name known only at
## run time (``registerTestCase`` called with a name the program builds) that
## repeats one already registered is listed with a numeric suffix: the first
## keeps the name, the next is ``<name>#2``, then ``#3``, skipping a suffixed
## name another test already has.
##
## One test, one binary
## =====================
##
## ``nim c -d:entrypointsTest=<name> prog.nim`` builds a binary for the one
## ``testCase`` named ``<name>`` (the name as ``--list`` prints it). Every
## other ``testCase`` expands to nothing: its body is not type-checked and
## leaves no code, and its name is not in the binary. So a binary built for
## ``alpha`` does not change when only another test's body changes, as long
## as ``alpha``'s own lines do not move (its line numbers are in the binary,
## for stack traces and failure messages). A build tool that keys a test's
## run on the bytes of its binary therefore reruns only the test that was
## edited.
##
## * The build must hold the tests entry (``-d:entrypoint=tests`` or
##   ``-d:entrypoint=main,tests``); the binary lists and runs that one test.
## * ``tests:`` blocks leave no code in such a build. Their tests belong to a
##   framework that runs them all from one block, so they cannot be built one
##   by one; a name that only a ``tests:`` block declares is refused like an
##   unknown one. ``--list-test-cases`` names the tests that can be.
## * The compile stops when no ``testCase`` has the name (the message names
##   the define), when the build holds no tests entry, and when the name is
##   empty or holds a line break.
##
## ``tests:`` blocks
## =================
##
## A test written ``testCase "name": body`` passes when its body returns and
## fails when it raises. A ``tests:`` block is a test framework's code (such
## as unittest2's): the framework runs its tests and reports them. The
## arguments the framework itself takes (``--output-level``, ``--xml``, ...)
## pass through. A block's tests are listed from its ``suite "..."`` and
## ``test "..."`` calls with literal names. Under ``--run-exact`` those calls
## are the tests that can run: each one runs only when its listed name was
## given, and a ``test`` call the listing does not name (its name is not a
## literal, or the call is qualified, ``unittest2.test``) does not run at
## all. The framework is not handed the exact names as filters, because a
## framework's filters are patterns. In the answer file a listed block test's
## status is ``fail`` when the framework marked the process failed while it
## ran; a framework adapter (``compat/testutils/moduletests`` for unittest2)
## reports skips, failure messages and the framework's own durations
## (``reportTestsThroughFramework``).
##
## A block is a block of its own, guarded by a run-time check that the tests
## entry runs and is not only listing, so listing runs none of them (an
## ``import`` inside a block has to move out). Only a build made by
## nim-testutils' runner (``-d:testutils_test_build`` with no
## ``-d:entrypoint``) keeps the blocks where they are written, at module
## scope, where they run when the process starts, as nim-testutils expects;
## such a binary reads its arguments as nim-testutils' runner passes them and
## refuses ``--out`` as a first argument with 64, naming the define.
##
## A framework that reads the process's arguments itself sees the selector
## (or the answer option) as a test filter that nothing matches, so every
## test is skipped and the run passes. Give it ``entryArgs()`` or turn its
## argument reading off (``disableParamFiltering()`` for ``std/unittest``).
## ``compat/testutils/moduletests`` does this for unittest2.

import std/[exitprocs, macros, monotimes, strutils, times]
import ../entrypoints

type TestCase = object
  name: string
  run: proc () {.closure.}

type TestOutcome* = object
  ## One test's line of the result document.
  name*: string
  status*: string
    ## ``pass``, ``fail`` or ``skip``.
  durationMs*: int64
  message*: string

type NotedBlockTest = object
  listed, suite, test: string

var
  testCases: seq[TestCase]
  announced: seq[string]
  opaqueBlocks: int
  outcomes: seq[TestOutcome]
    ## The results of a run whose answer is written to a file, in the order
    ## the tests ended.
  answerWritten: bool
  exitHookInstalled: bool
  frameworkReports: bool
    ## A framework adapter reports the results of ``tests:`` blocks and
    ## says when its run ended (``reportTestsThroughFramework``).
  currentTest: string
    ## The test running now, when the answer goes to a file: the test that
    ## ended the process if it ends before the answer is written.
  currentStart: MonoTime
  savedProgramResult: int
  notedBlockTests: seq[NotedBlockTest]

const testsMode* =
  # How test blocks are placed in this build: 0 not at all (the build does
  # not hold the tests entry), 1 in place (a build nim-testutils' runner
  # made), 2 guarded by the run-time check that the tests entry runs.
  if not entryEnabled("tests"): 0
  elif testutilsTestBuild: 1
  else: 2

const
  entrypointsTestDefine {.strdefine: "entrypointsTest".} = ""
  testSelected* =
    when entrypointsTestDefine == "true":
      # What Nim gives a bare `-d:entrypointsTest`.
      {.error: "-d:entrypointsTest needs a test name: " &
        "-d:entrypointsTest=<name>".}
    elif defined(entrypointsTest) and entrypointsTestDefine.len == 0:
      # `-d:entrypointsTest=`: without this it would read as no define at
      # all and silently build every test.
      {.error: "-d:entrypointsTest needs a test name: " &
        "-d:entrypointsTest=<name>".}
    else: entrypointsTestDefine
    ## The one ``testCase`` this binary is built for
    ## (``-d:entrypointsTest=<name>``), or empty when it carries every test.
    ## See "One test, one binary" above.

when testSelected.len > 0:
  when testsMode == 0:
    {.error: "-d:entrypointsTest=" & testSelected & " builds the binary " &
      "for one test, but this build holds no tests entry; name it: " &
      "-d:entrypoint=tests (or -d:entrypoint=main,tests)".}
  when '\n' in testSelected or '\r' in testSelected:
    {.error: "-d:entrypointsTest: a test name holds no line break".}

when testsMode == 1:
  from std/os import commandLineParams
  # A build nim-testutils' runner made: its blocks run at start-up, before
  # any entry could read an answer option, so there is no machine mode.
  # Refuse it before a block runs (this module starts before the modules
  # that import it).
  block refuseAnswerOption:
    let argv = commandLineParams()
    if argv.len > 0 and (argv[0] == answerOption or
        argv[0].startsWith(answerOption & "=")):
      stderr.writeLine(entryProgramName() & ": " & answerOption & ": this " &
        "binary was built with -d:testutils_test_build, whose tests: " &
        "blocks run when the process starts, so it writes no answer file; " &
        "build it with -d:entrypoint=tests to list and run its tests " &
        "through " & answerOption & "=<path>")
      # Not `quit`: no framework's exit procedure (a summary of tests that
      # did not run) follows a usage error.
      exitImmediately(usageExitCode)

proc testsSelected*(): bool =
  ## Whether this process was asked to run the tests: always in a binary
  ## whose only entry is the tests, else when ``--entrypoint=tests`` was
  ## given.
  selectedEntry() == "tests"

const unlistableNameExitCode* = 70
  ## EX_SOFTWARE: ``--list`` met a test name that cannot be written on one
  ## line (a ``tests:`` block's framework test, or a name a library
  ## registered at run time; a ``testCase`` literal is refused by the
  ## compiler).

type TestsArgs* = object
  ## The tests entry's arguments.
  list*: bool
    ## ``--list``, or ``--list-test-cases`` (which also sets
    ## ``testCasesOnly``): print names, run nothing.
  testCasesOnly*: bool
    ## ``--list-test-cases``: list the ``testCase`` names alone.
  run*: seq[string]
    ## The ``--run=<name>`` names: names or ``*`` / ``?`` patterns.
  exact*: seq[string]
    ## The ``--run-exact=<name>`` names: each selects the test with exactly
    ## that name. They are not handed to a test framework.
  rest*: seq[string]
    ## The arguments the test framework is to see: ``--run=<name>`` as a
    ## bare name, then everything that is not ``--list`` or ``--run-exact``.

proc testsArgs*(): TestsArgs =
  var skipped = false
  for a in entryArgs():
    if a == "--list":
      result.list = true
    elif a == "--list-test-cases":
      result.list = true
      result.testCasesOnly = true
    elif a.startsWith("--run="):
      result.run.add(a["--run=".len .. ^1])
    elif a.startsWith("--run-exact="):
      result.exact.add(a["--run-exact=".len .. ^1])
    elif a == "--" and not skipped:
      skipped = true
    else:
      result.rest.add(a)

proc frameworkArgs*(): seq[string] =
  ## The arguments to hand a test framework: its own options and filters, and
  ## the ``--run`` names as filters.
  let a = testsArgs()
  result = a.run & a.rest

proc isOneLine*(name: string): bool =
  ## Whether ``name`` can be printed as one line of ``--list``: it holds no
  ## line break (``\n`` or ``\r``).
  '\n' notin name and '\r' notin name

proc exactTestWanted*(name: string): bool =
  ## Whether the ``tests:`` block test listed as ``name`` is to run: always
  ## without ``--run-exact``; with it, only when ``name`` is one of the exact
  ## names (and ``--run`` was not given too, which the entry refuses). A
  ## name with a line break is never selected: ``--list`` cannot print it.
  let a = testsArgs()
  a.exact.len == 0 or (a.run.len == 0 and name.isOneLine and name in a.exact)

proc unlistedTestWanted*(): bool =
  ## Whether a ``tests:`` block test whose name the entry cannot know (not a
  ## literal) is to run: only without ``--run-exact``, which selects listed
  ## names alone.
  testsArgs().exact.len == 0

proc listingOnly*(): bool =
  ## Whether the process only lists the tests (``--list`` or
  ## ``--list-test-cases``).
  testsArgs().list

proc answeredRun*(): bool =
  ## Whether this process runs tests and writes their results to the file
  ## ``--out`` names.
  when testsMode == 2:
    testsSelected() and answerRequested() and not listingOnly()
  else:
    false

proc announceBlock*() =
  ## Called when a ``tests:`` block starts up: its tests are not known to
  ## the entry (a framework runs them), so ``--run`` cannot reject a name.
  inc opaqueBlocks

var answerOptionChecked: bool

proc blockRunStarts*() =
  ## Called when a ``tests:`` block is about to run its tests: refuses a
  ## misplaced answer option (64) before any test runs, as the dispatcher
  ## does before the entry runs.
  if not answerOptionChecked:
    answerOptionChecked = true
    checkAnswerOption(entryCall())

proc uniqueTestName(name: string): string =
  ## ``name``, or ``name#<n>`` with the lowest ``n`` from 2 that no test
  ## registered before has: the listed name of a test whose name is known
  ## only at run time.
  if name notin announced:
    return name
  var n = 2
  while (name & "#" & $n) in announced:
    inc n
  name & "#" & $n

proc announceTest*(name: string) =
  ## Records the name of a test a ``tests:`` block contains, for ``--list``.
  announced.add(uniqueTestName(name))

proc registerTestCase*(name: string; run: proc () {.closure.}) =
  ## Registers a test that passes when ``run`` returns and fails when it
  ## raises. ``testCase`` calls it; a program calls it itself for tests it
  ## builds at run time (from data, in a loop). A name that repeats one
  ## registered before is listed as ``<name>#2``, ``<name>#3``, ... in
  ## registration order.
  let listed = uniqueTestName(name)
  announced.add(listed)
  testCases.add(TestCase(name: listed, run: run))

# ---------------------------------------------------------------------------
# The answer file.
# ---------------------------------------------------------------------------

proc listDocument(names: seq[string]; testCasesOnly: bool): string =
  var items: seq[string]
  for n in names:
    items.add(jsonQuote(n))
  "{\"schema\":\"entrypoints-tests-list/1\",\"selection\":" &
    jsonQuote(if testCasesOnly: "test-cases" else: "all") &
    ",\"tests\":[" & items.join(",") & "]}"

proc resultDocument(): string =
  var items: seq[string]
  for o in outcomes:
    var item = "{\"name\":" & jsonQuote(o.name) & ",\"status\":" &
      jsonQuote(o.status) & ",\"durationMs\":" & $o.durationMs
    if o.message.len > 0:
      item.add(",\"message\":" & jsonQuote(o.message))
    item.add("}")
    items.add(item)
  "{\"schema\":\"entrypoints-tests-result/1\",\"tests\":[" &
    items.join(",") & "]}"

proc writeResults() =
  ## Writes the result document, once.
  if answerWritten:
    return
  answerWritten = true
  writeAnswer(answerPath(), resultDocument())

proc recordOutcome*(name, status: string; durationMs: int64;
                    message = "") =
  ## Adds a test's result to the answer of a run whose answer goes to a
  ## file. ``status`` is ``pass``, ``fail`` or ``skip``. For a framework
  ## adapter; ``testCase`` tests and listed ``tests:`` block tests are
  ## recorded by the entry.
  outcomes.add(TestOutcome(name: name, status: status,
    durationMs: durationMs, message: message))

proc elapsedMs(since: MonoTime): int64 =
  (getMonoTime() - since).inMilliseconds

proc answerAtExit() =
  ## The exit procedure of a run whose answer goes to a file. A test that
  ## ended the process is its last result, as ``fail``.
  if answerWritten:
    return
  if currentTest.len > 0:
    recordOutcome(currentTest, "fail", elapsedMs(currentStart),
      "the test ended the process before it finished")
    currentTest = ""
    writeResults()
  elif not frameworkReports:
    writeResults()

proc installAnswerExit() =
  if not exitHookInstalled:
    exitHookInstalled = true
    onEntryExit(answerAtExit)

proc reportTestsThroughFramework*() =
  ## Called by a framework adapter before its ``tests:`` blocks run: the
  ## framework reports each test's result (``frameworkTestEnded``) and says
  ## when its run is over (``frameworkRunEnded``), which may be after the
  ## entry returns (unittest2 can run its tests from an exit procedure). The
  ## entry then writes the answer when the framework's run ends.
  if answeredRun():
    frameworkReports = true
    installAnswerExit()

proc frameworkTestEnded*(suite, test, status: string; durationMs: int64;
                         message = "") =
  ## A framework adapter's report of a test's result: ``suite`` and
  ## ``test`` as the framework names them (a test outside a suite may carry
  ## the framework's own suite name). Recorded under the test's listed name;
  ## a test the listing does not name (its name is not a literal) is not.
  if not frameworkReports:
    return
  currentTest = ""
  for n in notedBlockTests:
    if n.test == test and n.suite == suite:
      recordOutcome(n.listed, status, durationMs, message)
      return
  for n in notedBlockTests:
    if n.test == test and n.suite.len == 0:
      recordOutcome(n.listed, status, durationMs, message)
      return

proc frameworkRunEnded*() =
  ## A framework adapter's report that its run is over: the answer is
  ## written now.
  if frameworkReports and answeredRun():
    writeResults()

proc blockTestBegin*(listed, suite, test: string) =
  ## Called before a listed ``tests:`` block test runs (the call that runs
  ## it, for a framework that runs a test where it is written).
  if not answeredRun():
    return
  installAnswerExit()
  notedBlockTests.add(NotedBlockTest(listed: listed, suite: suite,
    test: test))
  # The test that ended the process, if it does (for a framework that runs
  # its tests later, this brackets only the call that schedules it).
  currentTest = listed
  currentStart = getMonoTime()
  if frameworkReports:
    return
  # A failing test of std/unittest or unittest2 sets the program's exit
  # code: start from 0 to see this test's.
  savedProgramResult = getProgramResult()
  setProgramResult(0)

proc blockTestEnd*() =
  ## Called after a listed ``tests:`` block test ran: without a framework
  ## adapter, the test failed when it set the program's exit code.
  if not answeredRun() or currentTest.len == 0:
    return
  if frameworkReports:
    # The adapter reports the result (`frameworkTestEnded`).
    currentTest = ""
    return
  let failed = getProgramResult() != 0
  recordOutcome(currentTest, if failed: "fail" else: "pass",
    elapsedMs(currentStart))
  currentTest = ""
  setProgramResult(max(savedProgramResult, getProgramResult()))

# ---------------------------------------------------------------------------
# The entry.
# ---------------------------------------------------------------------------

proc globMatch(pattern, s: string): bool =
  ## ``*`` and ``?`` patterns, the whole of ``s``.
  var p = 0
  var i = 0
  var starP = -1
  var starI = 0
  while i < s.len:
    if p < pattern.len and (pattern[p] == '?' or pattern[p] == s[i]):
      inc p; inc i
    elif p < pattern.len and pattern[p] == '*':
      starP = p; starI = i; inc p
    elif starP >= 0:
      p = starP + 1; inc starI; i = starI
    else:
      return false
  while p < pattern.len and pattern[p] == '*':
    inc p
  p == pattern.len

proc nameMatches(pattern, name: string): bool =
  pattern == name or globMatch(pattern, name)

proc runTests*(): int =
  ## The tests entry: ``--list``, or run the registered test cases (every
  ## one, or those ``--run`` or ``--run-exact`` names). The tests of
  ## ``tests:`` blocks ran when the process started and the framework sets
  ## their exit code. With ``--out=<path>`` the list or the results go to
  ## that file.
  let call = entryCall()
  let a = testsArgs()
  if a.list:
    # `--list-test-cases`: the names a `-d:entrypointsTest=<name>` build can
    # be made for, in listing order; not a `tests:` block's.
    var names: seq[string]
    for n in announced:
      if not a.testCasesOnly:
        names.add(n)
      else:
        for t in testCases:
          if t.name == n:
            names.add(n)
            break
    # Every name is checked before any is printed, so a tool never reads a
    # partial list as the whole.
    for n in names:
      if not n.isOneLine:
        stderr.writeLine("tests: the test name " & n.escape &
          " cannot be listed: it holds a line break, and --list prints " &
          "one name per line; rename the test")
        exitImmediately(unlistableNameExitCode)
    if call.answerGiven:
      writeAnswer(call.answerPath, listDocument(names, a.testCasesOnly))
    else:
      for n in names:
        stdout.writeLine(n)
    exitImmediately(0)
  if a.exact.len > 0:
    # An exact name is checked against the list before any test case runs.
    # (The tests of ``tests:`` blocks ran at start-up, but only those whose
    # listed name is exact; ``exactTestWanted``.)
    if a.run.len > 0:
      stderr.writeLine("tests: --run-exact cannot be combined with --run: " &
        "--run-exact selects listed names exactly, --run matches patterns")
      exitImmediately(usageExitCode)
    for e in a.exact:
      # A name with a line break is refused although a framework test may
      # carry it: --run-exact takes the names --list prints, and --list
      # cannot print that one.
      if not e.isOneLine or e notin announced:
        stderr.writeLine("tests: --run-exact: no test is named exactly " &
          e.escape & " (the name is compared as written, not as a " &
          "pattern, and must be one that --list prints); the tests are: " &
          announced.join(", "))
        exitImmediately(usageExitCode)
  let answered = answeredRun()
  if answered:
    installAnswerExit()
  var failed = 0
  var ran = 0
  for t in testCases:
    var wanted = a.run.len == 0 and a.exact.len == 0
    for r in a.run:
      if nameMatches(r, t.name):
        wanted = true
    if t.name in a.exact:
      wanted = true
    if not wanted:
      continue
    inc ran
    currentTest = t.name
    currentStart = getMonoTime()
    try:
      t.run()
      currentTest = ""
      if answered:
        recordOutcome(t.name, "pass", elapsedMs(currentStart))
      stdout.writeLine("[OK] " & t.name)
    except CatchableError, Defect:
      currentTest = ""
      inc failed
      if answered:
        recordOutcome(t.name, "fail", elapsedMs(currentStart),
          getCurrentExceptionMsg())
      stdout.writeLine("[FAILED] " & t.name & ": " &
        getCurrentExceptionMsg())
  if a.run.len > 0 and ran == 0 and opaqueBlocks == 0:
    stderr.writeLine("tests: no test is named " & a.run.join(", ") &
      "; the tests are: " & announced.join(", "))
    if answered:
      # A usage error has no answer: end here, before the exit procedure
      # (`answerAtExit`) would write an empty result document, and before
      # a return from `main` destroys the globals it reads.
      exitImmediately(usageExitCode)
    return usageExitCode
  if testCases.len > 0:
    stdout.writeLine($(ran - failed) & " of " & $ran & " tests passed")
  if answered:
    var anyFailed = false
    for o in outcomes:
      if o.status == "fail":
        anyFailed = true
    if not frameworkReports:
      writeResults()
    else:
      # The framework reports from an exit procedure (unittest2's run ends
      # there), and the answer is written when it does
      # (`frameworkRunEnded`). End the process here, through `quit`: a
      # return from `main` would destroy the module globals that hold the
      # results before the exit procedures run.
      quit(if anyFailed or failed > 0: 1 else: 0)
    if anyFailed:
      return 1
  if failed > 0: 1 else: 0

when testsMode == 2:
  entryPoint "tests", doc = "run the program's tests",
             args = "[--list] [--list-test-cases] [--run=<name>]... " &
               "[--run-exact=<name>]... [<test framework options>]",
             out = true:
    result = runTests()
elif testsMode == 1:
  entryPoint "tests", doc = "run the program's tests",
             args = "[--list] [--list-test-cases] [--run=<name>]... " &
               "[--run-exact=<name>]... [<test framework options>]":
    result = runTests()
when testsMode != 0 and testSelected.len > 0:
  # Only the end of the compilation (`main:`) knows that no module
  # declared the test.
  static:
    expectEntryNote("tests", testSelected, "entrypoints/tests: " &
      "-d:entrypointsTest=" & testSelected & ": no testCase is named " &
      "exactly " & testSelected.escape & ". The define names one " &
      "testCase as --list prints it; a test of a tests: block cannot be " &
      "built alone, because its framework runs the whole block")

# ---------------------------------------------------------------------------
# Declaring tests.
# ---------------------------------------------------------------------------

var literalTestNames {.compileTime.}: seq[tuple[name, where: string]]
  ## Every test name the program writes as a literal, with where.

proc whereOf(n: NimNode): string {.compileTime.} =
  let info = n.lineInfoObj
  info.filename & "(" & $info.line & ")"

proc claimTestName*(name, where: string) {.compileTime.} =
  ## Records the literal test name ``name``, declared at ``where``; a second
  ## test with the same listed name stops the compile, naming both places.
  for x in literalTestNames:
    if x.name == name:
      error("tests: two tests are named " & name.escape & ": declared at " &
        x.where & " and at " & where & ". A listed name selects exactly " &
        "one test, so rename one of them")
  literalTestNames.add((name, where))

macro testCase*(name: static string; body: untyped): untyped =
  ## A test: passes when ``body`` returns, fails when it raises. ``name``
  ## must fit on one line (no ``\n`` or ``\r``), in every build, so that
  ## ``--list`` can print it, and must be no other test's name.
  ## In a build without the tests entry, or a
  ## ``-d:entrypointsTest=<other name>`` build, it leaves no code.
  if not name.isOneLine:
    error("testCase " & name.escape & ": a test name must fit on one line " &
      "(no line break), because --list prints one name per line")
  result = newEmptyNode()
  when testsMode != 0:
    claimTestName(name, whereOf(body))
    if testSelected.len > 0 and name != testSelected:
      # A binary for another test: this one's body is neither type-checked
      # nor compiled, and its name is not in the binary, so an edit of it
      # leaves that binary unchanged.
      return
    addEntryNote("tests", name)
    result = newCall(bindSym"registerTestCase", newLit(name),
      newTree(nnkLambda, newEmptyNode(), newEmptyNode(), newEmptyNode(),
        newTree(nnkFormalParams, newEmptyNode()),
        newTree(nnkPragma, ident"closure"), newEmptyNode(), body))

proc isTestCall(n: NimNode): bool {.compileTime.} =
  ## Whether ``n`` is a framework test: a ``test`` call with a body
  ## (``test "name": body``), written ``test`` or qualified
  ## (``unittest2.test``). A ``test`` call without a body is not one: it is
  ## an expression, a helper procedure that happens to be called ``test``.
  if n.kind notin {nnkCall, nnkCommand} or n.len < 3 or
      n[^1].kind != nnkStmtList:
    return false
  let callee = n[0]
  (callee.kind == nnkIdent and callee.eqIdent("test")) or
    (callee.kind == nnkDotExpr and callee[1].kind == nnkIdent and
      callee[1].eqIdent("test"))

proc listedTestName(n: NimNode; suite: string): string {.compileTime.} =
  ## The name the listing gives the test call ``n``, or "" when it does not
  ## list it: only a call written ``test`` with a literal name is listed,
  ## as ``suite::name`` inside ``suite "suite"``.
  if n.isTestCall and n[0].kind == nnkIdent and
      n[1].kind in {nnkStrLit..nnkTripleStrLit}:
    result = if suite.len > 0: suite & "::" & n[1].strVal else: n[1].strVal

proc collectNames(n: NimNode; suite: string; names: var seq[string])
    {.compileTime.} =
  ## The ``suite "x"`` / ``test "y"`` names a block's body writes literally
  ## and unconditionally (not under ``when``, ``if`` or ``case``).
  if n.kind in {nnkCall, nnkCommand} and n.len >= 2 and n[0].kind == nnkIdent and
      n[1].kind in {nnkStrLit..nnkTripleStrLit}:
    if n[0].eqIdent("suite"):
      for i in 2 ..< n.len:
        collectNames(n[i], n[1].strVal, names)
      return
  if n.isTestCall:
    let name = listedTestName(n, suite)
    if name.len > 0:
      names.add(name)
    return
  if n.kind in {nnkWhenStmt, nnkIfStmt, nnkCaseStmt}:
    return
  for c in n:
    collectNames(c, suite, names)

proc announceCode(n: NimNode; suite: string): NimNode {.compileTime.} =
  ## Code that announces the tests of a block's body when the program starts:
  ## the same walk as ``collectNames``, but a ``when`` statement is kept with
  ## its conditions, so the compiler decides which of its tests exist in this
  ## build. Each listed name is also claimed at compile time
  ## (``claimTestName``), in the same branch, so a ``test`` in a branch that
  ## is not compiled is not counted.
  result = newStmtList()
  if n.kind in {nnkCall, nnkCommand} and n.len >= 2 and n[0].kind == nnkIdent and
      n[1].kind in {nnkStrLit..nnkTripleStrLit}:
    if n[0].eqIdent("suite"):
      for i in 2 ..< n.len:
        result.add(announceCode(n[i], n[1].strVal))
      return
  if n.isTestCall:
    let name = listedTestName(n, suite)
    if name.len > 0:
      result.add(nnkStaticStmt.newTree(newStmtList(newCall(
        bindSym"claimTestName", newLit(name), newLit(whereOf(n))))))
      result.add(newCall(bindSym"announceTest", newLit(name)))
    return
  if n.kind == nnkWhenStmt:
    var w = newTree(nnkWhenStmt)
    for branch in n:
      var b = branch.copyNimNode()
      for i in 0 ..< branch.len - 1:
        b.add(branch[i])
      b.add(announceCode(branch[^1], suite))
      w.add(b)
    result.add(w)
    return
  for c in n:
    result.add(announceCode(c, suite))

proc exactGuardCode(n: NimNode; suite: string): NimNode {.compileTime.} =
  ## ``n`` with every test call (``isTestCall``) guarded for
  ## ``--run-exact``. A call the listing names runs when that name, spelled
  ## as ``listedTestName`` spells it, is selected (``exactTestWanted``), and
  ## is bracketed by ``blockTestBegin`` / ``blockTestEnd`` for the answer
  ## file; any other (a name that is not a literal, a qualified
  ## ``unittest2.test``) runs only without ``--run-exact``
  ## (``unlistedTestWanted``). Like the run-time listing (``announceCode``),
  ## the walk goes under ``when``, ``if`` and ``case``, so that no test
  ## escapes the guard.
  if n.isTestCall:
    let name = listedTestName(n, suite)
    if name.len > 0:
      return newTree(nnkIfStmt, newTree(nnkElifBranch,
        newCall(bindSym"exactTestWanted", newLit(name)), newStmtList(
          newCall(bindSym"blockTestBegin", newLit(name), newLit(suite),
            newLit(n[1].strVal)),
          n,
          newCall(bindSym"blockTestEnd"))))
    return newTree(nnkIfStmt, newTree(nnkElifBranch,
      newCall(bindSym"unlistedTestWanted"), n))
  if n.kind in {nnkCall, nnkCommand} and n.len >= 2 and n[0].kind == nnkIdent and
      n[0].eqIdent("suite") and n[1].kind in {nnkStrLit..nnkTripleStrLit}:
    result = n.copyNimNode()
    result.add(n[0], n[1])
    for i in 2 ..< n.len:
      result.add(exactGuardCode(n[i], n[1].strVal))
    return
  if n.len == 0:
    return n
  result = n.copyNimNode()
  for c in n:
    result.add(exactGuardCode(c, suite))

proc testBlockCode*(body: NimNode; where: NimNode;
                    prelude: NimNode = newEmptyNode()): NimNode
    {.compileTime.} =
  ## The code a ``tests:`` block expands to in this build (see the module
  ## documentation). ``where`` is the node whose position labels the block.
  ## ``prelude`` is placed with the body, ahead of it, but its tests are
  ## neither listed nor guarded for ``--run-exact``: it is code a framework
  ## adapter runs whatever is selected (the unittest2 compat module's
  ## set-up and probe).
  result = newEmptyNode()
  when testsMode != 0:
    if testSelected.len > 0:
      # A binary for one ``testCase``: a framework's block cannot be split
      # into its tests, so it is left out whole.
      return
    var names: seq[string]
    collectNames(body, "", names)
    for n in names:
      addEntryNote("tests", n)
    var announce = newStmtList(newCall(bindSym"announceBlock"))
    announce.add(announceCode(body, ""))
    let guarded = exactGuardCode(body, "")
    when testsMode == 1:
      result = newStmtList(announce, prelude, guarded)
    else:
      result = newStmtList(announce, newTree(nnkIfStmt,
        newTree(nnkElifBranch,
          newTree(nnkInfix, ident"and", newCall(bindSym"testsSelected"),
            newTree(nnkPrefix, ident"not", newCall(bindSym"listingOnly"))),
          newTree(nnkBlockStmt, newEmptyNode(),
            newStmtList(newCall(bindSym"blockRunStarts"), prelude,
              guarded)))))

macro tests*(body: untyped): untyped =
  ## A block of a framework's tests; see the module documentation.
  testBlockCode(body, body)
