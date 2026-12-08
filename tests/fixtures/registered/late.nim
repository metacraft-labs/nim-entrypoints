## The program test_cs_m14_r12_registered_tests builds to show that a
## program has one answerer when `entrypoints` is imported after its last
## `std/unittest` test: with the metacraft-labs Nim fork's `std/unittest` in
## a test-only build, `std/unittest` writes the program's note (listing
## `test/1`) and registers the test, and the tests entry still takes and
## runs it.
import std/unittest

suite "late":
  test "one":
    echo "marker: late::one"
    check true

import entrypoints
import entrypoints/tests

main:
  echo "main"
