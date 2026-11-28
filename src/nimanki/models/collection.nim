## In-memory collection construction, lookup, validation, and editing.

import std/[json, options, os, sha1, strutils, tables]
import ../errors
import ../types
import ../utils/[ids, timestamps]
import ./card
import ./deck
import ./model

proc newCollection*(): Collection =
  ## Construct an empty schema-11 collection with a Basic model and Default deck.
  let
    created = nowSeconds()
    model = newBasicModel(id = ModelId(nextId()))
  result = Collection(
    metadata: CollectionMetadata(
      id: 1, created: created, modified: nowMillis(),
      schemaModified: nowMillis(), version: 11,
      config: newJObject(), tags: newJObject()
    ),
    models: @[model],
    decks: @[newDeck("Default", DeckId(1))],
    deckConfigs: @[newDeckConfig(id = DeckConfigId(1))],
    sourceFormat: pfLegacy2,
    schemaVersion: 11
  )
  result.media.format = pfLegacy2

proc modelIndex*(collection: Collection, id: ModelId): int =
  ## Return a model's sequence index, or -1 when absent.
  for i, model in collection.models:
    if model.id == id:
      return i
  -1

proc deckIndex*(collection: Collection, id: DeckId): int =
  ## Return a deck's sequence index, or -1 when absent.
  for i, deck in collection.decks:
    if deck.id == id:
      return i
  -1

proc deckConfigIndex*(collection: Collection, id: DeckConfigId): int =
  ## Return a deck configuration's sequence index, or -1 when absent.
  for i, config in collection.deckConfigs:
    if config.id == id:
      return i
  -1

proc getModel*(collection: Collection, id: ModelId): Option[NoteModel] =
  ## Return a copy of the requested model.
  let i = collection.modelIndex(id)
  if i >= 0: some(collection.models[i]) else: none(NoteModel)

proc getDeck*(collection: Collection, id: DeckId): Option[Deck] =
  ## Return a copy of the requested deck.
  let i = collection.deckIndex(id)
  if i >= 0: some(collection.decks[i]) else: none(Deck)

proc findModel*(collection: Collection, name: string): Option[NoteModel] =
  ## Find a model by its case-sensitive display name.
  for model in collection.models:
    if model.name == name:
      return some(model)
  none(NoteModel)

proc findDeck*(collection: Collection, name: string): Option[Deck] =
  ## Find a deck by its `::`-separated display name.
  for deck in collection.decks:
    if deck.name == name:
      return some(deck)
  none(Deck)

proc addModel*(collection: var Collection, model: var NoteModel) =
  ## Add a model, assigning an ID when needed and rejecting duplicates.
  if model.id == ModelId(0):
    model.id = ModelId(nextId())
  if collection.modelIndex(model.id) >= 0:
    raise newException(NimankiValidationError, "Duplicate model ID " & $model.id)
  if model.name.len == 0:
    raise newException(NimankiValidationError, "Model name cannot be empty")
  collection.models.add model

proc addDeck*(collection: var Collection, deck: var Deck) =
  ## Add a deck, assigning an ID when needed and rejecting duplicates.
  if deck.id == DeckId(0):
    deck.id = DeckId(nextId())
  if collection.deckIndex(deck.id) >= 0:
    raise newException(NimankiValidationError, "Duplicate deck ID " & $deck.id)
  if deck.name.len == 0:
    raise newException(NimankiValidationError, "Deck name cannot be empty")
  collection.decks.add deck

proc addDeckConfig*(collection: var Collection, config: var DeckConfig) =
  ## Add a deck configuration, assigning an ID when needed.
  if config.id == DeckConfigId(0):
    config.id = DeckConfigId(nextId())
  if collection.deckConfigIndex(config.id) >= 0:
    raise newException(NimankiValidationError, "Duplicate deck-config ID " & $config.id)
  collection.deckConfigs.add config

