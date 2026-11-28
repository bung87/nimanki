## Typed collection queries and transactional persistence for both schema families.

import std/[json, options, os, strutils]
import db_connector/db_sqlite
import ../errors
import ../types
import ../models/collection as collection_ops
import ../serialization/[json as anki_json, anki_proto, protobuf]
import ../utils/[ids, timestamps]
import ./database
import ./schema

proc int32Value(text: string): int32 =
  let value = parseBiggestInt(text)
  if value < int32.low or value > int32.high:
    raise newException(NimankiSchemaError, "SQLite integer exceeds int32: " & text)
  int32(value)

proc jsonValue(text, description: string): JsonNode =
  try:
    parseJson(text)
  except JsonParsingError as error:
    raise newException(NimankiSerializationError,
      "Invalid " & description & " JSON: " & error.msg)

proc rowNote(row: Row): Note =
  Note(
    id: NoteId(parseBiggestInt(row[0])), guid: row[1],
    modelId: ModelId(parseBiggestInt(row[2])), modified: parseBiggestInt(row[3]),
    usn: int32Value(row[4]), tags: splitTags(row[5]), fields: splitFields(row[6]),
    sortField: row[7], checksum: parseBiggestInt(row[8]), flags: int32Value(row[9]),
    data: row[10]
  )

proc rowCard(row: Row): Card =
  Card(
    id: CardId(parseBiggestInt(row[0])), noteId: NoteId(parseBiggestInt(row[1])),
    deckId: DeckId(parseBiggestInt(row[2])), ord: int32Value(row[3]),
    modified: parseBiggestInt(row[4]), usn: int32Value(row[5]),
    cardType: int32Value(row[6]), queue: int32Value(row[7]), due: int32Value(row[8]),
    interval: int32Value(row[9]), factor: int32Value(row[10]), reps: int32Value(row[11]),
    lapses: int32Value(row[12]), left: int32Value(row[13]),
    originalDue: int32Value(row[14]), originalDeckId: DeckId(parseBiggestInt(row[15])),
    flags: int32Value(row[16]), data: row[17]
  )

iterator notes*(db: CollectionDb): Note =
  ## Iterate notes without allocating a sequence containing the whole table.
  db.ensureOpen()
  try:
    for row in db.conn.fastRows(sql"""SELECT id,guid,mid,mod,usn,tags,flds,sfld,csum,flags,data
      FROM notes ORDER BY id"""):
      yield rowNote(row)
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getNotes*(db: CollectionDb): seq[Note] =
  ## Read all notes, preserving every notes-table column.
  for note in db.notes:
    result.add note

proc getNote*(db: CollectionDb, id: NoteId): Option[Note] =
  ## Find one note by ID.
  db.ensureOpen()
  try:
    let row = db.conn.getRow(sql"""SELECT id,guid,mid,mod,usn,tags,flds,sfld,csum,flags,data
      FROM notes WHERE id=?""", int64(id))
    if row.len == 11 and row[0].len > 0:
      return some(rowNote(row))
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)
  none(Note)

iterator cards*(db: CollectionDb): Card =
  ## Iterate cards without allocating the whole cards table.
  db.ensureOpen()
  try:
    for row in db.conn.fastRows(sql"""SELECT id,nid,did,ord,mod,usn,type,queue,due,ivl,
      factor,reps,lapses,left,odue,odid,flags,data FROM cards ORDER BY id"""):
      yield rowCard(row)
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getCards*(db: CollectionDb): seq[Card] =
  ## Read all cards, including scheduling and custom data.
  for card in db.cards:
    result.add card

proc getCard*(db: CollectionDb, id: CardId): Option[Card] =
  ## Find one card by ID.
  db.ensureOpen()
  try:
    let row = db.conn.getRow(sql"""SELECT id,nid,did,ord,mod,usn,type,queue,due,ivl,
      factor,reps,lapses,left,odue,odid,flags,data FROM cards WHERE id=?""", int64(id))
    if row.len == 18 and row[0].len > 0:
      return some(rowCard(row))
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)
  none(Card)

