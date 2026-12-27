## entrypoints: alternative entry points into a program's main module.
##
## A program writes its ordinary entry in a ``main:`` block. A library
## registers further entries with ``entryPoint``: running the program's tests,
## describing its command line, fuzzing a function, and so on. Which entries a
## binary holds is decided when it is compiled. By default a binary holds
## ``main`` alone, with the entries a library enables by default;
## ``-d:entrypoint=main,tests`` builds one that holds ``main`` and the tests,
## and chooses between them at run time.
##
## .. code-block:: nim
##   import entrypoints
##   import entrypoints/tests          # registers the "tests" entry
##
##   testCase "addition":
##     doAssert 1 + 1 == 2
##
##   main:
##     echo "the program"
##
## ``nim c prog.nim`` builds the program and nothing else: no test code, no
## selector. ``nim c -d:entrypoint=main,tests prog.nim`` builds a binary where
## ``prog`` runs ``main`` and ``prog --entrypoint=tests`` runs the tests.
## ``nim c -d:entrypoint=tests prog.nim`` builds a binary that holds the tests
## alone and takes the tests entry's arguments bare (``prog --list``).
##
## Registry
## ========
##
## Every ``entryPoint`` the compilation sees is recorded, in import order, in
## a compile-time table that is not part of the binary. ``main:`` closes the
## table and emits the dispatcher, so an ``entryPoint`` written after
## ``main:`` in the main module is a compile-time error (an entry that an
## imported library registers always comes first).
##
## Declaring an entry
## ==================
##
## .. code-block:: nim
##   entryPoint "tests", doc = "run the program's tests",
##              protocol = "test/2":
##     runAllTests(entryArgs())
##
## * The name is a literal matching ``[a-z][a-z0-9-]*``. ``main`` belongs to
##   the ``main:`` block and ``list`` to the list of entries.
## * ``protocol`` (optional) is the id of the machine protocol the entry
##   answers (see "Protocols" below), such as ``test/2``.
## * ``doc`` is the line the list shows; ``args`` describes the entry's
##   arguments for the list.
## * ``combinable`` (optional, ``true`` when not given) says whether the
##   entry can share an executable with other entry points; see "Combining
##   entry points" below.
## * The body is the whole of the entry's work. ``entryArgs()`` is its
##   arguments. It is the body of a ``proc (): int``: set ``result`` (or
##   ``return`` or ``quit``) to give the process's exit code.
## * A library packages an entry as a template or macro that expands to
##   ``entryPoint``. ``addEntryNote`` lets many modules contribute to one
##   entry's notes (every test of every module, for the tests entry), and
##   ``expectEntryNote`` makes the compile fail when a note or mark it names
##   is missing from that entry once ``main:`` closes the registry.
##
## Choosing the entries of a binary
## ================================
##
## At compile time, in the style of nim-chronicles: a binary holds the entries
## its build names and nothing of the others.
##
## * With no define the binary holds ``main`` only: no run-time selector, no
##   ``list`` entry, and no code of any other entry, except the entries a
##   library enables by default (``enableEntryByDefault``, which
##   ``describeProgram`` calls for its four self-description entries). Such
##   a binary holds them beside ``main``, with the selector and the list.
##   A build that names its entries, in any of the ways below, holds exactly
##   those: ``-d:entrypoint=main`` leaves them out.
## * ``-d:entrypoint=<name>[,<name>...]`` names the entries the binary holds.
##   ``main`` runs when no entry is selected if it is in the list; a list
##   without ``main`` names one entry. Every other entry's ``entryPoint``
##   expands to nothing (its body is not even type-checked, so a library's
##   other entries need not compile for this binary's target), and ``main:``'s
##   body is skipped when ``main`` is not in the list. A name that no entry
##   has stops the compile and lists the registered ones.
## * ``-d:entrypointRuntime=off`` is a synonym of ``-d:entrypoint=main``.
## * ``-d:testutils_test_build`` (the define nim-testutils' runner passes) is
##   read as ``-d:entrypoint=tests``; see ``entrypoints/tests``.
##
## A project usually names its entries in its configuration (``config.nims``,
## ``nim.cfg``, or its build declaration), for example
## ``-d:entrypoint=main,tests`` for development builds and nothing for a
## release.
##
## Combining entry points
## =======================
##
## Every entry point states whether it can be combined with other entry
## points in one executable. This module declares each entry the binary
## holds in nim-exec-protocols' registry (``addProgramEntry``) as the entry
## is registered: an ``entryPoint`` when it expands, ``main`` at ``main:``.
## Other libraries declare the entry points they put in a program there too
## (clispec declares ``main`` for the program's own command line), so the
## check names no library. Entries are combinable unless they say
## otherwise (``combinable = false``); a libFuzzer harness
## (``entrypoints/fuzz`` under ``-d:llvmFuzzer``) cannot be combined, since
## it replaces the program's ``main``. Two combinable entries of one name
## are one entry (clispec's ``main`` and this module's). An entry that
## cannot be combined must be the binary's only entry point: a compile that
## combines it with another stops, naming both entries, the libraries that
## declared them and where.
##
## Run time
## ========
##
## Only a binary that holds more than one entry has a run-time selector and
## the ``list`` entry. There the selector is the *first* argument,
## ``--entrypoint=<name>`` or ``--entrypoint <name>``. It is taken before
## ``main`` runs and the rest of the arguments belong to the entry
## (``entryArgs()``); with no selector ``main`` runs. Because it is only
## recognised first, it cannot collide with a program's own parameters. An
## unknown name prints an error naming the entries and exits with 64. A program
## with a clispec description declares the same parameter in it, as an
## internal one (``entrypoints/clispec``). ``--entrypoint=list`` prints the
## binary's entries, their docs and their notes, as text for a person.
##
## A binary that holds one entry has no selector: its arguments belong to
## that entry, bare.
##
## Protocols
## =========
##
## A machine protocol is a way for a tool to call a program: listing and
## running its tests, answering a shell's completion request, printing its
## command line as data. Each has an id, ``<name>/<major>`` (``test/2``), and
## a short specification of its arguments and its answer; the package
## nim-exec-protocols holds the ids this library knows and describes them.
## Every protocol is invoked one way::
##
##   <program> --exec-protocol=<id> <protocol arguments...>
##
## A tool learns which protocols a binary answers without running it: every
## binary whose main module has a ``main:`` block carries the **Executable
## Protocol Note**, a short text listing the ids, one per line, which
## nim-exec-protocols writes into the binary's file (an ELF note
## ``.note.exec-protocols``, a Mach-O section ``__TEXT,__xproto``, a PE
## section ``.xproto``) and reads back from it. The note lists the ids the
## binary's entries declare (``protocol = "<id>"``) and the ids ``main``
## answers itself (``addMainProtocol``, for a program whose own command line
## answers one, such as clispec's completion request).
##
## It is the program's one note. This module claims it when it is imported
## (nim-exec-protocols' ``claimNoteOwner``), so a library that answers a
## protocol itself adds its id to the program's ids (``addProgramProtocol``;
## ``addMainProtocol`` is the same) instead of writing a note. A library
## whose statement comes before ``import entrypoints`` cannot know that
## nim-entrypoints will come and writes the note itself; ``main:`` then
## writes nothing more when the binary answers exactly the ids that note
## lists, and otherwise stops the compile, saying to import this module
## before that statement.
##
## In every binary with a ``main:`` block, the first argument
## ``--exec-protocol=<id>`` selects the entry that answers ``id``, in a
## binary with one entry or several, and the protocol's arguments follow
## (``entryArgs()``; ``entryProtocol()`` is the id). An id that ``main``
## answers itself reaches ``main`` with every argument unchanged. Any other
## id, in a binary whose note lists none as well, exits with 64 and names
## the ids the binary answers: a tool that calls a protocol the binary does
## not answer (its declaration and the binary disagree) gets a usage error,
## never a run of the program with arguments it does not expect. Anywhere
## but first, ``--exec-protocol`` is an ordinary argument.

