## nim-testutils' ``testutils/moduletests`` (``tests:`` and ``programMain:``),
## over nim-entrypoints.
##
## Put this repository's ``compat`` directory ahead of nim-testutils on the
## Nim path and a project's sources need no change. Nim searches the ``--path``
## directories last-given first, so on the command line ``compat`` comes
## after nim-testutils (in a ``config.nims``, a ``switch("path", ...)`` after
## the ``include "nimble.paths"`` line):
##
## .. code-block:: sh
##   nim c --path:<nim-testutils> --path:<nim-entrypoints>/compat prog.nim
##
## * ``tests: body`` is the ``tests`` entry's block (``entrypoints/tests``)
##   with unittest2 imported for it, as nim-testutils does. A build with
##   ``-d:testutils_test_build`` (what nim-testutils' runner passes) is read as
##   ``-d:entrypoint=tests``: the body runs when the program starts and the
##   program's ``main`` is not in the binary. A build with neither holds
##   ``main`` alone, and the body leaves no code, as with nim-testutils.
## * ``programMain: body`` defines ``proc main`` and registers it as the
##   program's ``main:`` entry; it is called when the module is the main module
##   and the binary holds ``main``.
##
## What nim-entrypoints adds: a build that names the tests entry
## (``-d:entrypoint=tests``, or ``-d:entrypoint=main,tests`` with the program)
## lists its tests, runs them by exact name and answers the protocol
## ``test/2`` (``--exec-protocol=test/2 --out=<path> ...``) through the entry,
## and in the second case runs them when the program is started with
## ``--entrypoint=tests``. unittest2's own option and filter arguments, and
## ``--run=<name>``, are handed on to it. For the answer file, unittest2
## reports each test's status, duration and failure through an output
## formatter this module adds. ``--run-exact=<test>`` is not handed on:
## unittest2's filters are patterns, so the entry guards the block's ``test``
## calls itself (``entrypoints/tests``). Import this module (or
## ``entrypoints``) before ``unittest2``, so that the selector or the
## protocol arguments are not read by unittest2 as test filters. When the
## order is the other way round, a run with no filter would skip every test
## and pass; the first ``tests:`` block notices (it runs a probe test) and
## the process stops with an error that says how to fix the order.

{.used.}
{.define: unittest2DisableParamFiltering.}

import std/[macros, strutils, times]
# After the define above, so unittest2 is compiled with it. (A module that
# imports unittest2 before this one gets it without; see `probeFailed`.)
import unittest2
from ../../src/entrypoints import entryMain, multiEntry, usageExitCode,
  entryProtocol, exitImmediately
import ../../src/entrypoints/tests as entrypointsTests

var unittestPrepared = false

proc takeFirstPrepare*(): bool =
  ## True once: the first ``tests:`` block hands the arguments to unittest2.
  result = not unittestPrepared
  unittestPrepared = true

proc probeWanted*(): bool =
  ## Whether a probe of unittest2's argument filtering is called for: the
  ## tests run, an argument that is not unittest2's was given (the selector,
  ## or the protocol arguments), and no filter was given, so that unittest2
  ## reading the arguments itself would silently skip every test.
  result = testsSelected() and not listingOnly() and
    (multiEntry or entryProtocol().len > 0)
  if result:
    for a in frameworkArgs():
      if not a.startsWith("-"):
        return false

proc probeFailed*() {.noreturn.} =
  stderr.writeLine("tests: unittest2 skipped a test that nothing filters " &
    "out: it was imported before this module and took the selector or " &
    "protocol arguments for a test filter. Import testutils/moduletests (or " &
    "entrypoints) before unittest2, or build with " &
    "-d:unittest2DisableParamFiltering")
  # Not `quit`: a usage error writes no answer, and the exit procedures
  # would write one (and print a summary of tests that did not run).
  exitImmediately(usageExitCode)

type AnswerFormatter = ref object of OutputFormatter
  ## Reports unittest2's results to the tests entry, for the answer file of
  ## ``test/2``: each test's status, duration and failure, and the end of
  ## unittest2's run, which may come from an exit procedure.
  failure: seq[string]

method testStarted*(f: AnswerFormatter; testName: string) {.gcsafe.} =
  f.failure = @[]

method failureOccurred*(f: AnswerFormatter; checkpoints: seq[string];
                        stackTrace: string) {.gcsafe.} =
  for c in checkpoints:
    f.failure.add(c)
  if stackTrace.len > 0:
    f.failure.add(stackTrace)

method testEnded*(f: AnswerFormatter; testResult: TestResult) {.gcsafe.} =
  let status =
    case testResult.status
    of TestStatus.OK: "pass"
    of TestStatus.FAILED: "fail"
    of TestStatus.SKIPPED: "skip"
  {.cast(gcsafe).}:
    try:
      frameworkTestEnded(testResult.suiteName, testResult.testName, status,
        testResult.duration.inMilliseconds, f.failure.join("\n").strip())
    except Exception:
      discard
  f.failure = @[]

method testRunEnded*(f: AnswerFormatter) {.gcsafe.} =
  {.cast(gcsafe).}:
    try:
      frameworkRunEnded()
    except Exception:
      discard

proc reportToEntry*() =
  ## When the tests' results go to an answer file, has unittest2 report
  ## them to the entry.
  if answeredRun():
    reportTestsThroughFramework()
    unittest2.addOutputFormatter(AnswerFormatter())

macro tests*(body: untyped): untyped =
  ## A block of unittest2 tests; see the module documentation.
  let importer = quote do:
    when not declared(unittest2):
      import unittest2
  let ran = genSym(nskVar, "ran")
  let first = bindSym"takeFirstPrepare"
  let wanted = bindSym"probeWanted"
  let failed = bindSym"probeFailed"
  let args = bindSym"frameworkArgs"
  let report = bindSym"reportToEntry"
  # The probe runs, silently, a test that no sensible filter excludes. It
  # only runs where unittest2 runs its tests as it meets them (the default).
  let probe =
    when defined(unittest2Compat) or defined(unittest2NoCollect) or
        defined(unittest2ListTests) or defined(unittest2PreviewIsolate):
      newEmptyNode()
    else:
      quote do:
        if `wanted`():
          var `ran` = false
          unittest2.suite "entrypoints probe":
            unittest2.test "probe":
              `ran` = true
          if not `ran`:
            `failed`()
  let prepare = quote do:
    if `first`():
      unittest2.resetOutputFormatters()
      `probe`
      unittest2.parseParameters(`args`())
      `report`()
  # The set-up is the block's prelude: its probe is a test, and it must run
  # under ``--run-exact`` too, where the block's own tests are guarded.
  let code = testBlockCode(body, body, prepare)
  result = newStmtList(importer, code)

template programMain*(body: untyped) =
  ## The program's entry as ``proc main``; see the module documentation.
  proc main {.raises: [CatchableError].} =
    body

  when isMainModule:
    entryMain(main)
