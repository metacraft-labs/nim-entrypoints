## test_cs_m14_r12_entry_choice: a binary holds the entries its build names,
## `main` alone by default; only a binary with several entries has the
## run-time selector and the `list` entry; every binary is described by the
## compile-time manifest and by a protocol marker read from the file without
## running it.
##
## The fixture (`tests/fixtures/choice/program.nim`) has a `testCase`, a fuzz
## target, an entry of its own (`tool`), an entry that needs a binary of its
## own (`solo`) and `main`, each printing a marker string of its own. It is
## compiled with the real Nim in several ways.
##
## Checked:
##
## * No define: the binary holds `main` alone. Every argument is main's
##   (`--entrypoint=tests` and `--entrypoint=list` included). No other
##   entry's code is in it: their marker strings are absent, and so are the
##   tests entry's runner (`runTests`) and the selector (`entryPrelude`,
##   `entryUsageError`), detected by the names the binary holds for its
##   procedures. `-d:entrypointRuntime=off` builds the same binary.
## * `-d:entrypoint=main,tests,tool`: the selector and the list are there;
##   each entry runs by name; an entry the build did not name exits 64 and
##   the error names the binary's entries.
## * One entry (`-d:entrypoint=tool`, `-d:entrypoint=solo`): no selector;
##   the arguments are the entry's, bare (`--entrypoint=tool` is an ordinary
##   argument), and neither `main`'s code nor the selector is in it.
## * Refused at compile time, naming the problem: a list of several entries
##   without `main`, an empty name, `list`, an unknown name, a `{compileTime}`
##   entry beside others, `-d:entrypointRuntime=on`, and
##   `-d:entrypointRuntime=off` with another entry. Controls: each fixed
##   list builds.
## * The manifest (`-d:entrypointsManifest=<path>`) is written for every
##   binary, `entrypoints/2`, with `default`, `selector`, `testOnly` and the
##   tests' names as notes; the multi-entry binary's `--entrypoint=list`
##   prints it.
## * The marker: `entrypoints/marker` reads the manifest's document, without
##   `notes`, from every binary's `.note.entrypoints` ELF note (which
##   `readelf -n` shows too); after `strip`, still; with the section renamed,
##   by the scan for the magic. Negative controls: with the section removed
##   (`objcopy --remove-section`), and in a Nim program that does not use
##   nim-entrypoints, there is none.
##
## Nothing is mocked: the compiler and the binutils (`readelf`, `strip`,
## `objcopy`) are real; the test fails when one is missing.

import std/[json, os, sets, strutils, unittest]

import harness
import ../src/entrypoints/marker

const
  fixture = testsDir / "fixtures" / "choice" / "program.nim"
  markers = ["CHOICEMARKER test", "CHOICEMARKER fuzz", "CHOICEMARKER tool",
    "CHOICEMARKER solo", "CHOICEMARKER main"]

var built: HashSet[string]

proc manifestOf(name: string): string =
  scratchRoot / name / (name & ".entrypoints.json")