import std/[compilesettings, exitprocs, macros, os, strutils]
from exec_protocols/ids import isProtocolId, parseExecProtocolArgument,
  exitUsage, exitSoftware
from exec_protocols/registry import addProgramEntry, addProgramProtocol,
  claimNoteOwner, programProtocols, programNote

func parseEntryList(s: string): seq[string] =
  ## The names of ``-d:entrypoint=<name>[,<name>...]``, as written.
  for part in s.split(','):
    result.add(part.strip())

func entryListProblem(names: seq[string]): string =
  ## Why the ``-d:entrypoint`` list cannot be used, or "".
  for i, n in names:
    if n.len == 0:
      return "-d:entrypoint: an empty name in the list; write " &
        "-d:entrypoint=<name>[,<name>...]"
    if n == "list":
      return "-d:entrypoint: 'list' is the list of a binary's entries, " &
        "not an entry to build for; a binary with more than one entry has it"
    for j in 0 ..< i:
      if names[j] == n:
        return "-d:entrypoint: '" & n & "' is named twice"
  if names.len > 1 and "main" notin names:
    return "-d:entrypoint=" & names.join(",") & ": a binary with more " &
      "than one entry runs main when no entry is selected, so the list " &
      "names main too (or names one entry)"

const
  entrypointDefine {.strdefine: "entrypoint".} = ""
  entrypointRuntimeDefine {.strdefine: "entrypointRuntime".} = ""
  entryListGiven = entrypointDefine.len > 0
  enabledEntries*: seq[string] =
    when entrypointDefine == "true":
      # What Nim gives a bare `-d:entrypoint`.
      {.error: "-d:entrypoint needs a name: -d:entrypoint=<name>[,<name>...]".}
    elif entrypointRuntimeDefine == "off":
      when entryListGiven and entrypointDefine != "main":
        {.error: "-d:entrypointRuntime=off is -d:entrypoint=main; it " &
          "cannot be combined with -d:entrypoint=" & entrypointDefine.}
      else: @["main"]
    elif entrypointRuntimeDefine.len > 0:
      {.error: "-d:entrypointRuntime takes only 'off' (a synonym of " &
        "-d:entrypoint=main); name a binary's entries with " &
        "-d:entrypoint=<name>[,<name>...]".}
    elif entryListGiven: parseEntryList(entrypointDefine)
    elif defined(testutils_test_build): @["tests"]
    else: @["main"]
    ## The entries the build named; ``@["main"]`` when it named none. A
    ## build that names none also holds the entries libraries enable by
    ## default (``enableEntryByDefault``), which ``entryEnabled`` reports
    ## and this constant does not: they are known only once the library's
    ## statement has been compiled.
  defaultEntryList = not entryListGiven and
    entrypointRuntimeDefine.len == 0 and not defined(testutils_test_build)
    # Whether the build names no entries (no ``-d:entrypoint``, no
    # ``-d:entrypointRuntime=off``, not a build nim-testutils' runner made):
    # the binary holds ``main`` and the entries libraries enable by default.
  multiEntry* = enabledEntries.len > 1
    ## Whether the build named several entries, so that the binary has the
    ## run-time selector and the ``list`` entry. A build that names none
    ## has them too when a library enables an entry by default
    ## (``enableEntryByDefault``).
  onlyEntry* = (if enabledEntries.len == 1: enabledEntries[0] else: "")
    ## The one entry the build named, or "" when it named several.
  testutilsTestBuild* = defined(testutils_test_build) and not entryListGiven
    ## A build nim-testutils' runner made (``-d:testutils_test_build``
    ## without ``-d:entrypoint``): its tests entry keeps nim-testutils'
    ## behaviour (``entrypoints/tests``).

