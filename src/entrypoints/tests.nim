## entrypoints/tests: the ``tests`` entry. List the program's tests and run
## all of them or some by name, for a person at a terminal or, through the
## ``test/1`` protocol, for a tool that reads the answer from a file.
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
## ``tests:`` expand to nothing.
##
## Naming a test
## =============
##
## Every test has three spellings:
##
## * its **qualified name**, ``<package>::<module>::<suite>::<name>``, or
##   ``<package>::<module>::<name>`` for a test outside a suite. The package
##   is the Nimble package that holds the test's module: the nearest
##   directory above the module's file that holds a ``.nimble`` file (its
##   name without the extension), else one that holds a reprobuild
##   ``repro.nim`` (the name its ``package <name>:`` gives), else the
##   program's own name. The module is the file's path below that directory,
##   with ``/`` between directories, without ``.nim`` and without the
##   package's ``srcDir`` (``utils/strings`` for ``src/utils/strings.nim``).
##   Both are taken when the module is compiled.
## * its **short name**, the ``<name>`` part alone;
## * its **id**, ``#<n>``: ``#1`` for the first test in listing order. Ids
##   hold within one binary; a rebuild may change them.
##
## Two tests may have the same short name, or even the same qualified name;
## the program still compiles and lists them. ``--run-exact=<test>`` takes
## exactly one of the three spellings: an id (``#`` and digits), else a
## qualified name (it holds ``::``), else a short name. When it names
## several tests it exits with 64 and names each candidate's qualified name
## and id; when it names none it exits with 64 too. No part of a name may be
## empty or hold a line break; a test whose name breaks this cannot be
## listed, and listing exits with 70 (``unlistableNameExitCode``) before it
## prints or writes anything.
##
## The protocol form: ``test/1``
## ==============================
##
## A tool calls the entry as the protocol ``test/1``, whose id the binary's
## Executable Protocol Note lists, with ``--exec-protocol=test/1`` as the
## first argument, in a test-only binary and in one that also holds ``main``
## alike::
##
##   prog --exec-protocol=test/1 --out=<path> [--run-id=<id>] [--slot=<n>]
##        [--list | --run-exact=<test>...]
##
## The arguments after the first come in any order. ``--out=<path>`` is
## required: the answer goes to that file, written whole (a temporary file
## renamed onto it) or not at all. Standard output and standard error belong
## to the tests.
##
## * ``--list`` writes ``{"schema":"test-list/1","tests":[{"name":"add",
##   "qualified":"calc::math::arith::add","id":"#1"}, ...]}``.
## * ``--run-exact=<test>``, one or more, runs those tests (each once, even
##   when named twice), in the order given, and writes their results; with
##   neither ``--list`` nor ``--run-exact``, every test runs. The selected
##   tests of one ``tests:`` block run when that block runs, in the block's
##   order (the framework runs them), where the first of them is named. The
##   results, in the order the tests ran:
##   ``{"schema":"test-result/1","tests":[{"name":"add","qualified":"...",
##   "id":"#1","status":"pass","durationMs":3}, ...]}``, ``status`` being
##   ``pass``, ``fail`` or ``skip`` and ``message`` the failure or the reason
##   for a skip when there is one. After writing it the entry ends the
##   process with exit code 1 when a test failed, else 0, so the exit code
##   and the document always agree. When a test ends the process
##   (``quit``) and exit procedures still run, the document is written with
##   that test as ``fail`` and the process exits with 1.
## * ``--run-id=<id>`` and ``--slot=<n>`` (or the environment variables
##   ``EXEC_PROTOCOL_RUN_ID`` and ``EXEC_PROTOCOL_SLOT``; the argument wins)
##   are a runner's run id and the slot the process runs in. A test reads
##   them with ``testRunId()`` and ``testSlot()``; the entry removes the
##   environment variables, so a program a test starts does not inherit
##   them.
## * Anything else exits with 64 and writes nothing: no ``--out``, an
##   unknown argument, ``--list`` with ``--run-exact``, a ``<test>`` that
##   names no test or several. An answer file that cannot be written is
##   named on standard error, with exit code 70.
##
## A caller that finds no document, one it cannot read or one that does not
## name the test it ran has no answer, and for a run that is a failure:
## neither the exit code nor the file alone makes a pass.
##
## The person's form
## =================
##
## Without the protocol argument the entry's arguments are for a person (in
## a binary that also holds ``main``, put ``--entrypoint=tests`` first):
##
## * ``prog`` runs every test; the exit code is 0 only when every selected
##   test passed.
## * ``prog --list`` prints each test's id and qualified name, one per line,
##   without running any; ``prog --list-test-cases`` prints only the
##   ``testCase`` tests, the ones a ``-d:entrypointsTest=<name>`` build
##   (below) can be made for.
## * ``prog --run=<pattern>`` runs the tests whose short or qualified name
##   the pattern matches (``*`` and ``?``; ``--run`` can be repeated; a
##   framework's tests are selected by the framework's own filters).
## * ``prog --run-exact=<test>`` runs the tests named as ``test/1`` names
##   them, never read as a pattern; it can be repeated, and exits with 64 on
##   a name that selects no test or several, and together with ``--run``.
##
## Every other argument is handed to the test framework of ``tests:``
## blocks.
##
## One test, one binary
## =====================
##
## ``nim c -d:entrypointsTest=<name> prog.nim`` builds a binary for the
## ``testCase`` whose short or qualified name is ``<name>``. Every other
## ``testCase`` expands to nothing: its body is not type-checked and leaves
## no code, and its name is not in the binary. So a binary built for
## ``alpha`` does not change when only another test's body changes, as long
## as ``alpha``'s own lines do not move (its line numbers are in the binary,
## for stack traces and failure messages). A build tool that keys a test's
## run on the bytes of its binary therefore reruns only the test that was
## edited.
##
## * The build must hold the tests entry (``-d:entrypoint=tests`` or
##   ``-d:entrypoint=main,tests``); the binary lists and runs that test.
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
## as unittest2's): the framework runs its tests and reports them. A block's
## tests are listed from its ``suite "..."`` and ``test "..."`` calls with
## literal names. Under ``--run-exact`` those calls are the tests that can
## run: each one runs only when it was selected, and a ``test`` call the
## listing does not name (its name is not a literal, or the call is
## qualified, ``unittest2.test``) does not run at all. The framework is not
## handed the exact names as filters, because a framework's filters are
## patterns. In a result document a listed block test's status is ``fail``
## when the framework marked the process failed while it ran; a framework
## adapter (``compat/testutils/moduletests`` for unittest2) reports skips,
## failure messages and the framework's own durations
## (``reportTestsThroughFramework``).
##
## A block becomes a procedure that the entry runs when it runs tests (not
## when it only lists them), so an ``import`` inside a block has to move
## out. A run of every test runs the blocks first, then the ``testCase``
## tests; under ``--run-exact`` a block runs where the first of its selected
## tests is named, and a block with no selected test does not run. Only a build made by nim-testutils' runner
## (``-d:testutils_test_build`` with no ``-d:entrypoint``) keeps the blocks
## where they are written, at module scope, where they run when the process
## starts, as nim-testutils expects; such a binary reads its arguments as
## nim-testutils' runner passes them, does not answer ``test/1`` (its note
## does not list it) and, given ``--exec-protocol=<id>`` first, exits with
## 64, naming the define.
##
## A framework that reads the process's arguments itself sees the selector
## (or the protocol arguments) as a test filter that nothing matches, so
## every test is skipped and the run passes. Give it ``frameworkArgs()`` or
## turn its argument reading off (``disableParamFiltering()`` for Nim's own
## ``std/unittest``; the metacraft-labs Nim fork's takes ``frameworkArgs()``
## itself). ``compat/testutils/moduletests`` does this for unittest2.
##
## Tests a framework registers
## ===========================
##
## A test framework may register its tests instead of running them where
## they are declared, and leave running them to the library that owns the
## program's arguments: the metacraft-labs Nim fork's ``std/unittest`` does
## so in a test-only build (``-d:entrypoint=tests``). It says so at compile
## time (the ``std/macrocache`` key ``std.unittest.deferred-tests/1``), and
## only then does ``main:`` import ``entrypoints/unittest_registered``,
## which takes the tests before anything reads the arguments
## (``std/unittest`` then answers nothing by itself, and lists them: a
## suite's body runs once in list mode) and adds them to the listing
## (``addRegisteredTests``), after the other tests, in ``std/unittest``'s
## order. They are listed, named and selected as ``testCase``s
## are, and run one by one through the framework, which reports each one's
## status (a skip included), duration and message; ``--list-test-cases``
## leaves them out, and a ``-d:entrypointsTest=<name>`` binary holds none of
## them. ``main:`` also marks the point where it takes them: a ``suite`` or
## ``test`` after ``main:`` would never run, and stops the compile. A
## framework test inside a ``tests:`` block runs after the tests were taken,
## so it runs where it is declared, as part of its block. The block's code
## declares ``unittestRunsWhereDeclared``, which tells ``std/unittest`` so:
## it refuses a test in a loop outside a suite only where it would register
## the test to run later, and accepts one in a ``tests:`` block.

