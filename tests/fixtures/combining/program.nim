## The program test_combining builds with different entry
## lists: a test, a fuzz target, an entry of its own that cannot be
## combined (`solo`), and `main`. At the end of the compile it prints the
## entry points declared in nim-exec-protocols' registry, one per line
## (`ENTRY <name> combinable=<bool> by=<by>`), so the test reads what the
## program declared from the compiler's output.
import entrypoints
import entrypoints/[tests, fuzz]
import exec_protocols/registry

testCase "t1":
  echo "COMBINEMARKER test"

fuzzTarget "len":
  echo "COMBINEMARKER fuzz ", payload.len

entryPoint "solo", doc = "an entry that needs a binary of its own",
           combinable = false:
  echo "COMBINEMARKER solo"

main:
  echo "COMBINEMARKER main"

static:
  for e in programEntries():
    echo "ENTRY ", e.name, " combinable=", e.combinable, " by=", e.by
