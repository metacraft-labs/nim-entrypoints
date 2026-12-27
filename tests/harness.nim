## Helpers the tests share: where the repository and its optional
## dependencies are, compiling a fixture with the Nim that runs the test, and
## running a program with a deadline. Nothing here mocks anything.

import std/[algorithm, json, os, osproc, strtabs, strutils]
from std/posix import dup, dup2, close
import exec_protocols/reader

const
  testsDir* = currentSourcePath().parentDir()
  repoDir* = testsDir.parentDir()
  scratchRoot* = repoDir / ".nimcache" / "test-builds"
    ## Where fixture builds go: inside the checkout, which `.gitignore` covers.

type RunResult* = object
  output*: string
    ## Standard output.
  errors*: string
    ## Standard error.
  code*: int
  timedOut*: bool

proc firstExistingDir(candidates: openArray[string]): string =
  for c in candidates:
    if c.len > 0 and dirExists(c):
      return c

proc execProtocolsPath*(): string =
  ## The `src` directory of nim-exec-protocols, the library's dependency:
  ## `ENTRYPOINTS_EXEC_PROTOCOLS_PATH`, else a checkout beside this one.
  ## Every fixture is compiled with it on the path.
  result = firstExistingDir([getEnv("ENTRYPOINTS_EXEC_PROTOCOLS_PATH"),
    repoDir.parentDir() / "nim-exec-protocols" / "src"])
  doAssert result.len > 0 and fileExists(result / "exec_protocols.nim"),
    "nim-exec-protocols is not on hand: set ENTRYPOINTS_EXEC_PROTOCOLS_PATH " &
    "to the `src` directory of nim-exec-protocols"

proc clispecPath*(): string =
  ## The directory to put on the Nim path to import clispec, an optional
  ## dependency: `ENTRYPOINTS_CLISPEC_PATH`, else a checkout beside this one.
  result = firstExistingDir([getEnv("ENTRYPOINTS_CLISPEC_PATH"),
    repoDir.parentDir() / "wt-cli-spec" / "src",
    repoDir.parentDir() / "nim-cli-spec" / "src"])
  doAssert result.len > 0, "clispec is not on hand: set " &
    "ENTRYPOINTS_CLISPEC_PATH to the `src` directory of nim-cli-spec"

proc nimbleDep*(name: string): string =
  ## A package's directory in the nimble package store, the newest by name.
  let pkgs = getHomeDir() / ".nimble" / "pkgs2"
  var found: seq[string]
  if dirExists(pkgs):
    for kind, path in walkDir(pkgs):
      if kind == pcDir and path.extractFilename.startsWith(name & "-"):
        found.add(path)
  if found.len > 0:
    found.sort()
    return found[^1]

proc depPath*(name, envVar: string; siblings: openArray[string]): string =
  ## Where a package is: the environment variable, else a checkout beside
  ## this one, else the nimble package store. Empty when nowhere.
  result = getEnv(envVar)
  if result.len > 0:
    return
  for s in siblings:
    if dirExists(repoDir.parentDir() / s):
      return repoDir.parentDir() / s
  result = nimbleDep(name)

proc testutilsPath*(): string =
  ## nim-testutils' checkout: `ENTRYPOINTS_TESTUTILS_PATH`, else a checkout
  ## beside this one, else the nimble package store.
  result = depPath("testutils", "ENTRYPOINTS_TESTUTILS_PATH",
    ["nim-testutils", "wt-testutils"])
  doAssert result.len > 0 and fileExists(result / "testutils" / "moduletests.nim"),
    "nim-testutils is not on hand: set ENTRYPOINTS_TESTUTILS_PATH to its checkout"

proc packagePaths*(): seq[string] =
  ## The packages nim-testutils needs (unittest2, stew, results):
  ## `ENTRYPOINTS_NIM_PATHS` (separated like `PATH`), else the nimble
  ## package store.
  let given = getEnv("ENTRYPOINTS_NIM_PATHS")
  if given.len > 0:
    for p in given.split(PathSep):
      if p.len > 0: result.add(p)
  for pkg in ["unittest2", "stew", "results"]:
    var present = false
    for p in result:
      if (p / (pkg & ".nim")).fileExists or dirExists(p / pkg):
        present = true
    if not present:
      let dir = nimbleDep(pkg)
      doAssert dir.len > 0, "the package '" & pkg & "' (needed by " &
        "nim-testutils) is not on hand: set ENTRYPOINTS_NIM_PATHS"
      result.add(dir)

var runCount = 0
  ## Numbers the files `runProgram` captures a run's streams in.