import std/[compilesettings, exitprocs, macros, monotimes, os, strutils, times]
import ../entrypoints
from exec_protocols/ids import testProtocol, parseExecProtocolArgument

const
  runIdVariable* = "EXEC_PROTOCOL_RUN_ID"
    ## The environment variable a runner may set to the run's id
    ## (``--run-id=<id>`` wins over it).
  slotVariable* = "EXEC_PROTOCOL_SLOT"
    ## The environment variable a runner may set to the process's slot
    ## (``--slot=<n>`` wins over it).
  unlistableNameExitCode* = answerWriteExitCode
    ## 70, ``EX_SOFTWARE``: a test's name cannot be listed (a part is empty
    ## or holds a line break; a ``testCase`` literal like that is refused by
    ## the compiler).

type
  RegisteredOutcome* = object
    ## What a test framework reports of one of its registered tests that it
    ## ran (``addRegisteredTests``).
    status*: string
      ## ``pass``, ``fail`` or ``skip``.
    durationMs*: int64
      ## The time the test took, as the framework measured it.
    message*: string
      ## A failure's message or a skip's reason, or "".

  TestEntry = object
    ## One test of the listing.
    name: string
      ## The short name.
    qualified: string
    run: proc () {.closure.}
      ## The body of a ``testCase``; nil for a ``tests:`` block's test and
      ## for a framework's registered test.
    key: int
      ## A ``tests:`` block test's compile-time key; -1 for a ``testCase``
      ## and for a registered test.
    registered: int
      ## A framework's registered test: its index in the framework's list,
      ## which ``registeredRun`` takes; -1 for every other test.

  TestOutcome* = object
    ## One test's line of the result document.
    index*: int
      ## Its place in the listing (its id is ``#<index + 1>``).
    status*: string
      ## ``pass``, ``fail`` or ``skip``.
    durationMs*: int64
    message*: string

  NotedBlockTest = object
    index: int
    suite, test: string
    reported: bool