proc getReviewLog*(db: CollectionDb): seq[RevlogEntry] =
  ## Read all review-history rows ordered by review ID.
  db.ensureOpen()
  try:
    for row in db.conn.fastRows(sql"SELECT id,cid,usn,ease,ivl,lastIvl,factor,time,type FROM revlog ORDER BY id"):
      result.add RevlogEntry(
        id: ReviewId(parseBiggestInt(row[0])), cardId: CardId(parseBiggestInt(row[1])),
        usn: int32Value(row[2]), ease: int32Value(row[3]), interval: int32Value(row[4]),
        lastInterval: int32Value(row[5]), factor: int32Value(row[6]),
        timeMs: parseBiggestInt(row[7]), reviewType: int32Value(row[8])
      )
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getGraves*(db: CollectionDb): seq[Grave] =
  ## Read deletion markers.
  db.ensureOpen()
  try:
    for row in db.conn.fastRows(sql"SELECT oid,usn,type FROM graves ORDER BY oid,type"):
      result.add Grave(oid: parseBiggestInt(row[0]), usn: int32Value(row[1]),
        graveType: int32Value(row[2]))
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getMetadata*(db: CollectionDb): CollectionMetadata =
  ## Read the scalar and legacy JSON columns of the singleton col row.
  db.ensureOpen()
  try:
    let row = db.conn.getRow(sql"SELECT id,crt,mod,scm,ver,dty,usn,ls,conf,tags FROM col LIMIT 1")
    if row.len != 10 or row[0].len == 0:
      raise newException(NimankiSchemaError, "Collection has no col metadata row")
    result = CollectionMetadata(
      id: parseBiggestInt(row[0]), created: parseBiggestInt(row[1]),
      modified: parseBiggestInt(row[2]), schemaModified: parseBiggestInt(row[3]),
      version: parseInt(row[4]), dirty: int32Value(row[5]), usn: int32Value(row[6]),
      lastSync: parseBiggestInt(row[7]),
      config: (if db.schemaVersion >= 14 and row[8].len == 0: newJObject()
        else: jsonValue(row[8], "collection config")),
      tags: (if db.schemaVersion >= 14 and row[9].len == 0: newJObject()
        else: jsonValue(row[9], "collection tags"))
    )
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getModels*(db: CollectionDb): seq[NoteModel] =
  ## Read models from legacy JSON or normalized notetype/field/template tables.
  db.ensureOpen()
  try:
    if not normalizedDecks(db.schemaVersion):
      return parseModelsJson(db.conn.getValue(sql"SELECT models FROM col"))
    for row in db.conn.fastRows(sql"SELECT id,name,mtime_secs,usn,config FROM notetypes ORDER BY id"):
      var model = NoteModel(
        id: ModelId(parseBiggestInt(row[0])), name: row[1],
        mtimeSecs: parseBiggestInt(row[2]), usn: int32Value(row[3]), extra: newJObject()
      )
      parseModelConfigProto(model, toBytes(row[4]))
      for fieldRow in db.conn.fastRows(sql"SELECT ord,name,config FROM fields WHERE ntid=? ORDER BY ord", int64(model.id)):
        var field = ModelField(ord: parseInt(fieldRow[0]), name: fieldRow[1], extra: newJObject())
        parseFieldConfigProto(field, toBytes(fieldRow[2]))
        model.fields.add field
      for templateRow in db.conn.fastRows(sql"SELECT ord,name,mtime_secs,usn,config FROM templates WHERE ntid=? ORDER BY ord", int64(model.id)):
        var tmpl = CardTemplate(
          ord: parseInt(templateRow[0]), name: templateRow[1],
          mtimeSecs: parseBiggestInt(templateRow[2]), usn: int32Value(templateRow[3]),
          extra: newJObject()
        )
        parseTemplateConfigProto(tmpl, toBytes(templateRow[4]))
        model.templates.add tmpl
      result.add model
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getModel*(db: CollectionDb, id: ModelId): Option[NoteModel] =
  ## Find a model by ID.
  for model in db.getModels():
    if model.id == id:
      return some(model)
  none(NoteModel)

