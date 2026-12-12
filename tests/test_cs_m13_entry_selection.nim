## test_cs_m13_entry_selection: a program with a `main:` block and test,
## self-description and fuzz entries (`tests/fixtures/selection/fixture.nim`)
## is compiled with the real Nim and run, many ways.
##
## * With no define it holds `main` and the four self-description entries
##   `describeProgram` enables by default, with the run-time selector, and
##   its note lists their four protocols; it holds no other entry's code (the
##   tests, the fuzz target, the entry built alone). A list that leaves them
##   out excludes them: `-d:entrypoint=main` holds and runs `main` alone,
##   `-d:entrypoint=main,complete` holds `main` and the completion request,
##   and a test-only build (`-d:entrypoint=tests`, `-d:testutils_test_build`)
##   holds none of them. Built with every entry named
##   (`-d:entrypoint=main,tests,...`), its list names them and its
##   Executable Protocol Note lists the protocols they answer.
## * Every entry runs when named at run time in that binary
##   (`--entrypoint=<name>`, and the two-word `--entrypoint <name>`), and
##   when the binary is built for it alone (`-d:entrypoint=<name>`, the
##   arguments then bare), each time doing its own work: the tests list,
##   run all, run one by name and fail the process when a test fails; the
##   self-description entries print a completion answer, a script, the help
##   JSON and the configuration file's JSON Schema, by name and as their
##   protocols (`--exec-protocol=help-json/1`, ...), and exit 64 on
##   arguments they do not take (the completion request excepted, which
##   always exits 0); the fuzz entry reads its input from standard input or
##   a file and aborts on a failing input.
## * The run-time selector is in no help screen, no completion answer and no
##   script (it is an internal parameter of the clispec description), is
##   listed as internal by the machine-readable help, and still works when
##   given anywhere but first: it fills the configuration field.
## * A binary built for one entry holds no code of the others: marker strings
##   that only the other entries print are absent from the binary, and its
##   note lists that entry's protocol alone. `-d:entrypointRuntime=off`
##   builds `main` alone, without the selector or the self-description
##   entries.
## * Negative controls: an unknown entry (at run time and at compile time)
##   fails with an error naming the entries that exist, an entry the binary
##   was not built with is unknown at run time, a failing test makes the
##   tests entry fail, and the selector is not taken when it is not the first
##   argument.
##
## Nothing is mocked: the compiler and the fixture binaries run for real.

import std/[algorithm, json, os, sets, strutils, unittest]

import harness

const
  fixture = testsDir / "fixtures" / "selection" / "fixture.nim"
  runtimeEntries = ["tests", "complete", "completion", "help-json",
    "config-schema", "fuzz-len"]
    ## The entries the binary that holds several is built with: all but
    ## the fixture's `compile-only`, which is built alone.
  allEntries = ["main", "tests", "complete", "completion", "help-json",
    "config-schema", "fuzz-len", "compile-only"]
  describeEntries = ["complete", "completion", "help-json", "config-schema"]
    ## The entries `describeProgram` registers and enables by default.
  describeMarkers = [("config-schema", "json-schema.org/draft/2020-12"),
    ("completion", "_clispec_complete_"), ("complete", "completionReply"),
    ("help-json", "helpJson")]
    ## Strings each self-description entry's code alone puts in a binary
    ## (the last two are procedure names, which the binary holds exactly
    ## when the procedure is compiled in).
  protocolOf = [("tests", "test/2"), ("complete", "complete-request/1"),
    ("completion", "completion-script/1"), ("help-json", "help-json/1"),
    ("config-schema", "config-schema/1")]
    ## The protocol each entry that answers one answers.

var built: HashSet[string]

proc build(name: string; flags: varargs[string]): string =
  ## Compiles the fixture once per name; returns the binary.
  if name notin built:
    let r = compileProgram(fixture, name, flags,
      [repoDir / "src", clispecPath()])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc defaultBinary(): string =
  ## The fixture as built with no define: `main` and the self-description
  ## entries `describeProgram` enables by default.
  build("fx_default")