var
  listing: seq[TestEntry]
    ## Every test, in listing order: as the modules start, each module's
    ## ``testCase``s and block tests in the order they are written.
  blockIndexOfKey: seq[int]
    ## A block test's place in ``listing``, by its compile-time key.
  blockOfKey: seq[int]
    ## The ``tests:`` block that holds a block test (its place in
    ## ``testBlocks``), by its compile-time key.
  testBlocks: seq[proc () {.nimcall.}]
    ## The ``tests:`` blocks, as procedures, in the order they are written.
  opaqueBlocks: int
  outcomes: seq[TestOutcome]
    ## The results of a protocol run, in the order the tests ended.
  answerWritten: bool
  exitHookInstalled: bool
  frameworkReports: bool
    ## A framework adapter reports the results of ``tests:`` blocks and
    ## says when its run ended (``reportTestsThroughFramework``).
  currentTest = -1
    ## The test running now (its index), in a protocol run: the test that
    ## ended the process if it ends before the answer is written.
  currentStart: MonoTime
  savedProgramResult: int
  notedBlockTests: seq[NotedBlockTest]
  selection: seq[int]
    ## The tests ``--run-exact`` selected, resolved, in the order given,
    ## each once.
  selectionResolved: bool
    ## ``selection`` is resolved (the entry resolves it before any block
    ## runs; in a build nim-testutils' runner made, blocks run first).
  runId: string
  slot = -1
  answerPath: string
  registeredRun: proc (index: int): RegisteredOutcome {.closure.}
    ## Runs a framework's registered test (``addRegisteredTests``).
  registeredEnded: proc () {.closure.}
    ## Tells that framework that the entry has run the last of them.

const testsMode* =
  # How test blocks are placed in this build: 0 not at all (the build does
  # not hold the tests entry), 1 in place (a build nim-testutils' runner
  # made), 2 as procedures the entry runs.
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
    ## The ``testCase`` this binary is built for (``-d:entrypointsTest=
    ## <name>``, its short or qualified name), or empty when it carries
    ## every test. See "One test, one binary" above.
  selectedTestMark = "entrypointsTest"
    ## The mark a ``testCase`` the define selects leaves on the entry.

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
  # any entry could read a protocol's arguments, so it answers no protocol.
  # Refuse one before a block runs (this module starts before the modules
  # that import it).
  block refuseProtocol:
    let argv = commandLineParams()
    var id = ""
    if argv.len > 0 and parseExecProtocolArgument(argv[0], id):
      stderr.writeLine(entryProgramName() & ": --exec-protocol=" & id &
        ": this binary was built with -d:testutils_test_build, whose " &
        "tests: blocks run when the process starts, so it answers no " &
        "protocol; build it with -d:entrypoint=tests to answer " &
        testProtocol)
      # Not `quit`: no framework's exit procedure (a summary of tests that
      # did not run) follows a usage error.
      exitImmediately(usageExitCode)

proc testsSelected*(): bool =
  ## Whether this process was asked to run the tests: always in a binary
  ## whose only entry is the tests, else when ``--entrypoint=tests`` or
  ## ``--exec-protocol=test/1`` was given.
  selectedEntry() == "tests"

proc protocolForm*(): bool =
  ## Whether the entry runs as the protocol ``test/1``.
  testsSelected() and entryProtocol() == testProtocol

type TestsArgs* = object
  ## The tests entry's arguments.
  list*: bool
    ## ``--list``, or ``--list-test-cases`` (which also sets
    ## ``testCasesOnly``): list, run nothing.
  testCasesOnly*: bool
    ## ``--list-test-cases``: list the ``testCase`` tests alone.
  run*: seq[string]
    ## The ``--run=<pattern>`` patterns (the person's form).
  exact*: seq[string]
    ## The ``--run-exact=<test>`` names. They are not handed to a test
    ## framework.
  rest*: seq[string]
    ## The arguments the test framework is to see (the person's form):
    ## ``--run=<name>`` as a bare name, then everything that is not
    ## ``--list`` or ``--run-exact``. Empty under the protocol.
  outPath*: string
    ## ``--out=<path>`` (the protocol form).
  runId*: string
    ## ``--run-id=<id>`` (the protocol form), "" when not given.
  slot*: string
    ## ``--slot=<n>`` as written (the protocol form), "" when not given.
  problem*: string
    ## Why the arguments are not ones the form defines, or "".

proc isDecimal(s: string): bool =
  s.len > 0 and s.allCharsInSet({'0'..'9'})

proc protocolArgs(argv: openArray[string]): TestsArgs =
  ## The arguments of ``test/1`` (in any order).
  for a in argv:
    if a == "--list":
      result.list = true
    elif a.startsWith("--run-exact="):
      result.exact.add(a["--run-exact=".len .. ^1])
    elif a.startsWith("--out="):
      if result.outPath.len > 0:
        result.problem = "--out is given twice"
      result.outPath = a["--out=".len .. ^1]
      if result.outPath.len == 0:
        result.problem = "--out= needs a path: --out=<path>"
    elif a.startsWith("--run-id="):
      result.runId = a["--run-id=".len .. ^1]
      if result.runId.len == 0:
        result.problem = "--run-id= needs a value: --run-id=<id>"
    elif a.startsWith("--slot="):
      result.slot = a["--slot=".len .. ^1]
      if not result.slot.isDecimal:
        result.problem = "--slot=" & result.slot & ": a slot is a " &
          "decimal integer from 0"
    else:
      result.problem = a.escape & " is not an argument of " & testProtocol &
        " (it takes --out=<path>, --list, --run-exact=<test>, " &
        "--run-id=<id> and --slot=<n>)"
    if result.problem.len > 0:
      return
  if result.outPath.len == 0:
    result.problem = testProtocol & " needs --out=<path>, the answer file"
  elif result.list and result.exact.len > 0:
    result.problem = "--list cannot be combined with --run-exact"