const listProblem = entryListProblem(enabledEntries)
when listProblem.len > 0:
  {.error: listProblem.}

const
  usageExitCode* = exitUsage
    ## 64, ``EX_USAGE``: an unknown or unusable entry, a protocol the binary
    ## does not answer, or protocol arguments the protocol does not define.
  answerWriteExitCode* = exitSoftware
    ## 70, ``EX_SOFTWARE``: an answer file cannot be written.

var defaultEntries {.compileTime.}: seq[string]
  ## The entries libraries enabled by default (``enableEntryByDefault``),
  ## in a build that names none; empty in every other build.

proc entryEnabled*(name: string): bool {.compileTime.} =
  ## Whether code for entry ``name`` belongs in this binary: the build
  ## names it, or it names no entry and a library enabled ``name`` by
  ## default.
  name in enabledEntries or name in defaultEntries

# ---------------------------------------------------------------------------
# The compile-time registry.
# ---------------------------------------------------------------------------

type
  EntryDef = object
    name: string
    doc: string
    args: string
    protocol: string
      ## The id of the protocol the entry answers, or "".
    sym: NimNode
    notes: seq[string]
    marks: seq[string]
      ## Facts a library recorded for ``expectEntryNote`` that the list does
      ## not show (``addEntryMark``).
    expected: seq[tuple[note, missing: string]]
      ## Notes or marks that must be among ``notes`` or ``marks`` when
      ## ``main:`` closes the registry, each with the compile error to give
      ## when it is not (``expectEntryNote``).

var
  entryRegistry {.compileTime.}: seq[EntryDef]
  registryClosed {.compileTime.}: bool

# nim-entrypoints writes the program's one Executable Protocol Note, in
# `main:`, where every id is known. It claims the note as soon as it is
# imported, so a library that answers a protocol itself and comes later
# (clispec's own command line, a test framework) adds its id to the
# program's ids (nim-exec-protocols' `addProgramProtocol`) instead of
# writing a note of its own. The ids `main` answers itself are those ids.
static:
  claimNoteOwner("nim-entrypoints", "entrypoints")

func validEntryName(name: string): bool =
  if name.len == 0 or name[0] notin {'a'..'z'}:
    return false
  for c in name:
    if c notin {'a'..'z', '0'..'9', '-'}:
      return false
  true

proc registryIndex(name: string): int {.compileTime.} =
  result = -1
  for i, e in entryRegistry:
    if e.name == name:
      return i

template registeredNames(): string =
  ## The names of every entry, `main` first. (A template, not a procedure:
  ## the compiler folds a call of a compile-time procedure whose arguments
  ## are constants, which would read the registry before it is filled.)
  var names = "main"
  for i in 0 ..< entryRegistry.len:
    names.add(", " & entryRegistry[i].name)
  names

const mainEntryBy* = "nim-entrypoints' main: (entrypoints)"
  ## How ``main:`` names itself when it declares the entry ``main`` in
  ## nim-exec-protocols' registry (see "Combining entry points" in the
  ## README).

func entryPointBy*(name: string): string =
  ## How ``entryPoint`` names itself when it declares the entry ``name`` in
  ## nim-exec-protocols' registry, unless the library passes its own ``by``
  ## to ``registerEntry``. One text per entry, the same at every
  ## declaration, as the registry asks.
  "nim-entrypoints' entryPoint \"" & name & "\" (entrypoints)"

