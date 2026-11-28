import std/[os, streams]
import unittest
import nimanki/errors
import nimanki/serialization/protobuf
import nimanki/package/archive

suite "ZIP archives":
  test "streaming ZIP64 entries round trip":
    let path = getTempDir() / "nimanki-stream-test.zip"
    if fileExists(path):
      removeFile(path)
    let writer = createZipWriter(path)
    writer.addEntry("empty", newStringStream())
    writer.addEntry("meta", toBytes("hello\x00world"))
    var large = newSeq[byte](200000)
    for i in 0 ..< large.len:
      large[i] = byte(i mod 251)
    writer.addEntry("0", large)
    writer.close()

    let archive = openArchive(path)
    check archive.hasEntry("meta")
    check archive.readEntry("meta") == toBytes("hello\x00world")
    check archive.readEntry("empty").len == 0
    check archive.readEntry("0") == large
    archive.close()
    removeFile(path)

  test "duplicate names and malformed input are errors":
    let path = getTempDir() / "nimanki-invalid-test.zip"
    if fileExists(path):
      removeFile(path)
    let writer = createZipWriter(path)
    writer.addEntry("x", toBytes("one"))
    expect NimankiArchiveError:
      writer.addEntry("x", toBytes("two"))
    writer.abort()
    removeFile(path)
    writeFile(path, "not a zip")
    expect NimankiArchiveError:
      discard openArchive(path)
    removeFile(path)
