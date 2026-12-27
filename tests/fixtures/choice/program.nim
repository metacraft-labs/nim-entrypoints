## The program test_cs_m14_r12_entry_choice builds with different entry
## lists: a test, a fuzz target, an entry of its own, a second entry of its
## own, and `main`. Each prints a marker no other entry prints, so the test
## can tell which code a binary holds.
import entrypoints
import entrypoints/[tests, fuzz]

testCase "t1":
  echo "CHOICEMARKER test"

fuzzTarget "len":
  echo "CHOICEMARKER fuzz ", payload.len

entryPoint "tool", doc = "an entry of the program's own":
  echo "CHOICEMARKER tool ", entryArgs()

entryPoint "solo", doc = "another entry of the program's own":
  echo "CHOICEMARKER solo"

main:
  echo "CHOICEMARKER main ", entryArgs()
