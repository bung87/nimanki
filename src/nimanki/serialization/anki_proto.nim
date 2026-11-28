## Adapters for protobuf messages persisted by Anki package and schema-18 tables.

import std/options
import ../errors
import ../types
import ./protobuf

proc packageFormatToProto*(format: PackageFormat): seq[byte] =
  ## Encode `PackageMetadata` for a package version.
  encodeProto(@[protoVarintField(1, uint64(ord(format)))])

proc packageFormatFromProto*(data: openArray[byte]): PackageFormat =
  ## Decode and validate `PackageMetadata`; version zero/future versions are errors.
  let version = getUint32(decodeProto(data), 1)
  case version
  of 1: pfLegacy1
  of 2: pfLegacy2
  of 3: pfLatest
  else:
    raise newException(NimankiUnsupportedError,
      "Unsupported Anki package metadata version " & $version)

proc mediaEntriesFromProto*(data: openArray[byte]): seq[MediaEntry] =
  ## Decode the latest `MediaEntries` manifest; ZIP indices are list positions.
  var index = 0
  for fields in repeatedMessages(decodeProto(data), 1):
    result.add MediaEntry(
      name: getString(fields, 1),
      size: getUint32(fields, 2),
      sha1: getBytes(fields, 3),
      index: index,
      sourceKind: mskArchive
    )
    inc index

proc mediaEntriesToProto*(entries: openArray[MediaEntry]): seq[byte] =
  ## Encode latest media entries in sequential ZIP-index order.
  var root: seq[ProtoField]
  for entry in entries:
    var fields = @[
      protoStringField(1, entry.name),
      protoVarintField(2, uint64(entry.size)),
      protoBytesField(3, entry.sha1)
    ]
    root.add protoMessageField(1, fields)
  encodeProto(root)

proc parseRequirement(fields: seq[ProtoField]): CardRequirement =
  CardRequirement(
    cardOrd: getUint32(fields, 1),
    kind: getInt32(fields, 2),
    fieldOrds: repeatedUint(fields, 3)
  )

proc parseModelConfigProto*(model: var NoteModel, raw: openArray[byte]) =
  ## Populate model configuration while retaining the original protobuf bytes.
  model.rawProto = @raw
  let fields = decodeProto(raw)
  model.kind = getInt32(fields, 1)
  model.sortField = int(getUint32(fields, 2))
  model.css = getString(fields, 3)
  model.latexPre = getString(fields, 5)
  model.latexPost = getString(fields, 6)
  model.latexSvg = getBool(fields, 7)
  model.requirements = @[]
  for requirement in repeatedMessages(fields, 8):
    model.requirements.add parseRequirement(requirement)
  model.originalStockKind = getInt32(fields, 9)
  model.originalId = if hasField(fields, 10): some(getInt64(fields, 10)) else: none(int64)
  model.other = getBytes(fields, 255)