proc testsArgs*(): TestsArgs =
  ## The tests entry's arguments, read for the form it runs in.
  let args = entryArgs()
  if protocolForm():
    return protocolArgs(args)
  var skipped = false
  for a in args:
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
  ## the ``--run`` names as filters; none under the protocol, which defines
  ## every argument itself.
  let a = testsArgs()
  result = a.run & a.rest

proc listingOnly*(): bool =
  ## Whether the process only lists the tests.
  testsArgs().list

proc answeredRun*(): bool =
  ## Whether this process runs tests and writes their results to the file
  ## ``--out`` names (the protocol ``test/1``).
  when testsMode == 2:
    protocolForm() and not listingOnly()
  else:
    false

proc testRunId*(): string =
  ## The run's id a runner gave the protocol run (``--run-id=<id>`` or
  ## ``EXEC_PROTOCOL_RUN_ID``), or "" when it gave none.
  runId

proc testSlot*(): int =
  ## The slot a runner gave the protocol run (``--slot=<n>`` or
  ## ``EXEC_PROTOCOL_SLOT``), or -1 when it gave none.
  slot

# ---------------------------------------------------------------------------
# The listing.
# ---------------------------------------------------------------------------

proc testId(index: int): string =
  "#" & $(index + 1)

proc isOneLine*(name: string): bool =
  ## Whether ``name`` holds no line break (``\n`` or ``\r``).
  '\n' notin name and '\r' notin name

proc nameProblem(t: TestEntry): string =
  ## Why ``t`` cannot be listed, or "": every part of its qualified name is
  ## non-empty and holds no line break or NUL.
  if t.name.len == 0:
    return "a test has an empty name"
  for part in t.qualified.split("::"):
    if part.len == 0:
      return "the test " & t.qualified.escape & " has an empty part"
  if not t.qualified.isOneLine or '\0' in t.qualified:
    return "the test name " & t.name.escape & " holds a line break"

proc announceBlockTest*(key: int; name, qualified: string) =
  ## Records a ``tests:`` block test, for the listing (the code a block
  ## expands to calls it when its module starts).
  while blockIndexOfKey.len <= key:
    blockIndexOfKey.add(-1)
    blockOfKey.add(-1)
  blockIndexOfKey[key] = listing.len
  # The block's procedure is registered right after its tests are announced
  # (``testBlockCode``), so it will take the next place.
  blockOfKey[key] = testBlocks.len
  listing.add(TestEntry(name: name, qualified: qualified, key: key,
    registered: -1))

proc addTestCase*(name, qualified: string; run: proc () {.closure.}) =
  ## Registers a test that passes when ``run`` returns and fails when it
  ## raises, with its short and qualified names. ``testCase`` and
  ## ``registerTestCase`` call it.
  listing.add(TestEntry(name: name, qualified: qualified, run: run, key: -1,
    registered: -1))

proc addRegisteredTests*(tests: openArray[tuple[name, qualified: string]];
                         run: proc (index: int): RegisteredOutcome {.closure.};
                         ended: proc () {.closure.}) =
  ## Adds the tests a test framework registered and runs on request (the
  ## metacraft-labs Nim fork's ``std/unittest`` in a test-only build; see
  ## "Tests a framework registers" above), after the listing's other tests,
  ## in the framework's order. ``run(i)`` runs the framework's test ``i``
  ## (its place in ``tests``) and reports it; ``ended()`` is called after
  ## the last one the entry runs.
  for i, t in tests:
    listing.add(TestEntry(name: t.name, qualified: t.qualified, key: -1,
      registered: i))
  registeredRun = run
  registeredEnded = ended

proc announceBlock*() =
  ## Called when a ``tests:`` block's module starts: its tests are not
  ## known to the entry (a framework runs them), so ``--run`` cannot reject
  ## a name.
  inc opaqueBlocks

proc registerTestBlock*(body: proc () {.nimcall.}) =
  ## Registers a ``tests:`` block, as a procedure the entry runs when it
  ## runs tests.
  testBlocks.add(body)

proc displayName(index: int): string =
  ## How a person is shown the test: its short name, its qualified name
  ## when another test has the same short name, and its id as well when the
  ## qualified name repeats too.
  let t = listing[index]
  var sameShort, sameQualified = 0
  for o in listing:
    if o.name == t.name: inc sameShort
    if o.qualified == t.qualified: inc sameQualified
  if sameQualified > 1: t.qualified & " " & testId(index)
  elif sameShort > 1: t.qualified
  else: t.name

proc matches(index: int; test: string): bool =
  ## Whether ``test`` (an id, a qualified name or a short name, as
  ## ``test/1`` reads it) names the test at ``index``.
  let t = listing[index]
  if t.nameProblem.len > 0:
    return false
  if test.len > 1 and test[0] == '#' and test[1 .. ^1].isDecimal:
    return test == testId(index)
  if "::" in test:
    return t.qualified == test
  t.name == test

proc resolve(test: string): seq[int] =
  ## The tests ``test`` names.
  for i in 0 ..< listing.len:
    if matches(i, test):
      result.add(i)

# ---------------------------------------------------------------------------
# The answer file.
# ---------------------------------------------------------------------------