proc allBinary(): string =
  ## The fixture with `main` and every entry that can be selected at run
  ## time.
  build("fx_all", "-d:entrypoint=main," & runtimeEntries.join(","))

proc compileTimeBinary(entry: string): string =
  build("fx_ct_" & entry, "-d:entrypoint=" & entry)

proc runWith(exe: string; args: seq[string]; input = "";
             env: openArray[(string, string)] = []): RunResult =
  result = runProgram(exe, args, input, env)
  checkpoint(exe.extractFilename & " " & args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc run(exe: string; args: varargs[string]): RunResult =
  runWith(exe, @args)

proc protocolsOf(entries: openArray[string]): seq[string] =
  ## The ids a binary holding `entries` answers, as the reader sorts them.
  for (entry, id) in protocolOf:
    if entry in entries:
      result.add(id)
  result.sort()

proc entryNamesIn(list: string): seq[string] =
  ## The entries `--entrypoint=list` prints, in its order.
  # The first line is the header; each entry's paragraph starts with
  # `<name>: <doc>`, its other lines are indented.
  for line in list.splitLines()[1 .. ^1]:
    if line.len > 0 and line[0] in {'a'..'z'} and ": " in line:
      result.add(line[0 ..< line.find(": ")])

suite "test_cs_m13_entry_selection":

  test "with no define the program holds main and the self-description entries":
    let exe = defaultBinary()
    var r = run(exe)
    check r.code == 0
    check r.output == "MAINMARKER verbose=false selector=[]\n"
    # main's arguments are the program's own, parsed by its clispec description
    r = run(exe, "--verbose", "run", "x")
    check r.output == "MAINMARKER verbose=true selector=[]\n"
    # the binary holds several entries, so it has the selector and the list:
    # main and describeProgram's four, in registration order, and no other
    r = run(exe, "--entrypoint=list")
    check r.code == 0
    check "MAINMARKER" notin r.output
    check entryNamesIn(r.output) == @["main"] & @describeEntries
    # an entry the build did not name and no library enabled is unknown
    for name in ["tests", "fuzz-len", "compile-only"]:
      r = run(exe, "--entrypoint=" & name)
      check r.code == 64
      check ("unknown entry '" & name & "'") in r.errors
      check "main, complete, completion, help-json, config-schema" in r.errors
      check r.output == ""
    # the note lists the four protocols, and each answers
    check noteDocuments(exe) == 1
    check noteIds(exe) == protocolsOf(describeEntries)
    r = run(exe, "--exec-protocol=complete-request/1", "zsh", "run", "--ver")
    check r.code == 0 and r.output == "--verbose\tTalk more\n"
    r = run(exe, "--exec-protocol=completion-script/1", "zsh")
    check r.code == 0
    check "--exec-protocol=complete-request/1" in r.output
    r = run(exe, "--exec-protocol=help-json/1", "run")
    check r.code == 0
    check parseJson(r.output)["command"]["path"] == %*["run"]
    r = run(exe, "--exec-protocol=config-schema/1")
    check r.code == 0
    check parseJson(r.output)["$id"].getStr == "fx.config.v1"
    r = run(exe, "--entrypoint=help-json")
    check r.code == 0
    check parseJson(r.output)["schema"].getStr == "clispec-help/1"
    # the four entries' code is there; no other entry's is
    for (owner, marker) in describeMarkers:
      checkpoint(owner & ": " & marker)
      check binaryHolds("fx_default", marker)
    for marker in ["TESTMARKER", "FUZZMARKER", "COMPILEONLYMARKER"]:
      checkpoint(marker)
      check not binaryHolds("fx_default", marker)
    # the selector `main:` installs for entries enabled by default
    check binaryHolds("fx_default", "callAmongEntries")

  test "a list that leaves the self-description entries out excludes them":
    # `-d:entrypoint=main`: main alone, without the selector
    let mainOnly = compileTimeBinary("main")
    var r = run(mainOnly, "--entrypoint=tests")
    check r.code == 0
    check r.output == "MAINMARKER verbose=false selector=[tests]\n"
    r = run(mainOnly, "--entrypoint=complete")
    check r.output == "MAINMARKER verbose=false selector=[complete]\n"
    check noteDocuments(mainOnly) == 1
    check noteIds(mainOnly).len == 0
    r = run(mainOnly, "--exec-protocol=complete-request/1", "zsh", "")
    check r.code == 64
    check "it answers no protocol" in r.errors
    for (owner, marker) in describeMarkers:
      checkpoint(owner & ": " & marker)
      check not binaryHolds("fx_ct_main", marker)
    for symbol in ["entryPrelude", "entryUsageError", "parseSelector"]:
      checkpoint(symbol)
      check not binaryHolds("fx_ct_main", symbol)
    # a partial list holds the entries it names and no other
    let partial = build("fx_main_complete", "-d:entrypoint=main,complete")
    r = run(partial, "--entrypoint=list")
    check r.code == 0
    check entryNamesIn(r.output) == @["main", "complete"]
    check noteIds(partial) == @["complete-request/1"]
    r = run(partial, "--exec-protocol=complete-request/1", "zsh", "run",
      "--ver")
    check r.code == 0 and r.output == "--verbose\tTalk more\n"
    for args in [@["--exec-protocol=help-json/1"],
                 @["--entrypoint=config-schema"]]:
      r = runWith(partial, args)
      check r.code == 64
      check r.output == ""
    for (owner, marker) in describeMarkers:
      checkpoint(owner & ": " & marker)
      check binaryHolds("fx_main_complete", marker) == (owner == "complete")
    # test-only builds hold the tests alone, as before
    discard compileTimeBinary("tests")
    check noteIds(binaryOf("fx_ct_tests")) == @["test/2"]
    let testutils = build("fx_testutils", "-d:testutils_test_build")
    # (a build nim-testutils' runner made keeps its blocks at module scope
    # and answers no protocol; what matters here is that it answers none
    # of the self-description entries')
    for id in protocolsOf(describeEntries):
      check id notin noteIds(testutils)
    for name in ["fx_ct_tests", "fx_testutils"]:
      for (owner, marker) in describeMarkers:
        checkpoint(name & ": " & owner & ": " & marker)
        check not binaryHolds(name, marker)
      check binaryHolds(name, "TESTMARKER")
      check not binaryHolds(name, "MAINMARKER")
    r = run(testutils)
    check r.code == 0
    check "TESTMARKER block ran" in r.output

  test "the list names every entry of the binary, main first":
    let r = run(allBinary(), "--entrypoint=list")
    check r.code == 0
    check r.errors == ""
    check "MAINMARKER" notin r.output          # listing runs nothing
    let list = r.output
    check entryNamesIn(list) == @["main"] & @runtimeEntries
    for (entry, id) in protocolOf:
      check ("\n" & entry & ": ") in list
      check ("  protocol: " & id & "\n") in list
    # the tests entry lists its tests by their qualified names
    for name in ["passes", "also-passes", "fails-when-asked"]:
      check ("\n  " & qualifiedIn("selection/fixture", name) & "\n") in list
    check "fuzz the input length" in list

  test "the note lists the protocols of the entries the binary holds":
    check noteIds(allBinary()) == protocolsOf(runtimeEntries)
    check noteIds(allBinary()) == @["complete-request/1",
      "completion-script/1", "config-schema/1", "help-json/1", "test/2"]
    for entry in allEntries:
      checkpoint(entry)
      check noteIds(compileTimeBinary(entry)) == protocolsOf([entry])

  test "at run time each entry does its own work":
    let exe = allBinary()
    # tests: run all
    var r = run(exe, "--entrypoint=tests")
    check r.code == 0
    check "TESTMARKER block ran" in r.output
    check "[OK] passes" in r.output and "[OK] also-passes" in r.output
    check "3 of 3 tests passed" in r.output
    check "MAINMARKER" notin r.output
    # the two-word spelling of the selector
    r = run(exe, "--entrypoint", "tests", "--run=passes")
    check r.code == 0 and "[OK] passes" in r.output
    # tests: list (nothing runs)
    r = run(exe, "--entrypoint=tests", "--list")
    check r.code == 0
    check r.output == "#1 " & qualifiedIn("selection/fixture", "passes") &
      "\n#2 " & qualifiedIn("selection/fixture", "also-passes") &
      "\n#3 " & qualifiedIn("selection/fixture", "fails-when-asked") & "\n"
    # tests: run one by name
    r = run(exe, "--entrypoint=tests", "--run=also-passes")
    check r.code == 0
    check "TESTMARKER also-passes" in r.output
    check "TESTMARKER passes" notin r.output
    check "1 of 1 tests passed" in r.output
    # self-description
    r = run(exe, "--entrypoint=complete", "zsh", "")
    check r.code == 0 and r.output == "run\tRun something\n"
    r = run(exe, "--entrypoint=complete", "zsh", "run", "--ver")
    check r.output == "--verbose\tTalk more\n"
    r = run(exe, "--entrypoint=completion", "zsh")
    check r.code == 0
    check "_clispec_complete_fx" in r.output
    check "--exec-protocol=complete-request/1" in r.output
    r = run(exe, "--entrypoint=help-json", "run")
    check r.code == 0
    check parseJson(r.output)["command"]["path"] == %*["run"]
    r = run(exe, "--entrypoint=config-schema")
    check r.code == 0
    check parseJson(r.output)["$schema"].getStr ==
      "https://json-schema.org/draft/2020-12/schema"
    # the fuzz entry: input on standard input, then in a file
    r = runWith(exe, @["--entrypoint=fuzz-len"], input = "abc\n")
    check r.code == 0 and "FUZZMARKER input of 3 bytes" in r.output
    let input = scratchRoot / "fuzz-input.bin"
    createDir(scratchRoot)
    writeFile(input, "xy")
    r = run(exe, "--entrypoint=fuzz-len", input)
    check r.code == 0 and "FUZZMARKER input of 2 bytes" in r.output
    # main by name
    r = run(exe, "--entrypoint=main", "--verbose")
    check r.output == "MAINMARKER verbose=true selector=[]\n"

  test "a failing input aborts the fuzz entry and a failing test fails tests":
    let exe = allBinary()
    var r = runWith(exe, @["--entrypoint=fuzz-len"], input = "abcdefgh")
    check r.code != 0
    check "Fuzzed code raised exception" in r.output
    check "FUZZMARKER input too long" in r.output
    r = runWith(exe, @["--entrypoint=tests"], env = [("FX_FAIL", "1")])
    check r.code == 1
    check "[FAILED] fails-when-asked: TESTMARKER failing on request" in
      r.output
    check "2 of 3 tests passed" in r.output
    r = runWith(exe, @["--entrypoint=tests", "--run=fails-when-asked"],
      env = [("FX_FAIL", "1")])
    check r.code == 1
    # the same test passes when nothing makes it fail
    r = run(exe, "--entrypoint=tests", "--run=fails-when-asked")
    check r.code == 0

  test "each entry runs when the binary is built for it":
    # (one build per entry; the input and the expected output are the entry's)
    var r = run(compileTimeBinary("main"), "--verbose")
    check r.code == 0 and r.output == "MAINMARKER verbose=true selector=[]\n"
    r = run(compileTimeBinary("tests"))
    check r.code == 0
    check "TESTMARKER block ran" in r.output and
      "3 of 3 tests passed" in r.output
    r = run(compileTimeBinary("tests"), "--run=passes")
    check "1 of 1 tests passed" in r.output
    r = run(compileTimeBinary("complete"), "zsh", "run", "--ver")
    check r.output == "--verbose\tTalk more\n"
    r = run(compileTimeBinary("completion"), "bash")
    check r.code == 0 and "_clispec_complete_fx" in r.output
    r = run(compileTimeBinary("help-json"))
    check r.code == 0
    check parseJson(r.output)["schema"].getStr == "clispec-help/1"
    r = run(compileTimeBinary("config-schema"))
    check r.code == 0
    check parseJson(r.output)["$id"].getStr == "fx.config.v1"
    r = runWith(compileTimeBinary("fuzz-len"), @[], input = "ab")
    check r.code == 0 and "FUZZMARKER input of 2 bytes" in r.output
    r = run(compileTimeBinary("compile-only"))
    check r.code == 0 and r.output == "COMPILEONLYMARKER\n"

  test "a binary built for one entry answers that entry's protocol and holds no other":
    # the markers each entry's code alone holds
    const markers = [
      ("main", "MAINMARKER"), ("tests", "TESTMARKER"),
      ("fuzz-len", "FUZZMARKER"), ("compile-only", "COMPILEONLYMARKER"),
      ("config-schema", "json-schema.org/draft/2020-12"),
      ("completion", "_clispec_complete_"),
      # The two below are procedure names, which the binary holds (the
      # symbol table, and the frame names of stack traces) exactly when the
      # procedure is compiled in.
      ("complete", "completionReply"),
      ("help-json", "helpJson")]
    for entry in allEntries:
      let name = "fx_ct_" & entry
      discard compileTimeBinary(entry)
      for (owner, marker) in markers:
        check binaryHolds(name, marker) == (owner == entry)
    # the binary that carries every entry it can select holds every marker
    # of them (the compile-only entry is not in it)
    discard allBinary()
    for (owner, marker) in markers:
      checkpoint(owner & ": " & marker)
      check binaryHolds("fx_all", marker) == (owner != "compile-only")
    # and the others are smaller than the whole
    let whole = getFileSize(binaryOf("fx_all"))
    for entry in allEntries:
      check getFileSize(binaryOf("fx_ct_" & entry)) < whole
    echo "binary sizes: whole ", whole, ", main ",
      getFileSize(binaryOf("fx_ct_main")), ", tests ",
      getFileSize(binaryOf("fx_ct_tests"))

  test "-d:entrypointRuntime=off builds main alone, without the selector":
    let exe = build("fx_runtime_off", "-d:entrypointRuntime=off")
    # main is all it runs: the selector is an ordinary argument, which the
    # clispec description accepts as its internal parameter
    var r = run(exe, "--entrypoint=tests")
    check r.code == 0
    check r.output == "MAINMARKER verbose=false selector=[tests]\n"
    r = run(exe, "--entrypoint=list")
    check r.output == "MAINMARKER verbose=false selector=[list]\n"
    check noteIds(exe).len == 0
    # The selector's error path, `entryUsageError`, is detected by its name,
    # which the binary holds as data (the symbol table, and the procedure's
    # frame name for stack traces) exactly when the procedure is compiled in.
    # Its message text is no marker: the C compiler may store a short
    # literal as immediate operands of the instructions that copy it, so the
    # text is not in the binary in one piece even when the code is.
    check not binaryHolds("fx_runtime_off", "entryUsageError")
    discard allBinary()
    check binaryHolds("fx_all", "entryUsageError")
    check getFileSize(binaryOf("fx_runtime_off")) <
      getFileSize(binaryOf("fx_all"))
    # without the selector, the other entries are not in the binary either,
    # the self-description entries included: the define names main
    check not binaryHolds("fx_runtime_off", "FUZZMARKER")
    check not binaryHolds("fx_runtime_off", "TESTMARKER")
    for (owner, marker) in describeMarkers:
      checkpoint(owner & ": " & marker)
      check not binaryHolds("fx_runtime_off", marker)

  test "the run-time selector is in no help screen":
    let exe = allBinary()
    for args in [@["--help"], @["-h"], @["run", "--help"]]:
      let r = runWith(exe, args)
      check "entrypoint" notin r.output
      check "entrypoint" notin r.errors
    # a help screen that is shown at all (the check above is not vacuous)
    check "--verbose" in run(exe, "--help").output
    # completion never offers it, at the root or under a subcommand
    for words in [@["--"], @["run", "--"], @["--e"], @["run", "--e"]]:
      let r = runWith(exe, @["--entrypoint=complete", "zsh"] & words)
      check "entrypoint" notin r.output
      if words == @["--"]:
        check "--verbose" in r.output
    # the generated scripts (which would repeat any flag) do not name it as a
    # parameter: they call the complete entry through it, nothing else
    for shell in ["bash", "zsh", "fish", "powershell"]:
      let script = run(exe, "--entrypoint=completion", shell).output
      check script.len > 0
      check "entrypoint" notin script
      check "--exec-protocol=complete-request/1" in script
    # the machine-readable help lists it, marked internal, and nothing else
    # about it is hidden
    for path in [@[], @["run"]]:
      let doc = parseJson(runWith(exe, @["--entrypoint=help-json"] & path).output)
      var found = false
      for p in doc["command"]["parameters"]:
        if p["name"].getStr == "entrypoint":
          found = true
          check p["visibility"].getStr == "internal"
      check found
      check "entrypoint" notin $doc["command"]["help"]
    # and it works: given anywhere but first, it fills the configuration
    var r = run(exe, "--verbose", "--entrypoint=tests")
    check r.output == "MAINMARKER verbose=true selector=[tests]\n"
    r = run(exe, "run", "--entrypoint", "x")
    check r.output == "MAINMARKER verbose=false selector=[x]\n"
    check "TESTMARKER" notin r.output

  test "negative: selecting an unknown entry fails and names the known ones":
    let exe = allBinary()
    for args in [@["--entrypoint=nonesuch"], @["--entrypoint", "nonesuch"]]:
      let r = runWith(exe, args)
      check r.code == 64
      check r.output == ""
      check "unknown entry 'nonesuch'" in r.errors
      for name in @["main"] & @runtimeEntries:
        check name in r.errors
      # `main` ran no code
      check "MAINMARKER" notin r.output
    # an entry the program has but this binary was not built with is unknown
    # to it, and the message says how a binary gets its entries
    var r = run(exe, "--entrypoint=compile-only")
    check r.code == 64
    check "unknown entry 'compile-only'" in r.errors
    check "-d:entrypoint=" in r.errors
    check "COMPILEONLYMARKER" notin r.output
    # no name
    r = run(exe, "--entrypoint")
    check r.code == 64 and "needs an entry name" in r.errors
    # a binary built for another entry alone has no selector: the word is
    # an argument of that entry, and main does not run
    r = run(compileTimeBinary("tests"), "--entrypoint=main")
    check r.code == 0
    check "3 of 3 tests passed" in r.output
    check "MAINMARKER" notin r.output
    # at compile time
    let bad = compileProgram(fixture, "fx_unknown_entry",
      ["-d:entrypoint=nonesuch"], [repoDir / "src", clispecPath()])
    check bad.code != 0
    let message = bad.output & bad.errors
    check "no such entry" in message
    for name in allEntries:
      if name != "main":
        check name in message
    check not fileExists(binaryOf("fx_unknown_entry"))
    # the same fixture builds when the name is a real one (the control)
    check fileExists(compileTimeBinary("tests"))

  test "negative: an entry registered after main: is a compile error":
    let src = scratchRoot / "late_entry.nim"
    createDir(scratchRoot)
    writeFile(src, """
import entrypoints
main:
  echo "MAIN"
entryPoint "late":
  echo "LATE"
""")
    let bad = compileProgram(src, "fx_late_entry", [], [repoDir / "src"])
    check bad.code != 0
    check "registered after `main:`" in bad.output & bad.errors
    check "move the entryPoint above" in bad.output & bad.errors

  test "the bodies of unselected entries are not even type-checked":
    # a body that cannot compile belongs to an entry another binary selects
    let src = scratchRoot / "unchecked_body.nim"
    createDir(scratchRoot)
    writeFile(src, """
import entrypoints
entryPoint "broken":
  let x: int = "not an int"
  echo undeclaredName
entryPoint "fine":
  echo "FINE"
main:
  echo "MAIN"
""")
    let ok = compileProgram(src, "fx_unchecked_fine", ["-d:entrypoint=fine"],
      [repoDir / "src"])
    checkpoint(ok.output & ok.errors)
    check ok.code == 0
    check run(binaryOf("fx_unchecked_fine")).output == "FINE\n"
    let okMain = compileProgram(src, "fx_unchecked_main",
      ["-d:entrypoint=main"], [repoDir / "src"])
    check okMain.code == 0
    # the control: the broken entry's own binary does not compile
    let bad = compileProgram(src, "fx_unchecked_broken",
      ["-d:entrypoint=broken"], [repoDir / "src"])
    check bad.code != 0
    check "type mismatch" in bad.output & bad.errors

  test "the self-description entries answer their protocols":
    let exe = allBinary()
    var r = run(exe, "--exec-protocol=complete-request/1", "zsh", "run",
      "--ver")
    check r.code == 0
    check r.output == "--verbose\tTalk more\n"
    r = run(exe, "--exec-protocol=completion-script/1", "fish")
    check r.code == 0
    check "--exec-protocol=complete-request/1" in r.output
    r = run(exe, "--exec-protocol=help-json/1", "run")
    check r.code == 0
    check parseJson(r.output)["schema"].getStr == "clispec-help/1"
    check parseJson(r.output)["command"]["path"] == %*["run"]
    r = run(exe, "--exec-protocol=config-schema/1")
    check r.code == 0
    let schema = parseJson(r.output)
    check schema["$schema"].getStr ==
      "https://json-schema.org/draft/2020-12/schema"
    check schema["$id"].getStr == "fx.config.v1"
    check not schema.hasKey("schema")
    check schema["type"].getStr == "object"
    check schema["additionalProperties"] == %false
    let props = schema["properties"]
    check props["verbose"] == %*{"type": "boolean", "description": "Talk more"}
    check props["build"]["type"].getStr == "object"
    check props["build"]["additionalProperties"] == %false
    check props["build"]["properties"]["jobs"] == %*{"type": "integer",
      "default": 4, "description": "Parallel jobs"}
    check props["build"]["properties"]["mode"] == %*{"type": "string",
      "enum": ["fast", "slow"], "default": "fast",
      "description": "How to build"}
    check props["tags"] == %*{"type": "array", "items": {"type": "string"},
      "description": "Tags to apply"}
    check props["schema"]["const"].getStr == "fx.config.v1"
    check not props.hasKey("entrypoint")
    check "required" notin $schema

  test "negative: the self-description protocols refuse arguments they do not take":
    let exe = allBinary()
    for args in [@["--exec-protocol=config-schema/1", "x"],
                 @["--entrypoint=config-schema", "x"],
                 @["--exec-protocol=completion-script/1"],
                 @["--exec-protocol=completion-script/1", "zsh", "bash"],
                 @["--exec-protocol=completion-script/1", "tcsh"],
                 @["--exec-protocol=help-json/1", "nonesuch"]]:
      let r = runWith(exe, args)
      check r.code == 64
      check r.output == ""
    # a completion request never fails: an unknown shell gets no answer
    let r = run(exe, "--exec-protocol=complete-request/1", "tcsh", "x")
    check r.code == 0
    check r.output == ""
    # the controls
    check run(exe, "--exec-protocol=config-schema/1").code == 0
    check run(exe, "--exec-protocol=completion-script/1", "PWSH").code == 0
