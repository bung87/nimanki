import std/[options, os]
import unittest
import nimanki/types
import nimanki/models/collection
import nimanki/package/[apkg, media]

proc checkFixture(collection: Collection, format: PackageFormat) =
  check collection.sourceFormat == format
  check collection.schemaVersion == (if format == pfLatest: 18 else: 11)
  check collection.notes.len == 2
  check collection.cards.len == 4
  check collection.revlog.len == 1
  # APKG export omits deletion graves; COLPKG retains the three fixture graves.
  check collection.graves.len == 0
  check collection.findModel("NimAnki Unicode 模型").isSome
  check collection.findDeck("NimAnki Fixture").isSome
  check collection.media.entries.len == 2
  check collection.readMedia("fixture-pixel.png").len > 0
  check collection.readMedia("fixture-tone.wav").len == 364

proc checkRoundTrip(original, reread: Collection) =
  check reread.notes == original.notes
  check reread.cards == original.cards
  check reread.revlog == original.revlog
  check reread.graves == original.graves
  check reread.models.len == original.models.len
  for model in original.models:
    let actual = reread.getModel(model.id)
    check actual.isSome
    check actual.get.name == model.name
    check actual.get.css == model.css
    check actual.get.fields.len == model.fields.len
    check actual.get.templates.len == model.templates.len
    for i in 0 ..< model.templates.len:
      check actual.get.templates[i].questionFormat == model.templates[i].questionFormat
      check actual.get.templates[i].answerFormat == model.templates[i].answerFormat
  check reread.decks.len == original.decks.len
  for deck in original.decks:
    let actual = reread.getDeck(deck.id)
    check actual.isSome
    check actual.get.name == deck.name
    check actual.get.filtered == deck.filtered
    check actual.get.configId == deck.configId
  check reread.deckConfigs.len == original.deckConfigs.len
  check reread.configEntries == original.configEntries
  check reread.tagEntries == original.tagEntries
  check reread.media.entries.len == original.media.entries.len
  for entry in original.media.entries:
    check reread.readMedia(entry.name) == original.readMedia(entry.name)

suite "official APKG fixtures":
  test "legacy Anki 26.9.4 package reads and round trips":
    let original = readApkg("tests/fixtures/legacy.apkg")
    checkFixture(original, pfLegacy2)
    let output = getTempDir() / "nimanki-legacy-roundtrip.apkg"
    if fileExists(output):
      removeFile(output)
    writeApkg(original, output)
    let reread = readApkg(output)
    checkRoundTrip(original, reread)
    removeFile(output)

  test "latest Anki 26.9.4 package reads and round trips":
    let original = readApkg("tests/fixtures/latest.apkg")
    checkFixture(original, pfLatest)
    let output = getTempDir() / "nimanki-latest-roundtrip.apkg"
    if fileExists(output):
      removeFile(output)
    writeApkg(original, output)
    let reread = readApkg(output)
    checkRoundTrip(original, reread)
    removeFile(output)

  test "empty collections write in both current formats":
    for format in [pfLegacy2, pfLatest]:
      let output = getTempDir() / ("nimanki-empty-" & $ord(format) & ".apkg")
      if fileExists(output):
        removeFile(output)
      var collection = newCollection()
      writeApkg(collection, output, format)
      let loaded = readApkg(output)
      check loaded.sourceFormat == format
      check loaded.notes.len == 0
      check loaded.cards.len == 0
      check loaded.media.entries.len == 0
      removeFile(output)

  test "legacy to latest conversion regenerates media integrity metadata":
    let original = readApkg("tests/fixtures/legacy.apkg")
    let output = getTempDir() / "nimanki-converted-latest.apkg"
    if fileExists(output):
      removeFile(output)
    writeApkg(original, output, pfLatest)
    let converted = readApkg(output)
    check converted.sourceFormat == pfLatest
    checkRoundTrip(original, converted)
    removeFile(output)
