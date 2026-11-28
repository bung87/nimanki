## Small, bounds-checked protobuf wire codec for Anki's persisted messages.
## Unknown fields retain their complete original wire representation.

import std/options
import ../errors

type
  ProtoWireType* = enum
    pwVarint = 0
    pwFixed64 = 1
    pwLength = 2
    pwFixed32 = 5

  ProtoField* = object
    number*: uint32
    wireType*: ProtoWireType
    value*: uint64       ## Varint or fixed-width integer payload.
    data*: seq[byte]     ## Length-delimited payload.
    raw*: seq[byte]      ## Complete key and payload, retained for unknown fields.

proc toBytes*(text: string): seq[byte] =
  ## Copy UTF-8/string bytes without assuming NUL termination.
  result = newSeq[byte](text.len)
  if text.len > 0:
    copyMem(result[0].addr, text[0].unsafeAddr, text.len)

proc toString*(data: openArray[byte]): string =
  ## Copy arbitrary protobuf bytes into a Nim string.
  result = newString(data.len)
  if data.len > 0:
    copyMem(result[0].addr, data[0].unsafeAddr, data.len)

proc encodeVarint*(input: uint64): seq[byte] =
  ## Encode an unsigned protobuf varint.
  var value = input
  while value >= 0x80:
    result.add byte((value and 0x7f) or 0x80)
    value = value shr 7
  result.add byte(value)

proc readVarint(data: openArray[byte], pos: var int): uint64 =
  let start = pos
  for i in 0 ..< 10:
    if pos >= data.len:
      raise newException(NimankiSerializationError,
        "Truncated protobuf varint at byte " & $start)
    let b = data[pos]
    inc pos
    if i == 9 and b > 1:
      raise newException(NimankiSerializationError,
        "Protobuf varint overflows uint64 at byte " & $start)
    result = result or (uint64(b and 0x7f) shl (7 * i))
    if b < 0x80:
      return
  raise newException(NimankiSerializationError,
    "Unterminated protobuf varint at byte " & $start)

proc decodeProto*(data: openArray[byte]): seq[ProtoField] =
  ## Decode all fields, rejecting truncation, overflow, groups, and invalid tags.
  var pos = 0
  while pos < data.len:
    let start = pos
    let key = readVarint(data, pos)
    let number = key shr 3
    let wire = key and 7
    if number == 0 or number > uint32.high:
      raise newException(NimankiSerializationError,
        "Invalid protobuf field number at byte " & $start)
    var field = ProtoField(number: uint32(number))
    case wire
    of 0:
      field.wireType = pwVarint
      field.value = readVarint(data, pos)
    of 1:
      field.wireType = pwFixed64
      if pos + 8 > data.len:
        raise newException(NimankiSerializationError, "Truncated protobuf fixed64")
      for i in 0 ..< 8:
        field.value = field.value or (uint64(data[pos + i]) shl (8 * i))
      inc pos, 8
    of 2:
      field.wireType = pwLength
      let length = readVarint(data, pos)
      if length > uint64(data.len - pos) or length > uint64(int.high):
        raise newException(NimankiSerializationError,
          "Invalid protobuf length at byte " & $start)
      field.data = @data[pos ..< pos + int(length)]
      inc pos, int(length)
    of 5:
      field.wireType = pwFixed32
      if pos + 4 > data.len:
        raise newException(NimankiSerializationError, "Truncated protobuf fixed32")
      for i in 0 ..< 4:
        field.value = field.value or (uint64(data[pos + i]) shl (8 * i))
      inc pos, 4
    else:
      raise newException(NimankiSerializationError,
        "Unsupported protobuf wire type " & $wire & " at byte " & $start)
    field.raw = @data[start ..< pos]
    result.add field

proc encodeProto*(fields: openArray[ProtoField]): seq[byte] =
  ## Concatenate encoded fields in their supplied order.
  for field in fields:
    result.add field.raw

proc makeVarintField(number: uint32, value: uint64): ProtoField =
  result = ProtoField(number: number, wireType: pwVarint, value: value)
  result.raw = encodeVarint((uint64(number) shl 3) or 0)
  result.raw.add encodeVarint(value)

proc protoVarintField*(number: uint32, value: uint64): ProtoField =
  ## Construct a uint32/uint64/int32/int64/bool/enum varint field.
  makeVarintField(number, value)

