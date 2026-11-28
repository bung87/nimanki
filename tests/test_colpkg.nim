import std/[options, os]
import unittest
import nimanki/types
import nimanki/models/collection
import nimanki/package/[colpkg, media]

suite "official COLPKG fixtures":
  for (name, format) in [("legacy", pfLegacy2), ("latest", pfLatest)]:
    test name & " whole-collection package preserves filtered decks and scheduling":
      let original = readColpkg("tests/fixtures/" & name & ".colpkg")
      check original.sourceFormat == format
      check original.notes.len == 2
      check original.cards.len == 4
      check original.revlog.len == 1
      check original.graves.len == 3
      check original.findModel("NimAnki Unicode 模型").isSome
      check original.findDeck("NimAnki Fixture").isSome
      let filtered = original.findDeck("NimAnki Filtered")
      check filtered.isSome
      check filtered.get.filtered
      check filtered.get.searchTerms.len > 0
      check filtered.get.searchTerms[0].search == "tag:fixture-review"
      check not filtered.get.reschedule

      let output = getTempDir() / ("nimanki-" & name & "-roundtrip.colpkg")
      if fileExists(output):
        removeFile(output)
      writeColpkg(original, output)
      let reread = readColpkg(output)
      check reread.notes == original.notes
      check reread.cards == original.cards
      check reread.revlog == original.revlog
      check reread.graves == original.graves
      check reread.findDeck("NimAnki Filtered").isSome
      check reread.findDeck("NimAnki Filtered").get.searchTerms == filtered.get.searchTerms
      check reread.configEntries == original.configEntries
      check reread.tagEntries == original.tagEntries
      check reread.readMedia("fixture-tone.wav") == original.readMedia("fixture-tone.wav")
      removeFile(output)
