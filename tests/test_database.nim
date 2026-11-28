import std/[json, options, os]
import unittest
import db_connector/db_sqlite
import nimanki/errors
import nimanki/types
import nimanki/models/[collection, note, revlog]
import nimanki/database/[database, queries]

proc tempCollectionPath(name: string): string =
  getTempDir() / ("nimanki-" & name & ".anki2")

proc populatedCollection(): Collection =
  result = newCollection()
  result.metadata.config = %*{"curDeck": 1, "future": {"kept": true}}
  result.metadata.tags = %*{"legacyTag": 7}
  result.models[0].extra["futureModel"] = %*{"answer": 42}
  var note = newNote(result.models[0].id, @["Front π", "Back 汉字"], @["tag", "日本語"])
  result.addNote(note)
  result.cards[0].cardType = 2
  result.cards[0].queue = 2
  result.cards[0].due = 12345
  result.cards[0].interval = 17
  result.cards[0].factor = 2750
  result.cards[0].data = "custom-card-data"
  result.revlog.add newRevlogEntry(result.cards[0].id, 4, 17, 10, 2750,
    1600000000123'i64, 1, ReviewId(1600000000123'i64))
  result.graves.add newGrave(999888777, 1, -1)

suite "SQLite connections":
  test "create, reopen, integrity check, and idempotent close":
    let path = tempCollectionPath("connection-test")
    if fileExists(path):
      removeFile(path)
    var db = createCollection(path, sv11)
    db.close()
    db.close()
    db = openCollection(path, readOnly = true)
    check db.schemaVersion == 11
    check db.integrityCheck() == "ok"
    db.close()
    removeFile(path)

  test "missing and malformed databases are rejected":
    let path = tempCollectionPath("does-not-exist")
    if fileExists(path):
      removeFile(path)
    expect NimankiDatabaseError:
      discard openCollection(path)
    check not fileExists(path)
    writeFile(path, "not sqlite")
    expect NimankiDatabaseError:
      discard openCollection(path)
    removeFile(path)

  test "unsupported schema is rejected":
    let path = tempCollectionPath("unsupported")
    if fileExists(path):
      removeFile(path)
    let db = createCollection(path, sv11)
    db.conn.exec(sql"UPDATE col SET ver=99")
    db.close()
    expect NimankiUnsupportedError:
      discard openCollection(path)
    removeFile(path)

suite "collection persistence":
  test "schema 11 preserves entities, scheduling, and unknown JSON":
    let path = tempCollectionPath("schema11-roundtrip")
    if fileExists(path):
      removeFile(path)
    let original = populatedCollection()
    writeCollection(original, path, sv11)
    let db = openCollection(path, readOnly = true)
    let loaded = db.loadCollection()
    check loaded.notes == original.notes
    check loaded.cards == original.cards
    check loaded.revlog == original.revlog
    check loaded.graves == original.graves
    check loaded.models[0].name == original.models[0].name
    check loaded.models[0].extra["futureModel"] == original.models[0].extra["futureModel"]
    check loaded.decks == original.decks
    check loaded.deckConfigs == original.deckConfigs
    check loaded.metadata.config == original.metadata.config
    check loaded.metadata.tags == original.metadata.tags
    db.close()
    removeFile(path)

  test "schema 18 preserves normalized models, decks, config, and nullable tags":
    let path = tempCollectionPath("schema18-roundtrip")
    if fileExists(path):
      removeFile(path)
    var original = populatedCollection()
    original.schemaVersion = 18
    original.metadata.version = 18
    original.configEntries = @[
      ConfigEntry(key: "custom", usn: -1, mtimeSecs: 123, value: @[0x08'u8, 0x01])
    ]
    original.tagEntries = @[
      TagEntry(tag: "nullConfig", usn: -1, collapsed: false, hasConfig: false),
      TagEntry(tag: "withConfig", usn: 2, collapsed: true, hasConfig: true,
        config: @[0x08'u8, 0x01])
    ]
    writeCollection(original, path, sv18)
    let db = openCollection(path, readOnly = true)
    let loaded = db.loadCollection()
    check loaded.schemaVersion == 18
    check loaded.notes == original.notes
    check loaded.cards == original.cards
    check loaded.revlog == original.revlog
    check loaded.graves == original.graves
    check loaded.models[0].name == original.models[0].name
    check loaded.models[0].css == original.models[0].css
    check loaded.models[0].fields.len == 2
    check loaded.models[0].templates[0].questionFormat == "{{Front}}"
    check loaded.decks[0].name == "Default"
    check loaded.deckConfigs[0].newPerDay == original.deckConfigs[0].newPerDay
    check loaded.configEntries == original.configEntries
    check loaded.tagEntries == original.tagEntries
    db.close()
    removeFile(path)

  test "database note and card operations":
    let path = tempCollectionPath("crud")
    if fileExists(path):
      removeFile(path)
    let original = populatedCollection()
    writeCollection(original, path, sv11)
    let db = openCollection(path)
    var note = newNote(original.models[0].id, @["Second", "Answer"])
    db.addNote(note)
    check db.getNote(note.id).isSome
    check db.getCards().len == 2
    note.fields[1] = "Updated"
    note.modified = 1234567
    db.updateNote(note)
    check db.getNote(note.id).get.fields[1] == "Updated"
    var card = db.getCards()[1]
    card.due = 777
    db.updateCard(card)
    check db.getCard(card.id).get.due == 777
    var orphan = card
    orphan.id = CardId(0)
    orphan.deckId = DeckId(-99)
    expect NimankiValidationError:
      db.addCard(orphan)
    check db.getCards().len == 2
    db.close()
    removeFile(path)

  test "failed bulk save rolls back":
    let path = tempCollectionPath("rollback")
    if fileExists(path):
      removeFile(path)
    var original = populatedCollection()
    writeCollection(original, path, sv11)
    let db = openCollection(path)
    var broken = original
    var duplicate = original.revlog[0]
    duplicate.timeMs = 999
    broken.revlog.add duplicate
    expect NimankiDatabaseError:
      db.saveCollection(broken)
    check db.getNotes() == original.notes
    check db.getReviewLog() == original.revlog
    db.close()
    removeFile(path)

  test "read-only connections reject writes":
    let path = tempCollectionPath("readonly")
    if fileExists(path):
      removeFile(path)
    let original = populatedCollection()
    writeCollection(original, path, sv11)
    let db = openCollection(path, readOnly = true)
    expect NimankiDatabaseError:
      db.saveCollection(original)
    db.close()
    removeFile(path)
