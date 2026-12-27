## entrypoints/describe: a clispec program describes itself through entries.
##
## ``describeProgram(Tool)`` registers, for a program whose command line is
## described with clispec (``cliProgram(Tool, ...)``), the entries a package
## build, an installer or an editor calls on the binary it just built. Each
## answers a machine protocol, which the binary's Executable Protocol Note
## lists, so a tool finds them without running the program:
##
## ================= ======================= =========================== =====================================
## entry             protocol                arguments                   prints
## ================= ======================= =========================== =====================================
## ``complete``      ``complete-request/1``  ``<shell> <words...>``      the answer to a completion request
## ``completion``    ``completion-script/1`` ``<shell>``                 the shell's completion script
## ``help-json``     ``help-json/1``         ``[<subcommand words>...]`` the ``clispec-help/1`` document
## ``config-schema`` ``config-schema/1``     none                        the configuration file's JSON Schema
## ================= ======================= =========================== =====================================
##
## .. code-block:: nim
##   import clispec, entrypoints, entrypoints/[clispec, describe]
##
##   cliProgramWithEntryPoint(Tool, "tool"):
##     flag jobs is int, default = 4, key = "build.jobs"
##
##   describeProgram(Tool)
##
##   main:
##     discard Tool.load(entryArgs())
##
## A build that names no entries holds the four beside ``main``, since they
## can share the binary with it: ``describeProgram`` enables them by default
## (``enableEntryByDefault``), and the binary has the run-time selector and
## the ``list`` entry. A build that names its entries holds exactly those:
## ``-d:entrypoint=main`` builds ``main`` alone, and
## ``-d:entrypoint=main,complete`` ``main`` and the completion request.
##
## A tool calls them as protocols, ``tool --exec-protocol=help-json/1 run``;
## a person can also select them by name, ``tool --entrypoint=help-json
## run``. ``tool --exec-protocol=completion-script/1 zsh`` prints a zsh script
## that asks ``tool --exec-protocol=complete-request/1 zsh <words>`` for
## candidates, so the script matches the binary it was generated from and the
## program's own command line needs no ``completion`` word or ``__complete``
## handling of its own. The entries appear in no help screen, only in the
## binary's note and ``--entrypoint=list``.
##
## Exit codes: ``complete`` always exits with 0 (an unknown shell or a
## malformed request gets an empty answer, so a completion request never
## prints an error into a user's shell); the others exit with 64 when their
## arguments are not ones they take: a missing, extra or unknown shell, words
## that name no command, any argument to ``config-schema``.
##
## The ``config-schema`` document is a JSON Schema (draft 2020-12,
## https://json-schema.org/draft/2020-12) of the configuration file's
## content, which editors and language servers read for JSON, YAML and TOML
## files: ``$schema``, ``$id`` (the description's ``configSchema``, when it
## names one), and an object whose properties are the keys a configuration
## file can supply (the parameters whose ``sources`` include ``file``),
## dotted keys nested (``build.jobs`` is the property ``jobs`` of the object
## ``build``). Each key has its ``type`` (``array`` with ``items`` for a
## list), its closed value set as ``enum``, its ``default`` when it can be
## written as JSON and its help as ``description``. No key is required. A
## description that names a ``configSchema`` is one whose files clispec
## checks: such a file declares the identifier in a top-level ``schema``
## string and may hold an ``extensions`` table, and any other key is refused,
## so its objects carry ``"additionalProperties": false``.
##
## The ``entrypoint`` parameter that ``cliProgramWithEntryPoint`` declares is
## left out of every one of these.

import std/[json, strutils]
import clispec/[model, grammar, errors, parser, completion]
import ../entrypoints

const
  jsonSchemaDialect* = "https://json-schema.org/draft/2020-12/schema"
    ## The ``$schema`` of the ``config-schema`` document.
  completionWord* = "--exec-protocol=complete-request/1"
    ## The word the completion scripts call the program with: the protocol
    ## argument that selects the ``complete`` entry.

proc jsonType(t: CliConfigType): string =
  case t
  of cctString: "string"
  of cctInteger: "integer"
  of cctFloat: "number"
  of cctBool: "boolean"

