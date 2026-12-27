## test_cs_m14_r12_entry_choice: a binary holds the entries its build names,
## `main` alone by default; only a binary with several entries has the
## run-time selector and the `list` entry; every binary with a `main:` block
## carries an Executable Protocol Note listing the protocols its entries
## answer, read back from the file without running it.
##
## The fixture (`tests/fixtures/choice/program.nim`) has a `testCase`, a fuzz
## target, two entries of its own (`tool`, `solo`) and `main`, each printing
## a marker string of its own. It is compiled with the real Nim in several
## ways.
##
## Checked:
##
## * No define: the binary holds `main` alone. Every argument is main's
##   (`--entrypoint=tests` and `--entrypoint=list` included), except a first
##   `--exec-protocol=<id>`, which exits 64: the binary answers no protocol.
##   No other
##   entry's code is in it: their marker strings are absent, and so are the
##   tests entry's runner (`runTests`) and the selector (`entryPrelude`,
##   `entryUsageError`, `parseSelector`, `callAmongEntries`), detected by
##   the names the binary holds for its procedures: a program none of whose
##   libraries enables an entry by default is unchanged by that rule (the
##   self-description entries are, in test_cs_m13_entry_selection).
##   `-d:entrypointRuntime=off` builds the same binary.
## * `-d:entrypoint=main,tests,tool`: the selector and the list are there;
##   each entry runs by name; an entry the build did not name exits 64 and
##   the error names the binary's entries; `--entrypoint=list` prints, for a
##   person, each entry with its doc, the tests entry's protocol and its
##   tests' qualified names, and refuses arguments with 64.
## * One entry (`-d:entrypoint=tool`, `-d:entrypoint=solo`): no selector;
##   the arguments are the entry's, bare (`--entrypoint=tool` is an ordinary
##   argument), and neither `main`'s code nor the selector is in it.
## * Refused at compile time, naming the problem: a list of several entries
##   without `main`, an empty name, `list`, an unknown name,
##   `-d:entrypointRuntime=on`, `-d:entrypointRuntime=off` with another
##   entry, an `entryPoint` that passes `select =` (the message says the
##   knob was removed and `-d:entrypoint` alone chooses) or `out =`, and a
##   fuzz target built as a libFuzzer harness (`-d:llvmFuzzer`) beside
##   another entry (nim-exec-protocols' registry: the harness cannot be
##   combined), or with no fuzz target named. Controls: each fixed list
##   builds, the same program without `select` builds, and the harness alone
##   builds.
## * An entry a library enables by default (`enableEntryByDefault`, here
##   without describeProgram): a build that names no entries holds it beside
##   `main` and behaves exactly as the build that names both (exit code,
##   output and errors over the same arguments: the selector, the list, an
##   unknown entry, a protocol the binary does not answer); a build that
##   names its entries holds exactly those. Refused at compile time: the
##   call after `main:` or after the entry is registered, `tests`, `main`,
##   `list`, a name no library registers, and an entry that cannot be
##   combined.
## * `-d:entrypointsManifest=<path>`, which an earlier version read, writes
##   no file and changes nothing else.
## * The note, read with nim-exec-protocols' reader: no id in a binary that
##   holds `main` alone or an entry that answers none, `test/2` where the
##   tests entry is; it survives `strip`. The platform's own tool shows it:
##   `readelf -n` as an `EXECPROTO` note in `.note.exec-protocols` of an ELF
##   binary, `otool` as the section `__TEXT,__xproto` of a Mach-O one.
##   Negative controls: with the section removed (`objcopy
##   --remove-section`; on macOS LLVM's `objcopy`, which the dev shell has),
##   and in a Nim program that does not use nim-entrypoints, there is none.
##   Each platform checks its own form only, and the test prints which.
##
## Nothing is mocked: the compiler, `strip`, `objcopy` and `readelf` (on
## macOS `otool`) are real; the test fails when one is missing.

import std/[os, sets, strutils, unittest]

import harness