proc runProgram*(exe: string; args: openArray[string] = [];
                 input = ""; env: openArray[(string, string)] = [];
                 timeoutMs = 60_000): RunResult =
  ## Runs `exe` with `args`, feeds `input` to its standard input, and kills it
  ## (by the pid this started) after `timeoutMs`.
  ##
  ## The program's standard input, output and error are files, not pipes: a
  ## pipe this process read only after the program ended would stop a
  ## program that writes more than the pipe holds (64 KiB, or one page once
  ## the user's pipe quota is spent) until the deadline killed it. The files
  ## are given to the program by pointing this process's descriptors 0, 1
  ## and 2 at them while it starts (`poParentStreams`), then back.
  var environment = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    environment[k] = v
  for (k, v) in env:
    environment[k] = v
  let dir = scratchRoot / "runs"
  createDir(dir)
  inc runCount
  let stem = dir / ($getCurrentProcessId() & "-" & $runCount)
  writeFile(stem & ".in", input)
  let files = [open(stem & ".in", fmRead), open(stem & ".out", fmWrite),
    open(stem & ".err", fmWrite)]
  flushFile(stdout)
  flushFile(stderr)
  var saved: array[3, cint]
  for fd in 0 .. 2:
    saved[fd] = dup(cint(fd))
    doAssert saved[fd] >= 0 and dup2(getFileHandle(files[fd]), cint(fd)) >= 0
  var p: Process
  try:
    p = startProcess(exe, args = @args, env = environment,
      options = {poParentStreams})
  finally:
    for fd in 0 .. 2:
      discard dup2(saved[fd], cint(fd))
      discard close(saved[fd])
    for f in files:
      f.close()
  let code = p.waitForExit(timeoutMs)
  if p.running:
    result.timedOut = true
    p.kill()
    discard p.waitForExit(5000)
  p.close()
  result.output = readFile(stem & ".out")
  result.errors = readFile(stem & ".err")
  result.code = if result.timedOut: -1 else: code
  for ext in [".in", ".out", ".err"]:
    removeFile(stem & ext)

proc compileProgram*(source, name: string; flags: openArray[string] = [];
                     paths: openArray[string] = []): RunResult =
  ## Compiles `source` with the Nim that runs this test, hermetically,
  ## into `scratchRoot / name`, with nim-exec-protocols on the path and then
  ## `paths` (Nim searches them last-given first). Returns the compiler's
  ## output; the binary is `scratchRoot / name / name`. A binary left by an
  ## earlier run is removed first, so a refused compile leaves none.
  let dir = scratchRoot / name
  createDir(dir)
  if fileExists(dir / name):
    removeFile(dir / name)
  var args = @["c", "--hints:off", "--warnings:off", "--skipParentCfg",
    "--skipUserCfg", "--nimcache:" & (dir / "nimcache"),
    "-o:" & (dir / name), "--path:" & execProtocolsPath()]
  for p in paths:
    args.add("--path:" & p)
  for f in flags:
    args.add(f)
  args.add(source)
  result = runProgram(getCurrentCompilerExe(), args, timeoutMs = 600_000)

proc binaryOf*(name: string): string =
  scratchRoot / name / name

proc binaryHolds*(name, text: string): bool =
  ## Whether the compiled binary contains `text` (as `strings` would find it).
  readFile(binaryOf(name)).contains(text)

proc normalizeTimings*(s: string): string =
  ## unittest2 prints each suite's duration, `(0.00s)`; make runs comparable.
  var i = 0
  while i < s.len:
    if s[i] == '(' and i + 1 < s.len and s[i + 1] in {'0'..'9'}:
      let close = s.find("s)", i)
      if close > 0 and s[i + 1 ..< close].allCharsInSet({'0'..'9', '.'}):
        result.add("(Ns)")
        i = close + 2
        continue
    result.add(s[i])
    inc i

# ---------------------------------------------------------------------------
# The answer file of `test/2` (`--out=<path>`), and what a caller concludes
# from it.
# ---------------------------------------------------------------------------

proc answerFile*(name: string): string =
  ## A path for an answer file that does not exist yet, in a directory the
  ## test owns (the caller's side of the protocol: one new path per process).
  let dir = scratchRoot / "answers"
  createDir(dir)
  result = dir / (name & ".json")
  if fileExists(result):
    removeFile(result)

proc readAnswer*(path: string): string =
  ## The answer file's text, or "" when there is none.
  if fileExists(path): readFile(path) else: ""

type Verdict* = enum
  ## What a runner concludes about one test it ran alone in a process.
  vPassed = "passed"
  vSkipped = "skipped"
  vFailedAsExpected = "failed as expected"
    ## ``xfail``: a test declared expected to fail failed; the run does not
    ## fail.
  vFailed = "failed"
  vErrored = "errored"
    ## A usage error (64) or an unwritable answer path (70): not a test
    ## result.
  vCrashed = "crashed"

proc testVerdict*(code: int; answer, qualified: string): Verdict =
  ## The caller's table of `test/2`: the exit code and the result document
  ## together decide; neither alone makes a pass. Exit 0 goes with `pass`,
  ## `skip` and `xfail`, exit 1 with `fail`. A missing, empty,
  ## unparsable or unknown-schema document, one that does not name the test
  ## (by its qualified name), or one whose status disagrees with the exit
  ## code, is no answer, and no answer is a failure. (The runner that keeps
  ## this table lives outside this library; it is restated here so the tests
  ## can show that what the entry writes leads to the right conclusion.)
  if code == 64 or code == 70:
    return vErrored
  if code != 0 and code != 1:
    return vCrashed
  var status = ""
  if answer.len > 0:
    try:
      let doc = parseJson(answer)
      if doc{"schema"}.getStr == "test-result/2":
        for t in doc["tests"]:
          if t["qualified"].getStr == qualified:
            status = t["status"].getStr
    except CatchableError:
      status = ""
  if code == 1:
    return vFailed
  case status
  of "pass": vPassed
  of "skip": vSkipped
  of "xfail": vFailedAsExpected
  else: vFailed

