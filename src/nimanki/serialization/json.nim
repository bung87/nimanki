## Schema-11 JSON representations of note models, decks, and deck configs.

import std/[json, math, options, strutils, tables]
import ../errors
import ../types

const
  modelKeys = [
    "id", "name", "mod", "usn", "type", "sortf", "css", "latexPre",
    "latexPost", "latexSvg", "latexsvg", "reqs", "req", "originalStockKind",
    "originalId", "flds", "tmpls", "other"
  ]
  fieldKeys = [
    "ord", "name", "sticky", "rtl", "font", "fontSize", "size",
    "description", "plainText", "collapsed", "excludeFromSearch", "id", "tag",
    "preventDeletion", "other"
  ]
  templateKeys = [
    "ord", "name", "mtime", "usn", "qfmt", "afmt", "bqfmt", "bafmt", "did",
    "bfont", "bsize", "id", "other"
  ]
  deckKeys = [
    "id", "name", "mod", "usn", "collapsed", "browserCollapsed", "newToday",
    "revToday", "lrnToday", "timeToday", "dyn", "conf", "extendNew",
    "extendReview", "extendRev", "desc", "markdownDescription", "md",
    "reviewLimit", "newLimit", "reviewLimitToday", "newLimitToday",
    "desiredRetention", "reschedule", "resched", "terms", "delays",
    "previewDelay", "previewAgainSecs", "previewHardSecs", "previewGoodSecs",
    "other"
  ]
  configKeys = [
    "id", "name", "mod", "usn", "new", "rev", "lapse", "newPerDayMinimum",
    "newGatherPriority", "newSortOrder", "newMix", "reviewOrder",
    "interdayLearningMix", "buryInterdayLearning", "autoplay", "maxTaken",
    "timer", "stopTimerOnAnswer", "secondsToShowQuestion",
    "secondsToShowAnswer", "questionAction", "answerAction", "waitForAudio",
    "replayq", "fsrsWeights", "fsrsParams4", "fsrsParams5", "fsrsParams6",
    "easyDaysPercentages", "desiredRetention", "ignoreRevlogsBeforeDate",
    "sm2Retention", "weightSearch", "other"
  ]
  configNewKeys = ["bury", "delays", "perDay", "initialFactor", "ints", "order"]
  configRevKeys = ["bury", "ease4", "hardFactor", "ivlFct", "maxIvl", "perDay"]
  configLapseKeys = ["delays", "leechAction", "leechFails", "minInt", "mult"]

proc fail(message: string) {.noreturn.} =
  raise newException(NimankiSerializationError, message)

proc finite(value: float64|float32): bool =
  classify(value) notin {fcNaN, fcInf, fcNegInf}

proc parseRoot(text: string): JsonNode =
  try:
    result = parseJson(text)
  except CatchableError:
    raise newException(NimankiSerializationError,
      "Invalid schema-11 JSON: " & getCurrentExceptionMsg())
  if result.kind != JObject:
    fail("Schema-11 JSON must be a top-level object")

proc decimalId(text, context: string): int64 =
  if text.len == 0:
    fail(context & " is empty")
  var firstDigit = 0
  if text[0] in {'+', '-'}:
    firstDigit = 1
  if firstDigit == text.len:
    fail(context & " is not a decimal int64: " & text)
  for i in firstDigit ..< text.len:
    if text[i] notin Digits:
      fail(context & " is not a decimal int64: " & text)
  try:
    parseBiggestInt(text)
  except ValueError:
    fail(context & " is outside the int64 range: " & text)

proc firstMember(obj: JsonNode, keys: openArray[string]): JsonNode =
  for key in keys:
    result = obj{key}
    if not result.isNil:
      return

proc readObject(node: JsonNode, context: string): JsonNode =
  if node.isNil or node.kind != JObject:
    fail(context & " must be a JSON object")
  node

proc readArray(node: JsonNode, context: string): JsonNode =
  if node.isNil or node.kind != JArray:
    fail(context & " must be a JSON array")
  node

proc readString(node: JsonNode, context: string): string =
  if node.isNil or node.kind != JString:
    fail(context & " must be a string")
  node.str

proc readInt64(node: JsonNode, context: string): int64 =
  if node.isNil:
    fail(context & " must be an integer")
  case node.kind
  of JInt:
    node.num
  of JString:
    decimalId(node.str, context)
  else:
    fail(context & " must be an integer or decimal integer string")

proc readInt32(node: JsonNode, context: string): int32 =
  let value = readInt64(node, context)
  if value < int64(int32.low) or value > int64(int32.high):
    fail(context & " is outside the int32 range")
  int32(value)