proc clozeOrdinals(fields: seq[string]): seq[int32] =
  for field in fields:
    var pos = 0
    while pos < field.len:
      let start = field.find("{{c", pos)
      if start < 0:
        break
      var i = start + 3
      var number = 0
      var digits = 0
      while i < field.len and field[i] in Digits:
        number = number * 10 + (ord(field[i]) - ord('0'))
        inc i
        inc digits
      if digits > 0 and i + 1 < field.len and field[i] == ':' and field[i + 1] == ':':
        let ordinal = int32(number - 1)
        if ordinal >= 0 and ordinal notin result:
          result.add ordinal
        pos = i + 2
      else:
        pos = start + 3

proc shouldGenerate(model: NoteModel, requirement: CardRequirement,
                    fields: seq[string]): bool =
  proc nonEmpty(ord: uint32): bool =
    int(ord) < fields.len and fields[int(ord)].strip.len > 0
  case requirement.kind
  of 0: false
  of 1:
    for ord in requirement.fieldOrds:
      if nonEmpty(ord):
        return true
    false
  of 2:
    for ord in requirement.fieldOrds:
      if not nonEmpty(ord):
        return false
    true
  else:
    raise newException(NimankiValidationError,
      "Unknown card requirement kind " & $requirement.kind)

proc nextNewCardDue(collection: Collection): int32 =
  result = 0
  for card in collection.cards:
    if card.cardType == cardTypeNew and card.due >= result:
      result = card.due + 1

proc addNote*(collection: var Collection, note: var Note,
              deckId = DeckId(1), generateCards = true) =
  ## Validate and add a note, creating its ordinary or cloze cards by default.
  let mi = collection.modelIndex(note.modelId)
  if mi < 0:
    raise newException(NimankiValidationError, "Unknown model ID " & $note.modelId)
  if collection.decks.len > 0 and collection.deckIndex(deckId) < 0:
    raise newException(NimankiValidationError, "Unknown deck ID " & $deckId)
  if note.fields.len != collection.models[mi].fields.len:
    raise newException(NimankiValidationError,
      "Note has " & $note.fields.len & " fields; model requires " &
      $collection.models[mi].fields.len)
  for field in note.fields:
    if FieldSeparator in field:
      raise newException(NimankiValidationError,
        "A note field cannot contain the unit separator U+001F")
  for existing in collection.notes:
    if existing.id == note.id and note.id != NoteId(0):
      raise newException(NimankiValidationError, "Duplicate note ID " & $note.id)
  if note.id == NoteId(0):
    note.id = NoteId(nextId())
  if note.guid.len == 0:
    note.guid = newGuid()
  if note.modified == 0:
    note.modified = nowSeconds()
  note.sortField = note.fields[0]
  note.checksum = checksumForFields(note.fields)

  var generatedCards: seq[Card]
  if generateCards:
    var ords: seq[int32]
    if collection.models[mi].kind == 1:
      ords = clozeOrdinals(note.fields)
    elif collection.models[mi].requirements.len == 0:
      for tmpl in collection.models[mi].templates:
        ords.add int32(tmpl.ord)
    else:
      for requirement in collection.models[mi].requirements:
        if shouldGenerate(collection.models[mi], requirement, note.fields):
          ords.add int32(requirement.cardOrd)
    var due = collection.nextNewCardDue()
    for ord in ords:
      if collection.models[mi].kind != 1:
        var found = false
        for tmpl in collection.models[mi].templates:
          if tmpl.ord == int(ord):
            found = true
            break
        if not found:
          raise newException(NimankiValidationError,
            "Card requirement references unknown template " & $ord)
      var card = newCard(note.id, deckId, ord)
      card.id = CardId(nextId())
      card.modified = note.modified
      card.due = due
      inc due
      generatedCards.add card
  collection.notes.add note
  collection.cards.add generatedCards

proc addCard*(collection: var Collection, card: var Card) =
  ## Add an existing card row without generating review history.
  for note in collection.notes:
    if note.id == card.noteId:
      if collection.decks.len > 0 and collection.deckIndex(card.deckId) < 0:
        raise newException(NimankiValidationError, "Unknown deck ID " & $card.deckId)
      if card.id == CardId(0):
        card.id = CardId(nextId())
      if card.modified == 0:
        card.modified = nowSeconds()
      for existing in collection.cards:
        if existing.id == card.id:
          raise newException(NimankiValidationError, "Duplicate card ID " & $card.id)
      collection.cards.add card
      return
  raise newException(NimankiValidationError, "Unknown note ID " & $card.noteId)

