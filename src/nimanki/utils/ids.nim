## ID, GUID, field, tag, and checksum helpers compatible with Anki storage.

import std/[random, sha1, strutils]
import ./timestamps

const
  FieldSeparator* = '\x1f'
  Base91 = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&()*+,-./:;<=>?@[]^_`{|}~"

var
  lastGeneratedId = 0'i64
  randomInitialized = false

proc nextId*(): int64 =
  ## Return a process-local unique millisecond identifier.
  result = nowMillis()
  if result <= lastGeneratedId:
    result = lastGeneratedId + 1
  lastGeneratedId = result

proc newGuid*(): string =
  ## Return a ten-character base91 GUID suitable for a new note.
  if not randomInitialized:
    randomize()
    randomInitialized = true
  result = newString(10)
  for i in result.mitems:
    i = Base91[rand(Base91.len - 1)]

proc splitFields*(stored: string): seq[string] =
  ## Split the database representation of note fields.
  stored.split(FieldSeparator)

proc joinFields*(fields: openArray[string]): string =
  ## Join note fields using Anki's unit-separator representation.
  fields.join($FieldSeparator)

proc splitTags*(stored: string): seq[string] =
  ## Split Anki's space-delimited tag representation.
  stored.splitWhitespace()

proc joinTags*(tags: openArray[string]): string =
  ## Return canonical database tags, including Anki's surrounding spaces.
  if tags.len == 0:
    ""
  else:
    " " & tags.join(" ") & " "

proc stripHtmlMedia(text: string): string =
  ## Strip HTML tags and sound references for Anki's first-field checksum.
  result = newStringOfCap(text.len)
  var
    i = 0
    inTag = false
  while i < text.len:
    if not inTag and text[i] == '[' and i + 7 < text.len and
        text.continuesWith("[sound:", i):
      let close = text.find(']', i + 7)
      if close >= 0:
        i = close + 1
        continue
    case text[i]
    of '<':
      inTag = true
    of '>':
      inTag = false
    else:
      if not inTag:
        result.add text[i]
    inc i

proc fieldChecksum*(firstField: string): int64 =
  ## Return Anki's unsigned 32-bit checksum of a stripped first field.
  let digest = secureHash(stripHtmlMedia(firstField))
  result = 0
  let text = $digest
  for i in 0 ..< 8:
    result = (result shl 4) or int64(parseHexInt($text[i]))

proc checksumForFields*(fields: openArray[string]): int64 =
  ## Compute a note checksum, including the empty-first-field case.
  if fields.len == 0:
    fieldChecksum("")
  else:
    fieldChecksum(fields[0])