# ---------------------------------------------------------------------------
# The Executable Protocol Note, read from a built binary.
# ---------------------------------------------------------------------------

proc noteIds*(exe: string): seq[string] =
  ## The protocol ids the binary's note lists, read with nim-exec-protocols'
  ## reader (every well-formed id, known to the reader or not).
  readExecProtocols(exe, ReadOptions(acceptUnknownIds: true)).ids

proc noteDocuments*(exe: string): int =
  ## How many valid notes the reader found in the binary (0: it has none).
  readExecProtocols(exe, ReadOptions(acceptUnknownIds: true)).documents.len

proc noteFoundInSection*(exe: string): bool =
  ## Whether the binary's note was read from a section (not by the scan).
  let p = readExecProtocols(exe)
  p.documents.len > 0 and not p.foundByScan

const entrypointsPrefix* = "entrypoints::"
  ## The package part of a test declared in this repository's fixtures.

proc qualifiedIn*(fixture, name: string): string =
  ## The qualified name of a test outside a suite in the fixture
  ## `tests/fixtures/<fixture>.nim` (`fixture` without `.nim`).
  entrypointsPrefix & "tests/fixtures/" & fixture & "::" & name

# ---------------------------------------------------------------------------
# A compiler whose `std/unittest` has a test-only mode.
#
# Some compilers' `std/unittest` (the metacraft-labs Nim fork's) has a mode
# of its own for a `-d:entrypoint=tests` build: its first `suite` or `test`
# declares the program's `tests` entry point, not combinable with any other,
# in nim-exec-protocols' registry. nim-entrypoints' tests entry declares
# `tests` too, so a test-only build that puts such a `suite` or `test` in a
# `tests:` block stops the compile, naming both. With a stock `std/unittest`
# the same program builds, and nim-entrypoints hands the block's tests the
# entry's filters. The tests that build such programs ask which compiler
# runs them, and expect the stop under the first.
# ---------------------------------------------------------------------------

const
  unittestTestsBy* = "std/unittest's suite and test"
    ## How the test-only `std/unittest` names itself in the registry's
    ## messages (the start of its `by`).
  entrypointsTestsBy* = "nim-entrypoints' entryPoint \"tests\" (entrypoints)"
    ## How nim-entrypoints' tests entry names itself in the same messages.

var unittestModeProbe = -1
  ## The probe's answer: -1 not asked yet, 0 no test-only mode, 1 one.

proc unittestHasTestOnlyMode*(): bool =
  ## Whether the compiler running this test has a `std/unittest` with the
  ## test-only mode. It exports the constant `unittestTestOnly` in a
  ## `-d:entrypoint=tests` build only, so the probe compiles
  ## `import std/unittest; static: doAssert declared(unittestTestOnly)` with
  ## that define, once per process. A compile that fails for any other
  ## reason than the assertion stops the test run: the probe must not read
  ## a broken compiler as a stock one.
  if unittestModeProbe < 0:
    let dir = scratchRoot / "unittest_mode_probe_src"
    createDir(dir)
    let source = dir / "probe.nim"
    writeFile(source, "import std/unittest\n" &
      "static: doAssert declared(unittestTestOnly)\n")
    let r = compileProgram(source, "unittest_mode_probe",
      ["-d:entrypoint=tests"])
    if r.code == 0:
      unittestModeProbe = 1
    else:
      # Only the probe's own assertion means "no mode": the compiler reports
      # it as an `AssertionDefect` that quotes the asserted expression.
      let said = r.output & r.errors
      doAssert "`declared(unittestTestOnly)`" in said and
        "[AssertionDefect]" in said,
        "the probe for std/unittest's test-only mode failed to compile " &
        "for another reason:\n" & said
      unittestModeProbe = 0
    echo "  (the compiler's std/unittest ",
      (if unittestModeProbe == 1: "has a" else: "has no"),
      " test-only mode: a test-only build of std/unittest tests in a " &
      "tests: block is expected to ",
      (if unittestModeProbe == 1: "stop the compile)" else: "build)")
  unittestModeProbe == 1

template checkCombinedTestsStop*(r: RunResult; name: string) =
  ## `r` is the compile, into `name`, of a test-only build that holds
  ## `std/unittest` tests in a `tests:` block under a compiler whose
  ## `std/unittest` has the test-only mode: it stopped, the message names
  ## both declarers of `tests` and says that `std/unittest`'s entry is the
  ## one that cannot be combined, and no binary was left.
  check r.code != 0
  check entrypointsTestsBy in r.output & r.errors
  check ("'tests' (" & unittestTestsBy) in r.output & r.errors
  check "cannot be combined with any other entry point" in
    r.output & r.errors
  check not fileExists(binaryOf(name))