proc testJson(index: int): string =
  let t = listing[index]
  "{\"name\":" & jsonQuote(t.name) & ",\"qualified\":" &
    jsonQuote(t.qualified) & ",\"id\":" & jsonQuote(testId(index))

proc listDocument(indices: seq[int]): string =
  var items: seq[string]
  for i in indices:
    items.add(testJson(i) & "}")
  "{\"schema\":\"test-list/1\",\"tests\":[" & items.join(",") & "]}"

proc resultDocument(): string =
  var items: seq[string]
  for o in outcomes:
    var item = testJson(o.index) & ",\"status\":" & jsonQuote(o.status) &
      ",\"durationMs\":" & $o.durationMs
    if o.message.len > 0:
      item.add(",\"message\":" & jsonQuote(o.message))
    item.add("}")
    items.add(item)
  "{\"schema\":\"test-result/1\",\"tests\":[" & items.join(",") & "]}"

proc resultExitCode(): int =
  ## The exit code the result document gives: 1 when a test failed.
  for o in outcomes:
    if o.status == "fail":
      return 1
  0

proc writeResultsAndExit() {.noreturn.} =
  ## Writes the result document, once, and ends the process with the exit
  ## code it gives. For the exit procedures (the process is already ending,
  ## so another exit code could not be set any other way) and for a
  ## framework that reports the end of its run from one.
  answerWritten = true
  writeAnswer(answerPath, resultDocument())
  exitImmediately(resultExitCode())

proc recordOutcome(index: int; status: string; durationMs: int64;
                   message = "") =
  outcomes.add(TestOutcome(index: index, status: status,
    durationMs: durationMs, message: message))

proc elapsedMs(since: MonoTime): int64 =
  (getMonoTime() - since).inMilliseconds

proc answerAtExit() =
  ## The exit procedure of a protocol run. A test that ended the process is
  ## its last result, as ``fail``.
  if answerWritten:
    return
  if currentTest >= 0:
    recordOutcome(currentTest, "fail", elapsedMs(currentStart),
      "the test ended the process before it finished")
    currentTest = -1
    writeResultsAndExit()
  elif not frameworkReports:
    writeResultsAndExit()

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
  ## the framework's own suite name). Recorded for the earliest listed test
  ## of that suite and name that has no result yet; a test the listing does
  ## not name (its name is not a literal) is not recorded.
  if not frameworkReports:
    return
  currentTest = -1
  for pass in 0 .. 1:
    for n in notedBlockTests.mitems:
      if not n.reported and n.test == test and
          (if pass == 0: n.suite == suite else: n.suite.len == 0):
        n.reported = true
        recordOutcome(n.index, status, durationMs, message)
        return

proc frameworkRunEnded*() =
  ## A framework adapter's report that its run is over: the answer is
  ## written now, and the process ends with the exit code it gives.
  if frameworkReports and answeredRun() and not answerWritten:
    writeResultsAndExit()

proc blockTestWanted*(key: int): bool =
  ## Whether the listed ``tests:`` block test with compile-time key ``key``
  ## is to run: always without ``--run-exact``; with it, when it was
  ## selected.
  let a = testsArgs()
  if a.exact.len == 0:
    return true
  if a.run.len > 0 or key >= blockIndexOfKey.len:
    return false
  let index = blockIndexOfKey[key]
  if index < 0:
    return false
  if selectionResolved:
    return index in selection
  # A build nim-testutils' runner made runs its blocks before the entry can
  # resolve the selection: the test runs when a name given names it.
  for e in a.exact:
    if matches(index, e):
      return true

proc unlistedTestWanted*(): bool =
  ## Whether a ``tests:`` block test whose name the entry cannot know (not a
  ## literal) is to run: only without ``--run-exact``, which selects listed
  ## tests alone.
  testsArgs().exact.len == 0

proc blockTestBegin*(key: int; suite, test: string) =
  ## Called before a listed ``tests:`` block test runs (the call that runs
  ## it, for a framework that runs a test where it is written).
  if not answeredRun() or key >= blockIndexOfKey.len:
    return
  let index = blockIndexOfKey[key]
  installAnswerExit()
  notedBlockTests.add(NotedBlockTest(index: index, suite: suite, test: test))
  # The test that ended the process, if it does (for a framework that runs
  # its tests later, this brackets only the call that schedules it).
  currentTest = index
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
  if not answeredRun() or currentTest < 0:
    return
  if frameworkReports:
    # The adapter reports the result (`frameworkTestEnded`).
    currentTest = -1
    return
  let failed = getProgramResult() != 0
  recordOutcome(currentTest, if failed: "fail" else: "pass",
    elapsedMs(currentStart))
  currentTest = -1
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

proc usage(message: string) {.noreturn.} =
  ## A usage error: nothing ran and no answer is written.
  stderr.writeLine("tests: " & message)
  exitImmediately(usageExitCode)

proc readRunAndSlot(a: TestsArgs) =
  ## The run id and slot of a protocol run: the arguments, else the
  ## environment. The environment variables are then removed, so a program
  ## a test starts does not inherit them.
  runId = a.runId
  if runId.len == 0:
    runId = getEnv(runIdVariable)
  var slotText = a.slot
  if slotText.len == 0:
    slotText = getEnv(slotVariable)
    if slotText.len > 0 and not slotText.isDecimal:
      usage(slotVariable & "=" & slotText & ": a slot is a decimal " &
        "integer from 0")
  if slotText.len > 0:
    try:
      slot = parseInt(slotText)
    except ValueError:
      usage("--slot=" & slotText & ": out of range")
  delEnv(runIdVariable)
  delEnv(slotVariable)

