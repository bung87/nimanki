## Core data structures. Scalar database columns are represented without loss;
## `extra`, `rawProto`, and `other` fields retain data unknown to this version.

import std/[json, options]

type
  NoteId* = distinct int64
  CardId* = distinct int64
  DeckId* = distinct int64
  ModelId* = distinct int64
  DeckConfigId* = distinct int64
  ReviewId* = distinct int64

  PackageFormat* = enum
    pfPreserve = 0 ## Write using the collection's source package format.
    pfLegacy1 = 1 ## Uncompressed collection.anki2, JSON media map, no meta required.
    pfLegacy2 = 2 ## Uncompressed collection.anki21, JSON media map.
    pfLatest = 3  ## Zstd collection.anki21b and protobuf/zstd media entries.

  SchemaVersion* = enum
    sv11 = 11
    sv18 = 18

  MediaSourceKind* = enum
    mskArchive
    mskMemory
    mskFile
    mskMissing

  CardRequirement* = object
    cardOrd*: uint32
    kind*: int32
    fieldOrds*: seq[uint32]

  FieldConfig* = object
    sticky*: bool
    rtl*: bool
    fontName*: string
    fontSize*: uint32
    description*: string
    plainText*: bool
    collapsed*: bool
    excludeFromSearch*: bool
    id*: Option[int64]
    tag*: Option[uint32]
    preventDeletion*: bool
    other*: seq[byte]
    rawProto*: seq[byte]

  ModelField* = object
    ord*: int
    name*: string
    config*: FieldConfig
    extra*: JsonNode

  CardTemplate* = object
    ord*: int
    name*: string
    mtimeSecs*: int64
    usn*: int32
    questionFormat*: string
    answerFormat*: string
    browserQuestionFormat*: string
    browserAnswerFormat*: string
    targetDeckId*: DeckId
    browserFontName*: string
    browserFontSize*: uint32
    id*: Option[int64]
    other*: seq[byte]
    rawProto*: seq[byte]
    extra*: JsonNode

  NoteModel* = object
    id*: ModelId
    name*: string
    mtimeSecs*: int64
    usn*: int32
    kind*: int32
    sortField*: int
    css*: string
    latexPre*: string
    latexPost*: string
    latexSvg*: bool
    requirements*: seq[CardRequirement]
    originalStockKind*: int32
    originalId*: Option[int64]
    fields*: seq[ModelField]
    templates*: seq[CardTemplate]
    other*: seq[byte]
    rawProto*: seq[byte]
    extra*: JsonNode

  DayLimit* = object
    limit*: uint32
    today*: uint32

  DeckSearchTerm* = object
    search*: string
    limit*: uint32
    order*: int32

  Deck* = object
    id*: DeckId
    name*: string
    mtimeSecs*: int64
    usn*: int32
    studyCollapsed*: bool
    browserCollapsed*: bool
    lastDayStudied*: uint32
    newStudied*: int32
    reviewStudied*: int32
    learningStudied*: int32
    millisecondsStudied*: int32
    filtered*: bool
    configId*: DeckConfigId
    extendNew*: uint32
    extendReview*: uint32
    description*: string
    markdownDescription*: bool
    reviewLimit*: Option[uint32]
    newLimit*: Option[uint32]
    reviewLimitToday*: Option[DayLimit]
    newLimitToday*: Option[DayLimit]
    desiredRetention*: Option[float32]
    reschedule*: bool
    searchTerms*: seq[DeckSearchTerm]
    delays*: seq[float32]
    previewDelay*: uint32
    previewAgainSecs*: uint32
    previewHardSecs*: uint32
    previewGoodSecs*: uint32
    commonOther*: seq[byte]
    rawCommonProto*: seq[byte]
    rawKindProto*: seq[byte]
    extra*: JsonNode

  DeckConfig* = object
    id*: DeckConfigId
    name*: string
    mtimeSecs*: int64
    usn*: int32
    learnSteps*: seq[float32]
    relearnSteps*: seq[float32]
    fsrsParams4*: seq[float32]
    fsrsParams5*: seq[float32]
    fsrsParams6*: seq[float32]
    easyDaysPercentages*: seq[float32]
    newPerDay*: uint32
    reviewsPerDay*: uint32
    newPerDayMinimum*: uint32
    initialEase*: float32
    easyMultiplier*: float32
    hardMultiplier*: float32
    lapseMultiplier*: float32
    intervalMultiplier*: float32
    maximumReviewInterval*: uint32
    minimumLapseInterval*: uint32
    graduatingIntervalGood*: uint32
    graduatingIntervalEasy*: uint32
    newCardInsertOrder*: int32
    newCardGatherPriority*: int32
    newCardSortOrder*: int32
    newMix*: int32
    reviewOrder*: int32
    interdayLearningMix*: int32
    leechAction*: int32
    leechThreshold*: uint32
    disableAutoplay*: bool
    capAnswerTimeToSecs*: uint32
    showTimer*: bool
    stopTimerOnAnswer*: bool
    secondsToShowQuestion*: float32
    secondsToShowAnswer*: float32
    questionAction*: int32
    answerAction*: int32
    waitForAudio*: bool
    skipQuestionWhenReplayingAnswer*: bool
    buryNew*: bool
    buryReviews*: bool
    buryInterdayLearning*: bool
    desiredRetention*: float32
    ignoreRevlogsBeforeDate*: string
    historicalRetention*: float32
    paramSearch*: string
    other*: seq[byte]
    rawProto*: seq[byte]
    extra*: JsonNode

  Note* = object
    id*: NoteId
    guid*: string
    modelId*: ModelId
    modified*: int64
    usn*: int32
    tags*: seq[string]
    fields*: seq[string]
    sortField*: string
    checksum*: int64
    flags*: int32
    data*: string

  Card* = object
    id*: CardId
    noteId*: NoteId
    deckId*: DeckId
    ord*: int32
    modified*: int64
    usn*: int32
    cardType*: int32
    queue*: int32
    due*: int32
    interval*: int32
    factor*: int32
    reps*: int32
    lapses*: int32
    left*: int32
    originalDue*: int32
    originalDeckId*: DeckId
    flags*: int32
    data*: string

  RevlogEntry* = object
    id*: ReviewId
    cardId*: CardId
    usn*: int32
    ease*: int32
    interval*: int32
    lastInterval*: int32
    factor*: int32
    timeMs*: int64
    reviewType*: int32

  Grave* = object
    oid*: int64
    usn*: int32
    graveType*: int32

  CollectionMetadata* = object
    id*: int64
    created*: int64
    modified*: int64
    schemaModified*: int64
    version*: int
    dirty*: int32
    usn*: int32
    lastSync*: int64
    config*: JsonNode
    tags*: JsonNode

  ConfigEntry* = object
    key*: string
    usn*: int32
    mtimeSecs*: int64
    value*: seq[byte]

  TagEntry* = object
    tag*: string
    usn*: int32
    collapsed*: bool
    hasConfig*: bool
    config*: seq[byte]

  MediaEntry* = object
    name*: string
    index*: int
    size*: uint32
    sha1*: seq[byte]
    sourceKind*: MediaSourceKind
    archivePath*: string
    filePath*: string
    data*: seq[byte]

  MediaCollection* = object
    entries*: seq[MediaEntry]
    archivePath*: string
    format*: PackageFormat

  Collection* = object
    metadata*: CollectionMetadata
    notes*: seq[Note]
    cards*: seq[Card]
    revlog*: seq[RevlogEntry]
    graves*: seq[Grave]
    models*: seq[NoteModel]
    decks*: seq[Deck]
    deckConfigs*: seq[DeckConfig]
    configEntries*: seq[ConfigEntry]
    tagEntries*: seq[TagEntry]
    media*: MediaCollection
    sourceFormat*: PackageFormat
    schemaVersion*: int
    sourcePath*: string

proc `$`*(id: NoteId|CardId|DeckId|ModelId|DeckConfigId|ReviewId): string =
  $int64(id)

proc `==`*(a, b: NoteId|CardId|DeckId|ModelId|DeckConfigId|ReviewId): bool =
  int64(a) == int64(b)

proc `<`*(a, b: NoteId|CardId|DeckId|ModelId|DeckConfigId|ReviewId): bool =
  int64(a) < int64(b)

proc hashId*(id: NoteId|CardId|DeckId|ModelId|DeckConfigId|ReviewId): int =
  ## Return the integer hash used by tables keyed on a distinct Anki ID.
  int(id)
