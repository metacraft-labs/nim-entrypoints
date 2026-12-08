## entrypoints/unittest_registered: the tests entry takes, lists and runs the
## tests that the metacraft-labs Nim fork's ``std/unittest`` registers in a
## test-only build (``-d:entrypoint=tests``), where its ``suite`` and
## ``test`` register their tests instead of running them where they are
## declared, and the component that owns the program's arguments runs them
## on request.
##
## A program does not import this module: ``main:`` imports it, and calls
## ``entrypointsTakeUnittestTests`` before anything reads the arguments,
## only when that ``std/unittest`` says at compile time that the program
## declares such tests (see ``entrypoints/tests``, "Tests a framework
## registers"). With any other ``std/unittest`` it is not compiled.

import std/unittest
import ./tests

when not declared(unittestTakeTests) or not declared(unittestRunTest) or
    not declared(unittestEndTests):
  {.error: "entrypoints/unittest_registered: this std/unittest declares " &
    "deferred tests but has no unittestTakeTests, unittestRunTest or " &
    "unittestEndTests; it is not the one this module was written for".}

const takenBy = "entrypoints/unittest_registered"
  ## How the tests entry names itself when it takes the tests.

proc registeredOutcome(o: RegisteredTestOutcome): RegisteredOutcome =
  RegisteredOutcome(
    status: (case o.status
             of TestStatus.OK: "pass"
             of TestStatus.SKIPPED: "skip"
             of TestStatus.FAILED: "fail"),
    durationMs: o.durationMs, message: o.message)

proc entrypointsTakeUnittestTests*() =
  ## Takes ``std/unittest``'s registered tests, so that ``std/unittest``
  ## answers nothing by itself, and adds them to the tests entry's listing,
  ## after its other tests, in ``std/unittest``'s listing order (taking
  ## them lists them). In a build for one ``testCase``
  ## (``-d:entrypointsTest=<name>``) they are taken and left out: that
  ## binary holds one test.
  let taken = unittestTakeTests(takenBy)
  when testsMode == 2 and testSelected.len == 0:
    var tests: seq[tuple[name, qualified: string]]
    for t in taken:
      tests.add((t.name, t.qualified))
    addRegisteredTests(tests,
      proc (index: int): RegisteredOutcome =
        registeredOutcome(unittestRunTest(index)),
      proc () = unittestEndTests())
  else:
    discard taken
