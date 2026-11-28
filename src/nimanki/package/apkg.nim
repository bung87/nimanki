## Anki deck-package reading and writing. COLPKG uses the same container layout;
## `colpkg.nim` exposes the corresponding semantic entry points.

import std/[algorithm, os, streams, tempfiles]
import ../errors
import ../types
import ../models/collection as collection_ops
import ../database/[database, queries]
import ../serialization/[anki_proto, protobuf, zstd]
import ../utils/ids
import ./archive
import ./media

proc collectionFilename*(format: PackageFormat): string =
  ## Return the authoritative database member for a package version.
  case format
  of pfLegacy1: "collection.anki2"
  of pfLegacy2: "collection.anki21"
  of pfLatest: "collection.anki21b"
  of pfPreserve:
    raise newException(NimankiValidationError, "Preserve is not an archive member format")

proc detectPackageFormat*(archive: ArchiveReader): PackageFormat =
  ## Detect package format from optional metadata, then legacy member fallback.
  if archive.hasEntry("meta"):
    result = packageFormatFromProto(archive.readEntry("meta"))
  elif archive.hasEntry("collection.anki21"):
    result = pfLegacy2
  elif archive.hasEntry("collection.anki2"):
    result = pfLegacy1
  else:
    raise newException(NimankiArchiveError, "Archive has no Anki collection database")
  if not archive.hasEntry(collectionFilename(result)):
    raise newException(NimankiArchiveError,
      "Package metadata requires missing member " & collectionFilename(result))

proc readPackage*(path: string, allowMissingMedia = false): Collection =
  ## Shared APKG/COLPKG reader. Media bodies stay in the archive until requested.
  let archive = openArchive(path)
  var format: PackageFormat
  var mediaEntries: MediaCollection
  try:
    format = detectPackageFormat(archive)
    mediaEntries = loadMediaManifest(archive, format, allowMissingMedia)
    let stored = archive.readEntry(collectionFilename(format))
    let tempDir = createTempDir("nimanki-read-", "")
    let dbPath = tempDir / "collection.anki2"
    try:
      if format == pfLatest:
        let input = newStringStream(stored.toString())
        let output = newFileStream(dbPath, fmWrite)
        if output.isNil:
          raise newException(NimankiArchiveError, "Could not create temporary collection")
        try:
          decompressZstd(input, output)
        finally:
          input.close()
          output.close()
      else:
        writeFile(dbPath, stored.toString())
      let db = openCollection(dbPath, readOnly = true)
      try:
        let integrity = db.integrityCheck()
        if integrity != "ok":
          raise newException(NimankiDatabaseError,
            "Packaged collection fails SQLite integrity_check: " & integrity)
        result = db.loadCollection()
      finally:
        db.close()
    finally:
      removeDir(tempDir)
  finally:
    archive.close()
  result.sourceFormat = format
  result.sourcePath = path
  result.media = mediaEntries

proc readApkg*(path: string, allowMissingMedia = false): Collection =
  ## Read an Anki deck package in legacy1, legacy2, or latest format.
  readPackage(path, allowMissingMedia)

proc writePackage*(collection: Collection, path: string,
                   format = pfPreserve) =
  ## Write an APKG/COLPKG container atomically, preserving source format by default.
  var target = format
  if ord(target) == 0:
    target = collection.sourceFormat
  if ord(target) notin [ord(pfLegacy1), ord(pfLegacy2), ord(pfLatest)]:
    raise newException(NimankiUnsupportedError, "Invalid output package format")
  collection_ops.validate(collection)
  for entry in collection.media.entries:
    if entry.sourceKind == mskMissing:
      raise newMissingMediaError(entry.name, "Cannot export missing media: " & entry.name)

  let tempDir = createTempDir("nimanki-write-", "")
  let tempOutput = path & ".tmp-" & $nextId()
  var writer: StreamingZipWriter
  try:
    let dbPath = tempDir / "collection.anki2"
    writeCollection(collection, dbPath, if target == pfLatest: sv18 else: sv11)
    var mainCollectionPath = dbPath
    if target == pfLatest:
      mainCollectionPath = tempDir / "collection.zst"
      compressZstdFile(dbPath, mainCollectionPath)

    writer = createZipWriter(tempOutput)
    if target != pfLegacy1:
      writer.addEntry("meta", packageFormatToProto(target))
    writer.addFileEntry(collectionFilename(target), mainCollectionPath)
    if target != pfLegacy1:
      let dummyPath = tempDir / "dummy.anki2"
      writeCollection(newCollection(), dummyPath, sv11)
      writer.addFileEntry("collection.anki2", dummyPath)

    var entries = collection.media.entries
    entries.sort(proc(a, b: MediaEntry): int = cmp(a.index, b.index))
    for i in 0 ..< entries.len:
      let sourceEntry = entries[i]
      entries[i].index = i
      let content = collection.media.readMedia(sourceEntry)
      if content.len.uint64 > uint32.high:
        raise newException(NimankiMediaError,
          "Media exceeds Anki's uint32 size field: " & sourceEntry.name)
      entries[i].size = uint32(content.len)
      entries[i].sha1 = mediaSha1(content)
      if target == pfLatest:
        writer.addEntry($i, compressZstd(content))
      else:
        writer.addEntry($i, content)
    writer.addEntry("media", mediaManifest(entries, target))
    writer.close()
    moveFile(tempOutput, path)
  except:
    if not writer.isNil:
      writer.abort()
    if fileExists(tempOutput):
      removeFile(tempOutput)
    raise
  finally:
    removeDir(tempDir)

proc writeApkg*(collection: Collection, path: string, format = pfPreserve) =
  ## Write an Anki deck package in legacy1, legacy2, or latest format.
  writePackage(collection, path, format)
