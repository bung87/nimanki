import std/[options, streams, strutils]
import unittest
import nimanki/errors
import nimanki/types
import nimanki/models/[deck, model]
import nimanki/serialization/[protobuf, anki_proto, zstd]

suite "protobuf wire format":
  test "hand-checked varint and signed vectors":
    check encodeVarint(0) == @[0'u8]
    check encodeVarint(300) == @[0xac'u8, 0x02]
    let signed = encodeProto(@[protoSint32Field(4, -123)])
    check getSint32(decodeProto(signed), 4) == -123
    check getInt64(decodeProto(encodeProto(@[protoInt64Field(1, -9)])), 1) == -9

  test "packed values and unknown fields survive editing":
    let original = encodeProto(@[
      protoStringField(1, "old"),
      protoPackedUintField(3, @[1'u32, 2, 300]),
      protoVarintField(200, 42)
    ])
    let merged = mergeProto(original, @[
      protoStringField(1, "new"),
      protoPackedUintField(3, @[1'u32, 2, 300])
    ], @[1'u32, 3])
    let decoded = decodeProto(merged)
    check getString(decoded, 1) == "new"
    check repeatedUint(decoded, 3) == @[1'u32, 2, 300]
    check getVarint(decoded, 200) == 42

  test "malformed protobuf is rejected":
    expect NimankiSerializationError:
      discard decodeProto(@[0x80'u8])
    expect NimankiSerializationError:
      discard decodeProto(@[0x0a'u8, 0x05, 0x01])
    expect NimankiSerializationError:
      discard decodeProto(@[0xff'u8, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x02])

  test "Anki model config round trip":
    var model = newBasicModel()
    model.originalId = some(1234567890123'i64)
    model.other = @[9'u8, 8, 7]
    let encoded = modelConfigToProto(model)
    var decoded = newModel("other")
    parseModelConfigProto(decoded, encoded)
    check decoded.css == model.css
    check decoded.requirements == model.requirements
    check decoded.originalId == model.originalId
    check decoded.other == model.other

  test "normal and filtered deck configs round trip":
    var normal = newDeck("normal")
    normal.reviewLimit = some(77'u32)
    normal.reviewLimitToday = some(DayLimit(limit: 50, today: 12))
    normal.desiredRetention = some(0.87'f32)
    var decodedNormal = newDeck("decoded")
    parseDeckKindProto(decodedNormal, deckKindToProto(normal))
    check not decodedNormal.filtered
    check decodedNormal.reviewLimit == normal.reviewLimit
    check decodedNormal.reviewLimitToday == normal.reviewLimitToday
    check decodedNormal.desiredRetention == normal.desiredRetention

    var filtered = newDeck("filtered", filtered = true)
    filtered.searchTerms = @[DeckSearchTerm(search: "tag:x", limit: 9, order: 3)]
    filtered.delays = @[1.5'f32, 10.0]
    var decodedFiltered = newDeck("decoded")
    parseDeckKindProto(decodedFiltered, deckKindToProto(filtered))
    check decodedFiltered.filtered
    check decodedFiltered.searchTerms == filtered.searchTerms
    check decodedFiltered.delays == filtered.delays

  test "deck scheduler config round trip":
    var config = newDeckConfig()
    config.fsrsParams6 = @[0.1'f32, 0.2]
    config.easyDaysPercentages = @[0.2'f32, 0.8]
    config.stopTimerOnAnswer = true
    config.paramSearch = "preset"
    config.other = @[1'u8, 3, 3, 7]
    var decoded = newDeckConfig()
    parseDeckConfigProto(decoded, deckConfigToProto(config))
    check decoded.learnSteps == config.learnSteps
    check decoded.fsrsParams6 == config.fsrsParams6
    check decoded.easyDaysPercentages == config.easyDaysPercentages
    check decoded.stopTimerOnAnswer
    check decoded.paramSearch == "preset"
    check decoded.other == config.other

  test "package and media metadata":
    check packageFormatFromProto(packageFormatToProto(pfLatest)) == pfLatest
    expect NimankiUnsupportedError:
      discard packageFormatFromProto(@[0x08'u8, 0x7f])
    let entries = @[MediaEntry(name: "a.png", size: 3, sha1: @[1'u8, 2])]
    let decoded = mediaEntriesFromProto(mediaEntriesToProto(entries))
    check decoded.len == 1
    check decoded[0].name == "a.png"
    check decoded[0].size == 3
    check decoded[0].sha1 == @[1'u8, 2]

suite "zstd":
  test "buffer and unknown-size stream round trips":
    let original = toBytes("Anki zstd\x00" & "data".repeat(1000))
    check decompressZstd(compressZstd(original)) == original
    let empty = newSeq[byte]()
    check decompressZstd(compressZstd(empty)) == empty

    let input = newStringStream(toString(original))
    let compressed = newStringStream()
    compressZstd(input, compressed)
    compressed.setPosition(0)
    let compressedBytes = toBytes(compressed.readAll())
    check decompressZstd(compressedBytes) == original

  test "invalid compressed input raises":
    expect NimankiSerializationError:
      discard decompressZstd(toBytes("not zstd"))