proc readUint32(node: JsonNode, context: string): uint32 =
  let value = readInt64(node, context)
  if value < 0 or value > int64(uint32.high):
    fail(context & " is outside the uint32 range")
  uint32(value)

proc readInt(node: JsonNode, context: string): int =
  let value = readInt64(node, context)
  if value < int64(int.low) or value > int64(int.high):
    fail(context & " is outside the int range")
  int(value)

proc readBool(node: JsonNode, context: string): bool =
  if node.isNil:
    fail(context & " must be a boolean")
  case node.kind
  of JBool:
    node.bval
  of JInt, JString:
    let value = readInt64(node, context)
    if value == 0:
      false
    elif value == 1:
      true
    else:
      fail(context & " must be false/true or 0/1")
  else:
    fail(context & " must be false/true or 0/1")

proc readFloat32(node: JsonNode, context: string): float32 =
  var value: float64
  if node.isNil:
    fail(context & " must be a number")
  case node.kind
  of JInt:
    value = float64(node.num)
  of JFloat:
    value = node.fnum
  else:
    fail(context & " must be a number")
  if not finite(value):
    fail(context & " must be finite")
  result = float32(value)
  if not finite(result):
    fail(context & " is outside the float32 range")

proc stringMember(obj: JsonNode, key: string; default = ""): string =
  let node = obj{key}
  if node.isNil: default else: readString(node, key)

