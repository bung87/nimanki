import std/[json, os, tempfiles]
import unittest
import nimanki/errors
import nimanki/types
import nimanki/package/[archive, apkg, media]
import nimanki/serialization/[protobuf, zstd]

proc rewritePackage(source, destination: string,
    change: proc(name: string, data: seq[byte]): tuple[name: string,
      data: seq[byte], keep: bool]) =
  if fileExists(destination):
    removeFile(destination)
  let archive = openArchive(source)
  let writer = createZipWriter(destination)
  try:
    for name in archive.entryNames:
      let changed = change(name, archive.readEntry(name))
      if changed.keep:
        writer.addEntry(changed.name, changed.data)
    writer.close()
  except:
    writer.abort()
    raise
  finally:
    archive.close()

suite "media error handling":
  test "malformed archive is rejected":
    let path = getTempDir() / "nimanki-malformed.apkg"
    writeFile(path, "not a zip")
    expect NimankiArchiveError:
      discard readApkg(path)
    removeFile(path)

  test "missing media is explicit and optionally inspectable":
    let path = getTempDir() / "nimanki-missing-media.apkg"
    rewritePackage("tests/fixtures/latest.apkg", path,
      proc(name: string, data: seq[byte]): auto =
        (name, data, name != "0"))
    expect NimankiMissingMediaError:
      discard readApkg(path)
    let collection = readApkg(path, allowMissingMedia = true)
    check missingMedia(collection.media) == @["fixture-pixel.png"]
    expect NimankiMissingMediaError:
      discard collection.readMedia("fixture-pixel.png")
    removeFile(path)

  test "latest media size and checksum mismatches are rejected":
    let path = getTempDir() / "nimanki-corrupt-media.apkg"
    rewritePackage("tests/fixtures/latest.apkg", path,
      proc(name: string, data: seq[byte]): auto =
        if name == "0":
          (name, compressZstd(toBytes("bad")), true)
        else:
          (name, data, true))
    let collection = readApkg(path)
    expect NimankiChecksumError:
      discard collection.readMedia("fixture-pixel.png")
    removeFile(path)

  test "malformed and unsafe legacy manifests are rejected":
    for unsafe in [false, true]:
      let path = getTempDir() / ("nimanki-manifest-" & $unsafe & ".apkg")
      rewritePackage("tests/fixtures/legacy.apkg", path,
        proc(name: string, data: seq[byte]): auto =
          if name != "media":
            return (name, data, true)
          if unsafe:
            var manifest = parseJson(data.toString())
            manifest["0"] = newJString("../escape")
            (name, toBytes($manifest), true)
          else:
            (name, toBytes("not json"), true))
      expect NimankiMediaError:
        discard readApkg(path)
      removeFile(path)

  test "latest package requires its media manifest":
    let path = getTempDir() / "nimanki-no-manifest.apkg"
    rewritePackage("tests/fixtures/latest.apkg", path,
      proc(name: string, data: seq[byte]): auto =
        (name, data, name != "media"))
    expect NimankiMediaError:
      discard readApkg(path)
    removeFile(path)

suite "media access and packaging":
  test "noncontiguous legacy indices read and reindex correctly":
    let path = getTempDir() / "nimanki-sparse-media.apkg"
    var names: JsonNode
    rewritePackage("tests/fixtures/legacy.apkg", path,
      proc(name: string, data: seq[byte]): auto =
        case name
        of "0": return ("2", data, true)
        of "1": return ("7", data, true)
        of "media":
          names = parseJson(data.toString())
          let mapped = %*{"2": names["0"].getStr, "7": names["1"].getStr}
          return (name, toBytes($mapped), true)
        else:
          return (name, data, true))
    let collection = readApkg(path)
    check collection.media.entries[0].index == 2
    check collection.media.entries[1].index == 7
    check collection.readMedia("fixture-pixel.png").len == 68
    let output = getTempDir() / "nimanki-reindexed-media.apkg"
    writeApkg(collection, output)
    let reread = readApkg(output)
    check reread.media.entries[0].index == 0
    check reread.media.entries[1].index == 1
    check reread.readMedia("fixture-pixel.png") == collection.readMedia("fixture-pixel.png")
    removeFile(path)
    removeFile(output)

  test "single and bulk extraction write expected bytes":
    let collection = readApkg("tests/fixtures/latest.apkg")
    let destination = createTempDir("nimanki-media-", "")
    collection.extractMedia("fixture-pixel.png", destination)
    check toBytes(readFile(destination / "fixture-pixel.png")) ==
      collection.readMedia("fixture-pixel.png")
    collection.extractAllMedia(destination)
    check toBytes(readFile(destination / "fixture-tone.wav")) ==
      collection.readMedia("fixture-tone.wav")
    removeDir(destination)
