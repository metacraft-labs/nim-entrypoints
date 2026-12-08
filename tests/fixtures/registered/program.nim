## The program test_cs_m14_r12_registered_tests builds: a `testCase`, tests
## of `std/unittest` at module level (in a suite whose body declares a
## variable its tests read, and outside a suite) and in a `tests:` block,
## and module code between them. Each test prints a `marker: ` line no other
## test prints, the module code `init: ` lines and the suite's own code a
## `suite: ` line, so a run shows what ran, in what order, and how often (in
## a fork test-only build the suite's code runs once to list its tests and
## once for each of them that runs).
##
## With the metacraft-labs Nim fork's `std/unittest` in a test-only build
## (`-d:entrypoint=tests`), the module-level tests are registered, and the
## tests entry takes, lists and runs them; with any other `std/unittest`
## they run where they are declared. Under `-d:fixtureSuiteAfterMain` a
## `suite` follows `main:`, which stops the compile of a fork test-only
## build: `main:` takes the registered tests, so it would never run. Under
## `-d:fixtureLoopInBlock` the `tests:` block also declares tests in a loop,
## outside a suite, which a fork test-only build accepts there: the block's
## tests run where they are declared.
import entrypoints
import entrypoints/tests
import std/unittest

echo "init: top"

testCase "case one":
  echo "marker: case one"

suite "math":
  echo "suite: math"
  let factors = @[2, 3]

  test "add":
    echo "marker: math::add"
    check factors[0] + factors[1] == 5

  test "fails":
    echo "marker: math::fails"
    check factors[0] * factors[1] == 7

  test "skips":
    echo "marker: math::skips"
    when compiles(skip("not here")):
      skip("not here")
    else:
      skip()    # a std/unittest whose skip takes no reason

test "outside":
  echo "marker: outside"
  check true

tests:
  suite "blk":
    test "in block":
      echo "marker: blk::in block"
      check true
  when defined(fixtureLoopInBlock):
    for i in 0 .. 1:
      test "loop " & $i:
        echo "marker: loop ", i
        check true

echo "init: end"

main:
  echo "main"

when defined(fixtureSuiteAfterMain):
  suite "late":
    test "never":
      discard