proc jsonDefault(p: CliGrammarParam; value: var JsonNode): bool =
  ## The parameter's default as JSON of its configuration type, when it is
  ## written as a literal that has one.
  if not p.hasDefault or p.isList:
    return false
  let text = p.defaultText
  case p.configType
  of cctInteger:
    try:
      value = %parseBiggestInt(text)
      return true
    except ValueError:
      return false
  of cctFloat:
    try:
      value = %parseFloat(text)
      return true
    except ValueError:
      return false
  of cctBool:
    if text in ["true", "false"]:
      value = %(text == "true")
      return true
  of cctString:
    # A string literal, or a value of the closed set (an enum's).
    if p.defaultIsText or text in p.choices:
      value = %text
      return true

proc keySchema(p: CliGrammarParam): JsonNode =
  ## The schema of one key's value.
  var item = %*{"type": jsonType(p.configType)}
  if p.choices.len > 0:
    item["enum"] = %p.choices
  if p.isList:
    result = %*{"type": "array", "items": item}
  else:
    result = item
  var default: JsonNode
  if jsonDefault(p, default):
    result["default"] = default
  if p.help.len > 0:
    result["description"] = %p.help

proc newObjectSchema(closed: bool): JsonNode =
  result = %*{"type": "object", "properties": newJObject()}
  if closed:
    result["additionalProperties"] = %false

proc configJsonSchema*(g: CliGrammar): string =
  ## The ``config-schema`` document of a program's grammar: a JSON Schema
  ## (draft 2020-12) of its configuration file's content.
  let closed = g.configSchema.len > 0
  var root = newObjectSchema(closed)
  root["$schema"] = %jsonSchemaDialect
  if closed:
    root["$id"] = %g.configSchema
    root["properties"]["schema"] = %*{"type": "string",
      "const": g.configSchema,
      "description": "The configuration schema this file is written for"}
    root["properties"]["extensions"] = %*{"type": "object",
      "description": "Settings of extensions, which the program does not check"}
  var seen: seq[string]
  for p in g.params:
    if csFile notin p.sources or p.configKey.len == 0:
      continue
    if p.name == "entrypoint" and p.visibility == cvInternal:
      continue
    if p.configKey in seen:
      # Several parameters may share one key; the first declaration gives it.
      continue
    seen.add(p.configKey)
    let parts = p.configKey.split('.')
    var node = root
    for i in 0 ..< parts.len - 1:
      let props = node["properties"]
      if not props.hasKey(parts[i]) or props[parts[i]]{"type"}.getStr != "object":
        props[parts[i]] = newObjectSchema(closed)
      node = props[parts[i]]
    node["properties"][parts[^1]] = keySchema(p)
  # Members in the order a reader expects: `$schema` and `$id` first.
  var ordered = newJObject()
  ordered["$schema"] = root["$schema"]
  if root.hasKey("$id"):
    ordered["$id"] = root["$id"]
  for k, v in root:
    if k notin ["$schema", "$id"]:
      ordered[k] = v
  $ordered

proc describeUsage*(message: string): int =
  stderr.writeLine(message)
  usageExitCode

template describeProgram*(T: typedesc) =
  ## Registers the self-description entries for the clispec program ``T``,
  ## and enables them by default: a build that names no entries holds them
  ## beside ``main``.
  static:
    for name in ["complete", "completion", "help-json", "config-schema"]:
      enableEntryByDefault(name)
  entryPoint "complete",
             doc = "answer a shell's completion request",
             args = "<shell> <words...>", protocol = "complete-request/1":
    stdout.write(T.completionReply(entryArgs()))
  entryPoint "completion",
             doc = "print a shell's completion script",
             args = "<bash|zsh|fish|powershell>",
             protocol = "completion-script/1":
    let words = entryArgs()
    var shell: CliShell
    if words.len != 1 or not cliParseShell(words[0], shell):
      result = describeUsage("completion: expected one of: bash, zsh, " &
        "fish, powershell")
    else:
      stdout.write(T.completionScript(shell,
        options = CliOptions(completionEntry: completionWord)))
  entryPoint "help-json",
             doc = "print the machine-readable help (clispec-help/1)",
             args = "[<subcommand words>...]", protocol = "help-json/1":
    try:
      stdout.writeLine(T.helpJson(entryArgs()))
    except CliUsageError as e:
      result = describeUsage("help-json: " & e.msg)
  entryPoint "config-schema",
             doc = "print the configuration file's JSON Schema",
             protocol = "config-schema/1":
    if entryArgs().len > 0:
      result = describeUsage("config-schema: takes no arguments")
    else:
      stdout.writeLine(configJsonSchema(T.cliGrammar))