proc resolveSelection(a: TestsArgs) =
  ## Resolves ``--run-exact``: each name must select exactly one test.
  for e in a.exact:
    let found = resolve(e)
    if found.len == 1:
      if found[0] notin selection:
        selection.add(found[0])
      continue
    var msg = "--run-exact=" & e & ": "
    if found.len == 0:
      msg.add("no test is named so (a test is named by its id, #<n>, its " &
        "qualified name or its short name, as --list gives them); the " &
        "tests are:")
      for i in 0 ..< listing.len:
        msg.add("\n  " & listing[i].qualified & " " & testId(i))
    else:
      msg.add("names " & $found.len & " tests; select one by its " &
        "qualified name or its id:")
      for i in found:
        msg.add("\n  " & listing[i].qualified & " " & testId(i))
    usage(msg)
  selectionResolved = true

proc runTests*(): int =
  ## The tests entry (see the module documentation).
  let a = testsArgs()
  if a.problem.len > 0:
    usage(a.problem)
  let protocol = protocolForm()
  if protocol:
    answerPath = a.outPath
    readRunAndSlot(a)
  if a.list:
    var indices: seq[int]
    for i, t in listing:
      if not a.testCasesOnly or (t.key < 0 and t.registered < 0):
        indices.add(i)
    # Every name is checked before any is printed or written, so a tool
    # never reads a partial list as the whole.
    for i in indices:
      let problem = listing[i].nameProblem
      if problem.len > 0:
        stderr.writeLine("tests: " & problem & ", so it cannot be listed; " &
          "rename the test")
        exitImmediately(unlistableNameExitCode)
    if protocol:
      writeAnswer(answerPath, listDocument(indices))
    else:
      for i in indices:
        stdout.writeLine(testId(i) & " " & listing[i].qualified)
    exitImmediately(0)
  if a.exact.len > 0:
    if a.run.len > 0:
      usage("--run-exact cannot be combined with --run: --run-exact " &
        "selects tests by name exactly, --run matches patterns")
    resolveSelection(a)
  if protocol:
    # A result names each test: a program that cannot name one writes
    # nothing (`test/1`).
    for i in 0 ..< listing.len:
      if (a.exact.len == 0 or i in selection) and
          listing[i].nameProblem.len > 0:
        stderr.writeLine("tests: " & listing[i].nameProblem & ", so its " &
          "result cannot name it; rename the test")
        exitImmediately(unlistableNameExitCode)
    installAnswerExit()
  var order: seq[int]
    ## The testCases that run.
  var failed = 0
  proc runTestCase(i: int) =
    let t = listing[i]
    order.add(i)
    currentTest = i
    currentStart = getMonoTime()
    if t.registered >= 0:
      # The framework runs it, reports it to a person as it reports its
      # tests, and measures it.
      let outcome = registeredRun(t.registered)
      currentTest = -1
      if outcome.status == "fail":
        inc failed
      if protocol:
        recordOutcome(i, outcome.status, outcome.durationMs, outcome.message)
      return
    try:
      t.run()
      currentTest = -1
      if protocol:
        recordOutcome(i, "pass", elapsedMs(currentStart))
      stdout.writeLine("[OK] " & displayName(i))
    except CatchableError, Defect:
      currentTest = -1
      inc failed
      if protocol:
        recordOutcome(i, "fail", elapsedMs(currentStart),
          getCurrentExceptionMsg())
      stdout.writeLine("[FAILED] " & displayName(i) & ": " &
        getCurrentExceptionMsg())
  if a.exact.len > 0:
    # The selected tests in the order given. A block test runs when its
    # block runs, and the block runs, once, where the first of its selected
    # tests is named: the framework runs the block's tests in the block's
    # order, so the selected tests of one block run in that order. A block
    # that holds no selected test does not run.
    var blockRan = newSeq[bool](testBlocks.len)
    for i in selection:
      let key = listing[i].key
      if key < 0:
        runTestCase(i)
      else:
        let b = blockOfKey[key]
        if b >= 0 and b < testBlocks.len and not blockRan[b]:
          blockRan[b] = true
          testBlocks[b]()
        # (Under -d:testutils_test_build the blocks ran at start-up.)
  else:
    # The tests of `tests:` blocks first, then the testCases.
    for body in testBlocks:
      body()
    for i, t in listing:
      if t.key >= 0:
        continue
      var wanted = a.run.len == 0
      for r in a.run:
        if globMatch(r, t.name) or globMatch(r, t.qualified):
          wanted = true
      if wanted:
        runTestCase(i)
  if not registeredEnded.isNil:
    registeredEnded()
  if a.run.len > 0 and order.len == 0 and opaqueBlocks == 0:
    usage("no test is named " & a.run.join(", ") & "; the tests are: " &
      (block:
        var names: seq[string]
        for t in listing: names.add(t.qualified)
        names.join(", ")))
  var testCaseCount = 0
  for t in listing:
    if t.key < 0: inc testCaseCount
  if testCaseCount > 0:
    stdout.writeLine($(order.len - failed) & " of " & $order.len &
      " tests passed")
  if protocol:
    if frameworkReports:
      # The framework reports from an exit procedure (unittest2's run ends
      # there), and the answer is written when it does
      # (`frameworkRunEnded`). End the process here, through `quit`: a
      # return from `main` would destroy the module globals that hold the
      # results before the exit procedures run.
      quit(resultExitCode())
    answerWritten = true
    writeAnswer(answerPath, resultDocument())
    # The exit code is the document's. Exit procedures still run, after the
    # answer is written.
    quit(resultExitCode())
  if failed > 0: 1 else: 0

