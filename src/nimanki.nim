## Native reading, writing, and manipulation of Anki collections and packages.
##
## Supports schema 11 and normalized schemas 14–18, legacy APKG/COLPKG files,
## and current zstd/protobuf packages. Package media is loaded on demand.

import nimanki/[
  errors, types,
  models/collection, models/note, models/card, models/deck, models/model,
  models/card_template, models/revlog,
  utils/ids, utils/timestamps,
  database/database, database/queries,
  package/apkg, package/colpkg, package/media
]

export errors, types
export collection, note, card, deck, model, card_template, revlog
export ids, timestamps
export database, queries
export apkg, colpkg, media
