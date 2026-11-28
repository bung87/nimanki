import std/[options, sequtils]
import unittest
import nimanki

suite "core models":
  test "new collection has usable defaults":
    let collection = newCollection()
    check collection.metadata.version == 11
    check collection.decks.len == 1
    check collection.deckConfigs.len == 1
    check collection.models.len == 1
    check collection.models[0].fields.mapIt(it.name) == @["Front", "Back"]
    check collection.findDeck("Default").isSome

  test "add note fills identity and generates cards":
    var collection = newCollection()
    var note = newNote(collection.models[0].id, @["Question", "Answer"], @["one", "two"])
    collection.addNote(note)
    check note.id != NoteId(0)
    check note.guid.len == 10
    check collection.notes.len == 1
    check collection.cards.len == 1
    check collection.cards[0].noteId == note.id
    check joinFields(collection.notes[0].fields) == "Question\x1fAnswer"
    check joinTags(collection.notes[0].tags) == " one two "

  test "normal requirements skip empty required fields":
    var collection = newCollection()
    var note = newNote(collection.models[0].id, @["", "Answer"])
    collection.addNote(note)
    check collection.cards.len == 0

  test "cloze note creates used ordinals":
    var collection = newCollection()
    collection.models[0].kind = 1
    var note = newNote(collection.models[0].id,
      @["{{c1::first}} and {{c3::third}}", "extra"])
    collection.addNote(note)
    check collection.cards.len == 2
    check collection.cards[0].ord == 0
    check collection.cards[1].ord == 2

  test "media is checksummed and validated":
    var collection = newCollection()
    collection.addMedia("image.png", @[0'u8, 1, 2, 255])
    check collection.media.entries[0].size == 4
    check collection.media.entries[0].sha1.len == 20
    expect NimankiMediaError:
      collection.addMedia("../escape", @[])

  test "invalid references are rejected":
    var collection = newCollection()
    var note = newNote(ModelId(999), @["a", "b"])
    expect NimankiValidationError:
      collection.addNote(note)

  test "failed card generation does not partially add a note":
    var collection = newCollection()
    collection.models[0].requirements[0].kind = 99
    var note = newNote(collection.models[0].id, @["a", "b"])
    expect NimankiValidationError:
      collection.addNote(note)
    check collection.notes.len == 0
    check collection.cards.len == 0