when testsMode == 2:
  entryPoint "tests", doc = "run the program's tests", protocol = "test/1",
             args = "[--list] [--list-test-cases] [--run=<pattern>]... " &
               "[--run-exact=<test>]... [<test framework options>]":
    result = runTests()
elif testsMode == 1:
  # A build nim-testutils' runner made answers no protocol (see above).
  entryPoint "tests", doc = "run the program's tests",
             args = "[--list] [--list-test-cases] [--run=<pattern>]... " &
               "[--run-exact=<test>]... [<test framework options>]":
    result = runTests()
when testsMode != 0 and testSelected.len > 0:
  # Only the end of the compilation (`main:`) knows that no module
  # declared the test.
  static:
    expectEntryNote("tests", selectedTestMark, "entrypoints/tests: " &
      "-d:entrypointsTest=" & testSelected & ": no testCase is named " &
      testSelected.escape & ". The define names one testCase by its short " &
      "or qualified name; a test of a tests: block cannot be built alone, " &
      "because its framework runs the whole block")

# ---------------------------------------------------------------------------
# Naming tests at compile time.
# ---------------------------------------------------------------------------

proc slashed(path: string): string {.compileTime.} =
  path.replace('\\', '/')

proc firstQuoted(line: string): string {.compileTime.} =
  ## The text of the first ``"..."`` in ``line``, or "".
  let start = line.find('"')
  if start >= 0:
    let stop = line.find('"', start + 1)
    if stop > start:
      return line[start + 1 ..< stop]

type PackageInfo = object
  name, root, srcDir: string

proc packageAt(dir: string): PackageInfo {.compileTime.} =
  ## The package whose root is ``dir``, or an empty name: a ``.nimble``
  ## file there (the first by name), else a ``repro.nim`` with a
  ## ``package <name>:`` line.
  var nimbles: seq[string]
  for kind, path in walkDir(dir):
    if kind in {pcFile, pcLinkToFile} and path.endsWith(".nimble"):
      nimbles.add(path)
  if nimbles.len > 0:
    var first = nimbles[0]
    for n in nimbles:
      if n < first: first = n
    result = PackageInfo(name: first.extractFilename[0 ..< ^".nimble".len],
      root: dir)
    for line in staticRead(first).splitLines():
      let code = line.strip()
      if code.startsWith("srcDir") and '=' in code:
        result.srcDir = firstQuoted(code).strip(chars = {'/', '.'})
    return
  let repro = dir / "repro.nim"
  if fileExists(repro):
    for line in staticRead(repro).splitLines():
      let code = line.strip()
      if code.startsWith("package ") and code.endsWith(":"):
        let name = code["package ".len ..< ^1].strip()
        if name.len > 0:
          return PackageInfo(name: name, root: dir)

var qualifierCache {.compileTime.}: seq[tuple[file, qualifier: string]]

proc testQualifier*(file: string): string {.compileTime.} =
  ## ``<package>::<module>`` for a test declared in the source file
  ## ``file`` (an absolute path), as "Naming a test" in the module
  ## documentation describes.
  for c in qualifierCache:
    if c.file == file:
      return c.qualifier
  var pkg: PackageInfo
  var dir = file.parentDir
  while dir.len > 0:
    pkg = packageAt(dir)
    if pkg.name.len > 0:
      break
    let parent = dir.parentDir
    if parent == dir or parent.len == 0:
      break
    dir = parent
  var module = file.slashed
  if module.endsWith(".nim"):
    module.setLen(module.len - ".nim".len)
  if pkg.name.len == 0:
    # No package holds the module: the program's own name, and the
    # module's path below the program's directory.
    pkg = PackageInfo(name: querySetting(SingleValueSetting.projectName),
      root: querySetting(SingleValueSetting.projectPath))
  let root = pkg.root.slashed & "/"
  if module.startsWith(root):
    module = module[root.len .. ^1]
    if pkg.srcDir.len > 0 and module.startsWith(pkg.srcDir & "/"):
      module = module[pkg.srcDir.len + 1 .. ^1]
  else:
    module = module.extractFilename
  result = pkg.name & "::" & module
  qualifierCache.add((file, result))

template registerTestCase*(name: string; run: proc () {.closure.}) =
  ## Registers a test that passes when ``run`` returns and fails when it
  ## raises; a program calls it for tests it builds at run time (from data,
  ## in a loop). The test's qualified name is ``<package>::<module>::<name>``
  ## for the module that calls it.
  const qualifierOfCaller = testQualifier(instantiationInfo(-1,
    fullPaths = true).filename)
  let testName = name
  addTestCase(testName, qualifierOfCaller & "::" & testName, run)

# ---------------------------------------------------------------------------
# Declaring tests.
# ---------------------------------------------------------------------------

proc fileOf(n: NimNode): string {.compileTime.} =
  n.lineInfoObj.filename

