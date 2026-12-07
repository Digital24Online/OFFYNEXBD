import 'dart:convert';
import 'dart:typed_data';

/// Preflights ZIP central-directory metadata before any archive is decompressed.
/// This prevents a small compressed Office/backup file from allocating an
/// unbounded amount of memory before the caller can enforce expanded limits.
class ZipArchiveGuard {
  const ZipArchiveGuard._();

  static const int _endSignature = 0x06054b50;
  static const int _centralSignature = 0x02014b50;
  static const int _localSignature = 0x04034b50;
  static const int _maxCommentBytes = 0xFFFF;
  static const int _endRecordBytes = 22;
  static const int _centralHeaderBytes = 46;
  static const int _localHeaderBytes = 30;

  static void validate(
    Uint8List bytes, {
    required int maxEntries,
    required int maxExpandedBytes,
    int? maxEntryBytes,
  }) {
    if (bytes.length < _endRecordBytes || maxEntries < 1 || maxExpandedBytes < 0) {
      throw const FormatException('ZIP archive is empty or invalid.');
    }

    final data = ByteData.sublistView(bytes);
    final searchStart = bytes.length - _endRecordBytes;
    final searchEnd = (bytes.length - _endRecordBytes - _maxCommentBytes)
        .clamp(0, searchStart)
        .toInt();
    var endOffset = -1;
    for (var offset = searchStart; offset >= searchEnd; offset--) {
      if (_u32(data, offset) == _endSignature) {
        final commentLength = _u16(data, offset + 20);
        if (offset + _endRecordBytes + commentLength == bytes.length) {
          endOffset = offset;
          break;
        }
      }
    }
    if (endOffset < 0) {
      throw const FormatException('ZIP end-of-central-directory record is missing.');
    }

    final diskNumber = _u16(data, endOffset + 4);
    final centralDisk = _u16(data, endOffset + 6);
    final entriesOnDisk = _u16(data, endOffset + 8);
    final entryCount = _u16(data, endOffset + 10);
    final centralSize = _u32(data, endOffset + 12);
    final centralOffset = _u32(data, endOffset + 16);

    if (diskNumber != 0 ||
        centralDisk != 0 ||
        entriesOnDisk != entryCount ||
        entryCount == 0 ||
        entryCount > maxEntries ||
        entryCount == 0xFFFF ||
        centralSize == 0xFFFFFFFF ||
        centralOffset == 0xFFFFFFFF ||
        centralOffset > endOffset ||
        centralSize > endOffset - centralOffset) {
      throw const FormatException('ZIP archive directory metadata is invalid or unsupported.');
    }

    final centralEnd = centralOffset + centralSize;
    var cursor = centralOffset;
    var expandedBytes = 0;

    for (var index = 0; index < entryCount; index++) {
      if (cursor > centralEnd - _centralHeaderBytes ||
          _u32(data, cursor) != _centralSignature) {
        throw const FormatException('ZIP archive contains an invalid file entry.');
      }
      final flags = _u16(data, cursor + 8);
      final compressedSize = _u32(data, cursor + 20);
      final uncompressedSize = _u32(data, cursor + 24);
      final nameLength = _u16(data, cursor + 28);
      final extraLength = _u16(data, cursor + 30);
      final commentLength = _u16(data, cursor + 32);
      final startDisk = _u16(data, cursor + 34);
      final localOffset = _u32(data, cursor + 42);
      final recordLength = _centralHeaderBytes + nameLength + extraLength + commentLength;

      if (recordLength > centralEnd - cursor ||
          (flags & 0x0001) != 0 ||
          startDisk != 0 ||
          compressedSize == 0xFFFFFFFF ||
          uncompressedSize == 0xFFFFFFFF ||
          localOffset == 0xFFFFFFFF ||
          localOffset > centralOffset ||
          localOffset > bytes.length - _localHeaderBytes ||
          _u32(data, localOffset) != _localSignature) {
        throw const FormatException('ZIP archive contains an unsafe or unsupported entry.');
      }

      final nameBytes = bytes.sublist(cursor + _centralHeaderBytes, cursor + _centralHeaderBytes + nameLength);
      final name = utf8.decode(nameBytes, allowMalformed: false);
      if (name.isEmpty ||
          name.startsWith('/') ||
          name.contains(String.fromCharCode(92)) ||
          name.split('/').contains('..') ||
          name.contains('\u0000')) {
        throw const FormatException('ZIP archive contains an unsafe path.');
      }

      if ((maxEntryBytes != null && uncompressedSize > maxEntryBytes) ||
          uncompressedSize > maxExpandedBytes - expandedBytes) {
        throw const FormatException('ZIP archive expands beyond the allowed size.');
      }
      expandedBytes += uncompressedSize;
      cursor += recordLength;
    }

    if (cursor != centralEnd) {
      throw const FormatException('ZIP central directory size does not match its entries.');
    }
  }

  static int _u16(ByteData data, int offset) => data.getUint16(offset, Endian.little);
  static int _u32(ByteData data, int offset) => data.getUint32(offset, Endian.little);
}