proc protoInt64Field*(number: uint32, value: int64): ProtoField =
  makeVarintField(number, cast[uint64](value))

proc protoInt32Field*(number: uint32, value: int32): ProtoField =
  makeVarintField(number, cast[uint64](cast[int64](value)))

proc protoBoolField*(number: uint32, value: bool): ProtoField =
  makeVarintField(number, if value: 1'u64 else: 0'u64)

proc zigZag64(value: int64): uint64 =
  cast[uint64]((value shl 1) xor (value shr 63))

proc zigZag32(value: int32): uint32 =
  cast[uint32]((value shl 1) xor (value shr 31))

proc protoSint64Field*(number: uint32, value: int64): ProtoField =
  makeVarintField(number, zigZag64(value))

proc protoSint32Field*(number: uint32, value: int32): ProtoField =
  makeVarintField(number, uint64(zigZag32(value)))

proc makeBytesField(number: uint32, wire: ProtoWireType, data: openArray[byte]): ProtoField =
  result = ProtoField(number: number, wireType: wire, data: @data)
  let wireValue = if wire == pwLength: 2'u64 else: 1'u64
  result.raw = encodeVarint((uint64(number) shl 3) or wireValue)
  result.raw.add encodeVarint(uint64(data.len))
  result.raw.add data

proc protoBytesField*(number: uint32, data: openArray[byte]): ProtoField =
  ## Construct a bytes field.
  makeBytesField(number, pwLength, data)

proc protoStringField*(number: uint32, value: string): ProtoField =
  protoBytesField(number, toBytes(value))

proc protoMessageField*(number: uint32, fields: openArray[ProtoField]): ProtoField =
  protoBytesField(number, encodeProto(fields))

proc fixed32Bytes(value: uint32): seq[byte] =
  for i in 0 ..< 4:
    result.add byte((value shr (8 * i)) and 0xff)

proc fixed64Bytes(value: uint64): seq[byte] =
  for i in 0 ..< 8:
    result.add byte((value shr (8 * i)) and 0xff)

proc protoFixed32Field*(number: uint32, value: uint32): ProtoField =
  result = ProtoField(number: number, wireType: pwFixed32, value: value)
  result.raw = encodeVarint((uint64(number) shl 3) or 5)
  result.raw.add fixed32Bytes(value)

proc protoFloatField*(number: uint32, value: float32): ProtoField =
  protoFixed32Field(number, cast[uint32](value))

proc protoFixed64Field*(number: uint32, value: uint64): ProtoField =
  result = ProtoField(number: number, wireType: pwFixed64, value: value)
  result.raw = encodeVarint((uint64(number) shl 3) or 1)
  result.raw.add fixed64Bytes(value)

proc protoPackedUintField*(number: uint32, values: openArray[uint32]): ProtoField =
  ## Construct a packed repeated uint32 field.
  var data: seq[byte]
  for value in values:
    data.add encodeVarint(uint64(value))
  protoBytesField(number, data)

proc protoPackedFloatField*(number: uint32, values: openArray[float32]): ProtoField =
  ## Construct a packed repeated float field.
  var data: seq[byte]
  for value in values:
    data.add fixed32Bytes(cast[uint32](value))
  protoBytesField(number, data)

proc firstField*(fields: openArray[ProtoField], number: uint32): Option[ProtoField] =
  ## Return the first occurrence of a field number.
  for field in fields:
    if field.number == number:
      return some(field)
  none(ProtoField)

proc hasField*(fields: openArray[ProtoField], number: uint32): bool =
  firstField(fields, number).isSome

proc expectWire(field: ProtoField, wire: ProtoWireType) =
  if field.wireType != wire:
    raise newException(NimankiSerializationError,
      "Unexpected wire type for protobuf field " & $field.number)