const
  fixture = testsDir / "fixtures" / "choice" / "program.nim"
  markers = ["CHOICEMARKER test", "CHOICEMARKER fuzz", "CHOICEMARKER tool",
    "CHOICEMARKER solo", "CHOICEMARKER main"]

  elfForm = "ELF form, the section .note.exec-protocols"
  machoForm = "Mach-O form, the section __TEXT,__xproto"
  noteSection = when defined(macosx): "__TEXT,__xproto"
                else: ".note.exec-protocols"
    ## The note's section, as `objcopy` names it.
  noteForm = when defined(macosx): machoForm else: elfForm
  otherNoteForm = when defined(macosx): elfForm else: machoForm

var built: HashSet[string]

proc build(name: string; flags: varargs[string]): string =
  ## Compiles the fixture once per name.
  if name notin built:
    let r = compileProgram(fixture, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    built.incl(name)
  binaryOf(name)

# A template, not a procedure: `check` marks the running test as failed only
# where it expands inside the test's body; in a procedure it sets the
# process's exit code and the test still reads OK.
template refusedSource(source, name: string; flags: varargs[string]): string =
  ## Compiles `source` expecting a refusal; the compiler's messages.
  block:
    let r = compileProgram(source, name, flags, [repoDir / "src"])
    checkpoint(r.output & r.errors)
    check r.code != 0
    check not fileExists(binaryOf(name))
    r.output & r.errors

template refused(name: string; flags: varargs[string]): string =
  refusedSource(fixture, name, flags)

proc run(exe: string; args: varargs[string]): RunResult =
  result = runProgram(exe, @args)
  checkpoint(exe.extractFilename & " " & @args.join(" ") & "\n" &
    result.output & result.errors)
  require not result.timedOut

proc held(name: string): seq[string] =
  for m in markers:
    if binaryHolds(name, m):
      result.add(m)

proc tool(name: string): string =
  # Not the symlink's target: LLVM's tools are one binary that acts by the
  # name it is called by, so `otool` resolved would run as `objdump`.
  result = findExe(name, followSymlinks = false)
  require result.len > 0

proc writeSource(name, text: string): string =
  let dir = scratchRoot / "choice_src"
  createDir(dir)
  result = dir / (name & ".nim")
  writeFile(result, text)

suite "test_cs_m14_r12_entry_choice":

  test "with no define a binary holds main alone":
    let exe = build("ch_default")
    for args in [@[], @["--entrypoint=tests"], @["--entrypoint=list"],
                 @["--entrypoint=tool", "x"]]:
      let r = run(exe, args)
      check r.code == 0
      check r.output == "CHOICEMARKER main " & $args & "\n"
    # a protocol argument first is refused: the binary answers none
    let p = run(exe, "--exec-protocol=test/2", "--out=x", "--list")
    check p.code == 64
    check p.output == ""
    check "it answers no protocol" in p.errors
    check held("ch_default") == @["CHOICEMARKER main"]
    # (`parseSelector` and `callAmongEntries`: a program whose libraries
    # enable no entry by default holds no code of the selector a library's
    # default entries would give it)
    for symbol in ["runTests", "entryPrelude", "entryUsageError",
                   "parseSelector", "callAmongEntries"]:
      checkpoint(symbol)
      check not binaryHolds("ch_default", symbol)
    # -d:entrypointRuntime=off is the same build
    discard build("ch_runtime_off", "-d:entrypointRuntime=off")
    check held("ch_runtime_off") == @["CHOICEMARKER main"]
    check run(binaryOf("ch_runtime_off"), "--entrypoint=tests").output ==
      "CHOICEMARKER main @[\"--entrypoint=tests\"]\n"
    # the control: the binary that holds the tests has their code, and the
    # selector's
    discard build("ch_multi", "-d:entrypoint=main,tests,tool")
    for symbol in ["runTests", "entryPrelude", "entryUsageError",
                   "parseSelector"]:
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
    # entries the build did not name are not there
    for name in ["fuzz-len", "solo", "nonesuch"]:
      r = run(exe, "--entrypoint=" & name)
      check r.code == 64
      check ("unknown entry '" & name & "'") in r.errors
      check "main, tests, tool" in r.errors
      check "CHOICEMARKER" notin r.output

  test "--entrypoint=list prints the entries for a person":
    let exe = build("ch_multi", "-d:entrypoint=main,tests,tool")
    let r = run(exe, "--entrypoint=list")
    check r.code == 0
    check r.errors == ""
    check "CHOICEMARKER" notin r.output        # nothing ran
    let text = r.output
    check text.startsWith("program: the entries of this binary")   # the program's name
    check "\nmain: run the program\n" in text
    check "\ntests: run the program's tests\n  protocol: test/2\n" in text
    check ("  " & qualifiedIn("choice/program", "t1") & "\n") in text
    check "\ntool: an entry of the program's own\n" in text
    check "fuzz-len" notin text and "solo" notin text
    # main comes first, then the entries in registration order
    check text.find("\nmain:") < text.find("\ntests:")
    check text.find("\ntests:") < text.find("\ntool:")
    # it takes no arguments
    let extra = run(exe, "--entrypoint=list", "x")
    check extra.code == 64
    check extra.output == ""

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
    m = refused("ch_bad_on", "-d:entrypointRuntime=on")
    check "takes only 'off'" in m
    m = refused("ch_bad_off", "-d:entrypointRuntime=off",
      "-d:entrypoint=tests")
    check "cannot be combined" in m
    # the controls: the fixed lists build
    check fileExists(build("ch_multi", "-d:entrypoint=main,tests,tool"))
    check fileExists(build("ch_solo", "-d:entrypoint=solo"))

  test "negative: select = and out = stop the compile and say what replaced them":
    for (knob, text) in [("select", "select = {compileTime}"),
                         ("select_runtime", "select = {runTime}"),
                         ("out", "out = true")]:
      let src = writeSource("knob_" & knob, """
import entrypoints
entryPoint "old", doc = "an entry written for an earlier version",
           """ & text & """:
  echo "OLD"
main:
  echo "MAIN"
""")
      # whether or not the build names the entry: the argument is refused
      for flags in [newSeq[string](), @["-d:entrypoint=main,old"]]:
        let m = refusedSource(src, "ch_knob_" & knob, flags)
        if knob.startsWith("select"):
          check "the select knob was removed" in m
          check "-d:entrypoint alone chooses a binary's entries" in m
          check "delete `select = ...`" in m
        else:
          check "`out = true` was removed" in m
          check "protocol = \"<id>\"" in m
    # the control: the same entry without the knob builds and runs
    let ok = writeSource("knob_none", """
import entrypoints
entryPoint "old", doc = "an entry written for an earlier version":
  echo "OLD"
main:
  echo "MAIN"
""")
    let r = compileProgram(ok, "ch_knob_none", ["-d:entrypoint=main,old"],
      [repoDir / "src"])
    checkpoint(r.output & r.errors)
    require r.code == 0
    check run(binaryOf("ch_knob_none"), "--entrypoint=old").output == "OLD\n"

  test "an entry a library enables by default joins main when the build names none":
    # A library of the program's own enables `tool` by default; `solo` is
    # an ordinary entry. No describeProgram, so this is the mechanism alone.
    let src = writeSource("by_default", """
import entrypoints
static: enableEntryByDefault("tool")
entryPoint "tool", doc = "an entry enabled by default":
  echo "DEFAULTMARKER tool ", entryArgs()
entryPoint "solo", doc = "an ordinary entry":
  echo "DEFAULTMARKER solo"
main:
  echo "DEFAULTMARKER main ", entryArgs()
""")
    template buildIt(name: string; flags: varargs[string]): string =
      block:
        let r = compileProgram(src, name, flags, [repoDir / "src"])
        checkpoint(r.output & r.errors)
        require r.code == 0
        binaryOf(name)
    let byDefault = buildIt("ch_by_default")
    let named = buildIt("ch_by_default_named", "-d:entrypoint=main,tool")
    check binaryHolds("ch_by_default", "DEFAULTMARKER tool")
    check not binaryHolds("ch_by_default", "DEFAULTMARKER solo")
    check binaryHolds("ch_by_default", "callAmongEntries")
    # the binary behaves exactly as one whose build names main and the
    # entry: the selector, the list, the unknown-entry message, the protocol
    # refusal (the program's name aside)
    for args in [newSeq[string](), @["a", "b"], @["--entrypoint=tool", "x"],
                 @["--entrypoint", "tool"], @["--entrypoint=main", "y"],
                 @["--entrypoint=list"], @["--entrypoint=solo"],
                 @["--entrypoint=tests"], @["--entrypoint"],
                 @["--entrypoint="], @["--exec-protocol=test/2"]]:
      let d = run(byDefault, args)
      let n = run(named, args)
      checkpoint(args.join(" "))
      check d.code == n.code
      check d.output == n.output
      check d.errors.replace("ch_by_default:", "<program>:") ==
        n.errors.replace("ch_by_default_named:", "<program>:")
    check run(byDefault, "--entrypoint=tool", "x").output ==
      "DEFAULTMARKER tool @[\"x\"]\n"
    check run(byDefault, "--entrypoint=main", "y").output ==
      "DEFAULTMARKER main @[\"y\"]\n"
    let unknown = run(byDefault, "--entrypoint=solo")
    check unknown.code == 64
    check "the entries of this binary are: main, tool" in unknown.errors
    # a build that names its entries holds exactly those
    let mainOnly = buildIt("ch_by_default_main", "-d:entrypoint=main")
    check not binaryHolds("ch_by_default_main", "DEFAULTMARKER tool")
    for symbol in ["entryPrelude", "parseSelector", "callAmongEntries"]:
      checkpoint(symbol)
      check not binaryHolds("ch_by_default_main", symbol)
    check run(mainOnly, "--entrypoint=tool").output ==
      "DEFAULTMARKER main @[\"--entrypoint=tool\"]\n"
    discard buildIt("ch_by_default_solo", "-d:entrypoint=solo")
    check not binaryHolds("ch_by_default_solo", "DEFAULTMARKER tool")
    check binaryHolds("ch_by_default_solo", "DEFAULTMARKER solo")

  test "negative: what enableEntryByDefault refuses":
    # after `main:`: the statement goes above it
    var m = refusedSource(writeSource("default_after_main", """
import entrypoints
main:
  echo "MAIN"
static: enableEntryByDefault("late")
"""), "ch_default_after_main")
    check "enableEntryByDefault('late') after `main:`" in m
    check "goes above `main:`" in m
    # after the entry was registered
    m = refusedSource(writeSource("default_after_entry", """
import entrypoints
entryPoint "tool":
  echo "TOOL"
static: enableEntryByDefault("tool")
main:
  echo "MAIN"
"""), "ch_default_after_entry")
    check "enableEntryByDefault('tool') after the entry was registered" in m
    # the tests entry, main and list
    for name in ["tests", "main", "list"]:
      m = refusedSource(writeSource("default_" & name, """
import entrypoints
static: enableEntryByDefault("""" & name & """")
main:
  echo "MAIN"
"""), "ch_default_" & name)
      if name == "tests":
        check "the tests entry is in a binary when its build names it" in m
      else:
        check ("'" & name & "' is not the name of an entry") in m
    # an entry enabled by default that no library registers
    m = refusedSource(writeSource("default_unregistered", """
import entrypoints
static: enableEntryByDefault("ghost")
main:
  echo "MAIN"
"""), "ch_default_unregistered")
    check "'ghost' was enabled by default" in m
    # an entry enabled by default that cannot be combined: the combining
    # rule holds for it as for a named one (nim-exec-protocols' registry)
    m = refusedSource(writeSource("default_alone", """
import entrypoints
static: enableEntryByDefault("alone")
entryPoint "alone", combinable = false:
  echo "ALONE"
main:
  echo "MAIN"
"""), "ch_default_alone")
    check "cannot be combined with any other entry point" in m
    check "alone" in m

  test "negative: a libFuzzer harness must be its binary's only entry":
    # nim-exec-protocols' registry refuses it: the harness's entry cannot
    # be combined (test_combining checks the message in full).
    let m = refused("ch_llvm_multi", "-d:llvmFuzzer", "--noMain",
      "--app:staticlib", "-d:entrypoint=main,fuzz-len")
    check "'fuzz-len' (nim-entrypoints' fuzzTarget \"len\" under " &
      "-d:llvmFuzzer (entrypoints/fuzz)) cannot be combined with any " &
      "other entry point in one executable" in m
    check "the entry point 'main'" in m
    let alone = refused("ch_llvm_main", "-d:llvmFuzzer", "--noMain",
      "--app:staticlib")
    check "pick the target with -d:entrypoint=fuzz-len" in alone
    # a list that names entries but no fuzz target holds no harness either
    let others = refused("ch_llvm_others", "-d:llvmFuzzer", "--noMain",
      "--app:staticlib", "-d:entrypoint=main,tests")
    check "pick the target with -d:entrypoint=fuzz-len" in others
    # the control: the harness alone builds (a static library libFuzzer's
    # own main links against)
    let r = compileProgram(fixture, "ch_llvm_alone", ["-d:llvmFuzzer",
      "--noMain", "--app:staticlib", "-d:entrypoint=fuzz-len"],
      [repoDir / "src"])
    checkpoint(r.output & r.errors)
    check r.code == 0
    # nim writes the static library to `-o:` as given (or with the
    # platform's `lib` prefix and `.a` suffix)
    var lib = binaryOf("ch_llvm_alone")
    if not fileExists(lib):
      lib = scratchRoot / "ch_llvm_alone" / "libch_llvm_alone.a"
    require fileExists(lib)
    check "LLVMFuzzerTestOneInput" in readFile(lib)

  test "every binary carries a note listing its entries' protocols":
    for (name, flags, ids) in [
        ("ch_default", newSeq[string](), newSeq[string]()),
        ("ch_tests", @["-d:entrypoint=tests"], @["test/2"]),
        ("ch_multi", @["-d:entrypoint=main,tests,tool"], @["test/2"]),
        ("ch_tool", @["-d:entrypoint=tool"], newSeq[string]()),
        ("ch_fuzz", @["-d:entrypoint=fuzz-len"], newSeq[string]())]:
      let exe = build(name, flags)
      checkpoint(name)
      check noteDocuments(exe) == 1
      check noteFoundInSection(exe)
      check noteIds(exe) == ids
    echo "  (checked here: the note's ", noteForm, "; not covered: its ",
      otherNoteForm, ")"
    when defined(macosx):
      # otool sees the note's section
      let commands = runProgram(tool("otool"), ["-l", binaryOf("ch_tests")])
      check commands.code == 0
      check "sectname __xproto\n   segname __TEXT\n" in commands.output
    else:
      # readelf sees an ELF note owned by EXECPROTO in its own section
      let notes = runProgram(tool("readelf"), ["-n", binaryOf("ch_tests")])
      check notes.code == 0
      check ".note.exec-protocols" in notes.output
      check "EXECPROTO" in notes.output

  test "the note survives strip":
    let src = build("ch_tests", "-d:entrypoint=tests")
    let stripped = scratchRoot / "ch_tests" / "stripped"
    let r = runProgram(tool("strip"), ["-o", stripped, src])
    check r.code == 0
    check noteFoundInSection(stripped)
    check noteIds(stripped) == @["test/2"]
    # the control: strip did remove something (the symbol table)
    check getFileSize(stripped) < getFileSize(src)

  test "the removed manifest define writes no file":
    # `-d:entrypointsManifest=<path>` named a file the compile wrote; the
    # note replaced it, and nothing reads the define any more. A build tool
    # that still passes it builds the same program and finds no file.
    let manifest = scratchRoot / "ch_manifest" / "entries.json"
    createDir(manifest.parentDir)
    if fileExists(manifest):
      removeFile(manifest)
    let exe = build("ch_manifest", "-d:entrypoint=main,tests,tool",
      "-d:entrypointsManifest=" & manifest)
    check not fileExists(manifest)
    check noteIds(exe) == @["test/2"]
    check run(exe, "--entrypoint=tool", "a").output ==
      "CHOICEMARKER tool @[\"a\"]\n"

  test "negative: no note without the section, or without nim-entrypoints":
    discard build("ch_tests", "-d:entrypoint=tests")
    let removed = scratchRoot / "ch_tests" / "removed"
    let r = runProgram(tool("objcopy"), ["--remove-section",
      noteSection, binaryOf("ch_tests"), removed])
    check r.code == 0
    check noteDocuments(removed) == 0
    check noteIds(removed).len == 0
    # the control: the binary it was made from has one
    check noteDocuments(binaryOf("ch_tests")) == 1
    # a Nim program that does not use nim-entrypoints
    let other = writeSource("ch_other", "echo \"no entries\"\n")
    let c = compileProgram(other, "ch_other", [], [])
    require c.code == 0
    check noteDocuments(binaryOf("ch_other")) == 0