proc getDecks*(db: CollectionDb): seq[Deck] =
  ## Read normal and filtered decks from legacy JSON or normalized protobuf rows.
  db.ensureOpen()
  try:
    if not normalizedDecks(db.schemaVersion):
      return parseDecksJson(db.conn.getValue(sql"SELECT decks FROM col"))
    for row in db.conn.fastRows(sql"SELECT id,name,mtime_secs,usn,common,kind FROM decks ORDER BY id"):
      var deck = Deck(
        id: DeckId(parseBiggestInt(row[0])), name: deckNameFromNative(row[1]),
        mtimeSecs: parseBiggestInt(row[2]), usn: int32Value(row[3]), extra: newJObject()
      )
      parseDeckCommonProto(deck, toBytes(row[4]))
      parseDeckKindProto(deck, toBytes(row[5]))
      result.add deck
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getDeckConfigs*(db: CollectionDb): seq[DeckConfig] =
  ## Read scheduler presets from legacy JSON or normalized protobuf rows.
  db.ensureOpen()
  try:
    if not normalizedDeckConfigs(db.schemaVersion):
      return parseDeckConfigsJson(db.conn.getValue(sql"SELECT dconf FROM col"))
    for row in db.conn.fastRows(sql"SELECT id,name,mtime_secs,usn,config FROM deck_config ORDER BY id"):
      var config = DeckConfig(
        id: DeckConfigId(parseBiggestInt(row[0])), name: row[1],
        mtimeSecs: parseBiggestInt(row[2]), usn: int32Value(row[3]), extra: newJObject()
      )
      parseDeckConfigProto(config, toBytes(row[4]))
      result.add config
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getConfigEntries*(db: CollectionDb): seq[ConfigEntry] =
  ## Preserve normalized config keys and their raw protobuf values.
  db.ensureOpen()
  if not normalizedDeckConfigs(db.schemaVersion):
    return @[]
  try:
    for row in db.conn.fastRows(sql"SELECT key,usn,mtime_secs,val FROM config ORDER BY key"):
      result.add ConfigEntry(key: row[0], usn: int32Value(row[1]),
        mtimeSecs: parseBiggestInt(row[2]), value: toBytes(row[3]))
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc getTagEntries*(db: CollectionDb): seq[TagEntry] =
  ## Preserve normalized tag registry entries, including nullable config blobs.
  db.ensureOpen()
  if not normalizedDeckConfigs(db.schemaVersion):
    return @[]
  try:
    let hasExpanded = db.schemaVersion >= 17
    for row in db.conn.fastRows(sql"SELECT tag,usn FROM tags ORDER BY tag"):
      result.add TagEntry(tag: row[0], usn: int32Value(row[1]))
    if hasExpanded:
      for i in 0 ..< result.len:
        let row = db.conn.getRow(sql"SELECT collapsed,config FROM tags WHERE tag=?", result[i].tag)
        result[i].collapsed = parseInt(row[0]) != 0
        result[i].hasConfig = db.conn.getValue(sql"SELECT config IS NOT NULL FROM tags WHERE tag=?", result[i].tag) == "1"
        if result[i].hasConfig:
          result[i].config = toBytes(row[1])
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc loadCollection*(db: CollectionDb): Collection =
  ## Load all structured collection tables; media remains package-level and lazy.
  db.ensureOpen()
  result = Collection(
    metadata: db.getMetadata(), notes: db.getNotes(), cards: db.getCards(),
    revlog: db.getReviewLog(), graves: db.getGraves(), models: db.getModels(),
    decks: db.getDecks(), deckConfigs: db.getDeckConfigs(),
    configEntries: db.getConfigEntries(), tagEntries: db.getTagEntries(),
    sourceFormat: (if db.schemaVersion >= 18: pfLatest else: pfLegacy2),
    schemaVersion: db.schemaVersion, sourcePath: db.path
  )
  result.media.format = result.sourceFormat

