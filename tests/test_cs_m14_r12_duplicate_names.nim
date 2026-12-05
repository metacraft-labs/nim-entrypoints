## test_cs_m14_r12_duplicate_names: two tests with the same listed name stop
## the compile; a name known only at run time that repeats gets a numeric
## suffix.
##
## The programs are written by the test into the scratch directory and
## compiled with the real Nim, as a binary that holds `main` and the tests
## (`-d:entrypoint=main,tests`), unless a case says otherwise.
##
## Checked:
##
## * Two `testCase`s with one literal name stop the compile; the message
##   names both places (file and line). The same for a `testCase` and a
##   `tests:` block test with that listed name (`suite::test`), for two block
##   tests, and for two modules of one program.
## * A block test under a `when` branch that is not compiled is not counted;
##   under the branch that is, it is.
## * Controls: the same programs with the names made distinct compile, and
##   so does a `suite "s"` test `t` beside a top-level test `s::t`-free name
##   `t` (the listed names differ).
## * A name registered at run time (`registerTestCase`) that repeats is
##   listed `<name>#2`, `#3`, ..., skipping a suffixed name a literal already
##   holds; `--run-exact=<name>#<n>` runs that one, and the suffixes follow
##   registration order.
##
## Nothing is mocked: the compiler is the one running this test.

import std/[os, strutils, unittest]

import harness

proc program(name, text: string): string =
  ## Writes `text` as `<scratch>/dup_src/<name>.nim`.
  let dir = scratchRoot / "dup_src"
  createDir(dir)
  result = dir / (name & ".nim")
  writeFile(result, text)

proc compile(source, name: string;
             flags = @["-d:entrypoint=main,tests"]): RunResult =
  result = compileProgram(source, name, flags, [repoDir / "src"])
  checkpoint(source & " -> " & $result.code & "\n" & result.output &
    result.errors)

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc places(message: string): seq[string] =
  ## The files of the two places the duplicate-name error names
  ## ("declared at <file>(<line>) and at <file>(<line>)").
  let start = message.find("declared at ")
  if start < 0:
    return
  let stop = message.find(". A listed name", start)
  for part in message[start + "declared at ".len ..< stop].split(" and at "):
    result.add(part[0 ..< part.find('(')].extractFilename)

const header = "import std/unittest\nimport entrypoints\nimport entrypoints/tests\n"

suite "test_cs_m14_r12_duplicate_names":

  test "two testCases with one literal name stop the compile":
    let src = program("two_cases", header & """
testCase "same":
  discard
testCase "other":
  discard
testCase "same":
  echo "second"
main:
  discard
""")
    let r = compile(src, "dup_two_cases")
    check r.code != 0
    let message = r.output & r.errors
    check "two tests are named \"same\"" in message
    check places(message) == @["two_cases.nim", "two_cases.nim"]
    check not fileExists(binaryOf("dup_two_cases"))
    # also in a test-only build
    check compile(src, "dup_two_cases_t", @["-d:entrypoint=tests"]).code != 0
    # the control: distinct names compile
    let ok = program("two_cases_ok", header & """
testCase "same":
  discard
testCase "other":
  discard
testCase "same 2":
  echo "second"
main:
  discard
""")
    check compile(ok, "dup_two_cases_ok").code == 0

  test "a testCase and a block test, and two block tests, collide by listed name":
    let mixed = program("mixed", header & """
testCase "s::t":
  discard
tests:
  disableParamFiltering()
  suite "s":
    test "t":
      check true
main:
  discard
""")
    var r = compile(mixed, "dup_mixed")
    check r.code != 0
    check "two tests are named \"s::t\"" in r.output & r.errors
    let blocks = program("blocks", header & """
tests:
  disableParamFiltering()
  test "loose":
    check true
tests:
  test "loose":
    check true
main:
  discard
""")
    r = compile(blocks, "dup_blocks")
    check r.code != 0
    check "two tests are named \"loose\"" in r.output & r.errors
    check places(r.output & r.errors) == @["blocks.nim", "blocks.nim"]
    check "blocks.nim(6) and at " in r.output & r.errors
    check "blocks.nim(9). A listed name" in r.output & r.errors
    # the control: a suite's test and a top-level test of the same short
    # name are different listed names
    let apart = program("apart", header & """
testCase "t":
  discard
tests:
  disableParamFiltering()
  suite "s":
    test "t":
      check true
main:
  discard
""")
    r = compile(apart, "dup_apart")
    check r.code == 0
    let listing = run(binaryOf("dup_apart"), "--entrypoint=tests", "--list")
    check listing.output == "t\ns::t\n"

  test "two modules of one program collide":
    discard program("dup_lib", header & """
testCase "shared name":
  discard
""")
    let main = program("dup_main", "import dup_lib\n" & header & """
testCase "shared name":
  discard
main:
  discard
""")
    let r = compile(main, "dup_modules")
    check r.code != 0
    let message = r.output & r.errors
    check places(message) == @["dup_lib.nim", "dup_main.nim"]

  test "a test under a when branch counts only when the branch is compiled":
    let src = program("when_branch", header & """
testCase "w":
  discard
tests:
  disableParamFiltering()
  when defined(fixtureDup):
    test "w":
      check true
  else:
    test "v":
      check true
main:
  discard
""")
    let off = compile(src, "dup_when_off")
    check off.code == 0
    check run(binaryOf("dup_when_off"), "--entrypoint=tests",
      "--list").output == "w\nv\n"
    let on = compile(src, "dup_when_on",
      @["-d:entrypoint=main,tests", "-d:fixtureDup"])
    check on.code != 0
    check "two tests are named \"w\"" in on.output & on.errors

  test "a repeated name known only at run time gets a numeric suffix":
    let src = program("generated", header & """
testCase "gen#2":
  echo "GENMARKER literal"
proc body(n: int): proc () {.closure.} =
  result = proc () = echo "GENMARKER ", n
for i in 1 .. 3:
  registerTestCase("gen", body(i))
registerTestCase("gen#3", proc () = echo "GENMARKER explicit")
main:
  discard
""")
    require compile(src, "dup_generated").code == 0
    let exe = binaryOf("dup_generated")
    let listing = run(exe, "--entrypoint=tests", "--list")
    check listing.code == 0
    # `gen#2` is the literal's; the generated ones take `gen`, `gen#3`,
    # `gen#4`; an explicit `gen#3` registered after them becomes `gen#3#2`.
    check listing.output == "gen#2\ngen\ngen#3\ngen#4\ngen#3#2\n"
    for (name, marker) in [("gen", "GENMARKER 1"), ("gen#3", "GENMARKER 2"),
                           ("gen#4", "GENMARKER 3"),
                           ("gen#2", "GENMARKER literal"),
                           ("gen#3#2", "GENMARKER explicit")]:
      let r = run(exe, "--entrypoint=tests", "--run-exact=" & name)
      check r.code == 0
      check marker in r.output
      check "1 of 1 tests passed" in r.output