proc registerEntry*(name, doc, args: string; protocol = "";
                    combinable = true; where: NimNode = nil; by = ""): int
    {.compileTime.} =
  ## Records an entry in the registry and returns its index. ``entryPoint``
  ## calls this; call it directly to register an entry whose code the library
  ## emits itself (see ``setEntryProc``). ``protocol`` is the id of the
  ## protocol the entry answers, or "".
  ##
  ## When this binary holds the entry (``entryEnabled``), it is also
  ## declared in nim-exec-protocols' registry (``addProgramEntry``) with
  ## ``combinable``, which says whether the entry can share an executable
  ## with other entry points; ``by`` names the library and statement that
  ## define it, for messages (``entryPointBy(name)`` when empty), and
  ## ``where`` is the node whose position the messages name. A combination
  ## that includes an entry that cannot be combined stops the compile there,
  ## whichever library declared the other entry.
  if registryClosed:
    error("entrypoints: entry '" & name & "' is registered after `main:`; " &
      "move the entryPoint above the `main:` block (an entry registered " &
      "by an imported library always comes first)")
  if not validEntryName(name):
    error("entrypoints: an entry name matches [a-z][a-z0-9-]*, got '" &
      name & "'")
  if name == "main":
    error("entrypoints: the name 'main' is reserved for the `main:` block")
  if name == "list":
    error("entrypoints: the name 'list' is reserved for the entry list " &
      "(--entrypoint=list)")
  if registryIndex(name) >= 0:
    error("entrypoints: entry '" & name & "' is registered twice")
  if protocol.len > 0:
    if not isProtocolId(protocol):
      error("entrypoints: entry '" & name & "': '" & protocol & "' is not " &
        "a protocol id (<name>/<major>, such as test/2)")
    if entryEnabled(name):
      for e in entryRegistry:
        if e.protocol == protocol and entryEnabled(e.name):
          error("entrypoints: the entries '" & e.name & "' and '" & name &
            "' both answer the protocol " & protocol & "; a binary holds " &
            "at most one of them")
  if entryEnabled(name):
    # Declared before `main:` adds ids or writes the note, as the registry
    # asks, so a combination it refuses is reported as one.
    addProgramEntry(name, (if by.len > 0: by else: entryPointBy(name)),
      combinable, where)
  entryRegistry.add(EntryDef(name: name, doc: doc, args: args,
    protocol: protocol))
  entryRegistry.high

proc enableEntryByDefault*(name: string) {.compileTime.} =
  ## Makes the entry ``name`` part of every binary whose build names no
  ## entries, beside ``main``: such a build holds ``main``, the run-time
  ## selector, the ``list`` entry and ``name``. A build that names its
  ## entries (``-d:entrypoint=...``, ``-d:entrypointRuntime=off``, or
  ## ``-d:testutils_test_build``) holds exactly those, so
  ## ``-d:entrypoint=main`` leaves ``name`` out. A library calls it in a
  ## ``static:`` block before it registers the entry, for an entry whose
  ## only purpose is to be in the program (``describeProgram`` does for its
  ## four). The entry must be combinable, since it shares the binary with
  ## ``main``, and cannot be ``tests``, which is in a binary only when its
  ## build names it. Calling it after ``main:`` or after the entry was
  ## registered stops the compile.
  if registryClosed:
    error("entrypoints: enableEntryByDefault('" & name & "') after " &
      "`main:`: the binary's entries are fixed when `main:` closes the " &
      "registry, so the statement that enables the entry (such as " &
      "describeProgram) goes above `main:`")
  if not validEntryName(name) or name in ["main", "list"]:
    error("entrypoints: enableEntryByDefault: '" & name & "' is not the " &
      "name of an entry a library registers")
  if name == "tests":
    # A test entry is in the binaries whose build asks for the tests;
    # `entrypoints/tests` and the nim-testutils compatibility modules
    # decide how to read the arguments from the list the build names.
    error("entrypoints: enableEntryByDefault: the tests entry is in a " &
      "binary when its build names it (-d:entrypoint=main,tests or " &
      "-d:entrypoint=tests), never by default")
  if registryIndex(name) >= 0:
    error("entrypoints: enableEntryByDefault('" & name & "') after the " &
      "entry was registered; call it before")
  if defaultEntryList and name notin defaultEntries:
    defaultEntries.add(name)

proc addMainProtocol*(id: string) {.compileTime.} =
  ## Declares that the program's ``main`` answers the protocol ``id``
  ## itself: its own command-line parser recognises
  ## ``--exec-protocol=<id>`` as its first argument. It adds ``id`` to the
  ## program's ids, as nim-exec-protocols' ``addProgramProtocol`` does,
  ## which is what a library that answers a protocol itself calls (clispec
  ## does for ``complete-request/1``), whether or not the program uses this
  ## library. When the binary holds ``main``, the program's ids are listed
  ## in its Executable Protocol Note, and a process started with
  ## ``--exec-protocol=<id>`` first runs ``main`` with every argument
  ## unchanged, unless an entry of the binary declares the same id, which
  ## then answers it. Call it in a ``static:`` block (or from a macro) before
  ## ``main:``.
  if registryClosed:
    error("entrypoints: addMainProtocol('" & id & "') after `main:`; the " &
      "note is written when `main:` closes the registry")
  if not isProtocolId(id):
    error("entrypoints: addMainProtocol: '" & id & "' is not a protocol id " &
      "(<name>/<major>, such as complete-request/1)")
  addProgramProtocol(id, "addMainProtocol")

proc addEntryNote*(name, note: string) {.compileTime.} =
  ## Adds a line to the notes the list shows for entry ``name`` (the tests
  ## entry lists each test's qualified name this way). The entry must have
  ## been registered.
  let i = registryIndex(name)
  if i < 0:
    error("entrypoints: addEntryNote: no entry '" & name & "'")
  if registryClosed:
    error("entrypoints: addEntryNote('" & name & "') after `main:`; the " &
      "list is written when `main:` closes the registry")
  entryRegistry[i].notes.add(note)

proc addEntryMark*(name, mark: string) {.compileTime.} =
  ## Records a fact about entry ``name`` that ``expectEntryNote`` can
  ## require and the list does not show. The entry must have been
  ## registered.
  let i = registryIndex(name)
  if i < 0:
    error("entrypoints: addEntryMark: no entry '" & name & "'")
  if registryClosed:
    error("entrypoints: addEntryMark('" & name & "') after `main:`")
  entryRegistry[i].marks.add(mark)