proc execOwned(db: DbConn, statement: var SqlPrepared) =
  ## db_sqlite.tryExec finalizes failed statements; nil the handle so the
  ## caller's finally block cannot finalize the same SQLite statement twice.
  try:
    db.exec(statement)
  except DbError:
    statement = SqlPrepared(nil)
    raise

proc insertNoteRow(db: CollectionDb, note: Note) =
  var statement = db.conn.prepare("INSERT INTO notes VALUES(?,?,?,?,?,?,?,?,?,?,?)")
  try:
    statement.bindParams(int64(note.id), note.guid, int64(note.modelId), note.modified,
      note.usn, joinTags(note.tags), joinFields(note.fields), note.sortField,
      note.checksum, note.flags, note.data)
    db.conn.execOwned(statement)
  finally:
    finalize(statement)

proc insertCardRow(db: CollectionDb, card: Card) =
  var statement = db.conn.prepare("INSERT INTO cards VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)")
  try:
    statement.bindParams(int64(card.id), int64(card.noteId), int64(card.deckId), card.ord,
      card.modified, card.usn, card.cardType, card.queue, card.due, card.interval,
      card.factor, card.reps, card.lapses, card.left, card.originalDue,
      int64(card.originalDeckId), card.flags, card.data)
    db.conn.execOwned(statement)
  finally:
    finalize(statement)

proc insertReviewRow(db: CollectionDb, review: RevlogEntry) =
  var statement = db.conn.prepare("INSERT INTO revlog VALUES(?,?,?,?,?,?,?,?,?)")
  try:
    statement.bindParams(int64(review.id), int64(review.cardId), review.usn, review.ease,
      review.interval, review.lastInterval, review.factor, review.timeMs, review.reviewType)
    db.conn.execOwned(statement)
  finally:
    finalize(statement)

proc insertGraveRow(db: CollectionDb, grave: Grave) =
  var statement = db.conn.prepare("INSERT INTO graves(usn,oid,type) VALUES(?,?,?)")
  try:
    statement.bindParams(grave.usn, grave.oid, grave.graveType)
    db.conn.execOwned(statement)
  finally:
    finalize(statement)