proc int64Member(obj: JsonNode, key: string, default = 0'i64): int64 =
  let node = obj{key}
  if node.isNil: default else: readInt64(node, key)

proc int32Member(obj: JsonNode, key: string, default = 0'i32): int32 =
  let node = obj{key}
  if node.isNil: default else: readInt32(node, key)

proc uint32Member(obj: JsonNode, key: string, default = 0'u32): uint32 =
  let node = obj{key}
  if node.isNil: default else: readUint32(node, key)

proc intMember(obj: JsonNode, key: string, default = 0): int =
  let node = obj{key}
  if node.isNil: default else: readInt(node, key)

proc boolMember(obj: JsonNode, key: string, default = false): bool =
  let node = obj{key}
  if node.isNil: default else: readBool(node, key)

proc float32Member(obj: JsonNode, key: string, default = 0'f32): float32 =
  let node = obj{key}
  if node.isNil: default else: readFloat32(node, key)

proc optionalInt64(obj: JsonNode, key: string): Option[int64] =
  let node = obj{key}
  if node.isNil or node.kind == JNull:
    none(int64)
  else:
    some(readInt64(node, key))

proc optionalUint32(obj: JsonNode, key: string): Option[uint32] =
  let node = obj{key}
  if node.isNil or node.kind == JNull:
    none(uint32)
  else:
    some(readUint32(node, key))

proc readBytes(node: JsonNode, context: string): seq[byte] =
  if node.isNil or node.kind == JNull:
    return
  case node.kind
  of JString:
    result = newSeq[byte](node.str.len)
    for i, c in node.str:
      result[i] = byte(c)
  of JArray:
    result = newSeq[byte](node.elems.len)
    for i, item in node.elems:
      let value = readInt64(item, context & "[" & $i & "]")
      if value < 0 or value > 255:
        fail(context & " contains a value outside the byte range")
      result[i] = byte(value)
  else:
    fail(context & " must be a byte array or string")

proc bytesMember(obj: JsonNode, key: string): seq[byte] =
  readBytes(obj{key}, key)

proc floatSeq(node: JsonNode, context: string): seq[float32] =
  if node.isNil:
    return
  let array = readArray(node, context)
  result = newSeq[float32](array.elems.len)
  for i, item in array.elems:
    result[i] = readFloat32(item, context & "[" & $i & "]")

proc uintSeq(node: JsonNode, context: string): seq[uint32] =
  let array = readArray(node, context)
  result = newSeq[uint32](array.elems.len)
  for i, item in array.elems:
    result[i] = readUint32(item, context & "[" & $i & "]")

proc extraWithout(obj: JsonNode, known: openArray[string]): JsonNode =
  result = newJObject()
  for key in obj.fields.keys:
    if key notin known:
      result[key] = obj.fields[key]

proc mutableExtra(extra: JsonNode): JsonNode =
  if extra.isNil:
    return newJObject()
  if extra.kind != JObject:
    fail("extra must be a JSON object")
  result = newJObject()
  for key in extra.fields.keys:
    result[key] = extra.fields[key]

proc nestedExtra(extra: JsonNode, key: string): JsonNode =
  result = newJObject()
  let node = extra{key}
  if not node.isNil and node.kind == JObject:
    for nestedKey in node.fields.keys:
      result[nestedKey] = node.fields[nestedKey]

proc jsonBytes(bytes: seq[byte]): JsonNode =
  result = newJArray()
  for value in bytes:
    result.add newJInt(int64(value))

proc jsonFloats(values: seq[float32]): JsonNode =
  result = newJArray()
  for i, value in values:
    if not finite(value):
      fail("float sequence item " & $i & " must be finite")
    result.add newJFloat(float64(value))

proc jsonUints(values: seq[uint32]): JsonNode =
  result = newJArray()
  for value in values:
    result.add newJInt(int64(value))

proc jsonOption(value: Option[int64]): JsonNode =
  if value.isSome: newJInt(value.get) else: newJNull()

proc jsonOption(value: Option[uint32]): JsonNode =
  if value.isSome: newJInt(int64(value.get)) else: newJNull()

proc jsonDayLimit(value: Option[DayLimit]): JsonNode =
  if value.isNone:
    return newJNull()
  let limit = value.get
  %*{"limit": int64(limit.limit), "today": int64(limit.today)}

proc initialFactor(value: float32): int64 =
  let scaled = float64(value) * 1000.0
  if not finite(scaled) or scaled < 0 or scaled > 65535:
    fail("initialEase must convert to a uint16 initialFactor")
  int64(scaled)

proc retentionPercent(value: float32): int64 =
  let scaled = float64(value) * 100.0
  if not finite(scaled) or scaled < 0 or scaled > float64(uint32.high):
    fail("desiredRetention must convert to a uint32 percentage")
  int64(scaled)

proc parseRequirement(node: JsonNode): CardRequirement =
  let array = readArray(node, "card requirement")
  if array.elems.len != 3:
    fail("card requirement must contain ordinal, kind, and field ordinals")
  result.cardOrd = readUint32(array.elems[0], "requirement card ordinal")
  let kind = readString(array.elems[1], "requirement kind")
  case kind
  of "none": result.kind = 0
  of "any": result.kind = 1
  of "all": result.kind = 2
  else: fail("unknown card requirement kind: " & kind)
  result.fieldOrds = uintSeq(readArray(array.elems[2], "requirement fields"),
    "requirement fields")

proc requirementToJson(requirement: CardRequirement): JsonNode =
  let kind = case requirement.kind
    of 0: "none"
    of 1: "any"
    of 2: "all"
    else: fail("unknown card requirement kind: " & $requirement.kind)
  result = newJArray()
  result.add newJInt(int64(requirement.cardOrd))
  result.add newJString(kind)
  result.add jsonUints(requirement.fieldOrds)

proc parseModelField(node: JsonNode): ModelField =
  let obj = readObject(node, "model field")
  result.ord = intMember(obj, "ord")
  result.name = stringMember(obj, "name")
  result.config = FieldConfig(
    sticky: boolMember(obj, "sticky"),
    rtl: boolMember(obj, "rtl"),
    fontName: stringMember(obj, "font"),
    description: stringMember(obj, "description"),
    plainText: boolMember(obj, "plainText"),
    collapsed: boolMember(obj, "collapsed"),
    excludeFromSearch: boolMember(obj, "excludeFromSearch"),
    id: optionalInt64(obj, "id"),
    tag: optionalUint32(obj, "tag"),
    preventDeletion: boolMember(obj, "preventDeletion"),
    other: bytesMember(obj, "other")
  )
  let fontSize = firstMember(obj, ["fontSize", "size"])
  if not fontSize.isNil:
    result.config.fontSize = readUint32(fontSize, "fontSize")
  result.extra = extraWithout(obj, fieldKeys)

proc modelFieldToJson(field: ModelField): JsonNode =
  result = mutableExtra(field.extra)
  result["ord"] = newJInt(int64(field.ord))
  result["name"] = newJString(field.name)
  result["sticky"] = newJBool(field.config.sticky)
  result["rtl"] = newJBool(field.config.rtl)
  result["font"] = newJString(field.config.fontName)
  result["size"] = newJInt(int64(field.config.fontSize))
  result["description"] = newJString(field.config.description)
  result["plainText"] = newJBool(field.config.plainText)
  result["collapsed"] = newJBool(field.config.collapsed)
  result["excludeFromSearch"] = newJBool(field.config.excludeFromSearch)
  result["id"] = jsonOption(field.config.id)
  result["tag"] = jsonOption(field.config.tag)
  result["preventDeletion"] = newJBool(field.config.preventDeletion)
  result["other"] = jsonBytes(field.config.other)

proc parseTemplate(node: JsonNode): CardTemplate =
  let obj = readObject(node, "card template")
  result.ord = intMember(obj, "ord")
  result.name = stringMember(obj, "name")
  result.mtimeSecs = int64Member(obj, "mtime")
  result.usn = int32Member(obj, "usn")
  result.questionFormat = stringMember(obj, "qfmt")
  result.answerFormat = stringMember(obj, "afmt")
  result.browserQuestionFormat = stringMember(obj, "bqfmt")
  result.browserAnswerFormat = stringMember(obj, "bafmt")
  result.browserFontName = stringMember(obj, "bfont")
  result.browserFontSize = uint32Member(obj, "bsize")
  result.id = optionalInt64(obj, "id")
  result.other = bytesMember(obj, "other")
  let did = obj{"did"}
  if not did.isNil and did.kind != JNull:
    result.targetDeckId = DeckId(readInt64(did, "did"))
  result.extra = extraWithout(obj, templateKeys)

proc templateToJson(tmpl: CardTemplate): JsonNode =
  result = mutableExtra(tmpl.extra)
  result["ord"] = newJInt(int64(tmpl.ord))
  result["name"] = newJString(tmpl.name)
  result["mtime"] = newJInt(tmpl.mtimeSecs)
  result["usn"] = newJInt(int64(tmpl.usn))
  result["qfmt"] = newJString(tmpl.questionFormat)
  result["afmt"] = newJString(tmpl.answerFormat)
  result["bqfmt"] = newJString(tmpl.browserQuestionFormat)
  result["bafmt"] = newJString(tmpl.browserAnswerFormat)
  if int64(tmpl.targetDeckId) == 0:
    result["did"] = newJNull()
  else:
    result["did"] = newJInt(int64(tmpl.targetDeckId))
  result["bfont"] = newJString(tmpl.browserFontName)
  result["bsize"] = newJInt(int64(tmpl.browserFontSize))
  result["id"] = jsonOption(tmpl.id)
  result["other"] = jsonBytes(tmpl.other)

proc parseModel(node: JsonNode): NoteModel =
  let obj = readObject(node, "note model")
  result.id = ModelId(int64Member(obj, "id"))
  result.name = stringMember(obj, "name")
  result.mtimeSecs = int64Member(obj, "mod")
  result.usn = int32Member(obj, "usn")
  result.kind = int32Member(obj, "type")
  result.sortField = intMember(obj, "sortf")
  result.css = stringMember(obj, "css")
  result.latexPre = stringMember(obj, "latexPre")
  result.latexPost = stringMember(obj, "latexPost")
  let latexSvg = firstMember(obj, ["latexSvg", "latexsvg"])
  if not latexSvg.isNil:
    result.latexSvg = readBool(latexSvg, "latexSvg")
  result.originalStockKind = int32Member(obj, "originalStockKind")
  result.originalId = optionalInt64(obj, "originalId")
  result.other = bytesMember(obj, "other")

  let requirements = firstMember(obj, ["reqs", "req"])
  if not requirements.isNil:
    let array = readArray(requirements, "reqs")
    for item in array.elems:
      result.requirements.add parseRequirement(item)
  let fields = obj{"flds"}
  if not fields.isNil:
    for item in readArray(fields, "flds").elems:
      result.fields.add parseModelField(item)
  let templates = obj{"tmpls"}
  if not templates.isNil:
    for item in readArray(templates, "tmpls").elems:
      result.templates.add parseTemplate(item)
  result.extra = extraWithout(obj, modelKeys)

proc modelToJson(model: NoteModel): JsonNode =
  result = mutableExtra(model.extra)
  result["id"] = newJInt(int64(model.id))
  result["name"] = newJString(model.name)
  result["mod"] = newJInt(model.mtimeSecs)
  result["usn"] = newJInt(int64(model.usn))
  result["type"] = newJInt(int64(model.kind))
  result["sortf"] = newJInt(int64(model.sortField))
  result["css"] = newJString(model.css)
  result["latexPre"] = newJString(model.latexPre)
  result["latexPost"] = newJString(model.latexPost)
  result["latexsvg"] = newJBool(model.latexSvg)
  var requirements = newJArray()
  for requirement in model.requirements:
    requirements.add requirementToJson(requirement)
  result["req"] = requirements
  result["originalStockKind"] = newJInt(int64(model.originalStockKind))
  result["originalId"] = jsonOption(model.originalId)
  var fields = newJArray()
  for field in model.fields:
    fields.add modelFieldToJson(field)
  result["flds"] = fields
  var templates = newJArray()
  for tmpl in model.templates:
    templates.add templateToJson(tmpl)
  result["tmpls"] = templates
  result["other"] = jsonBytes(model.other)

proc parseToday(obj: JsonNode, key: string): tuple[day: uint32, amount: int32] =
  let node = obj{key}
  if node.isNil:
    return
  let array = readArray(node, key)
  if array.elems.len != 2:
    fail(key & " must contain day and amount")
  result.day = readUint32(array.elems[0], key & " day")
  result.amount = readInt32(array.elems[1], key & " amount")

proc parseDayLimit(obj: JsonNode, key: string): Option[DayLimit] =
  let node = obj{key}
  if node.isNil or node.kind == JNull:
    return none(DayLimit)
  let limit = readObject(node, key)
  some(DayLimit(
    limit: uint32Member(limit, "limit"),
    today: uint32Member(limit, "today")
  ))

proc parseSearchTerm(node: JsonNode): DeckSearchTerm =
  let array = readArray(node, "filtered deck search term")
  if array.elems.len != 3:
    fail("filtered deck search term must contain search, limit, and order")
  result.search = readString(array.elems[0], "search term")
  result.limit = readUint32(array.elems[1], "search limit")
  result.order = readInt32(array.elems[2], "search order")

proc parseDeck(node: JsonNode): Deck =
  let obj = readObject(node, "deck")
  result.id = DeckId(int64Member(obj, "id"))
  result.name = stringMember(obj, "name")
  result.mtimeSecs = int64Member(obj, "mod")
  result.usn = int32Member(obj, "usn")
  result.studyCollapsed = boolMember(obj, "collapsed")
  result.browserCollapsed = boolMember(obj, "browserCollapsed")
  result.filtered = boolMember(obj, "dyn")
  result.configId = DeckConfigId(int64Member(obj, "conf"))
  result.extendNew = uint32Member(obj, "extendNew")
  let extendReview = firstMember(obj, ["extendReview", "extendRev"])
  if not extendReview.isNil:
    result.extendReview = readUint32(extendReview, "extendReview")
  result.description = stringMember(obj, "desc")
  let markdown = firstMember(obj, ["markdownDescription", "md"])
  if not markdown.isNil:
    result.markdownDescription = readBool(markdown, "markdownDescription")
  result.reviewLimit = optionalUint32(obj, "reviewLimit")
  result.newLimit = optionalUint32(obj, "newLimit")
  result.reviewLimitToday = parseDayLimit(obj, "reviewLimitToday")
  result.newLimitToday = parseDayLimit(obj, "newLimitToday")
  let retention = optionalUint32(obj, "desiredRetention")
  if retention.isSome:
    result.desiredRetention = some(float32(retention.get) / 100.0'f32)
  let reschedule = firstMember(obj, ["reschedule", "resched"])
  if not reschedule.isNil:
    result.reschedule = readBool(reschedule, "reschedule")
  result.previewDelay = uint32Member(obj, "previewDelay")
  result.previewAgainSecs = uint32Member(obj, "previewAgainSecs")
  result.previewHardSecs = uint32Member(obj, "previewHardSecs")
  result.previewGoodSecs = uint32Member(obj, "previewGoodSecs")
  result.commonOther = bytesMember(obj, "other")

  let newToday = parseToday(obj, "newToday")
  let revToday = parseToday(obj, "revToday")
  let lrnToday = parseToday(obj, "lrnToday")
  let timeToday = parseToday(obj, "timeToday")
  result.lastDayStudied = max(max(newToday.day, revToday.day), max(lrnToday.day, timeToday.day))
  result.newStudied = if newToday.day == result.lastDayStudied: newToday.amount else: 0
  result.reviewStudied = if revToday.day == result.lastDayStudied: revToday.amount else: 0
  result.learningStudied = if lrnToday.day == result.lastDayStudied: lrnToday.amount else: 0
  result.millisecondsStudied = if timeToday.day == result.lastDayStudied: timeToday.amount else: 0

  let terms = obj{"terms"}
  if not terms.isNil:
    for item in readArray(terms, "terms").elems:
      result.searchTerms.add parseSearchTerm(item)
  let delays = obj{"delays"}
  if not delays.isNil and delays.kind != JNull:
    result.delays = floatSeq(delays, "delays")
  result.extra = extraWithout(obj, deckKeys)

proc deckToJson(deck: Deck): JsonNode =
  result = mutableExtra(deck.extra)
  result["id"] = newJInt(int64(deck.id))
  result["name"] = newJString(deck.name)
  result["mod"] = newJInt(deck.mtimeSecs)
  result["usn"] = newJInt(int64(deck.usn))
  result["collapsed"] = newJBool(deck.studyCollapsed)
  result["browserCollapsed"] = newJBool(deck.browserCollapsed)
  let day = int64(deck.lastDayStudied)
  result["newToday"] = %*[day, int64(deck.newStudied)]
  result["revToday"] = %*[day, int64(deck.reviewStudied)]
  result["lrnToday"] = %*[day, int64(deck.learningStudied)]
  result["timeToday"] = %*[day, int64(deck.millisecondsStudied)]
  result["dyn"] = newJInt(if deck.filtered: 1 else: 0)
  result["desc"] = newJString(deck.description)
  result["markdownDescription"] = newJBool(deck.markdownDescription)
  result["other"] = jsonBytes(deck.commonOther)
  if deck.filtered:
    result["resched"] = newJBool(deck.reschedule)
    var terms = newJArray()
    for term in deck.searchTerms:
      var item = newJArray()
      item.add newJString(term.search)
      item.add newJInt(int64(term.limit))
      item.add newJInt(int64(term.order))
      terms.add item
    result["terms"] = terms
    result["delays"] = jsonFloats(deck.delays)
    result["previewDelay"] = newJInt(int64(deck.previewDelay))
    result["previewAgainSecs"] = newJInt(int64(deck.previewAgainSecs))
    result["previewHardSecs"] = newJInt(int64(deck.previewHardSecs))
    result["previewGoodSecs"] = newJInt(int64(deck.previewGoodSecs))
  else:
    result["conf"] = newJInt(int64(deck.configId))
    result["extendNew"] = newJInt(int64(deck.extendNew))
    result["extendRev"] = newJInt(int64(deck.extendReview))
    result["reviewLimit"] = jsonOption(deck.reviewLimit)
    result["newLimit"] = jsonOption(deck.newLimit)
    result["reviewLimitToday"] = jsonDayLimit(deck.reviewLimitToday)
    result["newLimitToday"] = jsonDayLimit(deck.newLimitToday)
    if deck.desiredRetention.isSome:
      result["desiredRetention"] = newJInt(retentionPercent(deck.desiredRetention.get))
    else:
      result["desiredRetention"] = newJNull()

proc nestedObject(obj: JsonNode, key: string): JsonNode =
  let node = obj{key}
  if node.isNil: newJObject() else: readObject(node, key)

proc keepNestedExtra(extra: JsonNode, key: string, obj: JsonNode,
                     known: openArray[string]) =
  let unknown = extraWithout(obj, known)
  if unknown.fields.len > 0:
    extra[key] = unknown

proc parseDeckConfig(node: JsonNode): DeckConfig =
  let obj = readObject(node, "deck config")
  let newConfig = nestedObject(obj, "new")
  let revConfig = nestedObject(obj, "rev")
  let lapseConfig = nestedObject(obj, "lapse")
  result.id = DeckConfigId(int64Member(obj, "id"))
  result.name = stringMember(obj, "name")
  result.mtimeSecs = int64Member(obj, "mod")
  result.usn = int32Member(obj, "usn")
  result.learnSteps = floatSeq(newConfig{"delays"}, "new.delays")
  result.relearnSteps = floatSeq(lapseConfig{"delays"}, "lapse.delays")
  let fsrs4 = firstMember(obj, ["fsrsWeights", "fsrsParams4"])
  if not fsrs4.isNil:
    result.fsrsParams4 = floatSeq(fsrs4, "fsrsWeights")
  result.fsrsParams5 = floatSeq(obj{"fsrsParams5"}, "fsrsParams5")
  result.fsrsParams6 = floatSeq(obj{"fsrsParams6"}, "fsrsParams6")
  result.easyDaysPercentages = floatSeq(obj{"easyDaysPercentages"}, "easyDaysPercentages")
  result.newPerDay = uint32Member(newConfig, "perDay")
  result.reviewsPerDay = uint32Member(revConfig, "perDay")
  result.newPerDayMinimum = uint32Member(obj, "newPerDayMinimum")
  result.initialEase = float32(uint32Member(newConfig, "initialFactor")) / 1000.0'f32
  result.easyMultiplier = float32Member(revConfig, "ease4")
  result.hardMultiplier = float32Member(revConfig, "hardFactor")
  result.lapseMultiplier = float32Member(lapseConfig, "mult")
  result.intervalMultiplier = float32Member(revConfig, "ivlFct")
  result.maximumReviewInterval = uint32Member(revConfig, "maxIvl")
  result.minimumLapseInterval = uint32Member(lapseConfig, "minInt")
  let intervals = newConfig{"ints"}
  if not intervals.isNil:
    let array = readArray(intervals, "new.ints")
    if array.elems.len < 2:
      fail("new.ints must contain at least good and easy intervals")
    result.graduatingIntervalGood = readUint32(array.elems[0], "new.ints[0]")
    result.graduatingIntervalEasy = readUint32(array.elems[1], "new.ints[1]")
  result.newCardInsertOrder = int32Member(newConfig, "order")
  result.newCardGatherPriority = int32Member(obj, "newGatherPriority")
  result.newCardSortOrder = int32Member(obj, "newSortOrder")
  result.newMix = int32Member(obj, "newMix")
  result.reviewOrder = int32Member(obj, "reviewOrder")
  result.interdayLearningMix = int32Member(obj, "interdayLearningMix")
  result.leechAction = int32Member(lapseConfig, "leechAction")
  result.leechThreshold = uint32Member(lapseConfig, "leechFails")
  result.disableAutoplay = not boolMember(obj, "autoplay", true)
  result.capAnswerTimeToSecs = uint32Member(obj, "maxTaken")
  result.showTimer = boolMember(obj, "timer")
  result.stopTimerOnAnswer = boolMember(obj, "stopTimerOnAnswer")
  result.secondsToShowQuestion = float32Member(obj, "secondsToShowQuestion")
  result.secondsToShowAnswer = float32Member(obj, "secondsToShowAnswer")
  result.questionAction = int32Member(obj, "questionAction")
  result.answerAction = int32Member(obj, "answerAction")
  result.waitForAudio = boolMember(obj, "waitForAudio", true)
  result.skipQuestionWhenReplayingAnswer = not boolMember(obj, "replayq", true)
  result.buryNew = boolMember(newConfig, "bury")
  result.buryReviews = boolMember(revConfig, "bury")
  result.buryInterdayLearning = boolMember(obj, "buryInterdayLearning")
  result.desiredRetention = float32Member(obj, "desiredRetention")
  result.ignoreRevlogsBeforeDate = stringMember(obj, "ignoreRevlogsBeforeDate")
  result.historicalRetention = float32Member(obj, "sm2Retention")
  result.paramSearch = stringMember(obj, "weightSearch")
  result.other = bytesMember(obj, "other")
  result.extra = extraWithout(obj, configKeys)
  keepNestedExtra(result.extra, "new", newConfig, configNewKeys)
  keepNestedExtra(result.extra, "rev", revConfig, configRevKeys)
  keepNestedExtra(result.extra, "lapse", lapseConfig, configLapseKeys)

proc deckConfigToJson(config: DeckConfig): JsonNode =
  for value in [config.easyMultiplier, config.hardMultiplier,
      config.lapseMultiplier, config.intervalMultiplier,
      config.secondsToShowQuestion, config.secondsToShowAnswer,
      config.desiredRetention, config.historicalRetention]:
    if not finite(value):
      fail("deck-config numeric values must be finite")
  result = mutableExtra(config.extra)
  result["id"] = newJInt(int64(config.id))
  result["name"] = newJString(config.name)
  result["mod"] = newJInt(config.mtimeSecs)
  result["usn"] = newJInt(int64(config.usn))
  var newConfig = nestedExtra(result, "new")
  newConfig["bury"] = newJBool(config.buryNew)
  newConfig["delays"] = jsonFloats(config.learnSteps)
  newConfig["perDay"] = newJInt(int64(config.newPerDay))
  newConfig["initialFactor"] = newJInt(initialFactor(config.initialEase))
  newConfig["ints"] = %*[
    int64(config.graduatingIntervalGood),
    int64(config.graduatingIntervalEasy),
    0
  ]
  newConfig["order"] = newJInt(int64(config.newCardInsertOrder))
  result["new"] = newConfig
  var revConfig = nestedExtra(result, "rev")
  revConfig["bury"] = newJBool(config.buryReviews)
  revConfig["ease4"] = newJFloat(float64(config.easyMultiplier))
  revConfig["hardFactor"] = newJFloat(float64(config.hardMultiplier))
  revConfig["ivlFct"] = newJFloat(float64(config.intervalMultiplier))
  revConfig["maxIvl"] = newJInt(int64(config.maximumReviewInterval))
  revConfig["perDay"] = newJInt(int64(config.reviewsPerDay))
  result["rev"] = revConfig
  var lapseConfig = nestedExtra(result, "lapse")
  lapseConfig["delays"] = jsonFloats(config.relearnSteps)
  lapseConfig["leechAction"] = newJInt(int64(config.leechAction))
  lapseConfig["leechFails"] = newJInt(int64(config.leechThreshold))
  lapseConfig["minInt"] = newJInt(int64(config.minimumLapseInterval))
  lapseConfig["mult"] = newJFloat(float64(config.lapseMultiplier))
  result["lapse"] = lapseConfig
  result["newPerDayMinimum"] = newJInt(int64(config.newPerDayMinimum))
  result["newGatherPriority"] = newJInt(int64(config.newCardGatherPriority))
  result["newSortOrder"] = newJInt(int64(config.newCardSortOrder))
  result["newMix"] = newJInt(int64(config.newMix))
  result["reviewOrder"] = newJInt(int64(config.reviewOrder))
  result["interdayLearningMix"] = newJInt(int64(config.interdayLearningMix))
  result["autoplay"] = newJBool(not config.disableAutoplay)
  result["maxTaken"] = newJInt(int64(config.capAnswerTimeToSecs))
  result["timer"] = newJInt(if config.showTimer: 1 else: 0)
  result["stopTimerOnAnswer"] = newJBool(config.stopTimerOnAnswer)
  result["secondsToShowQuestion"] = newJFloat(float64(config.secondsToShowQuestion))
  result["secondsToShowAnswer"] = newJFloat(float64(config.secondsToShowAnswer))
  result["questionAction"] = newJInt(int64(config.questionAction))
  result["answerAction"] = newJInt(int64(config.answerAction))
  result["waitForAudio"] = newJBool(config.waitForAudio)
  result["replayq"] = newJBool(not config.skipQuestionWhenReplayingAnswer)
  result["buryInterdayLearning"] = newJBool(config.buryInterdayLearning)
  result["fsrsWeights"] = jsonFloats(config.fsrsParams4)
  result["fsrsParams5"] = jsonFloats(config.fsrsParams5)
  result["fsrsParams6"] = jsonFloats(config.fsrsParams6)
  result["easyDaysPercentages"] = jsonFloats(config.easyDaysPercentages)
  result["desiredRetention"] = newJFloat(float64(config.desiredRetention))
  result["ignoreRevlogsBeforeDate"] = newJString(config.ignoreRevlogsBeforeDate)
  result["sm2Retention"] = newJFloat(float64(config.historicalRetention))
  result["weightSearch"] = newJString(config.paramSearch)
  result["other"] = jsonBytes(config.other)

proc parseModelsJson*(text: string): seq[NoteModel] =
  ## Parse a schema-11 top-level object keyed by decimal note-model IDs.
  let root = parseRoot(text)
  for key in root.fields.keys:
    discard decimalId(key, "model map key")
    result.add parseModel(root.fields[key])

proc modelsToJson*(models: seq[NoteModel]): string =
  ## Serialize note models as a schema-11 object keyed by decimal IDs.
  var root = newJObject()
  for model in models:
    root[$int64(model.id)] = modelToJson(model)
  $root

proc parseDecksJson*(text: string): seq[Deck] =
  ## Parse a schema-11 top-level object keyed by decimal deck IDs.
  let root = parseRoot(text)
  for key in root.fields.keys:
    discard decimalId(key, "deck map key")
    result.add parseDeck(root.fields[key])

proc decksToJson*(decks: seq[Deck]): string =
  ## Serialize decks as a schema-11 object keyed by decimal IDs.
  var root = newJObject()
  for deck in decks:
    root[$int64(deck.id)] = deckToJson(deck)
  $root

proc parseDeckConfigsJson*(text: string): seq[DeckConfig] =
  ## Parse a schema-11 top-level object keyed by decimal deck-config IDs.
  let root = parseRoot(text)
  for key in root.fields.keys:
    discard decimalId(key, "deck-config map key")
    result.add parseDeckConfig(root.fields[key])

proc deckConfigsToJson*(configs: seq[DeckConfig]): string =
  ## Serialize deck configs as a schema-11 object keyed by decimal IDs.
  var root = newJObject()
  for config in configs:
    root[$int64(config.id)] = deckConfigToJson(config)
  $root
