## Anki timestamp helpers. IDs and collection modification times use milliseconds;
## note/card modification times and most metadata use seconds.

import std/times

proc nowSeconds*(): int64 =
  ## Return the current Unix timestamp in whole seconds.
  int64(epochTime())

proc nowMillis*(): int64 =
  ## Return the current Unix timestamp in milliseconds.
  int64(epochTime() * 1000.0)

proc secondsToMillis*(seconds: int64): int64 =
  seconds * 1000

proc millisToSeconds*(milliseconds: int64): int64 =
  milliseconds div 1000
