## Whole-collection package API. The container is shared with APKG, but these
## names make whole-collection intent explicit to callers.

import ../types
import ./apkg

proc readColpkg*(path: string, allowMissingMedia = false): Collection =
  ## Read an Anki whole-collection package, including scheduling and media manifest.
  readPackage(path, allowMissingMedia)

proc writeColpkg*(collection: Collection, path: string,
                  format = pfPreserve) =
  ## Write a whole-collection package, preserving source format by default.
  writePackage(collection, path, format)
