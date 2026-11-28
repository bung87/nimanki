## Review-history and grave constructors.

import ../types

proc newRevlogEntry*(cardId: CardId, ease, interval, lastInterval, factor: int32,
                     timeMs: int64, reviewType: int32, id = ReviewId(0),
                     usn = 0'i32): RevlogEntry =
  ## Construct a review-history row without changing card scheduling.
  RevlogEntry(id: id, cardId: cardId, usn: usn, ease: ease,
    interval: interval, lastInterval: lastInterval, factor: factor,
    timeMs: timeMs, reviewType: reviewType)

proc newGrave*(oid: int64, graveType: int32, usn = 0'i32): Grave =
  ## Construct a deletion marker (`graveType`: 0 card, 1 note, 2 deck).
  Grave(oid: oid, usn: usn, graveType: graveType)
