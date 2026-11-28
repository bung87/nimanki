import unittest
import nimanki

suite "public API":
  test "example note workflow":
    var collection = newCollection()
    var note = newNote(modelId = collection.models[0].id, fields = @["Front", "Back"])
    collection.addNote(note)
    check collection.notes[0].fields == @["Front", "Back"]
    check collection.cards.len == 1
