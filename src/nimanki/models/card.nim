## Card constructor and scheduling constants.

import ../types
import ../utils/timestamps

const
  cardTypeNew* = 0'i32
  cardTypeLearning* = 1'i32
  cardTypeReview* = 2'i32
  cardTypeRelearning* = 3'i32
  queueNew* = 0'i32
  queueLearning* = 1'i32
  queueReview* = 2'i32
  queueSuspended* = -1'i32
  queueBuriedSched* = -2'i32
  queueBuriedUser* = -3'i32

proc newCard*(noteId: NoteId, deckId: DeckId, ord = 0'i32): Card =
  ## Construct an unreviewed card; `Collection.addNote` normally creates cards.
  Card(
    id: CardId(0), noteId: noteId, deckId: deckId, ord: ord,
    modified: nowSeconds(), cardType: cardTypeNew, queue: queueNew
  )