proc saveNormalized(db: CollectionDb, collection: Collection) =
  if normalizedDeckConfigs(db.schemaVersion):
    db.conn.exec(sql"DELETE FROM deck_config")
    db.conn.exec(sql"DELETE FROM config")
    db.conn.exec(sql"DELETE FROM tags")
    for config in collection.deckConfigs:
      var statement = db.conn.prepare("INSERT INTO deck_config VALUES(?,?,?,?,?)")
      try:
        statement.bindParams(int64(config.id), config.name, config.mtimeSecs,
          config.usn, deckConfigToProto(config))
        db.conn.execOwned(statement)
      finally:
        finalize(statement)
    for entry in collection.configEntries:
      var statement = db.conn.prepare("INSERT INTO config VALUES(?,?,?,?)")
      try:
        statement.bindParams(entry.key, entry.usn, entry.mtimeSecs, entry.value)
        db.conn.execOwned(statement)
      finally:
        finalize(statement)
    for entry in collection.tagEntries:
      if db.schemaVersion >= 17:
        var statement = db.conn.prepare("INSERT INTO tags(tag,usn,collapsed,config) VALUES(?,?,?,?)")
        try:
          statement.bindParams(entry.tag, entry.usn, int32(entry.collapsed))
          if entry.hasConfig:
            statement.bindParam(4, entry.config)
          else:
            statement.bindNull(4)
          db.conn.execOwned(statement)
        finally:
          finalize(statement)
      else:
        var statement = db.conn.prepare("INSERT INTO tags(tag,usn) VALUES(?,?)")
        try:
          statement.bindParams(entry.tag, entry.usn)
          db.conn.execOwned(statement)
        finally:
          finalize(statement)
  if normalizedDecks(db.schemaVersion):
    db.conn.exec(sql"DELETE FROM fields")
    db.conn.exec(sql"DELETE FROM templates")
    db.conn.exec(sql"DELETE FROM notetypes")
    db.conn.exec(sql"DELETE FROM decks")
    for model in collection.models:
      var modelStatement = db.conn.prepare("INSERT INTO notetypes VALUES(?,?,?,?,?)")
      try:
        modelStatement.bindParams(int64(model.id), model.name, model.mtimeSecs,
          model.usn, modelConfigToProto(model))
        db.conn.execOwned(modelStatement)
      finally:
        finalize(modelStatement)
      for field in model.fields:
        var statement = db.conn.prepare("INSERT INTO fields VALUES(?,?,?,?)")
        try:
          statement.bindParams(int64(model.id), field.ord, field.name, fieldConfigToProto(field))
          db.conn.execOwned(statement)
        finally:
          finalize(statement)
      for tmpl in model.templates:
        var statement = db.conn.prepare("INSERT INTO templates VALUES(?,?,?,?,?,?)")
        try:
          statement.bindParams(int64(model.id), tmpl.ord, tmpl.name, tmpl.mtimeSecs,
            tmpl.usn, templateConfigToProto(tmpl))
          db.conn.execOwned(statement)
        finally:
          finalize(statement)
    for deck in collection.decks:
      var statement = db.conn.prepare("INSERT INTO decks VALUES(?,?,?,?,?,?)")
      try:
        statement.bindParams(int64(deck.id), deckNameToNative(deck.name), deck.mtimeSecs,
          deck.usn, deckCommonToProto(deck), deckKindToProto(deck))
        db.conn.execOwned(statement)
      finally:
        finalize(statement)

proc saveCollection*(db: CollectionDb, collection: Collection) =
  ## Replace all collection entities in one transaction. No media is written.
  db.ensureWritable()
  if db.schemaVersion < 14 and (collection.configEntries.len > 0 or collection.tagEntries.len > 0):
    raise newException(NimankiUnsupportedError,
      "Normalized config/tag entries cannot be represented in schema 11 without loss")
  collection_ops.validate(collection)
  db.beginTransaction()
  try:
    db.conn.exec(sql"DELETE FROM notes")
    db.conn.exec(sql"DELETE FROM cards")
    db.conn.exec(sql"DELETE FROM revlog")
    db.conn.exec(sql"DELETE FROM graves")
    for note in collection.notes:
      insertNoteRow(db, note)
    for card in collection.cards:
      insertCardRow(db, card)
    for review in collection.revlog:
      insertReviewRow(db, review)
    for grave in collection.graves:
      insertGraveRow(db, grave)
    saveNormalized(db, collection)
    let modelsText = if normalizedDecks(db.schemaVersion): "{}" else: modelsToJson(collection.models)
    let decksText = if normalizedDecks(db.schemaVersion): "{}" else: decksToJson(collection.decks)
    let configsText = if normalizedDeckConfigs(db.schemaVersion): "{}" else: deckConfigsToJson(collection.deckConfigs)
    var statement = db.conn.prepare("""UPDATE col SET id=?,crt=?,mod=?,scm=?,ver=?,dty=?,usn=?,ls=?,
      conf=?,models=?,decks=?,dconf=?,tags=?""")
    try:
      statement.bindParams(collection.metadata.id, collection.metadata.created,
        collection.metadata.modified, collection.metadata.schemaModified, db.schemaVersion,
        collection.metadata.dirty, collection.metadata.usn, collection.metadata.lastSync,
        $collection.metadata.config, modelsText, decksText, configsText, $collection.metadata.tags)
      db.conn.execOwned(statement)
    finally:
      finalize(statement)
    db.commit()
  except DbError as error:
    db.rollback()
    raise (ref NimankiDatabaseError)(msg: "Could not save collection: " & error.msg)
  except:
    db.rollback()
    raise