proc expectEntryNote*(name, note, missing: string) {.compileTime.} =
  ## Requires that entry ``name`` carry the note or mark ``note`` when
  ## ``main:`` closes the registry, and makes ``missing`` the compile error
  ## when it does not. The tests entry uses it for the test a
  ## ``-d:entrypointsTest=<name>`` build is for: only the end of the
  ## compilation knows that no module declared it. The entry must have been
  ## registered.
  let i = registryIndex(name)
  if i < 0:
    error("entrypoints: expectEntryNote: no entry '" & name & "'")
  if registryClosed:
    error("entrypoints: expectEntryNote('" & name & "') after `main:`; " &
      "the list is closed when `main:` closes the registry")
  entryRegistry[i].expected.add((note, missing))

proc setEntryProc*(index: int; sym: NimNode) {.compileTime.} =
  ## Gives entry ``index`` the procedure (taking nothing, returning ``int``,
  ## the exit code) that the dispatcher calls when it is chosen.
  entryRegistry[index].sym = sym

# ---------------------------------------------------------------------------
# Compile-time argument reading.
# ---------------------------------------------------------------------------

proc constString(n: NimNode; what: string): string {.compileTime.} =
  ## A string literal, or ``&`` of literals.
  case n.kind
  of nnkStrLit..nnkTripleStrLit:
    n.strVal
  of nnkInfix:
    if n[0].eqIdent("&"):
      constString(n[1], what) & constString(n[2], what)
    else:
      error("entrypoints: " & what & " is a string literal", n)
  of nnkPar:
    constString(n[0], what)
  else:
    error("entrypoints: " & what & " is a string literal", n)

type EntryOptions* = object
  ## What an ``entryPoint``-style macro call carries besides its body.
  doc*, args*: string
  protocol*: string
    ## ``protocol = "<id>"``, or "".
  combinable*: bool
    ## ``combinable = false`` for an entry that cannot share an executable
    ## with other entry points; true when not given.
  body*: NimNode

const
  selectRemovedMessage* = "the select knob was removed: an entry is in a " &
    "binary exactly when -d:entrypoint=<name>[,<name>...] names it, and " &
    "-d:entrypoint alone chooses a binary's entries; delete `select = ...`"
    ## The compile error for an ``entryPoint`` that still passes ``select``.
  outRemovedMessage* = "`out = true` was removed: an entry that writes a " &
    "machine answer answers a protocol (protocol = \"<id>\"), and the " &
    "protocol's own arguments name the answer file (test/2's --out=<path>)"
    ## The compile error for an ``entryPoint`` that still passes ``out``.

proc entryOptions*(rest: NimNode; macroName: string): EntryOptions
    {.compileTime.} =
  ## Reads ``doc = ".."``, ``args = ".."``, ``protocol = ".."``,
  ## ``combinable = true|false`` and the trailing body from the
  ## ``varargs[untyped]`` of an ``entryPoint``-style macro. ``select`` and
  ## ``out``, which earlier versions took, stop the compile with a message
  ## that says what replaced them.
  result.combinable = true
  for i in 0 ..< rest.len:
    let r = rest[i]
    if r.kind in {nnkExprEqExpr, nnkAsgn}:
      if r[0].eqIdent("doc"): result.doc = constString(r[1], "doc")
      elif r[0].eqIdent("args"): result.args = constString(r[1], "args")
      elif r[0].eqIdent("protocol"):
        result.protocol = constString(r[1], "protocol")
      elif r[0].eqIdent("combinable"):
        if r[1].eqIdent("true"): result.combinable = true
        elif r[1].eqIdent("false"): result.combinable = false
        else:
          error("entrypoints: " & macroName & ": combinable is true or " &
            "false, got " & r[1].repr, r[1])
      elif r[0].eqIdent("select"):
        error("entrypoints: " & macroName & ": " & selectRemovedMessage, r)
      elif r[0].repr == "out":
        # `out` is a keyword: the parser gives a type node, not an ident.
        error("entrypoints: " & macroName & ": " & outRemovedMessage, r)
      else:
        error("entrypoints: " & macroName & " takes doc, args, protocol " &
          "and combinable, not '" & r[0].repr & "'", r)
    elif i == rest.len - 1 and r.kind == nnkStmtList:
      result.body = r
    else:
      error("entrypoints: " & macroName & " is written " & macroName &
        " \"<name>\"[, doc = \"..\"][, args = \"..\"]" &
        "[, protocol = \"<id>\"][, combinable = false]: <body>", r)
  if result.body.isNil:
    error("entrypoints: " & macroName & " needs a body (a `:` block)")

# ---------------------------------------------------------------------------
# Run time: what the dispatcher and the entries use.
# ---------------------------------------------------------------------------

type EntrySelector* = tuple[name: string, taken: int]

proc parseSelector*(argv: openArray[string]): EntrySelector =
  ## The entry the first arguments select: ``--entrypoint=<name>`` (one
  ## argument taken) or ``--entrypoint <name>`` (two). ``taken`` is 0 when
  ## ``argv`` selects nothing.
  if argv.len > 0:
    if argv[0].startsWith("--entrypoint="):
      return (argv[0]["--entrypoint=".len .. ^1], 1)
    if argv[0] == "--entrypoint":
      if argv.len > 1:
        return (argv[1], 2)
      return ("", 1)

