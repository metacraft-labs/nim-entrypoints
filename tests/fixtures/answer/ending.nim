## Tests that end the process, for test_cs_m14_r12_test_protocol: one
## through `quit(0)`, after which exit procedures run, and one through
## `_exit(0)` (`exitImmediately`), after which nothing runs. Both exit 0;
## neither may read as a pass.
import entrypoints
import entrypoints/tests

testCase "quits":
  echo "ENDINGMARKER quits"
  quit(0)

testCase "vanishes":
  echo "ENDINGMARKER vanishes"
  exitImmediately(0)

testCase "passes":
  echo "ENDINGMARKER passes"

main:
  echo "ENDINGMARKER main"