proc build(name: string; flags: varargs[string]): string =
  ## Compiles the fixture once per name, with its manifest beside it.
  if name notin built:
    createDir(scratchRoot / name)
    let r = compileProgram(fixture, name,
      @flags & @["-d:entrypointsManifest=" & manifestOf(name)],
      [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

proc refused(name: string; flags: varargs[string]): string =
  ## Compiles the fixture expecting a refusal; the compiler's messages.
  let r = compileProgram(fixture, name, flags, [repoDir / "src"])
  checkpoint(r.output & r.errors)
  check r.code != 0
  check not fileExists(binaryOf(name))
  r.output & r.errors

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc held(name: string): seq[string] =
  for m in markers:
    if binaryHolds(name, m):
      result.add(m)

proc withoutNotes(doc: JsonNode): JsonNode =
  result = doc.copy()
  for e in result["entries"]:
    if e.hasKey("notes"):
      e.delete("notes")

proc tool(name: string): string =
  result = findExe(name)
  require result.len > 0

suite "test_cs_m14_r12_entry_choice":

  test "with no define a binary holds main alone":
    let exe = build("ch_default")
    for args in [@[], @["--entrypoint=tests"], @["--entrypoint=list"],
                 @["--entrypoint=tool", "x"]]:
      let r = run(exe, args)
      check r.code == 0
      check r.output == "CHOICEMARKER main " & $args & "\n"
    check held("ch_default") == @["CHOICEMARKER main"]
    for symbol in ["runTests", "entryPrelude", "entryUsageError"]:
      checkpoint(symbol)
      check not binaryHolds("ch_default", symbol)
    # -d:entrypointRuntime=off is the same build
    discard build("ch_runtime_off", "-d:entrypointRuntime=off")
    check held("ch_runtime_off") == @["CHOICEMARKER main"]
    check run(binaryOf("ch_runtime_off"), "--entrypoint=tests").output ==
      "CHOICEMARKER main @[\"--entrypoint=tests\"]\n"
    check readMarker(binaryOf("ch_runtime_off")).document ==
      readMarker(exe).document
    # the control: the binary that holds the tests has their code, and the
    # selector's
    discard build("ch_multi", "-d:entrypoint=main,tests,tool")
    for symbol in ["runTests", "entryPrelude", "entryUsageError"]:
      checkpoint(symbol)
      check binaryHolds("ch_multi", symbol)

  test "a binary with several entries selects among them at run time":
    let exe = build("ch_multi", "-d:entrypoint=main,tests,tool")
    check held("ch_multi") == @["CHOICEMARKER test", "CHOICEMARKER tool",
      "CHOICEMARKER main"]
    var r = run(exe, "a")
    check r.output == "CHOICEMARKER main @[\"a\"]\n"
    r = run(exe, "--entrypoint=main", "a")
    check r.output == "CHOICEMARKER main @[\"a\"]\n"
    r = run(exe, "--entrypoint=tool", "a")
    check r.output == "CHOICEMARKER tool @[\"a\"]\n"
    r = run(exe, "--entrypoint", "tests")
    check r.code == 0 and "CHOICEMARKER test" in r.output
    r = run(exe, "--entrypoint=list")
    check r.code == 0
    let list = parseJson(r.output)
    check list == parseJson(readFile(manifestOf("ch_multi")))
    # entries the build did not name are not there
    for name in ["fuzz-len", "solo", "nonesuch"]:
      r = run(exe, "--entrypoint=" & name)
      check r.code == 64
      check ("unknown entry '" & name & "'") in r.errors
      check "main, tests, tool" in r.errors
      check "CHOICEMARKER" notin r.output

  test "a binary with one entry takes its arguments bare":
    let exe = build("ch_tool", "-d:entrypoint=tool")
    var r = run(exe, "a", "b")
    check r.output == "CHOICEMARKER tool @[\"a\", \"b\"]\n"
    r = run(exe, "--entrypoint=tool")
    check r.output == "CHOICEMARKER tool @[\"--entrypoint=tool\"]\n"
    r = run(exe, "--entrypoint=list")
    check r.output == "CHOICEMARKER tool @[\"--entrypoint=list\"]\n"
    check held("ch_tool") == @["CHOICEMARKER tool"]
    for symbol in ["entryPrelude", "entryUsageError"]:
      check not binaryHolds("ch_tool", symbol)
    let solo = build("ch_solo", "-d:entrypoint=solo")
    check run(solo).output == "CHOICEMARKER solo\n"
    check held("ch_solo") == @["CHOICEMARKER solo"]
    let fuzz = build("ch_fuzz", "-d:entrypoint=fuzz-len")
    check runProgram(fuzz, [], "abc").output == "CHOICEMARKER fuzz 3\n"

  test "negative: unusable entry lists stop the compile":
    var m = refused("ch_bad_nomain", "-d:entrypoint=tests,tool")
    check "names main too" in m
    m = refused("ch_bad_empty", "-d:entrypoint=main,,tests")
    check "an empty name" in m
    m = refused("ch_bad_list", "-d:entrypoint=main,list")
    check "'list' is the list" in m
    m = refused("ch_bad_twice", "-d:entrypoint=main,tool,tool")
    check "'tool' is named twice" in m
    m = refused("ch_bad_unknown", "-d:entrypoint=main,nonesuch")
    check "no such entry" in m
    for name in ["tests", "fuzz-len", "tool", "solo"]:
      check name in m
    m = refused("ch_bad_solo", "-d:entrypoint=main,solo")
    check "cannot be selected at run time" in m
    check "-d:entrypoint=solo" in m
    m = refused("ch_bad_on", "-d:entrypointRuntime=on")
    check "takes only 'off'" in m
    m = refused("ch_bad_off", "-d:entrypointRuntime=off",
      "-d:entrypoint=tests")
    check "cannot be combined" in m
    # the controls: the fixed lists build
    check fileExists(build("ch_multi", "-d:entrypoint=main,tests,tool"))
    check fileExists(build("ch_solo", "-d:entrypoint=solo"))

  test "every binary has a manifest, entrypoints/2":
    let plain = parseJson(readFile(manifestOf("ch_default")))
    discard build("ch_default")
    check plain["schema"].getStr == "entrypoints/2"
    check plain["program"].getStr == "program"
    check plain["default"].getStr == "main"
    check plain["selector"].getBool == false
    check plain["testOnly"].getBool == false
    check plain["answerOption"].getStr == "--out"
    check plain["framework"].getStr == "nim-entrypoints"
    check plain["entries"] == %*[{"name": "main", "doc": "run the program"}]
    discard build("ch_tests", "-d:entrypoint=tests")
    let testOnly = parseJson(readFile(manifestOf("ch_tests")))
    check testOnly["default"].getStr == "tests"
    check testOnly["selector"].getBool == false
    check testOnly["testOnly"].getBool == true
    check testOnly["entries"].len == 1
    check testOnly["entries"][0]["notes"] == %*["t1"]
    check "--run-exact=<name>" in testOnly["entries"][0]["args"].getStr
    discard build("ch_multi", "-d:entrypoint=main,tests,tool")
    let multi = parseJson(readFile(manifestOf("ch_multi")))
    check multi["selector"].getBool == true
    check multi["testOnly"].getBool == false
    var names: seq[string]
    for e in multi["entries"]:
      names.add(e["name"].getStr)
    check names == @["main", "tests", "tool"]

  test "every binary carries its marker, read without running it":
    for (name, flags) in [("ch_default", newSeq[string]()),
                          ("ch_tests", @["-d:entrypoint=tests"]),
                          ("ch_multi", @["-d:entrypoint=main,tests,tool"]),
                          ("ch_tool", @["-d:entrypoint=tool"])]:
      discard build(name, flags)
      let m = readMarker(binaryOf(name))
      checkpoint(name & ": " & $m.source & " " & m.document)
      check m.source == msElfNote
      check parseJson(m.document) ==
        withoutNotes(parseJson(readFile(manifestOf(name))))
      check "\"notes\"" notin m.document
    # readelf sees an ELF note owned by "entrypoints"
    let notes = runProgram(tool("readelf"), ["-n", binaryOf("ch_tests")])
    check notes.code == 0
    check ".note.entrypoints" in notes.output
    check "entrypoints" in notes.output

  test "the marker survives strip and is found by its magic when renamed":
    discard build("ch_tests", "-d:entrypoint=tests")
    let src = binaryOf("ch_tests")
    let wanted = readMarker(src).document
    require wanted.len > 0
    let stripped = scratchRoot / "ch_tests" / "stripped"
    var r = runProgram(tool("strip"), ["-o", stripped, src])
    check r.code == 0
    let s = readMarker(stripped)
    check s.source == msElfNote
    check s.document == wanted
    # the control: strip did remove something (the symbol table)
    check getFileSize(stripped) < getFileSize(src)
    let renamed = scratchRoot / "ch_tests" / "renamed"
    r = runProgram(tool("objcopy"), ["--rename-section",
      ".note.entrypoints=.note.elsewhere", src, renamed])
    check r.code == 0
    let byScan = readMarker(renamed)
    check byScan.source == msScan
    check byScan.document == wanted

  test "negative: no marker without the section, or without nim-entrypoints":
    discard build("ch_tests", "-d:entrypoint=tests")
    let removed = scratchRoot / "ch_tests" / "removed"
    let r = runProgram(tool("objcopy"), ["--remove-section",
      ".note.entrypoints", binaryOf("ch_tests"), removed])
    check r.code == 0
    check readMarker(removed).source == msNone
    check readMarker(removed).document == ""
    # a Nim program that does not use nim-entrypoints
    let other = scratchRoot / "ch_other.nim"
    createDir(scratchRoot)
    writeFile(other, "echo \"no entries\"\n")
    let c = compileProgram(other, "ch_other", [], [])
    require c.code == 0
    check readMarker(binaryOf("ch_other")).source == msNone
