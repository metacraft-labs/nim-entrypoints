## A stand-in for a test framework whose tests entry cannot share an
## executable with any other entry point: the shape of a framework that
## owns a test-only program's arguments and answers `test/1` by itself.
## test_combining builds programs with it; nim-entrypoints'
## tests cannot depend on a real such framework (a compiler's standard
## library), so this module declares through the same registry call one
## would make, and nothing else of a framework is needed for the check.
##
## Its `suite` declares the entry `tests`, not combinable, in
## nim-exec-protocols' registry, at every expansion and with one `by`
## (a repeat changes nothing), then adds `test/1` to the program's ids and
## writes the program's note when no library owns it and none is written.
## The suite's body runs where it stands.
import std/macros
import exec_protocols/registry

const soleTestsBy* = "sole_tests' suite (sole_tests)"
  ## The `by` of every declaration this module makes.

macro declareSoleTests(at: untyped): untyped =
  addProgramEntry("tests", soleTestsBy, false, at)
  addProgramProtocol("test/1", soleTestsBy, at)
  if programNoteOwner() == "" and not noteWritten():
    result = programNote(soleTestsBy, programProtocols(), at)
  else:
    result = newStmtList()

template suite*(name: string; body: untyped) =
  declareSoleTests(name)
  body
