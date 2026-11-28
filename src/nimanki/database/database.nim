## SQLite ownership, schema detection, creation, and transactions.

import std/[os, strutils, unicode]
import db_connector/[db_sqlite, sqlite3]
import ../errors
import ../types
import ./schema

type
  CollectionDb* = ref object
    ## An owned SQLite connection. Always call `close` when finished.
    conn*: DbConn
    path*: string
    schemaVersion*: int
    readOnly*: bool
    closed*: bool

proc databaseError(message: string): ref NimankiDatabaseError =
  (ref NimankiDatabaseError)(msg: message)

proc unicaseCompare(_: pointer, leftLen: cint, left: pointer,
                    rightLen: cint, right: pointer): cint {.cdecl.} =
  ## Approximate Anki's Unicode case-insensitive ordering for SQLite integrity
  ## checks and indexes. Text bytes are always compared with their lengths.
  var leftText = newString(leftLen)
  var rightText = newString(rightLen)
  if leftLen > 0:
    copyMem(leftText[0].addr, left, leftLen)
  if rightLen > 0:
    copyMem(rightText[0].addr, right, rightLen)
  cint(cmp(toLower(leftText), toLower(rightText)))

proc registerCollations(connection: DbConn) =
  let status = connection.create_collation(
    "unicase", SQLITE_UTF8, nil, unicaseCompare
  )
  if status != SQLITE_OK:
    raise databaseError("Could not register Anki unicase collation: " & $sqlite3.errmsg(connection))

proc ensureOpen*(db: CollectionDb) =
  ## Raise a consistent error for operations on a closed connection.
  if db.isNil or db.closed or db.conn.isNil:
    raise databaseError("Collection database is closed")

proc execBatch(db: DbConn, batch: string) =
  for statement in batch.split(';'):
    if statement.strip.len > 0:
      db.exec(sql(statement))

proc validateColumns(db: DbConn, tableName: string, columns: openArray[string]) =
  var present: seq[string]
  for row in db.fastRows(sql("PRAGMA table_info(" & tableName & ")")):
    present.add row[1]
  for column in columns:
    if column notin present:
      raise newException(NimankiSchemaError,
        "Missing " & tableName & "." & column & " column")

proc validateSchema(db: DbConn): int =
  let table = db.getValue(sql"SELECT name FROM sqlite_master WHERE type='table' AND name='col'")
  if table != "col":
    raise newException(NimankiSchemaError, "Not an Anki collection: missing col table")
  for required in coreTables:
    let found = db.getValue(sql(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='" & required & "'"))
    if found != required:
      raise newException(NimankiSchemaError, "Missing Anki table: " & required)
  try:
    result = parseInt(db.getValue(sql"SELECT ver FROM col LIMIT 1"))
  except ValueError:
    raise newException(NimankiSchemaError, "Invalid Anki schema version")
  if not isSupportedSchema(result):
    raise newException(NimankiUnsupportedError,
      "Unsupported Anki schema version " & $result & "; supported: 11 and 14-18")
  validateColumns(db, "notes", noteColumns)
  validateColumns(db, "cards", cardColumns)

proc openCollection*(path: string, readOnly = false): CollectionDb =
  ## Open an existing collection without migrating it or creating a missing file.
  ## Read-only mode also enables SQLite's `query_only` guard.
  if not fileExists(path):
    raise databaseError("Collection database does not exist: " & path)
  var connection: DbConn
  try:
    connection = db_sqlite.open(path, "", "", "")
    registerCollations(connection)
    if readOnly:
      connection.exec(sql"PRAGMA query_only = ON")
  except DbError as error:
    raise databaseError("Could not open " & path & ": " & error.msg)
  result = CollectionDb(conn: connection, path: path, readOnly: readOnly)
  try:
    result.schemaVersion = validateSchema(connection)
  except DbError as error:
    discard sqlite3.close(connection)
    raise databaseError("Invalid collection database " & path & ": " & error.msg)
  except:
    discard sqlite3.close(connection)
    raise

proc createCollection*(path: string, schema = sv11): CollectionDb =
  ## Create a new empty schema-11 or schema-18 collection without stock notes.
  if fileExists(path):
    raise databaseError("Refusing to overwrite existing collection: " & path)
  var connection: DbConn
  try:
    connection = db_sqlite.open(path, "", "", "")
    registerCollations(connection)
  except DbError as error:
    raise databaseError("Could not create " & path & ": " & error.msg)
  try:
    case schema
    of sv11:
      connection.execBatch(schema11Sql)
      connection.exec(sql"UPDATE col SET ver=11")
    of sv18:
      connection.execBatch(schema18Sql)
      connection.exec(sql"UPDATE col SET ver=18")
    result = CollectionDb(conn: connection, path: path,
      schemaVersion: ord(schema), readOnly: false)
  except:
    discard sqlite3.close(connection)
    if fileExists(path):
      removeFile(path)
    raise

proc close*(db: CollectionDb) =
  ## Close the owned connection; repeated calls are harmless.
  if db.isNil or db.closed:
    return
  if not db.conn.isNil:
    try:
      db_sqlite.close(db.conn)
    except DbError as error:
      raise databaseError("Could not close " & db.path & ": " & error.msg)
  db.conn = nil
  db.closed = true

proc beginTransaction*(db: CollectionDb) =
  ## Begin an immediate write transaction.
  db.ensureOpen()
  if db.readOnly:
    raise databaseError("Collection is read-only")
  try:
    db.conn.exec(sql"BEGIN IMMEDIATE")
  except DbError as error:
    raise databaseError(error.msg)

proc commit*(db: CollectionDb) =
  ## Commit the current transaction.
  db.ensureOpen()
  try:
    db.conn.exec(sql"COMMIT")
  except DbError as error:
    raise databaseError(error.msg)

proc rollback*(db: CollectionDb) =
  ## Roll back the current transaction, preserving the original failure.
  if not db.isNil and not db.closed and not db.conn.isNil:
    try:
      db.conn.exec(sql"ROLLBACK")
    except DbError:
      discard

proc integrityCheck*(db: CollectionDb): string =
  ## Return SQLite's integrity_check result (`ok` means success).
  db.ensureOpen()
  try:
    db.conn.getValue(sql"PRAGMA integrity_check")
  except DbError as error:
    raise databaseError(error.msg)

proc ensureWritable*(db: CollectionDb) =
  ## Raise if this connection cannot perform a write operation.
  db.ensureOpen()
  if db.readOnly:
    raise databaseError("Collection is read-only")
