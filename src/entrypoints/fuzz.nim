## entrypoints/fuzz: fuzz targets as entries.
##
## .. code-block:: nim
##   import entrypoints
##   import entrypoints/fuzz
##
##   fuzzTarget "parser":
##     init:                    # optional; runs before the test
##       warmUp()
##     discard parse(payload)   # `payload` holds the fuzzer's input bytes
##
##   main:
##     runTheProgram()
##
## The target is the entry ``fuzz-parser``.
##
## The entry is in a binary when its build names it:
## ``-d:entrypoint=fuzz-parser`` (the target alone, its arguments bare) or
## ``-d:entrypoint=main,fuzz-parser`` (with the program; select it with
## ``--entrypoint=fuzz-parser``).
##
## * Run (``prog [<file>]``, or ``prog --entrypoint=fuzz-parser [<file>]``
##   in a binary that also holds ``main``), the entry reads
##   its input from the file named by its first argument, or from standard
##   input, and runs the body once on it: the shape AFL-style fuzzers, and a
##   person reproducing a crash, use. ``payload`` is a ``seq[byte]`` (a
##   trailing newline is removed). An exception the body does not handle is
##   reported and aborts the process, so a fuzzer sees a crash.
## * ``nim c -d:llvmFuzzer --noMain -d:entrypoint=fuzz-parser prog.nim``
##   builds the libFuzzer harness instead: it exports
##   ``LLVMFuzzerTestOneInput`` (``payload`` is then an ``openArray[byte]``
##   over the fuzzer's buffer) and ``LLVMFuzzerInitialize``, which starts the
##   Nim runtime and runs ``init``. libFuzzer's own ``main`` calls them, so the
##   binary has no entry dispatcher. ``-d:llvmFuzzer`` without
##   ``-d:entrypoint=`` for a fuzz entry is an error. The harness replaces
##   the program's ``main``, so its entry declares itself not combinable in
##   nim-exec-protocols' registry, and a binary that holds another entry
##   point beside it (``main`` or another entry, or one another library
##   declares) stops the compile, naming both.
## * ``-d:honggfuzz`` with ``-d:llvmFuzzer`` selects honggfuzz's use of the same
##   exports.
##
## A binary's fuzz entries are listed with every other entry by
## ``--entrypoint=list`` (in a binary that holds several entries).

import std/[macros, strutils]
when not (defined(llvmFuzzer) and not defined(honggfuzz)):
  import system/ansi_c
import ../entrypoints

proc fuzzFailed*(exc: ref Exception) =
  ## Reports an exception the fuzzed code let escape and aborts the process.
  try:
    echo "Fuzzed code raised exception:" &
      " name=" & $exc.name & " msg=" & exc.msg & "\n" & $getStackTrace(exc)
  except Exception:
    echo "Fuzzed code raised exception"
  finally:
    when defined(llvmFuzzer) and not defined(honggfuzz):
      quit QuitFailure
    else:
      c_abort()

template fuzzGuard*(body: untyped) =
  ## Runs ``body``; an exception it does not handle fails the fuzz run.
  try:
    body
  except Exception as exc:
    fuzzFailed(exc)

proc readFuzzInput*(args: openArray[string]): seq[byte] =
  ## The bytes to fuzz with: the file named by ``args[0]``, else standard
  ## input, with a trailing newline removed.
  var input: string
  if args.len > 0:
    try:
      input = readFile(args[0])
    except IOError:
      echo "Error opening input stream"
      quit QuitFailure
  else:
    try:
      input = stdin.readAll()
    except IOError:
      echo "Error opening input stream"
      quit QuitFailure
  input.removeSuffix
  cast[seq[byte]](input)

template makeOpenArray*(data: ptr byte; len: int): untyped =
  ## The bytes libFuzzer hands over, as a view.
  toOpenArray(cast[ptr UncheckedArray[byte]](data), 0, len - 1)

when defined(clangfast) and not defined(llvmFuzzer):
  proc aflInit*() {.importc: "__AFL_INIT", noDecl.}
    ## Deferred instrumentation: place where the fork server can start.
  proc aflLoopImpl(count: cuint): cint {.importc: "__AFL_LOOP", noDecl.}
  template aflLoop*(body: untyped): untyped =
    ## Persistent mode: runs ``body`` repeatedly for AFL.
    while aflLoopImpl(1000) != 0:
      `body`
else:
  proc aflInit*() = discard
  template aflLoop*(body: untyped): untyped = `body`

proc NimMain() {.importc: "NimMain".}