proc getVarint*(fields: openArray[ProtoField], number: uint32,
                default = 0'u64): uint64 =
  let field = firstField(fields, number)
  if field.isNone:
    return default
  expectWire(field.get, pwVarint)
  field.get.value

proc getInt64*(fields: openArray[ProtoField], number: uint32,
               default = 0'i64): int64 =
  cast[int64](getVarint(fields, number, cast[uint64](default)))

proc getUint32*(fields: openArray[ProtoField], number: uint32,
                default = 0'u32): uint32 =
  let value = getVarint(fields, number, uint64(default))
  if value > uint32.high:
    raise newException(NimankiSerializationError,
      "Protobuf field " & $number & " exceeds uint32")
  uint32(value)

proc getInt32*(fields: openArray[ProtoField], number: uint32,
               default = 0'i32): int32 =
  let value = getInt64(fields, number, int64(default))
  if value < int32.low or value > int32.high:
    raise newException(NimankiSerializationError,
      "Protobuf field " & $number & " exceeds int32")
  int32(value)

proc getBool*(fields: openArray[ProtoField], number: uint32,
              default = false): bool =
  getVarint(fields, number, if default: 1'u64 else: 0'u64) != 0

proc getSint64*(fields: openArray[ProtoField], number: uint32,
                default = 0'i64): int64 =
  let field = firstField(fields, number)
  if field.isNone:
    return default
  expectWire(field.get, pwVarint)
  let value = field.get.value
  cast[int64](value shr 1) xor -cast[int64](value and 1)

proc getSint32*(fields: openArray[ProtoField], number: uint32,
                default = 0'i32): int32 =
  let value = getSint64(fields, number, int64(default))
  if value < int32.low or value > int32.high:
    raise newException(NimankiSerializationError,
      "Signed protobuf field " & $number & " exceeds int32")
  int32(value)

proc getBytes*(fields: openArray[ProtoField], number: uint32): seq[byte] =
  let field = firstField(fields, number)
  if field.isNone:
    return @[]
  expectWire(field.get, pwLength)
  field.get.data

proc getString*(fields: openArray[ProtoField], number: uint32,
                default = ""): string =
  let field = firstField(fields, number)
  if field.isNone:
    return default
  expectWire(field.get, pwLength)
  toString(field.get.data)

proc getFloat*(fields: openArray[ProtoField], number: uint32,
               default = 0.0'f32): float32 =
  let field = firstField(fields, number)
  if field.isNone:
    return default
  expectWire(field.get, pwFixed32)
  cast[float32](uint32(field.get.value))

proc getMessage*(fields: openArray[ProtoField], number: uint32): seq[ProtoField] =
  decodeProto(getBytes(fields, number))

proc repeatedMessages*(fields: openArray[ProtoField], number: uint32): seq[seq[ProtoField]] =
  ## Decode every occurrence of a repeated embedded message.
  for field in fields:
    if field.number == number:
      expectWire(field, pwLength)
      result.add decodeProto(field.data)

proc repeatedUint*(fields: openArray[ProtoField], number: uint32): seq[uint32] =
  ## Read packed or unpacked repeated uint32 values.
  for field in fields:
    if field.number != number:
      continue
    case field.wireType
    of pwVarint:
      if field.value > uint32.high:
        raise newException(NimankiSerializationError, "Repeated uint32 overflow")
      result.add uint32(field.value)
    of pwLength:
      var pos = 0
      while pos < field.data.len:
        let value = readVarint(field.data, pos)
        if value > uint32.high:
          raise newException(NimankiSerializationError, "Repeated uint32 overflow")
        result.add uint32(value)
    else:
      raise newException(NimankiSerializationError, "Invalid repeated uint32 wire type")

proc repeatedFloat*(fields: openArray[ProtoField], number: uint32): seq[float32] =
  ## Read packed or unpacked repeated float values.
  for field in fields:
    if field.number != number:
      continue
    case field.wireType
    of pwFixed32:
      result.add cast[float32](uint32(field.value))
    of pwLength:
      if field.data.len mod 4 != 0:
        raise newException(NimankiSerializationError, "Invalid packed float length")
      var pos = 0
      while pos < field.data.len:
        var value = 0'u32
        for i in 0 ..< 4:
          value = value or (uint32(field.data[pos + i]) shl (8 * i))
        result.add cast[float32](value)
        inc pos, 4
    else:
      raise newException(NimankiSerializationError, "Invalid repeated float wire type")

proc mergeProto*(raw: openArray[byte], replacements: openArray[ProtoField],
                 knownNumbers: openArray[uint32]): seq[byte] =
  ## Replace known fields and append all unrecognized original fields unchanged.
  var fields: seq[ProtoField]
  fields.add replacements
  if raw.len > 0:
    for field in decodeProto(raw):
      if field.number notin knownNumbers:
        fields.add field
  encodeProto(fields)

proc fieldNumbers*(numbers: varargs[uint32]): seq[uint32] =
  ## Convenience constructor for `mergeProto` known-number lists.
  @numbers
