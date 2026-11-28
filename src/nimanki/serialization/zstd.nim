## Checked zstd helpers. Streams remain owned by the caller and are never closed
## by these procedures.

import std/streams
import zstd/common
import zstd/compress as zc
import zstd/decompress as zd
import ../errors
import ./protobuf

proc zstdError(operation: string, code: csize_t): ref NimankiSerializationError =
  (ref NimankiSerializationError)(msg:
    operation & ": " & $ZSTD_getErrorName(code))

proc checkZstd(operation: string, code: csize_t) =
  if ZSTD_isError(code):
    raise zstdError(operation, code)

proc compressZstd*(data: openArray[byte], level = 3): seq[byte] =
  ## Compress one buffer into a complete zstd frame.
  let capacity = ZSTD_compressBound(csize_t(data.len))
  result = newSeq[byte](int(capacity))
  let written = ZSTD_compress(
    if result.len > 0: result[0].addr else: nil,
    capacity,
    if data.len > 0: data[0].unsafeAddr else: nil,
    csize_t(data.len), cint(level)
  )
  checkZstd("zstd compression", written)
  result.setLen(int(written))

proc decompressZstd*(input, output: Stream) =
  ## Stream-decompress one or more frames and reject trailing truncation.
  if input.isNil or output.isNil:
    raise newException(NimankiSerializationError, "Nil zstd stream")
  let context = ZSTD_createDStream()
  if context.isNil:
    raise newException(NimankiSerializationError, "Could not allocate zstd decoder")
  try:
    var remaining = ZSTD_initDStream(context)
    checkZstd("zstd decoder initialization", remaining)
    let
      inputSize = int(ZSTD_DStreamInSize())
      outputSize = int(ZSTD_DStreamOutSize())
    var
      source = newSeq[byte](inputSize)
      destination = newSeq[byte](outputSize)
      sawInput = false
    while not input.atEnd():
      let count = input.readData(source[0].addr, inputSize)
      if count <= 0:
        break
      sawInput = true
      var inputBuffer = ZSTD_inBuffer(
        src: source[0].addr, size: csize_t(count), pos: 0
      )
      while inputBuffer.pos < inputBuffer.size:
        var outputBuffer = ZSTD_outBuffer(
          dst: destination[0].addr, size: csize_t(outputSize), pos: 0
        )
        remaining = ZSTD_decompressStream(context, outputBuffer.addr, inputBuffer.addr)
        checkZstd("zstd decompression", remaining)
        if outputBuffer.pos > 0:
          output.writeData(destination[0].addr, int(outputBuffer.pos))
    if not sawInput or remaining != 0:
      raise newException(NimankiSerializationError, "Truncated zstd frame")
    output.flush()
  finally:
    discard ZSTD_freeDStream(context)

proc compressZstd*(input, output: Stream, level = 3) =
  ## Stream-compress input with bounded memory.
  if input.isNil or output.isNil:
    raise newException(NimankiSerializationError, "Nil zstd stream")
  let context = ZSTD_createCStream()
  if context.isNil:
    raise newException(NimankiSerializationError, "Could not allocate zstd encoder")
  try:
    checkZstd("zstd encoder initialization", ZSTD_initCStream(context, cint(level)))
    let
      inputSize = int(ZSTD_CStreamInSize())
      outputSize = int(ZSTD_CStreamOutSize())
    var
      source = newSeq[byte](inputSize)
      destination = newSeq[byte](outputSize)
    while not input.atEnd():
      let count = input.readData(source[0].addr, inputSize)
      if count <= 0:
        break
      var inputBuffer = ZSTD_inBuffer(
        src: source[0].addr, size: csize_t(count), pos: 0
      )
      while inputBuffer.pos < inputBuffer.size:
        var outputBuffer = ZSTD_outBuffer(
          dst: destination[0].addr, size: csize_t(outputSize), pos: 0
        )
        checkZstd("zstd compression", ZSTD_compressStream(
          context, outputBuffer.addr, inputBuffer.addr))
        if outputBuffer.pos > 0:
          output.writeData(destination[0].addr, int(outputBuffer.pos))
    var remaining: csize_t
    while true:
      var outputBuffer = ZSTD_outBuffer(
        dst: destination[0].addr, size: csize_t(outputSize), pos: 0
      )
      remaining = ZSTD_endStream(context, outputBuffer.addr)
      checkZstd("zstd frame finalization", remaining)
      if outputBuffer.pos > 0:
        output.writeData(destination[0].addr, int(outputBuffer.pos))
      if remaining == 0:
        break
    output.flush()
  finally:
    discard ZSTD_freeCStream(context)

proc decompressZstd*(data: openArray[byte]): seq[byte] =
  ## Decompress a buffer, including frames without a declared content size.
  let input = newStringStream(toString(data))
  let output = newStringStream()
  try:
    decompressZstd(input, output)
    output.setPosition(0)
    toBytes(output.readAll())
  finally:
    input.close()
    output.close()

proc decompressZstdFile*(inputPath, outputPath: string) =
  ## Decompress a file using bounded memory, closing both streams on all paths.
  let input = newFileStream(inputPath, fmRead)
  if input.isNil:
    raise newException(NimankiSerializationError, "Cannot open zstd input: " & inputPath)
  var output: FileStream
  try:
    output = newFileStream(outputPath, fmWrite)
    if output.isNil:
      raise newException(NimankiSerializationError, "Cannot create output: " & outputPath)
    decompressZstd(input, output)
  finally:
    input.close()
    if not output.isNil:
      output.close()

proc compressZstdFile*(inputPath, outputPath: string, level = 3) =
  ## Compress a file using bounded memory, closing both streams on all paths.
  let input = newFileStream(inputPath, fmRead)
  if input.isNil:
    raise newException(NimankiSerializationError, "Cannot open compression input: " & inputPath)
  var output: FileStream
  try:
    output = newFileStream(outputPath, fmWrite)
    if output.isNil:
      raise newException(NimankiSerializationError, "Cannot create output: " & outputPath)
    compressZstd(input, output, level)
  finally:
    input.close()
    if not output.isNil:
      output.close()