proc writeCollection*(collection: Collection, path: string, schema = SchemaVersion(0)) =
  ## Create a new database at `path`, preserving the source schema by default.
  if fileExists(path):
    raise newException(NimankiDatabaseError, "Refusing to overwrite existing collection: " & path)
  var target = schema
  if ord(target) == 0:
    target = if collection.schemaVersion >= 18: sv18 else: sv11
  var toWrite = collection
  toWrite.metadata.version = ord(target)
  toWrite.schemaVersion = ord(target)
  let db = createCollection(path, target)
  try:
    db.saveCollection(toWrite)
    db.close()
  except:
    db.close()
    if fileExists(path):
      removeFile(path)
    raise

proc addNote*(db: CollectionDb, note: var Note, deckId = DeckId(1)) =
  ## Validate a note and insert it plus generated cards in one transaction.
  db.ensureWritable()
  var view = Collection(models: db.getModels(), decks: db.getDecks(),
    notes: db.getNotes(), cards: db.getCards())
  collection_ops.addNote(view, note, deckId)
  db.beginTransaction()
  try:
    insertNoteRow(db, note)
    for card in view.cards:
      if card.noteId == note.id:
        insertCardRow(db, card)
    db.conn.exec(sql"UPDATE col SET mod=?", nowMillis())
    db.commit()
  except:
    db.rollback()
    raise

proc updateNote*(db: CollectionDb, note: Note) =
  ## Update all notes-table fields for an existing note ID.
  db.ensureWritable()
  var statement = db.conn.prepare("""UPDATE notes SET guid=?,mid=?,mod=?,usn=?,tags=?,flds=?,
    sfld=?,csum=?,flags=?,data=? WHERE id=?""")
  try:
    statement.bindParams(note.guid, int64(note.modelId), note.modified, note.usn,
      joinTags(note.tags), joinFields(note.fields), note.sortField, note.checksum,
      note.flags, note.data, int64(note.id))
    db.conn.execOwned(statement)
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)
  finally:
    finalize(statement)

proc addCard*(db: CollectionDb, card: var Card) =
  ## Insert a card after validating its note and deck references.
  db.ensureWritable()
  if db.getNote(card.noteId).isNone:
    raise newException(NimankiValidationError, "Unknown note ID " & $card.noteId)
  var deckFound = false
  for deck in db.getDecks():
    if deck.id == card.deckId:
      deckFound = true
      break
  if not deckFound:
    raise newException(NimankiValidationError, "Unknown deck ID " & $card.deckId)
  if card.id == CardId(0):
    card.id = CardId(nextId())
  if card.modified == 0:
    card.modified = nowSeconds()
  try:
    insertCardRow(db, card)
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)

proc updateCard*(db: CollectionDb, card: Card) =
  ## Update every scheduling and custom-data field of an existing card.
  db.ensureWritable()
  var statement = db.conn.prepare("""UPDATE cards SET nid=?,did=?,ord=?,mod=?,usn=?,type=?,queue=?,
    due=?,ivl=?,factor=?,reps=?,lapses=?,left=?,odue=?,odid=?,flags=?,data=? WHERE id=?""")
  try:
    statement.bindParams(int64(card.noteId), int64(card.deckId), card.ord, card.modified,
      card.usn, card.cardType, card.queue, card.due, card.interval, card.factor,
      card.reps, card.lapses, card.left, card.originalDue, int64(card.originalDeckId),
      card.flags, card.data, int64(card.id))
    db.conn.execOwned(statement)
  except DbError as error:
    raise (ref NimankiDatabaseError)(msg: error.msg)
  finally:
    finalize(statement)
