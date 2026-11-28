## Note construction and stored field helpers.

import ../types
import ../utils/[ids, timestamps]

proc newNote*(modelId: ModelId, fields: seq[string], tags: seq[string] = @[],
              guid = "", id: NoteId = NoteId(0)): Note =
  ## Construct a note. `Collection.addNote` fills zero IDs/timestamps/checksums.
  Note(
    id: id,
    guid: guid,
    modelId: modelId,
    modified: nowSeconds(),
    tags: tags,
    fields: fields,
    sortField: (if fields.len > 0: fields[0] else: ""),
    checksum: checksumForFields(fields)
  )

proc newNote*(modelId: int64, fields: seq[string], tags: seq[string] = @[],
              guid = "", id: int64 = 0): Note =
  ## Integer-literal convenience overload of `newNote`.
  newNote(ModelId(modelId), fields, tags, guid, NoteId(id))
