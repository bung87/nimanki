## ZIP archive handling. Reads use zippy's memory-mapped central directory;
## writes stream stored ZIP64 entries with bounded memory.

import std/[os, streams, strutils, tables]
import zippy/ziparchives
import ../errors
import ../serialization/protobuf

type
  ArchiveReader* = ref object
    reader: ZipArchiveReader
    path*: string
    closed: bool

  ZipEntry = object
    name: string
    crc: uint32
    size: uint64
    offset: uint64

  StreamingZipWriter* = ref object
    file: File
    path: string
    entries: seq[ZipEntry]
    names: Table[string, bool]
    closed: bool

const
  localHeader = 0x04034b50'u32
  centralHeader = 0x02014b50'u32
  descriptorHeader = 0x08074b50'u32
  endCentral = 0x06054b50'u32
  zip64EndCentral = 0x06064b50'u32
  zip64Locator = 0x07064b50'u32
  crcTable = block:
    var table: array[256, uint32]
    for i in 0 ..< 256:
      var value = uint32(i)
      for _ in 0 ..< 8:
        value = (value shr 1) xor ((value and 1) * 0xedb88320'u32)
      table[i] = value
    table

proc openArchive*(path: string): ArchiveReader =
  ## Open a ZIP archive and parse its central directory.
  try:
    ArchiveReader(reader: openZipArchive(path), path: path)
  except IOError as error:
    raise (ref NimankiArchiveError)(msg: "Could not open archive " & path & ": " & error.msg)
  except OSError as error:
    raise (ref NimankiArchiveError)(msg: "Could not open archive " & path & ": " & error.msg)
  except ZippyError as error:
    raise (ref NimankiArchiveError)(msg: "Malformed ZIP archive " & path & ": " & error.msg)

proc close*(archive: ArchiveReader) =
  ## Close the archive's memory mapping; repeated calls are harmless.
  if archive.isNil or archive.closed:
    return
  archive.reader.close()
  archive.closed = true

proc entryNames*(archive: ArchiveReader): seq[string] =
  ## List file entry names without extracting their contents.
  for name in archive.reader.walkFiles:
    result.add name

proc hasEntry*(archive: ArchiveReader, name: string): bool =
  ## Return whether an exact file entry exists.
  for entry in archive.reader.walkFiles:
    if entry == name:
      return true
  false

proc readEntry*(archive: ArchiveReader, name: string): seq[byte] =
  ## Extract and CRC-check one entry, without loading other archive entries.
  try:
    toBytes(archive.reader.extractFile(name))
  except ZippyError as error:
    raise (ref NimankiArchiveError)(msg: "Could not extract " & name & ": " & error.msg)

proc writeRaw(writer: StreamingZipWriter, data: openArray[byte]) =
  if data.len > 0 and writer.file.writeBuffer(data[0].unsafeAddr, data.len) != data.len:
    raise (ref NimankiArchiveError)(msg: "Could not write ZIP output: " & writer.path)

proc write16(writer: StreamingZipWriter, value: uint16) =
  var data: array[2, byte]
  for i in 0 ..< 2:
    data[i] = byte((value shr (8 * i)) and 0xff)
  writer.writeRaw(data)

proc write32(writer: StreamingZipWriter, value: uint32) =
  var data: array[4, byte]
  for i in 0 ..< 4:
    data[i] = byte((value shr (8 * i)) and 0xff)
  writer.writeRaw(data)

proc write64(writer: StreamingZipWriter, value: uint64) =
  var data: array[8, byte]
  for i in 0 ..< 8:
    data[i] = byte((value shr (8 * i)) and 0xff)
  writer.writeRaw(data)

proc createZipWriter*(path: string): StreamingZipWriter =
  ## Create a streaming stored-entry ZIP64 writer at a new path.
  if fileExists(path):
    raise (ref NimankiArchiveError)(msg: "Refusing to overwrite archive: " & path)
  var file: File
  if not open(file, path, fmWrite):
    raise (ref NimankiArchiveError)(msg: "Could not create archive: " & path)
  StreamingZipWriter(file: file, path: path, names: initTable[string, bool]())

proc validateEntryName(name: string) =
  if name.len == 0 or name.len > int(uint16.high) or name[0] in {'/', '\\'} or
      ':' in name or '\0' in name:
    raise newException(NimankiArchiveError, "Unsafe ZIP entry name: " & name)
  for component in name.replace('\\', '/').split('/'):
    if component == "..":
      raise newException(NimankiArchiveError, "ZIP entry traversal rejected: " & name)

proc addEntry*(writer: StreamingZipWriter, name: string, input: Stream) =
  ## Stream one stored file entry. The caller retains ownership of `input`.
  if writer.closed:
    raise newException(NimankiArchiveError, "ZIP writer is closed")
  validateEntryName(name)
  if writer.names.hasKey(name):
    raise newException(NimankiArchiveError, "Duplicate ZIP entry: " & name)
  if input.isNil:
    raise newException(NimankiArchiveError, "Nil input for ZIP entry " & name)
  let offset = uint64(writer.file.getFilePos())
  writer.names[name] = true
  writer.write32(localHeader)
  writer.write16(45)
  writer.write16(0x0808) # UTF-8 names and a ZIP64 data descriptor.
  writer.write16(0)      # Stored; latest Anki entries use inner zstd compression.
  writer.write16(0)
  writer.write16(0x21)   # 1980-01-01.
  writer.write32(0)
  writer.write32(uint32.high)
  writer.write32(uint32.high)
  writer.write16(uint16(name.len))
  writer.write16(20)
  writer.writeRaw(toBytes(name))
  writer.write16(1)
  writer.write16(16)
  writer.write64(0)
  writer.write64(0)

  var
    buffer = newSeq[byte](64 * 1024)
    crc = not 0'u32
    size = 0'u64
  while not input.atEnd():
    let count = input.readData(buffer[0].addr, buffer.len)
    if count <= 0:
      break
    writer.writeRaw(buffer.toOpenArray(0, count - 1))
    for i in 0 ..< count:
      crc = crcTable[(crc xor buffer[i]) and 0xff] xor (crc shr 8)
    inc size, uint64(count)
  crc = not crc
  writer.write32(descriptorHeader)
  writer.write32(crc)
  writer.write64(size)
  writer.write64(size)
  writer.entries.add ZipEntry(name: name, crc: crc, size: size, offset: offset)

proc addEntry*(writer: StreamingZipWriter, name: string, data: openArray[byte]) =
  ## Add one in-memory entry without retaining it after the call.
  let input = newStringStream(toString(data))
  try:
    writer.addEntry(name, input)
  finally:
    input.close()

proc addFileEntry*(writer: StreamingZipWriter, name, path: string) =
  ## Stream an on-disk file into one archive entry.
  let input = newFileStream(path, fmRead)
  if input.isNil:
    raise (ref NimankiArchiveError)(msg: "Could not read ZIP input file: " & path)
  try:
    writer.addEntry(name, input)
  finally:
    input.close()

proc close*(writer: StreamingZipWriter) =
  ## Finish central-directory records and close the output file.
  if writer.isNil or writer.closed:
    return
  let centralStart = uint64(writer.file.getFilePos())
  for entry in writer.entries:
    writer.write32(centralHeader)
    writer.write16(45)
    writer.write16(45)
    writer.write16(0x0808)
    writer.write16(0)
    writer.write16(0)
    writer.write16(0x21)
    writer.write32(entry.crc)
    writer.write32(uint32.high)
    writer.write32(uint32.high)
    writer.write16(uint16(entry.name.len))
    writer.write16(28)
    writer.write16(0)
    writer.write16(0)
    writer.write16(0)
    writer.write32(0)
    writer.write32(uint32.high)
    writer.writeRaw(toBytes(entry.name))
    writer.write16(1)
    writer.write16(24)
    writer.write64(entry.size)
    writer.write64(entry.size)
    writer.write64(entry.offset)
  let centralEnd = uint64(writer.file.getFilePos())
  writer.write32(zip64EndCentral)
  writer.write64(44)
  writer.write16(45)
  writer.write16(45)
  writer.write32(0)
  writer.write32(0)
  writer.write64(uint64(writer.entries.len))
  writer.write64(uint64(writer.entries.len))
  writer.write64(centralEnd - centralStart)
  writer.write64(centralStart)
  writer.write32(zip64Locator)
  writer.write32(0)
  writer.write64(centralEnd)
  writer.write32(1)
  writer.write32(endCentral)
  writer.write16(0)
  writer.write16(0)
  writer.write16(uint16.high)
  writer.write16(uint16.high)
  writer.write32(uint32.high)
  writer.write32(uint32.high)
  writer.write16(0)
  writer.file.close()
  writer.closed = true

proc abort*(writer: StreamingZipWriter) =
  ## Close a failed writer without attempting to finish its central directory.
  if writer.isNil or writer.closed:
    return
  writer.file.close()
  writer.closed = true
