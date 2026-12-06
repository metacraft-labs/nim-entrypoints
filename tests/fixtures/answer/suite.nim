## The program test_cs_m14_r12_test_protocol builds as a test-only binary
## (`-d:entrypoint=tests`) and as a binary that also holds `main`
## (`-d:entrypoint=main,tests`): `testCase`s that pass, fail and take time,
## one that prints the run id and slot it was given and the environment it
## sees, tests built at run time, a `tests:` block of `std/unittest` tests
## (one passes, one fails) and a `main:` that prints its arguments. Each test
## prints a marker no other test prints.
##
## `entrypoints` is imported before `std/unittest`, which, in the
## metacraft-labs Nim fork, writes the program's note itself in a test-only
## build and answers `test/1` at start-up; nim-entrypoints' claim after it
## would stop the compile.
import entrypoints
import entrypoints/tests
import std/[os, unittest]

testCase "passes":
  echo "ANSWERMARKER passes"

testCase "fails":
  echo "ANSWERMARKER fails"
  raise newException(ValueError, "ANSWERMARKER expected failure")

testCase "sleeps":
  sleep(120)
  echo "ANSWERMARKER sleeps"

testCase "a*b":
  echo "ANSWERMARKER star"

testCase "ids":
  # What a test sees of the runner's run id and slot: the accessors, and
  # the environment a program it starts would inherit.
  echo "ANSWERMARKER ids run=", testRunId(), " slot=", testSlot(),
    " env=", getEnv("EXEC_PROTOCOL_RUN_ID"), "/", getEnv("EXEC_PROTOCOL_SLOT")

proc generated(n: int): proc () {.closure.} =
  ## A test body for the `n`th generated test (a closure over its own `n`;
  ## a module-level loop variable would be one global shared by all).
  result = proc () = echo "ANSWERMARKER generated ", n

for i in 1 .. 2:
  registerTestCase("gen" & $i, generated(i))

tests:
  disableParamFiltering()
  suite "blk":
    test "ok":
      echo "ANSWERMARKER blk ok"
      check 1 + 1 == 2
    test "bad":
      echo "ANSWERMARKER blk bad"
      check 1 + 1 == 3

main:
  echo "ANSWERMARKER main args=", entryArgs()
