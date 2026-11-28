## Exception types raised by nimanki.

type
  NimankiError* = object of CatchableError
    ## Base class for all library-specific errors.
  NimankiArchiveError* = object of NimankiError
    ## A package is not a valid or supported ZIP archive.
  NimankiDatabaseError* = object of NimankiError
    ## SQLite reported an error or a database operation failed.
  NimankiSchemaError* = object of NimankiError
    ## The collection schema is missing required objects or is invalid.
  NimankiSerializationError* = object of NimankiError
    ## JSON, protobuf, or compressed input is malformed.
  NimankiValidationError* = object of NimankiError
    ## An entity is inconsistent with its collection or the Anki format.
  NimankiUnsupportedError* = object of NimankiError
    ## The input uses a recognized but unsupported/future version.
  NimankiMediaError* = object of NimankiError
    ## A media manifest or media entry is invalid.
  NimankiMissingMediaError* = object of NimankiMediaError
    ## A manifest references data absent from the archive or filesystem.
    filename*: string
  NimankiChecksumError* = object of NimankiMediaError
    ## Media content does not match its recorded size or SHA-1.

proc newMissingMediaError*(filename, detail: string): ref NimankiMissingMediaError =
  ## Construct a missing-media exception with its manifest filename attached.
  result = (ref NimankiMissingMediaError)(msg: detail, filename: filename)