macro testCase*(name: static string; body: untyped): untyped =
  ## A test: passes when ``body`` returns, fails when it raises. ``name``
  ## must be non-empty and fit on one line (no ``\n`` or ``\r``), in every
  ## build, so that it can be listed. In a build without the tests entry, or
  ## a ``-d:entrypointsTest=<other name>`` build, it leaves no code.
  if name.len == 0:
    error("testCase: a test name is not empty")
  if not name.isOneLine:
    error("testCase " & name.escape & ": a test name must fit on one line " &
      "(no line break), because a listing gives one name per line")
  result = newEmptyNode()
  when testsMode != 0:
    let qualified = testQualifier(fileOf(body)) & "::" & name
    if testSelected.len > 0:
      if name != testSelected and qualified != testSelected:
        # A binary for another test: this one's body is neither
        # type-checked nor compiled, and its name is not in the binary, so
        # an edit of it leaves that binary unchanged.
        return
      addEntryMark("tests", selectedTestMark)
    addEntryNote("tests", qualified)
    result = newCall(bindSym"addTestCase", newLit(name), newLit(qualified),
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

proc isListed(n: NimNode): bool {.compileTime.} =
  ## Whether the listing names the test call ``n``: only a call written
  ## ``test`` with a literal name.
  n.isTestCall and n[0].kind == nnkIdent and
    n[1].kind in {nnkStrLit..nnkTripleStrLit}

proc qualifiedOf(n: NimNode; suite: string): string {.compileTime.} =
  ## The qualified name of the listed test call ``n`` inside ``suite``.
  result = testQualifier(fileOf(n)) & "::"
  if suite.len > 0:
    result.add(suite & "::")
  result.add(n[1].strVal)

proc isSuiteCall(n: NimNode): bool {.compileTime.} =
  n.kind in {nnkCall, nnkCommand} and n.len >= 2 and
    n[0].kind == nnkIdent and n[0].eqIdent("suite") and
    n[1].kind in {nnkStrLit..nnkTripleStrLit}

var blockTestKeys {.compileTime.} = 0
  ## The next key of a listed ``tests:`` block test, across the program.

proc collectNotes(n: NimNode; suite: string) {.compileTime.} =
  ## Adds to the entry's notes the tests a block's body writes literally
  ## and unconditionally (not under ``when``, ``if`` or ``case``).
  if n.isSuiteCall:
    for i in 2 ..< n.len:
      collectNotes(n[i], n[1].strVal)
    return
  if n.isTestCall:
    if n.isListed:
      addEntryNote("tests", qualifiedOf(n, suite))
    return
  if n.kind in {nnkWhenStmt, nnkIfStmt, nnkCaseStmt}:
    return
  for c in n:
    collectNotes(c, suite)

proc expandBlock(n: NimNode; suite: string;
                 announce: var NimNode): NimNode {.compileTime.} =
  ## One walk over a block's body. Returns the body with every test call
  ## guarded for ``--run-exact``, and adds to ``announce`` the code that
  ## records the block's tests for the listing when the module starts. A
  ## listed call gets the next key: it runs when it was selected
  ## (``blockTestWanted``) and is bracketed by ``blockTestBegin`` /
  ## ``blockTestEnd`` for the answer file; any other test call (a name that
  ## is not a literal, a qualified ``unittest2.test``) runs only without
  ## ``--run-exact`` (``unlistedTestWanted``). A ``when`` statement is kept
  ## in the announcing code with its conditions, so the compiler decides
  ## which of its tests exist in this build; the walk goes under ``if`` and
  ## ``case`` too, so that no test escapes the guard.
  if n.isTestCall:
    if n.isListed:
      let key = blockTestKeys
      inc blockTestKeys
      let qualified = qualifiedOf(n, suite)
      announce.add(newCall(bindSym"announceBlockTest", newLit(key),
        newLit(n[1].strVal), newLit(qualified)))
      return newTree(nnkIfStmt, newTree(nnkElifBranch,
        newCall(bindSym"blockTestWanted", newLit(key)), newStmtList(
          newCall(bindSym"blockTestBegin", newLit(key), newLit(suite),
            newLit(n[1].strVal)),
          n,
          newCall(bindSym"blockTestEnd"))))
    return newTree(nnkIfStmt, newTree(nnkElifBranch,
      newCall(bindSym"unlistedTestWanted"), n))
  if n.isSuiteCall:
    result = n.copyNimNode()
    result.add(n[0], n[1])
    for i in 2 ..< n.len:
      result.add(expandBlock(n[i], n[1].strVal, announce))
    return
  if n.kind == nnkWhenStmt:
    var w = newTree(nnkWhenStmt)
    result = n.copyNimNode()
    for branch in n:
      var b = branch.copyNimNode()
      var g = branch.copyNimNode()
      for i in 0 ..< branch.len - 1:
        b.add(branch[i].copyNimTree)
        g.add(branch[i])
      var inner = newStmtList()
      g.add(expandBlock(branch[^1], suite, inner))
      b.add(inner)
      w.add(b)
      result.add(g)
    announce.add(w)
    return
  if n.len == 0:
    return n
  result = n.copyNimNode()
  for c in n:
    result.add(expandBlock(c, suite, announce))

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
    collectNotes(body, "")
    var announce = newStmtList(newCall(bindSym"announceBlock"))
    let guarded = expandBlock(body, "", announce)
    when testsMode == 1:
      result = newStmtList(announce, prelude, guarded)
    else:
      # A procedure the entry runs when it runs tests, after it has read
      # and checked its arguments and resolved the selection. Its tests run
      # where they are declared, so it tells the Nim fork's `std/unittest`
      # so (`unittestRunsWhereDeclared`): that refuses a test in a loop, or
      # in a `block` at module level, only where it would register the
      # test to run later.
      let p = genSym(nskProc, "testsBlock")
      let marker = newTree(nnkConstSection, newTree(nnkConstDef,
        newTree(nnkPragmaExpr, ident"unittestRunsWhereDeclared",
          newTree(nnkPragma, ident"used")),
        newEmptyNode(), newLit(true)))
      result = newStmtList(announce,
        newProc(name = p, body = newStmtList(marker, prelude, guarded)),
        newCall(bindSym"registerTestBlock", p))

macro tests*(body: untyped): untyped =
  ## A block of a framework's tests; see the module documentation.
  testBlockCode(body, body)