var
  protocolIds: seq[string]
    ## The ids this binary answers, as its note lists them; set by the
    ## dispatcher ``main:`` emits, before any entry runs. Empty when the
    ## note lists none: every protocol argument is then refused.
  protocolTargets: seq[string]
    ## The entry that answers each of ``protocolIds``; ``main`` for an id
    ## ``main`` answers itself.

proc setProtocolTable*(ids, targets: openArray[string]) =
  ## Records the protocols this binary answers and the entry that answers
  ## each. ``main:`` emits the call; a program does not call it.
  protocolIds = @ids
  protocolTargets = @targets

proc answeredProtocols*(): seq[string] =
  ## The ids this binary answers (those its note lists).
  protocolIds

type EntryCall* = object
  ## How the process was asked to run its entry.
  name*: string
    ## The entry that runs; "" when the arguments select none the binary has
    ## (the dispatcher refuses them).
  protocol*: string
    ## The protocol id of a first argument ``--exec-protocol=<id>``, or ""
    ## when the process was started without one.
  byProtocol*: bool
    ## The first argument was ``--exec-protocol=<id>`` (its id may be
    ## empty or malformed, and then no entry answers it).
  args*: seq[string]
    ## The entry's arguments: without the selector or the protocol
    ## argument, except that an id ``main`` answers itself leaves every
    ## argument to ``main``.

template callBySelector(argv: seq[string]) {.dirty.} =
  # The call of a binary with several entries: the one the selector names,
  # else `main`. Dirty, so that its expansion in `entryCall` is the code
  # written out there, with the same local names.
  let s = parseSelector(argv)
  result.name = if s.taken > 0: s.name else: "main"
  result.args = if s.taken < argv.len: argv[s.taken .. ^1] else: @[]

when defaultEntryList:
  var defaultEntriesCall: proc (argv: seq[string]): EntryCall {.nimcall.}
    # In a build that names no entries: nil while the binary holds `main`
    # alone, the selector once `main:` found that libraries enabled
    # entries by default (`useEntrySelector`). Only such a build declares
    # it, and a binary holds the selector's code only when `main:` installs
    # it.

  proc callAmongEntries(argv: seq[string]): EntryCall =
    callBySelector(argv)

  proc useEntrySelector() =
    # Gives a build that names no entries the run-time selector, because
    # libraries enabled entries by default. `main:`'s dispatcher makes the
    # call before it reads the arguments; code that runs earlier (an
    # imported module's top-level statements) sees no selector.
    defaultEntriesCall = callAmongEntries
else:
  proc useEntrySelector() = discard
    # `main:` names it in every build and calls it in none of these.

proc entryCall*(): EntryCall =
  ## Reads the process's arguments: which entry runs, under which protocol,
  ## and the entry's own arguments.
  let argv = commandLineParams()
  var id = ""
  if argv.len > 0 and parseExecProtocolArgument(argv[0], id):
    result.protocol = id
    result.byProtocol = true
    let i = protocolIds.find(id)
    if i < 0:
      result.args = argv[1 .. ^1]
    elif protocolTargets[i] == "main":
      result.name = "main"
      result.args = argv
    else:
      result.name = protocolTargets[i]
      result.args = argv[1 .. ^1]
    return
  when onlyEntry.len > 0:
    when defaultEntryList:
      # `main`, unless a library enabled an entry by default, which `main:`
      # learns and says by installing the selector.
      if not defaultEntriesCall.isNil:
        return defaultEntriesCall(argv)
    result = EntryCall(name: onlyEntry, args: argv)
  else:
    callBySelector(argv)

proc entryArgs*(): seq[string] =
  ## The arguments of the running entry: the process's arguments without
  ## the run-time selector or the protocol argument, when they were given.
  entryCall().args

proc entryProtocol*(): string =
  ## The protocol the running entry was invoked under
  ## (``--exec-protocol=<id>`` as the first argument), or "".
  entryCall().protocol

proc selectedEntry*(): string =
  ## The entry this process runs: the one the protocol argument or the
  ## selector names, else the binary's only one, else ``main``.
  entryCall().name

proc entryProgramName*(): string =
  ## The running program's file name, for messages.
  try:
    getAppFilename().extractFilename
  except OSError:
    "program"

proc exitImmediately*(code: int) {.noreturn.} =
  ## Ends the process now, without running exit procedures (a test framework's
  ## summary, for one), after flushing standard output and standard error.
  flushFile(stdout)
  flushFile(stderr)
  when defined(windows):
    proc cExit(code: cint) {.importc: "_exit", header: "<stdlib.h>", noreturn.}
  else:
    proc cExit(code: cint) {.importc: "_exit", header: "<unistd.h>", noreturn.}
  cExit(cint(code))

proc entryUsageError*(name, runtimeNames: string) {.noreturn.} =
  ## The message for a ``--entrypoint=<name>`` the binary cannot run.
  var msg = entryProgramName() & ": "
  if name.len == 0:
    msg.add("--entrypoint needs an entry name")
  else:
    msg.add("unknown entry '" & name & "'")
  msg.add("; the entries of this binary are: " & runtimeNames & " (a " &
    "binary holds the entries its build names with -d:entrypoint=)")
  stderr.writeLine(msg)
  quit(usageExitCode)