proc splitFuzzBody*(body: NimNode): tuple[init, test: NimNode]
    {.compileTime.} =
  ## The ``init:`` block (if any) and the test statements of a fuzz body.
  ## A ``test:`` block is unwrapped.
  result.init = newStmtList()
  result.test = newStmtList()
  for st in body:
    if st.kind in {nnkCall, nnkCommand} and st.len == 2 and
        st[0].kind == nnkIdent and st[1].kind == nnkStmtList:
      if st[0].eqIdent("init"):
        result.init.add(st[1])
        continue
      if st[0].eqIdent("test"):
        result.test.add(st[1])
        continue
    result.test.add(st)

proc llvmHarness*(init, test: NimNode): NimNode {.compileTime.} =
  ## The libFuzzer exports for a target.
  let payloadId = ident"payload"
  let data = ident"data"
  let len = ident"len"
  let initProc = ident"LLVMFuzzerInitialize"
  let callProc = ident"LLVMFuzzerTestOneInput"
  let guard = bindSym"fuzzGuard"
  let nimMain = bindSym"NimMain"
  let mk = bindSym"makeOpenArray"
  result = quote do:
    proc `initProc`(): cint {.exportc: "LLVMFuzzerInitialize", dynlib.} =
      `nimMain`()
      `guard`:
        `init`
      return 0
    proc `callProc`(`data`: ptr byte; `len`: csize_t): cint
        {.exportc: "LLVMFuzzerTestOneInput", dynlib.} =
      template `payloadId`(): auto {.used.} = `mk`(`data`, int(`len`))
      `guard`:
        `test`
      return 0

func fuzzTargetBy*(name: string): string =
  ## How ``fuzzTarget`` names itself when it declares its entry in
  ## nim-exec-protocols' registry (an AFL-shape entry, combinable).
  "nim-entrypoints' fuzzTarget \"" & name & "\" (entrypoints/fuzz)"

func libFuzzerBy*(name: string): string =
  ## How ``fuzzTarget`` names itself when it declares its libFuzzer harness
  ## (``-d:llvmFuzzer``), which cannot be combined.
  "nim-entrypoints' fuzzTarget \"" & name & "\" under -d:llvmFuzzer " &
    "(entrypoints/fuzz)"

macro fuzzTarget*(name: static string; rest: varargs[untyped]): untyped =
  ## Declares the fuzz target ``name`` (the entry ``fuzz-<name>``); see the
  ## module documentation.
  let o = entryOptions(rest, "fuzzTarget")
  if o.protocol.len > 0:
    error("entrypoints: fuzzTarget answers no protocol; it takes doc and args")
  let entryName = "fuzz-" & name
  let (init, test) = splitFuzzBody(o.body)
  when defined(llvmFuzzer):
    # The harness replaces the program's `main` and its dispatcher, so the
    # entry cannot be combined with any other: nim-exec-protocols' registry
    # stops a compile that puts another entry point beside it (this
    # module's `main` or other entries, or another library's), naming both.
    discard registerEntry(entryName,
      if o.doc.len > 0: o.doc else: "fuzz target " & name & " (libFuzzer)",
      o.args, combinable = false, where = o.body,
      by = libFuzzerBy(name))
    if entryEnabled(entryName):
      result = llvmHarness(init, test)
    else:
      var targetNamed = false
      for e in enabledEntries:
        if e.startsWith("fuzz-"):
          targetNamed = true
      if not targetNamed:
        # Neither this target nor another one: the build would hold no
        # harness, only entries libFuzzer's own `main` never calls.
        error("entrypoints: -d:llvmFuzzer builds a libFuzzer harness, which " &
          "replaces the program's main: pick the target with " &
          "-d:entrypoint=" & entryName)
      # Another target is the harness; this one leaves no code.
      result = newEmptyNode()
  else:
    let doc = if o.doc.len > 0: o.doc else: "fuzz target " & name
    let args = if o.args.len > 0: o.args else: "[<input file>]"
    let index = registerEntry(entryName, doc, args, where = o.body,
      by = fuzzTargetBy(name))
    if not entryEnabled(entryName):
      return newEmptyNode()
    let p = genSym(nskProc, "fuzz_" & name.replace('-', '_'))
    setEntryProc(index, p)
    let payloadId = ident"payload"
    let guard = bindSym"fuzzGuard"
    let reader = bindSym"readFuzzInput"
    let argsProc = bindSym"entryArgs"
    result = quote do:
      proc `p`(): int =
        var `payloadId` {.inject.} = `reader`(`argsProc`())
        `guard`:
          `init`
          `test`