proc validateMediaName*(name: string) =
  ## Reject non-flat or unsafe media filenames instead of writing traversal paths.
  if name.len == 0 or name in [".", ".."] or name.isAbsolute or
      '/' in name or '\\' in name or ':' in name or '\0' in name:
    raise newException(NimankiMediaError, "Unsafe Anki media filename: " & name)
  for c in name:
    if ord(c) < 32:
      raise newException(NimankiMediaError, "Control character in media filename")

proc nextMediaIndex(media: MediaCollection): int =
  result = 0
  for entry in media.entries:
    if entry.index >= result:
      result = entry.index + 1

proc addMedia*(collection: var Collection, name: string, data: seq[byte]) =
  ## Add in-memory media with size and SHA-1 calculated from the original bytes.
  validateMediaName(name)
  for entry in collection.media.entries:
    if entry.name == name:
      raise newException(NimankiValidationError, "Duplicate media name " & name)
  if data.len.uint64 > uint32.high:
    raise newException(NimankiMediaError, "Media exceeds Anki's uint32 size field")
  var text = newString(data.len)
  if data.len > 0:
    copyMem(text[0].addr, data[0].unsafeAddr, data.len)
  let digest = $secureHash(text)
  var sha = newSeq[byte](20)
  for i in 0 ..< 20:
    sha[i] = byte(parseHexInt(digest.substr(i * 2, i * 2 + 1)))
  collection.media.entries.add MediaEntry(
    name: name, index: collection.media.nextMediaIndex(),
    size: uint32(data.len), sha1: sha, sourceKind: mskMemory, data: data
  )

proc addMediaFile*(collection: var Collection, name, path: string) =
  ## Add file-backed media; export reads the file instead of retaining it in RAM.
  if not fileExists(path):
    raise newMissingMediaError(name, "Media file does not exist: " & path)
  let size = getFileSize(path)
  if size < 0 or size.uint64 > uint32.high:
    raise newException(NimankiMediaError, "Media exceeds Anki's uint32 size field")
  let bytes = cast[seq[byte]](readFile(path))
  collection.addMedia(name, bytes)
  collection.media.entries[^1].sourceKind = mskFile
  collection.media.entries[^1].filePath = path
  collection.media.entries[^1].data = @[]

proc validate*(collection: Collection) =
  ## Check identifiers, references, field counts, and media names before export.
  var noteIds, cardIds, modelIds, deckIds = initTable[int64, bool]()
  for model in collection.models:
    if model.id == ModelId(0) or modelIds.hasKey(int64(model.id)):
      raise newException(NimankiValidationError, "Invalid or duplicate model ID")
    modelIds[int64(model.id)] = true
  for deck in collection.decks:
    if deck.id == DeckId(0) or deckIds.hasKey(int64(deck.id)):
      raise newException(NimankiValidationError, "Invalid or duplicate deck ID")
    deckIds[int64(deck.id)] = true
  for note in collection.notes:
    if note.id == NoteId(0) or noteIds.hasKey(int64(note.id)):
      raise newException(NimankiValidationError, "Invalid or duplicate note ID")
    if not modelIds.hasKey(int64(note.modelId)):
      raise newException(NimankiValidationError, "Note references a missing model")
    if collection.models[collection.modelIndex(note.modelId)].fields.len != note.fields.len:
      raise newException(NimankiValidationError, "Note/model field count mismatch")
    noteIds[int64(note.id)] = true
  for card in collection.cards:
    if card.id == CardId(0) or cardIds.hasKey(int64(card.id)):
      raise newException(NimankiValidationError, "Invalid or duplicate card ID")
    if not noteIds.hasKey(int64(card.noteId)) or not deckIds.hasKey(int64(card.deckId)):
      raise newException(NimankiValidationError, "Card references a missing note or deck")
    cardIds[int64(card.id)] = true
  for review in collection.revlog:
    if not cardIds.hasKey(int64(review.cardId)):
      raise newException(NimankiValidationError, "Review references a missing card")
  for entry in collection.media.entries:
    validateMediaName(entry.name)
