## The program test_cs_m14_r12_answer_file builds as a test-only binary
## (`-d:entrypoint=tests`) and as a binary that also holds `main`
## (`-d:entrypoint=main,tests`): `testCase`s that pass, fail and take time,
## tests built at run time, a `tests:` block of `std/unittest` tests (one
## passes, one fails), a `main:` that prints its arguments, and an entry of
## its own that writes a machine answer (`out = true`). Each test prints a
## marker no other test prints.
import std/[os, unittest]
import entrypoints
import entrypoints/tests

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

# A literal that looks like a suffixed name, then a name built at run time
# three times: the generated tests are listed `gen`, `gen#3` and `gen#4`
# (`gen#2` is taken).
testCase "gen#2":
  echo "ANSWERMARKER literal gen#2"

proc generated(n: int): proc () {.closure.} =
  ## A test body for the `n`th generated test (a closure over its own `n`;
  ## a module-level loop variable would be one global shared by all).
  result = proc () = echo "ANSWERMARKER generated ", n

for i in 1 .. 3:
  registerTestCase("g" & "en", generated(i))

tests:
  disableParamFiltering()
  suite "blk":
    test "ok":
      echo "ANSWERMARKER blk ok"
      check 1 + 1 == 2
    test "bad":
      echo "ANSWERMARKER blk bad"
      check 1 + 1 == 3

entryPoint "report", doc = "write a report", out = true:
  # An entry of the program's own that writes a machine answer: with
  # `--out=<path>` to that file, else to standard output.
  let doc = "{\"schema\":\"report/1\",\"args\":" & $entryArgs().len & "}"
  if answerRequested():
    writeAnswer(answerPath(), doc)
  else:
    echo doc

main:
  echo "ANSWERMARKER main args=", entryArgs()
