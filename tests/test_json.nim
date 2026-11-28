import std/[json, options, strutils]
import unittest
import nimanki/errors
import nimanki/types
import nimanki/serialization/json

suite "schema-11 note-model JSON":
  test "all model, field, template, requirement, and unknown fields round-trip":
    let text = """
      {
        "9223372036854775807": {
          "id": 9223372036854775807,
          "name": "日本語 🚀",
          "mod": "1700000000",
          "usn": -12,
          "type": 1,
          "sortf": 2,
          "css": ".card { color: navy; }",
          "latexPre": "\\begin{document}",
          "latexPost": "\\end{document}",
          "latexSvg": true,
          "reqs": [[0, "any", [0, 2]], [1, "none", []], [2, "all", [1]]],
          "originalStockKind": 7,
          "originalId": "-9223372036854775808",
          "flds": [{
            "ord": 0,
            "name": "Front θ",
            "sticky": true,
            "rtl": 1,
            "font": "Noto Sans",
            "fontSize": 24,
            "description": "説明",
            "plainText": true,
            "collapsed": true,
            "excludeFromSearch": true,
            "id": 9007199254740993,
            "tag": 4294967295,
            "preventDeletion": true,
            "other": [0, 127, 128, 255],
            "fieldFuture": {"kept": [1, 2]}
          }],
          "tmpls": [{
            "ord": 0,
            "name": "Card 🚀",
            "mtime": 1700000001,
            "usn": -2,
            "qfmt": "{{Front}}",
            "afmt": "{{Back}}",
            "bqfmt": "browser question",
            "bafmt": "browser answer",
            "did": 1234567890123,
            "bfont": "Serif",
            "bsize": 18,
            "id": -9007199254740993,
            "other": "template bytes",
            "templateFuture": true
          }],
          "other": [1, 2, 253],
          "modelFuture": {"answer": 42}
        }
      }
    """
    let models = parseModelsJson(text)
    check models.len == 1
    let model = models[0]
    check model.id == ModelId(int64.high)
    check model.name == "日本語 🚀"
    check model.mtimeSecs == 1700000000
    check model.usn == -12
    check model.kind == 1
    check model.sortField == 2
    check model.css == ".card { color: navy; }"
    check model.latexPre == "\\begin{document}"
    check model.latexPost == "\\end{document}"
    check model.latexSvg
    check model.originalStockKind == 7
    check model.originalId == some(int64.low)
    check model.other == @[1'u8, 2, 253]
    check model.extra["modelFuture"]["answer"].getInt == 42
    check model.requirements == @[
      CardRequirement(cardOrd: 0, kind: 1, fieldOrds: @[0'u32, 2]),
      CardRequirement(cardOrd: 1, kind: 0, fieldOrds: @[]),
      CardRequirement(cardOrd: 2, kind: 2, fieldOrds: @[1'u32])
    ]

    check model.fields.len == 1
    let field = model.fields[0]
    check field.ord == 0
    check field.name == "Front θ"
    check field.config.sticky
    check field.config.rtl
    check field.config.fontName == "Noto Sans"
    check field.config.fontSize == 24
    check field.config.description == "説明"
    check field.config.plainText
    check field.config.collapsed
    check field.config.excludeFromSearch
    check field.config.id == some(9007199254740993'i64)
    check field.config.tag == some(uint32.high)
    check field.config.preventDeletion
    check field.config.other == @[0'u8, 127, 128, 255]
    check field.extra["fieldFuture"]["kept"][1].getInt == 2

    check model.templates.len == 1
    let tmpl = model.templates[0]
    check tmpl.ord == 0
    check tmpl.name == "Card 🚀"
    check tmpl.mtimeSecs == 1700000001
    check tmpl.usn == -2
    check tmpl.questionFormat == "{{Front}}"
    check tmpl.answerFormat == "{{Back}}"
    check tmpl.browserQuestionFormat == "browser question"
    check tmpl.browserAnswerFormat == "browser answer"
    check tmpl.targetDeckId == DeckId(1234567890123'i64)
    check tmpl.browserFontName == "Serif"
    check tmpl.browserFontSize == 18
    check tmpl.id == some(-9007199254740993'i64)
    check tmpl.other == cast[seq[byte]]("template bytes")
    check tmpl.extra["templateFuture"].getBool

    let encoded = parseJson(modelsToJson(models))
    let output = encoded[$int64.high]
    check output["id"].getBiggestInt == int64.high
    check output["name"].getStr == "日本語 🚀"
    check output["req"][1][1].getStr == "none"
    check output["flds"][0]["size"].getInt == 24
    check output["flds"][0]["fieldFuture"]["kept"][0].getInt == 1
    check output["tmpls"][0]["templateFuture"].getBool
    check output["modelFuture"]["answer"].getInt == 42
    check output["other"] == %[1, 2, 253]
    check output["tmpls"][0]["other"] == %[
      116, 101, 109, 112, 108, 97, 116, 101, 32, 98, 121, 116, 101, 115
    ]
    check parseModelsJson(modelsToJson(models)) == models

  test "missing and null options stay none":
    let models = parseModelsJson("""
      {"1": {
        "id": 1, "name": "Options", "originalId": null,
        "flds": [{"name": "A", "id": null}, {"name": "B", "tag": null}],
        "tmpls": [{"name": "T", "did": null, "id": null}]
      }}
    """)
    check models[0].originalId.isNone
    check models[0].fields[0].config.id.isNone
    check models[0].fields[0].config.tag.isNone
    check models[0].fields[1].config.id.isNone
    check models[0].fields[1].config.tag.isNone
    check models[0].templates[0].id.isNone
    check models[0].templates[0].targetDeckId == DeckId(0)
    let output = parseJson(modelsToJson(models))["1"]
    check output["originalId"].kind == JNull
    check output["flds"][0]["id"].kind == JNull
    check output["flds"][0]["tag"].kind == JNull
    check output["tmpls"][0]["did"].kind == JNull
    check output["tmpls"][0]["id"].kind == JNull

  test "legacy aliases and int64 minimum ID are supported":
    let models = parseModelsJson("""
      {"-9223372036854775808": {
        "id": -9223372036854775808, "name": "Legacy", "latexsvg": 1,
        "req": [[0, "all", [0]]],
        "flds": [{"name": "A", "size": 21}], "tmpls": []
      }}
    """)
    check models[0].id == ModelId(int64.low)
    check models[0].latexSvg
    check models[0].fields[0].config.fontSize == 21
    check models[0].requirements[0].kind == 2
    let output = modelsToJson(models)
    check parseJson(output).hasKey($int64.low)
    check parseModelsJson(output) == models

  test "known values override stale extra members":
    var model = NoteModel(
      id: ModelId(44), name: "Actual",
      fields: @[ModelField(
        name: "Field", config: FieldConfig(fontSize: 17),
        extra: %*{"fontSize": 999, "unknown": "field"}
      )],
      templates: @[CardTemplate(
        name: "Template", questionFormat: "Q",
        extra: %*{"qfmt": "stale", "unknown": "template"}
      )],
      extra: %*{"name": "stale", "id": 0, "unknown": "model"}
    )
    let output = parseJson(modelsToJson(@[model]))["44"]
    check output["id"].getInt == 44
    check output["name"].getStr == "Actual"
    check output["unknown"].getStr == "model"
    check output["flds"][0]["size"].getInt == 17
    check output["flds"][0]["unknown"].getStr == "field"
    check output["tmpls"][0]["qfmt"].getStr == "Q"
    check output["tmpls"][0]["unknown"].getStr == "template"

suite "schema-11 deck JSON":
  test "normal deck maps every common and normal field":
    let decks = parseDecksJson("""
      {"9223372036854775806": {
        "id": 9223372036854775806,
        "name": "Parent::子供::🚀",
        "mod": 1700000100,
        "usn": -4,
        "collapsed": true,
        "browserCollapsed": true,
        "newToday": [345, 11],
        "revToday": [345, 22],
        "lrnToday": [345, 33],
        "timeToday": [345, 4444],
        "dyn": 0,
        "conf": 1234567890123,
        "extendNew": 50,
        "extendReview": 60,
        "desc": "説明 🚀",
        "markdownDescription": true,
        "reviewLimit": 70,
        "newLimit": null,
        "reviewLimitToday": {"limit": 80, "today": 81},
        "newLimitToday": null,
        "desiredRetention": 87,
        "other": "deck bytes",
        "deckFuture": {"x": "kept"}
      }}
    """)
    check decks.len == 1
    let deck = decks[0]
    check deck.id == DeckId(9223372036854775806'i64)
    check deck.name == "Parent::子供::🚀"
    check deck.mtimeSecs == 1700000100
    check deck.usn == -4
    check deck.studyCollapsed
    check deck.browserCollapsed
    check deck.lastDayStudied == 345
    check deck.newStudied == 11
    check deck.reviewStudied == 22
    check deck.learningStudied == 33
    check deck.millisecondsStudied == 4444
    check not deck.filtered
    check deck.configId == DeckConfigId(1234567890123'i64)
    check deck.extendNew == 50
    check deck.extendReview == 60
    check deck.description == "説明 🚀"
    check deck.markdownDescription
    check deck.reviewLimit == some(70'u32)
    check deck.newLimit.isNone
    check deck.reviewLimitToday == some(DayLimit(limit: 80, today: 81))
    check deck.newLimitToday.isNone
    check deck.desiredRetention == some(0.87'f32)
    check deck.commonOther == cast[seq[byte]]("deck bytes")
    check deck.extra["deckFuture"]["x"].getStr == "kept"

    let output = parseJson(decksToJson(decks))["9223372036854775806"]
    check output["name"].getStr == "Parent::子供::🚀"
    check output["newToday"] == %[345, 11]
    check output["revToday"] == %[345, 22]
    check output["lrnToday"] == %[345, 33]
    check output["timeToday"] == %[345, 4444]
    check output["dyn"].getInt == 0
    check output["conf"].getBiggestInt == 1234567890123'i64
    check output["extendRev"].getInt == 60
    check output["newLimit"].kind == JNull
    check output["newLimitToday"].kind == JNull
    check output["reviewLimitToday"] == %*{"limit": 80, "today": 81}
    check output["desiredRetention"].getInt == 87
    check output["deckFuture"]["x"].getStr == "kept"
    check parseDecksJson(decksToJson(decks)) == decks

  test "filtered deck maps terms, delays, and preview settings":
    let decks = parseDecksJson("""
      {"-8": {
        "id": -8, "name": "Filtered::復習", "dyn": true,
        "newToday": [100, 1], "revToday": [100, 2],
        "lrnToday": [100, 3], "timeToday": [100, 4],
        "desc": "filtered description", "markdownDescription": true,
        "reschedule": 1,
        "terms": [["deck:Parent::Child", "500", 2], ["tag:難しい", 25, 0]],
        "delays": [1.5, 10, 30.25],
        "previewDelay": 7,
        "previewAgainSecs": 61,
        "previewHardSecs": 62,
        "previewGoodSecs": 63,
        "other": [255, 0, 9],
        "filteredFuture": [true, null]
      }}
    """)
    let deck = decks[0]
    check deck.filtered
    check deck.name == "Filtered::復習"
    check deck.description == "filtered description"
    check deck.markdownDescription
    check deck.reschedule
    check deck.searchTerms == @[
      DeckSearchTerm(search: "deck:Parent::Child", limit: 500, order: 2),
      DeckSearchTerm(search: "tag:難しい", limit: 25, order: 0)
    ]
    check deck.delays == @[1.5'f32, 10, 30.25]
    check deck.previewDelay == 7
    check deck.previewAgainSecs == 61
    check deck.previewHardSecs == 62
    check deck.previewGoodSecs == 63
    check deck.commonOther == @[255'u8, 0, 9]
    check deck.extra["filteredFuture"][0].getBool
    check deck.extra["filteredFuture"][1].kind == JNull

    let output = parseJson(decksToJson(decks))["-8"]
    check output["dyn"].getInt == 1
    check output["resched"].getBool
    check output["terms"][0] == %*["deck:Parent::Child", 500, 2]
    check output["delays"] == %[1.5, 10.0, 30.25]
    check output["previewAgainSecs"].getInt == 61
    check output["filteredFuture"][1].kind == JNull
    check parseDecksJson(decksToJson(decks)) == decks

  test "legacy deck aliases and missing options are handled":
    let decks = parseDecksJson("""
      {"1": {
        "id": 1, "name": "A::B", "dyn": 0, "md": 1, "extendRev": 9,
        "reviewLimit": null, "reviewLimitToday": null, "desiredRetention": null
      }, "2": {
        "id": 2, "name": "Filtered", "dyn": 1, "resched": true,
        "terms": [], "delays": null
      }}
    """)
    check decks[0].markdownDescription
    check decks[0].extendReview == 9
    check decks[0].reviewLimit.isNone
    check decks[0].newLimit.isNone
    check decks[0].reviewLimitToday.isNone
    check decks[0].newLimitToday.isNone
    check decks[0].desiredRetention.isNone
    check decks[1].reschedule
    check decks[1].delays.len == 0
    check decksToJson(decks).contains("A::B")

  test "today counters from older days are reset like Anki":
    let deck = parseDecksJson("""
      {"1": {"id": 1, "newToday": [9, 10], "revToday": [10, 20],
        "lrnToday": [12, 30], "timeToday": [10, 40]}}
    """)[0]
    check deck.lastDayStudied == 12
    check deck.newStudied == 0
    check deck.reviewStudied == 0
    check deck.learningStudied == 30
    check deck.millisecondsStudied == 0

suite "schema-11 deck-config JSON":
  test "every deck-config field and nested unknown member round-trips":
    let configs = parseDeckConfigsJson("""
      {"9223372036854775805": {
        "id": 9223372036854775805,
        "name": "全部 🚀",
        "mod": 1700000200,
        "usn": -9,
        "new": {
          "bury": true, "delays": [0.5, 10], "perDay": 21,
          "initialFactor": 2750, "ints": [2, 5, 0], "order": 1,
          "newNestedFuture": {"v": 1}
        },
        "rev": {
          "bury": true, "ease4": 1.4, "hardFactor": 1.15,
          "ivlFct": 0.95, "maxIvl": 40000, "perDay": 201,
          "revNestedFuture": [2]
        },
        "lapse": {
          "delays": [15, 30], "leechAction": 1, "leechFails": 9,
          "minInt": 3, "mult": 0.25, "lapseNestedFuture": "yes"
        },
        "newPerDayMinimum": 4,
        "newGatherPriority": 5,
        "newSortOrder": 6,
        "newMix": 7,
        "reviewOrder": 8,
        "interdayLearningMix": 9,
        "autoplay": false,
        "maxTaken": 75,
        "timer": 1,
        "stopTimerOnAnswer": true,
        "secondsToShowQuestion": 12.5,
        "secondsToShowAnswer": 13.5,
        "questionAction": 1,
        "answerAction": 4,
        "waitForAudio": false,
        "replayq": false,
        "buryInterdayLearning": true,
        "fsrsWeights": [0.1, 0.2],
        "fsrsParams5": [0.3, 0.4, 0.5],
        "fsrsParams6": [0.6],
        "easyDaysPercentages": [1, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4],
        "desiredRetention": 0.91,
        "ignoreRevlogsBeforeDate": "2025-01-02",
        "sm2Retention": 0.82,
        "weightSearch": "deck:current",
        "other": "raw config",
        "configFuture": {"retained": true}
      }}
    """)
    check configs.len == 1
    let config = configs[0]
    check config.id == DeckConfigId(9223372036854775805'i64)
    check config.name == "全部 🚀"
    check config.mtimeSecs == 1700000200
    check config.usn == -9
    check config.learnSteps == @[0.5'f32, 10]
    check config.relearnSteps == @[15'f32, 30]
    check config.fsrsParams4 == @[0.1'f32, 0.2]
    check config.fsrsParams5 == @[0.3'f32, 0.4, 0.5]
    check config.fsrsParams6 == @[0.6'f32]
    check config.easyDaysPercentages == @[1'f32, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4]
    check config.newPerDay == 21
    check config.reviewsPerDay == 201
    check config.newPerDayMinimum == 4
    check config.initialEase == 2.75'f32
    check config.easyMultiplier == 1.4'f32
    check config.hardMultiplier == 1.15'f32
    check config.lapseMultiplier == 0.25'f32
    check config.intervalMultiplier == 0.95'f32
    check config.maximumReviewInterval == 40000
    check config.minimumLapseInterval == 3
    check config.graduatingIntervalGood == 2
    check config.graduatingIntervalEasy == 5
    check config.newCardInsertOrder == 1
    check config.newCardGatherPriority == 5
    check config.newCardSortOrder == 6
    check config.newMix == 7
    check config.reviewOrder == 8
    check config.interdayLearningMix == 9
    check config.leechAction == 1
    check config.leechThreshold == 9
    check config.disableAutoplay
    check config.capAnswerTimeToSecs == 75
    check config.showTimer
    check config.stopTimerOnAnswer
    check config.secondsToShowQuestion == 12.5'f32
    check config.secondsToShowAnswer == 13.5'f32
    check config.questionAction == 1
    check config.answerAction == 4
    check not config.waitForAudio
    check config.skipQuestionWhenReplayingAnswer
    check config.buryNew
    check config.buryReviews
    check config.buryInterdayLearning
    check config.desiredRetention == 0.91'f32
    check config.ignoreRevlogsBeforeDate == "2025-01-02"
    check config.historicalRetention == 0.82'f32
    check config.paramSearch == "deck:current"
    check config.other == cast[seq[byte]]("raw config")
    check config.extra["configFuture"]["retained"].getBool
    check config.extra["new"]["newNestedFuture"]["v"].getInt == 1
    check config.extra["rev"]["revNestedFuture"][0].getInt == 2
    check config.extra["lapse"]["lapseNestedFuture"].getStr == "yes"

    let output = parseJson(deckConfigsToJson(configs))["9223372036854775805"]
    check output["new"]["initialFactor"].getInt == 2750
    check output["new"]["ints"] == %[2, 5, 0]
    check output["newGatherPriority"].getInt == 5
    check not output.hasKey("newCardGatherPriority")
    check not output["autoplay"].getBool
    check output["timer"].getInt == 1
    check not output["replayq"].getBool
    check output["fsrsWeights"] == %[float64(0.1'f32), float64(0.2'f32)]
    check output.hasKey("fsrsWeights")
    check not output.hasKey("fsrsParams4")
    check output["sm2Retention"].getFloat == float64(0.82'f32)
    check output["weightSearch"].getStr == "deck:current"
    check output["configFuture"]["retained"].getBool
    check output["new"]["newNestedFuture"]["v"].getInt == 1
    check output["rev"]["revNestedFuture"][0].getInt == 2
    check output["lapse"]["lapseNestedFuture"].getStr == "yes"
    check parseDeckConfigsJson(deckConfigsToJson(configs)) == configs

  test "config known values override top-level and nested extras":
    var config = DeckConfig(
      id: DeckConfigId(2), name: "Real", initialEase: 2.5,
      newPerDay: 33, reviewsPerDay: 44, minimumLapseInterval: 5,
      extra: %*{
        "name": "stale", "configUnknown": 1,
        "new": {"perDay": 999, "newUnknown": 2},
        "rev": {"perDay": 999, "revUnknown": 3},
        "lapse": {"minInt": 999, "lapseUnknown": 4}
      }
    )
    let output = parseJson(deckConfigsToJson(@[config]))["2"]
    check output["name"].getStr == "Real"
    check output["configUnknown"].getInt == 1
    check output["new"]["perDay"].getInt == 33
    check output["new"]["newUnknown"].getInt == 2
    check output["rev"]["perDay"].getInt == 44
    check output["rev"]["revUnknown"].getInt == 3
    check output["lapse"]["minInt"].getInt == 5
    check output["lapse"]["lapseUnknown"].getInt == 4

  test "two-element new intervals and fsrsParams4 alias are accepted":
    let config = parseDeckConfigsJson("""
      {"1": {"id": 1, "new": {"ints": [3, 8]},
        "fsrsParams4": [0.7], "other": null}}
    """)[0]
    check config.graduatingIntervalGood == 3
    check config.graduatingIntervalEasy == 8
    check config.fsrsParams4 == @[0.7'f32]
    check config.other.len == 0

suite "schema-11 JSON validation":
  test "empty maps work for all public APIs":
    check parseModelsJson("{}").len == 0
    check parseDecksJson("{}").len == 0
    check parseDeckConfigsJson("{}").len == 0
    check modelsToJson(@[]) == "{}"
    check decksToJson(@[]) == "{}"
    check deckConfigsToJson(@[]) == "{}"

  test "malformed JSON, map keys, and container types raise library errors":
    expect NimankiSerializationError:
      discard parseModelsJson("{")
    expect NimankiSerializationError:
      discard parseModelsJson("[]")
    expect NimankiSerializationError:
      discard parseModelsJson("{\"not-an-id\": {}}")
    expect NimankiSerializationError:
      discard parseModelsJson("{\"9223372036854775808\": {}}")
    expect NimankiSerializationError:
      discard parseDecksJson("{\"1\": []}")
    expect NimankiSerializationError:
      discard parseDeckConfigsJson("{\"1\": {\"new\": []}}")

  test "wrong scalar types and numeric overflow raise library errors":
    expect NimankiSerializationError:
      discard parseModelsJson("{\"1\": {\"sortf\": 1.5}}")
    expect NimankiSerializationError:
      discard parseModelsJson("{\"1\": {\"usn\": 2147483648}}")
    expect NimankiSerializationError:
      discard parseModelsJson("{\"1\": {\"flds\": [{\"tag\": -1}]}}")
    expect NimankiSerializationError:
      discard parseModelsJson("{\"1\": {\"flds\": [{\"other\": [256]}]}}")
    expect NimankiSerializationError:
      discard parseDecksJson("{\"1\": {\"dyn\": 2}}")
    expect NimankiSerializationError:
      discard parseDecksJson("{\"1\": {\"newToday\": [1]}}")
    expect NimankiSerializationError:
      discard parseDeckConfigsJson("{\"1\": {\"new\": {\"ints\": [1]}}}")
    expect NimankiSerializationError:
      discard parseDeckConfigsJson("{\"1\": {\"desiredRetention\": 1e100}}")

  test "invalid in-memory numeric values raise library errors":
    var config = DeckConfig(initialEase: Inf)
    expect NimankiSerializationError:
      discard deckConfigsToJson(@[config])
    config = DeckConfig(easyMultiplier: NaN)
    expect NimankiSerializationError:
      discard deckConfigsToJson(@[config])
    var deck = Deck(desiredRetention: some(float32(NaN)))
    expect NimankiSerializationError:
      discard decksToJson(@[deck])
    var model = NoteModel(requirements: @[CardRequirement(kind: 99)])
    expect NimankiSerializationError:
      discard modelsToJson(@[model])