proc protocolUsageError*(id: string) {.noreturn.} =
  ## The message for a ``--exec-protocol=<id>`` the binary does not answer.
  let answered =
    if protocolIds.len > 0: "it answers: " & protocolIds.join(", ") &
      " (its Executable Protocol Note lists them)"
    else: "it answers no protocol (its Executable Protocol Note lists none)"
  stderr.writeLine(entryProgramName() & ": this program does not answer " &
    "the protocol '" & id & "'; " & answered)
  exitImmediately(usageExitCode)

proc refuseUnansweredProtocol*() =
  ## Run before the selected entry, in every binary: a first argument
  ## ``--exec-protocol=<id>`` whose id the binary does not answer exits
  ## with 64 (``protocolUsageError``), before any entry or ``main`` runs.
  let call = entryCall()
  if call.byProtocol and call.name.len == 0:
    protocolUsageError(call.protocol)

proc writeAnswer*(path, document: string) =
  ## Writes ``document`` (and a line break) to ``path`` whole: to a temporary
  ## file beside it, then renamed onto it, so ``path`` holds the whole
  ## document or nothing. When it cannot, names the path on standard error
  ## and exits with 70 (``answerWriteExitCode``).
  let tmp = path & ".tmp-" & $getCurrentProcessId()
  try:
    writeFile(tmp, document & "\n")
    moveFile(tmp, path)
  except CatchableError as e:
    try:
      if fileExists(tmp):
        removeFile(tmp)
    except CatchableError:
      discard
    stderr.writeLine(entryProgramName() & ": cannot write the answer file " &
      path.escape & ": " & e.msg)
    exitImmediately(answerWriteExitCode)

proc entryPrelude*(listText, runtimeNames: string) =
  ## Run before the selected entry in a binary that holds several entries,
  ## after ``refuseUnansweredProtocol``: handles ``--entrypoint=list`` and
  ## an empty or unknown name. Returns when the selected entry is one the
  ## dispatcher can run.
  let call = entryCall()
  if not call.byProtocol:
    let s = parseSelector(commandLineParams())
    if s.taken > 0:
      if s.name == "list":
        if call.args.len > 0:
          stderr.writeLine(entryProgramName() & ": --entrypoint=list " &
            "takes no arguments")
          exitImmediately(usageExitCode)
        stdout.write(listText)
        exitImmediately(0)
      if s.name.len == 0 or s.name notin runtimeNames.split(", "):
        entryUsageError(s.name, runtimeNames)

proc entryFinish*(code: int) =
  ## Ends the process with an entry's exit code when it is not 0.
  if code != 0:
    quit(code)

proc onEntryExit*(p: proc () {.closure.}) =
  ## Runs ``p`` when the process exits through ``quit`` (or returns from
  ## ``main``), not when ``exitImmediately`` ends it.
  addExitProc(p)

# ---------------------------------------------------------------------------
# JSON text.
# ---------------------------------------------------------------------------

func jsonQuote*(s: string): string =
  ## ``s`` as a JSON string, quotes included.
  result = "\""
  for c in s:
    case c
    of '"': result.add("\\\"")
    of '\\': result.add("\\\\")
    of '\n': result.add("\\n")
    of '\r': result.add("\\r")
    of '\t': result.add("\\t")
    elif c < ' ': result.add("\\u00" & toHex(ord(c), 2).toLowerAscii)
    else: result.add(c)
  result.add("\"")

# ---------------------------------------------------------------------------
# main: the dispatcher, the list, the note.
# ---------------------------------------------------------------------------

proc programNameOf(): string {.compileTime.} =
  querySetting(SingleValueSetting.projectName)

proc listText(entries: seq[EntryDef]; defaultName: string;
              mainIds: seq[string]): string {.compileTime.} =
  ## What ``--entrypoint=list`` prints: for a person, one entry per
  ## paragraph, its doc, its protocol, its arguments and its notes.
  result = programNameOf() & ": the entries of this binary (select one " &
    "with --entrypoint=<name> as the first argument; " & defaultName &
    " runs when none is selected)\n"
  for e in entries:
    result.add("\n" & e.name & ": " & e.doc & "\n")
    if e.protocol.len > 0:
      result.add("  protocol: " & e.protocol & "\n")
    elif e.name == "main":
      for id in mainIds:
        result.add("  protocol: " & id & "\n")
    if e.args.len > 0:
      result.add("  arguments: " & e.args & "\n")
    for n in e.notes:
      result.add("  " & n & "\n")

macro entryPoint*(name: static string; rest: varargs[untyped]): untyped =
  ## Registers the entry ``name`` and, when this binary holds it, defines
  ## its body as the procedure the dispatcher calls. See the module
  ## documentation.
  let o = entryOptions(rest, "entryPoint")
  let index = registerEntry(name, o.doc, o.args, o.protocol, o.combinable,
    o.body)
  if not entryEnabled(name):
    return newEmptyNode()
  let p = genSym(nskProc, "entry_" & name.replace('-', '_'))
  setEntryProc(index, p)
  result = newStmtList(newProc(name = p, params = [ident"int"], body = o.body,
    procType = nnkProcDef))

