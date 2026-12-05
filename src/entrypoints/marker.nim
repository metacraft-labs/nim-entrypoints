## entrypoints/marker: read a binary's protocol marker without running it.
##
## Every binary whose main module has a ``main:`` block embeds its
## ``entrypoints/2`` document (``entrypoints``, "The list, the manifest and
## the marker"), without the entries' ``notes``, so a tool can tell which
## entries the binary holds and which command-line protocol it answers
## without executing it: a cross-compiled binary, or one a tool must not run
## to find out what it is.
##
## Layout
## ======
##
## The record is the same bytes on every target: an ELF note.
##
## ============ ================================================================
## bytes        content
## ============ ================================================================
## 4            ``namesz`` = 12, in the target's byte order
## 4            ``descsz``: the length of the descriptor, its NUL included
## 4            ``type`` = 1
## 12           ``"entrypoints"`` and a NUL
## ``descsz``   the descriptor: ``markerMagic`` (``nim-entrypoints-marker/1:``),
##              the document (UTF-8 JSON), a NUL; padded with NULs to a
##              multiple of 4
## ============ ================================================================
##
## It is placed in a section of its own, marked used so neither the compiler
## nor the linker drops it:
##
## * ELF: ``.note.entrypoints``, an allocated note section (``readelf -n``
##   prints it). ``strip`` keeps it, as it keeps ``.note.gnu.build-id``.
## * Mach-O: ``__TEXT,__entrypoints``.
## * PE (Windows): ``.epmark``.
## * Elsewhere (the js backend writes a string constant): no section.
##
## A reader looks for the ELF section first and falls back to scanning the
## file for the magic followed by ``{``, which finds the record in any object
## format. ``readMarker`` does both. An explicit removal of the section
## (``objcopy --remove-section``) or a packer that compresses the image
## removes the marker; the build's declaration or its manifest
## (``-d:entrypointsManifest=<path>``) must then say what the binary is.

import std/strutils
from ../entrypoints import markerMagic

type
  MarkerSource* = enum
    ## Where ``readMarker`` found the document.
    msNone = "none"
    msElfNote = "elf-note"
      ## The ``entrypoints`` note of the ELF section ``.note.entrypoints``.
    msScan = "scan"
      ## A scan of the file's bytes for the magic.
  Marker* = object
    document*: string
      ## The ``entrypoints/2`` document, or "" when the binary has none.
    source*: MarkerSource

const
  elfSectionName* = ".note.entrypoints"
  machoSectionName* = "__entrypoints"
    ## In the ``__TEXT`` segment.
  peSectionName* = ".epmark"
  noteName* = "entrypoints"
  noteType* = 1

proc readUint(data: string; at, size: int; bigEndian: bool): uint64 =
  ## An unsigned integer of ``size`` bytes at ``at``; 0 past the end.
  if at < 0 or size <= 0 or at + size > data.len:
    return 0
  for i in 0 ..< size:
    let b = uint64(ord(data[at + (if bigEndian: i else: size - 1 - i)]))
    result = (result shl 8) or b

proc documentAfterMagic(data: string; at: int): string =
  ## The document that follows the magic at ``at``, up to its NUL, when it
  ## looks like one (starts with ``{``); "" otherwise.
  let start = at + markerMagic.len
  if start >= data.len or data[start] != '{':
    return ""
  let stop = data.find('\0', start)
  if stop < 0:
    return ""
  data[start ..< stop]

proc elfNoteDocument(data: string): string =
  ## The document in the ``.note.entrypoints`` section of an ELF image, or
  ## "" when it is not an ELF image or has no such note.
  if data.len < 64 or not data.startsWith("\x7fELF"):
    return ""
  let wide = data[4] == '\x02'
  let big = data[5] == '\x02'
  let shoff = int(if wide: readUint(data, 0x28, 8, big)
                  else: readUint(data, 0x20, 4, big))
  let shentsize = int(readUint(data, if wide: 0x3A else: 0x2E, 2, big))
  let shnum = int(readUint(data, if wide: 0x3C else: 0x30, 2, big))
  let shstrndx = int(readUint(data, if wide: 0x3E else: 0x32, 2, big))
  if shoff <= 0 or shentsize <= 0 or shnum <= 0 or shstrndx >= shnum:
    return ""
  proc sectionAt(i: int): tuple[name, offset, size: int] =
    let h = shoff + i * shentsize
    result.name = int(readUint(data, h, 4, big))
    if wide:
      result.offset = int(readUint(data, h + 0x18, 8, big))
      result.size = int(readUint(data, h + 0x20, 8, big))
    else:
      result.offset = int(readUint(data, h + 0x10, 4, big))
      result.size = int(readUint(data, h + 0x14, 4, big))
  let strtab = sectionAt(shstrndx)
  for i in 0 ..< shnum:
    let s = sectionAt(i)
    let nameAt = strtab.offset + s.name
    if nameAt < 0 or nameAt >= data.len:
      continue
    let nameEnd = data.find('\0', nameAt)
    if nameEnd < 0 or data[nameAt ..< nameEnd] != elfSectionName:
      continue
    # The notes of the section.
    var p = s.offset
    let stop = min(s.offset + s.size, data.len)
    while p + 12 <= stop:
      let namesz = int(readUint(data, p, 4, big))
      let descsz = int(readUint(data, p + 4, 4, big))
      let ntype = int(readUint(data, p + 8, 4, big))
      let nameStart = p + 12
      let descStart = nameStart + (namesz + 3) div 4 * 4
      let next = descStart + (descsz + 3) div 4 * 4
      if namesz < 0 or descsz < 0 or next > stop:
        break
      if ntype == noteType and namesz == noteName.len + 1 and
          data[nameStart ..< nameStart + noteName.len] == noteName and
          data[descStart ..< min(descStart + markerMagic.len, data.len)] ==
            markerMagic:
        return documentAfterMagic(data, descStart)
      p = next
  ""

proc markerIn*(data: string): Marker =
  ## The marker in the bytes of a binary: the ELF note when the image is ELF
  ## and has it, else the first magic in the bytes that a document follows.
  let fromNote = elfNoteDocument(data)
  if fromNote.len > 0:
    return Marker(document: fromNote, source: msElfNote)
  var at = data.find(markerMagic)
  while at >= 0:
    let doc = documentAfterMagic(data, at)
    if doc.len > 0:
      return Marker(document: doc, source: msScan)
    at = data.find(markerMagic, at + 1)
  Marker(source: msNone)

proc readMarker*(path: string): Marker =
  ## The marker of the binary at ``path``. Raises ``IOError`` when the file
  ## cannot be read.
  markerIn(readFile(path))
