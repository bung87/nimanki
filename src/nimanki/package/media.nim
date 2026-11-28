## Anki media manifests, lazy content access, and integrity checks.

import std/[json, os, sha1, strutils, tables]
import ../errors
import ../types
import ../models/collection as collection_ops
import ../serialization/[anki_proto, protobuf, zstd]
import ./archive

proc mediaSha1*(data: openArray[byte]): seq[byte] =
  ## Return the 20-byte SHA-1 digest used by latest Anki media manifests.
  let digest = $secureHash(toString(data))
  result = newSeq[byte](20)
  for i in 0 ..< 20:
    result[i] = byte(parseHexInt(digest.substr(i * 2, i * 2 + 1)))

proc parseLegacyManifest(data: openArray[byte]): seq[MediaEntry] =
  var root: JsonNode
  try:
    root = parseJson(toString(data))
  except JsonParsingError as error:
    raise (ref NimankiMediaError)(msg: "Invalid legacy media JSON: " & error.msg)
  if root.kind != JObject:
    raise newException(NimankiMediaError, "Legacy media manifest must be a JSON object")
  for key, value in root.fields:
    if value.kind != JString:
      raise newException(NimankiMediaError, "Media manifest value for " & key & " is not a filename")
    var index: int
    try:
      index = parseInt(key)
    except ValueError:
      raise newException(NimankiMediaError, "Invalid numeric media index: " & key)
    if index < 0:
      raise newException(NimankiMediaError, "Negative media index: " & key)
    result.add MediaEntry(name: value.getStr, index: index, sourceKind: mskArchive)

proc loadMediaManifest*(archive: ArchiveReader, format: PackageFormat,
                        allowMissing = false): MediaCollection =
  ## Parse a media manifest and verify entry presence without reading media bodies.
  result.archivePath = archive.path
  result.format = format
  if not archive.hasEntry("media"):
    if format == pfLatest:
      raise newException(NimankiMediaError, "Latest package is missing its media manifest")
    return
  let stored = archive.readEntry("media")
  var entries =
    if format == pfLatest:
      mediaEntriesFromProto(decompressZstd(stored))
    else:
      parseLegacyManifest(stored)
  var names, indices = initTable[string, bool]()
  for entry in entries.mitems:
    collection_ops.validateMediaName(entry.name)
    if names.hasKey(entry.name) or indices.hasKey($entry.index):
      raise newException(NimankiMediaError, "Duplicate media name or index in manifest")
    names[entry.name] = true
    indices[$entry.index] = true
    entry.archivePath = archive.path
    if format == pfLatest and entry.sha1.len != 20:
      raise newException(NimankiMediaError,
        "Latest media entry has no valid SHA-1: " & entry.name)
    if not archive.hasEntry($entry.index):
      if allowMissing:
        entry.sourceKind = mskMissing
      else:
        raise newMissingMediaError(entry.name,
          "Media entry " & $entry.index & " (" & entry.name & ") is missing from archive")
    result.entries.add entry

proc mediaManifest*(entries: openArray[MediaEntry], format: PackageFormat): seq[byte] =
  ## Encode a manifest for entries whose indices have already been assigned.
  if format == pfLatest:
    compressZstd(mediaEntriesToProto(entries))
  else:
    var root = newJObject()
    for entry in entries:
      root[$entry.index] = newJString(entry.name)
    toBytes($root)

proc findMedia*(media: MediaCollection, name: string): int =
  ## Return a media entry index in the manifest sequence, or -1.
  for i, entry in media.entries:
    if entry.name == name:
      return i
  -1

proc missingMedia*(media: MediaCollection): seq[string] =
  ## List filenames marked unavailable by an allow-missing import.
  for entry in media.entries:
    if entry.sourceKind == mskMissing:
      result.add entry.name

proc readMedia*(media: MediaCollection, entry: MediaEntry): seq[byte] =
  ## Read and verify one media file; unrelated entries remain unloaded.
  case entry.sourceKind
  of mskMemory:
    result = entry.data
  of mskFile:
    if not fileExists(entry.filePath):
      raise newMissingMediaError(entry.name, "Media file does not exist: " & entry.filePath)
    result = toBytes(readFile(entry.filePath))
  of mskArchive:
    let archive = openArchive(entry.archivePath)
    try:
      let stored = archive.readEntry($entry.index)
      result = if media.format == pfLatest: decompressZstd(stored) else: stored
    finally:
      archive.close()
  of mskMissing:
    raise newMissingMediaError(entry.name, "Media is missing: " & entry.name)
  if media.format == pfLatest:
    if result.len.uint64 != uint64(entry.size):
      raise (ref NimankiChecksumError)(msg:
        "Media size mismatch for " & entry.name & ": expected " & $entry.size &
        ", got " & $result.len)
    if mediaSha1(result) != entry.sha1:
      raise (ref NimankiChecksumError)(msg: "Media SHA-1 mismatch for " & entry.name)

proc readMedia*(collection: Collection, name: string): seq[byte] =
  ## Read one media file by manifest filename.
  let index = collection.media.findMedia(name)
  if index < 0:
    raise newMissingMediaError(name, "Media is not in the manifest: " & name)
  collection.media.readMedia(collection.media.entries[index])

proc extractMedia*(collection: Collection, name, destinationDir: string) =
  ## Extract one media file into `destinationDir` using its safe manifest name.
  createDir(destinationDir)
  writeFile(destinationDir / name, collection.readMedia(name).toString())

proc extractAllMedia*(collection: Collection, destinationDir: string) =
  ## Extract entries one at a time rather than preloading the complete media set.
  createDir(destinationDir)
  for entry in collection.media.entries:
    writeFile(destinationDir / entry.name, collection.media.readMedia(entry).toString())

proc verifyMedia*(media: MediaCollection, entry: MediaEntry) =
  ## Read and validate one entry, discarding its bytes after verification.
  discard media.readMedia(entry)