macro main*(rest: varargs[untyped]): untyped =
  ## The program's ordinary entry. ``main:`` closes the registry, embeds the
  ## binary's Executable Protocol Note and emits the dispatcher, so it comes
  ## after every ``entryPoint`` of the main module. ``main(doc = "..."):``
  ## sets the line the list shows. The body is the body of a procedure: its
  ## variables are local to it.
  var o = entryOptions(rest, "main")
  if o.protocol.len > 0:
    error("entrypoints: main takes no protocol; a program whose own " &
      "command line answers one declares it with addMainProtocol")
  if o.doc.len == 0:
    o.doc = "run the program"
  if registryClosed:
    error("entrypoints: `main:` is written once, and no entry's library may " &
      "come after it")
  registryClosed = true
  for e in entryRegistry:
    for x in e.expected:
      if x.note notin e.notes and x.note notin e.marks:
        error(x.missing)
  for n in enabledEntries:
    if n != "main" and registryIndex(n) < 0:
      error("entrypoints: -d:entrypoint names '" & n & "': no such entry; " &
        "the registered entries are: " & registeredNames())
  for n in defaultEntries:
    if registryIndex(n) < 0:
      error("entrypoints: '" & n & "' was enabled by default " &
        "(enableEntryByDefault) but no entry of that name was registered")
  let noteAt = if rest.len > 0: rest[^1] else: newEmptyNode()
  if "main" in enabledEntries:
    # `main` is registered here, so it is declared here: combinable, and
    # before the note is written (nim-exec-protocols' registry). Another
    # library's combinable `main` (clispec's own command line) is the same
    # entry; an entry that cannot be combined stops the compile.
    addProgramEntry("main", mainEntryBy, true, noteAt)
  let mainDef = EntryDef(name: "main", doc: o.doc)

  # The binary's entries, `main` first, then in registration order: those
  # the build named, and in a build that names none, those libraries
  # enabled by default.
  var held: seq[EntryDef]
  if "main" in enabledEntries:
    held.add(mainDef)
  for e in entryRegistry:
    if entryEnabled(e.name):
      held.add(e)
  var heldNames: seq[string]
  for e in held:
    heldNames.add(e.name)
  let defaultName =
    if "main" in enabledEntries: "main" else: enabledEntries[0]

  # The protocols: those the entries declare, then those main answers
  # itself and no entry declares (an entry's answer wins).
  var ids, targets: seq[string]
  for e in held:
    if e.protocol.len > 0:
      ids.add(e.protocol)
      targets.add(e.name)
  var mainIds: seq[string]
  if "main" in enabledEntries:
    for id in programProtocols():
      if id notin ids:
        ids.add(id)
        targets.add("main")
        mainIds.add(id)

  result = newStmtList()
  let mainProc = genSym(nskProc, "entrypointsMain")
  if "main" in enabledEntries:
    result.add newProc(name = mainProc, body = o.body)
  let mainCall = newCall(mainProc)

  # The note goes into every binary with a `main:`, listing no id when the
  # binary answers none; and every binary refuses a protocol argument whose
  # id its note does not list. It is the program's one note: when a library
  # wrote it before this module was imported, listing these same ids,
  # `programNote` returns nothing and that note stands; listing other ids,
  # the compile stops and says to import this module before that library's
  # statement (nim-exec-protocols' registry).
  let several = held.len > 1
    # `multiEntry`, or a build that names no entries and holds some that
    # libraries enabled by default.
  var dispatch = newStmtList(programNote("nim-entrypoints", ids, noteAt))
  if several and not multiEntry:
    # `entryCall` reads the selector only once it is installed.
    dispatch.add newCall(bindSym"useEntrySelector")
  if ids.len > 0:
    var idList = nnkBracket.newTree()
    var targetList = nnkBracket.newTree()
    for i in 0 ..< ids.len:
      idList.add newLit(ids[i])
      targetList.add newLit(targets[i])
    dispatch.add newCall(bindSym"setProtocolTable", idList, targetList)
  dispatch.add newCall(bindSym"refuseUnansweredProtocol")
  if several:
    dispatch.add newCall(bindSym"entryPrelude",
      newLit(listText(held, defaultName, mainIds)),
      newLit(heldNames.join(", ")))
  if several:
    var branches = nnkCaseStmt.newTree(newCall(bindSym"selectedEntry"))
    branches.add nnkOfBranch.newTree(newLit("main"), mainCall)
    for e in held:
      if e.name != "main" and not e.sym.isNil:
        branches.add nnkOfBranch.newTree(newLit(e.name), newStmtList(
          newCall(bindSym"entryFinish", newCall(e.sym))))
    branches.add nnkElse.newTree(newCall(bindSym"entryUsageError",
      newCall(bindSym"selectedEntry"), newLit(heldNames.join(", "))))
    dispatch.add branches
  elif held.len == 1 and held[0].name == "main":
    dispatch.add mainCall
  else:
    # `held[0]`, not a lookup by `onlyEntry`: a compile-time procedure
    # called with a constant is folded before the registry is filled.
    let e = held[0]
    if not e.sym.isNil:
      dispatch.add newCall(bindSym"entryFinish", newCall(e.sym))
  result.add nnkWhenStmt.newTree(nnkElifBranch.newTree(
    ident"isMainModule", dispatch))

macro entryMain*(callee: untyped): untyped =
  ## ``main:`` whose body is the call ``callee()``, for a program that
  ## already has its entry as a procedure (nim-testutils' ``programMain``).
  ## The procedure stays defined in every build; it is only called when the
  ## binary holds ``main``.
  result = newCall(bindSym"main", newStmtList(newCall(callee)))
