## The program test_cs_m13_entry_selection builds in many ways: a clispec
## command line with the run-time entry selector declared as an internal
## parameter, a `main:`, the self-description entries, test entries and a fuzz
## target. Each entry prints a marker string that exists in no other entry, so
## the test can tell which code a binary holds.
import std/os
import clispec
import entrypoints
import entrypoints/[clispec, tests, fuzz, describe]

cliProgramWithEntryPoint(Fx, "fx"):
  help "A fixture program"
  configSchema "fx.config.v1"
  boolFlag verbose is bool, help = "Talk more"
  flag jobs is int, default = 4, key = "build.jobs", help = "Parallel jobs"
  flag mode is string, default = "fast", values = ["fast", "slow"],
    key = "build.mode", help = "How to build"
  flag tags is seq[string], key = "tags", help = "Tags to apply"
  subcmd "run", help = "Run something":
    pos what is string, required = false, help = "What to run"
  call(help = "Run with the defaults"):
    pos target is string, required = false, help = "What to run"

describeProgram(Fx)

testCase "passes":
  echo "TESTMARKER passes"

testCase "also-passes":
  echo "TESTMARKER also-passes"

testCase "fails-when-asked":
  if getEnv("FX_FAIL") == "1":
    raise newException(ValueError, "TESTMARKER failing on request")

tests:
  echo "TESTMARKER block ran"

fuzzTarget "len", doc = "fuzz the input length":
  echo "FUZZMARKER input of ", payload.len, " bytes"
  doAssert payload.len < 4, "FUZZMARKER input too long"

entryPoint "compile-only", doc = "an entry built into a binary of its own":
  echo "COMPILEONLYMARKER"

main:
  try:
    let conf = Fx.load(entryArgs())
    echo "MAINMARKER verbose=", conf.verbose, " selector=[", conf.entrypoint,
      "]"
  except CliHelpRequest as e:
    Fx.printHelp(e)
  except CliUsageError as e:
    Fx.printError(e)
    quit(e.exitCode)