proc modelConfigToProto*(model: NoteModel): seq[byte] =
  ## Encode model configuration and preserve unknown fields from its source.
  var fields = @[
    protoInt32Field(1, model.kind),
    protoVarintField(2, uint64(model.sortField)),
    protoStringField(3, model.css),
    protoStringField(5, model.latexPre),
    protoStringField(6, model.latexPost),
    protoBoolField(7, model.latexSvg)
  ]
  for requirement in model.requirements:
    fields.add protoMessageField(8, @[
      protoVarintField(1, uint64(requirement.cardOrd)),
      protoInt32Field(2, requirement.kind),
      protoPackedUintField(3, requirement.fieldOrds)
    ])
  fields.add protoInt32Field(9, model.originalStockKind)
  if model.originalId.isSome:
    fields.add protoInt64Field(10, model.originalId.get)
  if model.other.len > 0:
    fields.add protoBytesField(255, model.other)
  mergeProto(model.rawProto, fields, @[1'u32, 2, 3, 5, 6, 7, 8, 9, 10, 255])

proc parseFieldConfigProto*(field: var ModelField, raw: openArray[byte]) =
  ## Populate a model field's persisted configuration.
  field.config.rawProto = @raw
  let fields = decodeProto(raw)
  field.config.sticky = getBool(fields, 1)
  field.config.rtl = getBool(fields, 2)
  field.config.fontName = getString(fields, 3)
  field.config.fontSize = getUint32(fields, 4)
  field.config.description = getString(fields, 5)
  field.config.plainText = getBool(fields, 6)
  field.config.collapsed = getBool(fields, 7)
  field.config.excludeFromSearch = getBool(fields, 8)
  field.config.id = if hasField(fields, 9): some(getInt64(fields, 9)) else: none(int64)
  field.config.tag = if hasField(fields, 10): some(getUint32(fields, 10)) else: none(uint32)
  field.config.preventDeletion = getBool(fields, 11)
  field.config.other = getBytes(fields, 255)

proc fieldConfigToProto*(field: ModelField): seq[byte] =
  ## Encode a model field configuration.
  var fields = @[
    protoBoolField(1, field.config.sticky),
    protoBoolField(2, field.config.rtl),
    protoStringField(3, field.config.fontName),
    protoVarintField(4, uint64(field.config.fontSize)),
    protoStringField(5, field.config.description),
    protoBoolField(6, field.config.plainText),
    protoBoolField(7, field.config.collapsed),
    protoBoolField(8, field.config.excludeFromSearch)
  ]
  if field.config.id.isSome:
    fields.add protoInt64Field(9, field.config.id.get)
  if field.config.tag.isSome:
    fields.add protoVarintField(10, uint64(field.config.tag.get))
  fields.add protoBoolField(11, field.config.preventDeletion)
  if field.config.other.len > 0:
    fields.add protoBytesField(255, field.config.other)
  mergeProto(field.config.rawProto, fields,
    @[1'u32, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 255])

proc parseTemplateConfigProto*(tmpl: var CardTemplate, raw: openArray[byte]) =
  ## Populate a card template's persisted configuration.
  tmpl.rawProto = @raw
  let fields = decodeProto(raw)
  tmpl.questionFormat = getString(fields, 1)
  tmpl.answerFormat = getString(fields, 2)
  tmpl.browserQuestionFormat = getString(fields, 3)
  tmpl.browserAnswerFormat = getString(fields, 4)
  tmpl.targetDeckId = DeckId(getInt64(fields, 5))
  tmpl.browserFontName = getString(fields, 6)
  tmpl.browserFontSize = getUint32(fields, 7)
  tmpl.id = if hasField(fields, 8): some(getInt64(fields, 8)) else: none(int64)
  tmpl.other = getBytes(fields, 255)

proc templateConfigToProto*(tmpl: CardTemplate): seq[byte] =
  ## Encode a card template configuration.
  var fields = @[
    protoStringField(1, tmpl.questionFormat),
    protoStringField(2, tmpl.answerFormat),
    protoStringField(3, tmpl.browserQuestionFormat),
    protoStringField(4, tmpl.browserAnswerFormat),
    protoInt64Field(5, int64(tmpl.targetDeckId)),
    protoStringField(6, tmpl.browserFontName),
    protoVarintField(7, uint64(tmpl.browserFontSize))
  ]
  if tmpl.id.isSome:
    fields.add protoInt64Field(8, tmpl.id.get)
  if tmpl.other.len > 0:
    fields.add protoBytesField(255, tmpl.other)
  mergeProto(tmpl.rawProto, fields, @[1'u32, 2, 3, 4, 5, 6, 7, 8, 255])

proc parseDeckCommonProto*(deck: var Deck, raw: openArray[byte]) =
  ## Populate counters and collapsed state shared by all deck kinds.
  deck.rawCommonProto = @raw
  let fields = decodeProto(raw)
  deck.studyCollapsed = getBool(fields, 1)
  deck.browserCollapsed = getBool(fields, 2)
  deck.lastDayStudied = getUint32(fields, 3)
  deck.newStudied = getInt32(fields, 4)
  deck.reviewStudied = getInt32(fields, 5)
  deck.learningStudied = getInt32(fields, 6)
  deck.millisecondsStudied = getInt32(fields, 7)
  deck.commonOther = getBytes(fields, 255)

proc deckCommonToProto*(deck: Deck): seq[byte] =
  ## Encode common deck state.
  var fields = @[
    protoBoolField(1, deck.studyCollapsed),
    protoBoolField(2, deck.browserCollapsed),
    protoVarintField(3, uint64(deck.lastDayStudied)),
    protoInt32Field(4, deck.newStudied),
    protoInt32Field(5, deck.reviewStudied),
    protoInt32Field(6, deck.learningStudied),
    protoInt32Field(7, deck.millisecondsStudied)
  ]
  if deck.commonOther.len > 0:
    fields.add protoBytesField(255, deck.commonOther)
  mergeProto(deck.rawCommonProto, fields, @[1'u32, 2, 3, 4, 5, 6, 7, 255])

proc parseDayLimit(fields: seq[ProtoField]): DayLimit =
  DayLimit(limit: getUint32(fields, 1), today: getUint32(fields, 2))

proc dayLimitField(number: uint32, value: DayLimit): ProtoField =
  protoMessageField(number, @[
    protoVarintField(1, uint64(value.limit)),
    protoVarintField(2, uint64(value.today))
  ])

proc parseDeckKindProto*(deck: var Deck, raw: openArray[byte]) =
  ## Populate normal or filtered deck-specific state from `KindContainer`.
  deck.rawKindProto = @raw
  let outer = decodeProto(raw)
  if hasField(outer, 1) and hasField(outer, 2):
    raise newException(NimankiSerializationError, "Deck has multiple oneof kinds")
  if hasField(outer, 1):
    deck.filtered = false
    let fields = getMessage(outer, 1)
    deck.configId = DeckConfigId(getInt64(fields, 1))
    deck.extendNew = getUint32(fields, 2)
    deck.extendReview = getUint32(fields, 3)
    deck.description = getString(fields, 4)
    deck.markdownDescription = getBool(fields, 5)
    deck.reviewLimit = if hasField(fields, 6): some(getUint32(fields, 6)) else: none(uint32)
    deck.newLimit = if hasField(fields, 7): some(getUint32(fields, 7)) else: none(uint32)
    deck.reviewLimitToday = if hasField(fields, 8): some(parseDayLimit(getMessage(fields, 8))) else: none(DayLimit)
    deck.newLimitToday = if hasField(fields, 9): some(parseDayLimit(getMessage(fields, 9))) else: none(DayLimit)
    deck.desiredRetention = if hasField(fields, 10): some(getFloat(fields, 10)) else: none(float32)
  elif hasField(outer, 2):
    deck.filtered = true
    let fields = getMessage(outer, 2)
    deck.reschedule = getBool(fields, 1)
    deck.searchTerms = @[]
    for term in repeatedMessages(fields, 2):
      deck.searchTerms.add DeckSearchTerm(
        search: getString(term, 1), limit: getUint32(term, 2), order: getInt32(term, 3)
      )
    deck.delays = repeatedFloat(fields, 3)
    deck.previewDelay = getUint32(fields, 4)
    deck.previewHardSecs = getUint32(fields, 5)
    deck.previewGoodSecs = getUint32(fields, 6)
    deck.previewAgainSecs = getUint32(fields, 7)

proc deckKindToProto*(deck: Deck): seq[byte] =
  ## Encode a normal/filtered `KindContainer`, retaining nested unknown fields.
  let outer = if deck.rawKindProto.len > 0: decodeProto(deck.rawKindProto) else: @[]
  if deck.filtered:
    var fields: seq[ProtoField] = @[protoBoolField(1, deck.reschedule)]
    for term in deck.searchTerms:
      fields.add protoMessageField(2, @[
        protoStringField(1, term.search),
        protoVarintField(2, uint64(term.limit)),
        protoInt32Field(3, term.order)
      ])
    fields.add protoPackedFloatField(3, deck.delays)
    fields.add @[
      protoVarintField(4, uint64(deck.previewDelay)),
      protoVarintField(5, uint64(deck.previewHardSecs)),
      protoVarintField(6, uint64(deck.previewGoodSecs)),
      protoVarintField(7, uint64(deck.previewAgainSecs))
    ]
    let inner = mergeProto(getBytes(outer, 2), fields, @[1'u32, 2, 3, 4, 5, 6, 7])
    mergeProto(deck.rawKindProto, @[protoBytesField(2, inner)], @[1'u32, 2])
  else:
    var fields = @[
      protoInt64Field(1, int64(deck.configId)),
      protoVarintField(2, uint64(deck.extendNew)),
      protoVarintField(3, uint64(deck.extendReview)),
      protoStringField(4, deck.description),
      protoBoolField(5, deck.markdownDescription)
    ]
    if deck.reviewLimit.isSome:
      fields.add protoVarintField(6, uint64(deck.reviewLimit.get))
    if deck.newLimit.isSome:
      fields.add protoVarintField(7, uint64(deck.newLimit.get))
    if deck.reviewLimitToday.isSome:
      fields.add dayLimitField(8, deck.reviewLimitToday.get)
    if deck.newLimitToday.isSome:
      fields.add dayLimitField(9, deck.newLimitToday.get)
    if deck.desiredRetention.isSome:
      fields.add protoFloatField(10, deck.desiredRetention.get)
    let inner = mergeProto(getBytes(outer, 1), fields,
      @[1'u32, 2, 3, 4, 5, 6, 7, 8, 9, 10])
    mergeProto(deck.rawKindProto, @[protoBytesField(1, inner)], @[1'u32, 2])

proc parseDeckConfigProto*(config: var DeckConfig, raw: openArray[byte]) =
  ## Populate every documented field of `DeckConfig.Config`.
  config.rawProto = @raw
  let fields = decodeProto(raw)
  config.learnSteps = repeatedFloat(fields, 1)
  config.relearnSteps = repeatedFloat(fields, 2)
  config.fsrsParams4 = repeatedFloat(fields, 3)
  config.easyDaysPercentages = repeatedFloat(fields, 4)
  config.fsrsParams5 = repeatedFloat(fields, 5)
  config.fsrsParams6 = repeatedFloat(fields, 6)
  config.newPerDay = getUint32(fields, 9)
  config.reviewsPerDay = getUint32(fields, 10)
  config.initialEase = getFloat(fields, 11)
  config.easyMultiplier = getFloat(fields, 12)
  config.hardMultiplier = getFloat(fields, 13)
  config.lapseMultiplier = getFloat(fields, 14)
  config.intervalMultiplier = getFloat(fields, 15)
  config.maximumReviewInterval = getUint32(fields, 16)
  config.minimumLapseInterval = getUint32(fields, 17)
  config.graduatingIntervalGood = getUint32(fields, 18)
  config.graduatingIntervalEasy = getUint32(fields, 19)
  config.newCardInsertOrder = getInt32(fields, 20)
  config.leechAction = getInt32(fields, 21)
  config.leechThreshold = getUint32(fields, 22)
  config.disableAutoplay = getBool(fields, 23)
  config.capAnswerTimeToSecs = getUint32(fields, 24)
  config.showTimer = getBool(fields, 25)
  config.skipQuestionWhenReplayingAnswer = getBool(fields, 26)
  config.buryNew = getBool(fields, 27)
  config.buryReviews = getBool(fields, 28)
  config.buryInterdayLearning = getBool(fields, 29)
  config.newMix = getInt32(fields, 30)
  config.interdayLearningMix = getInt32(fields, 31)
  config.newCardSortOrder = getInt32(fields, 32)
  config.reviewOrder = getInt32(fields, 33)
  config.newCardGatherPriority = getInt32(fields, 34)
  config.newPerDayMinimum = getUint32(fields, 35)
  config.questionAction = getInt32(fields, 36)
  config.desiredRetention = getFloat(fields, 37)
  config.stopTimerOnAnswer = getBool(fields, 38)
  config.historicalRetention = getFloat(fields, 40)
  config.secondsToShowQuestion = getFloat(fields, 41)
  config.secondsToShowAnswer = getFloat(fields, 42)
  config.answerAction = getInt32(fields, 43)
  config.waitForAudio = getBool(fields, 44)
  config.paramSearch = getString(fields, 45)
  config.ignoreRevlogsBeforeDate = getString(fields, 46)
  config.other = getBytes(fields, 255)

proc deckConfigToProto*(config: DeckConfig): seq[byte] =
  ## Encode every documented deck-config field and retain future fields.
  var fields = @[
    protoPackedFloatField(1, config.learnSteps),
    protoPackedFloatField(2, config.relearnSteps),
    protoPackedFloatField(3, config.fsrsParams4),
    protoPackedFloatField(4, config.easyDaysPercentages),
    protoPackedFloatField(5, config.fsrsParams5),
    protoPackedFloatField(6, config.fsrsParams6),
    protoVarintField(9, uint64(config.newPerDay)),
    protoVarintField(10, uint64(config.reviewsPerDay)),
    protoFloatField(11, config.initialEase),
    protoFloatField(12, config.easyMultiplier),
    protoFloatField(13, config.hardMultiplier),
    protoFloatField(14, config.lapseMultiplier),
    protoFloatField(15, config.intervalMultiplier),
    protoVarintField(16, uint64(config.maximumReviewInterval)),
    protoVarintField(17, uint64(config.minimumLapseInterval)),
    protoVarintField(18, uint64(config.graduatingIntervalGood)),
    protoVarintField(19, uint64(config.graduatingIntervalEasy)),
    protoInt32Field(20, config.newCardInsertOrder),
    protoInt32Field(21, config.leechAction),
    protoVarintField(22, uint64(config.leechThreshold)),
    protoBoolField(23, config.disableAutoplay),
    protoVarintField(24, uint64(config.capAnswerTimeToSecs)),
    protoBoolField(25, config.showTimer),
    protoBoolField(26, config.skipQuestionWhenReplayingAnswer),
    protoBoolField(27, config.buryNew),
    protoBoolField(28, config.buryReviews),
    protoBoolField(29, config.buryInterdayLearning),
    protoInt32Field(30, config.newMix),
    protoInt32Field(31, config.interdayLearningMix),
    protoInt32Field(32, config.newCardSortOrder),
    protoInt32Field(33, config.reviewOrder),
    protoInt32Field(34, config.newCardGatherPriority),
    protoVarintField(35, uint64(config.newPerDayMinimum)),
    protoInt32Field(36, config.questionAction),
    protoFloatField(37, config.desiredRetention),
    protoBoolField(38, config.stopTimerOnAnswer),
    protoFloatField(40, config.historicalRetention),
    protoFloatField(41, config.secondsToShowQuestion),
    protoFloatField(42, config.secondsToShowAnswer),
    protoInt32Field(43, config.answerAction),
    protoBoolField(44, config.waitForAudio),
    protoStringField(45, config.paramSearch),
    protoStringField(46, config.ignoreRevlogsBeforeDate)
  ]
  if config.other.len > 0:
    fields.add protoBytesField(255, config.other)
  mergeProto(config.rawProto, fields, @[
    1'u32, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19,
    20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    36, 37, 38, 40, 41, 42, 43, 44, 45, 46, 255
  ])
