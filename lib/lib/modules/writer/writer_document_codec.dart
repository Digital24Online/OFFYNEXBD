import 'dart:convert';

import 'writer_page_break.dart';
import 'writer_shapes.dart';
import 'writer_custom_embed.dart';

/// Validated interchange format for complete Writer document records.
class WriterDocumentCodec {
  static const format = 'OFFYNEXBD_WRITER_DOCUMENTS';
  static const version = 1;
  static const maxDocuments = 10000;
  static const int maxArchiveBytes = 25 * 1024 * 1024;
  static const int maxDocumentIdLength = 128;
  static const int maxDocumentTitleLength = 500;

  static String encode(
    List<Map<String, dynamic>> documents, {
    DateTime? createdAt,
  }) {
    final safe = _validate(documents);
    late final String encoded;
    try {
      encoded = const JsonEncoder.withIndent('  ').convert({
        'format': format,
        'version': version,
        'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
        'documents': safe,
      });
    } on JsonUnsupportedObjectError {
      throw const FormatException('Writer document contains unsupported data.');
    }
    if (utf8.encode(encoded).length > maxArchiveBytes) {
      throw const FormatException('Writer archive exceeds the 25 MB limit.');
    }
    return encoded;
  }

  static List<Map<String, dynamic>> decode(String source) {
    if (utf8.encode(source).length > maxArchiveBytes) {
      throw const FormatException('Writer archive exceeds the 25 MB limit.');
    }
    final dynamic decoded = jsonDecode(source);
    if (decoded is! Map ||
        decoded['format'] != format ||
        decoded['version'] != version ||
        decoded['documents'] is! List) {
      throw const FormatException('Unsupported Writer document file.');
    }
    final documents = (decoded['documents'] as List).map((item) {
      if (item is! Map) {
        throw const FormatException('Writer document must be an object.');
      }
      return Map<String, dynamic>.from(item);
    }).toList(growable: false);
    return _validate(documents);
  }

  static String encodeLibraryRecords(
    List<Map<String, dynamic>> documents,
  ) {
    final safe = _validate(documents);
    final encoded = _encodeLibraryJson(safe);
    if (utf8.encode(encoded).length > maxArchiveBytes) {
      throw const FormatException('Writer library exceeds the 25 MB storage limit.');
    }
    return encoded;
  }

  static List<Map<String, dynamic>> validateLibraryRecords(
    List<Map<String, dynamic>> documents,
  ) {
    final safe = _validate(documents);
    final encoded = _encodeLibraryJson(safe);
    if (utf8.encode(encoded).length > maxArchiveBytes) {
      throw const FormatException('Writer library exceeds the 25 MB storage limit.');
    }
    return safe;
  }

  static String _encodeLibraryJson(List<Map<String, dynamic>> documents) {
    try {
      return jsonEncode(documents);
    } on JsonUnsupportedObjectError {
      throw const FormatException('Writer document contains unsupported data.');
    }
  }

  static List<Map<String, dynamic>> _validate(
    List<Map<String, dynamic>> documents,
  ) {
    if (documents.length > maxDocuments) {
      throw const FormatException('Too many Writer documents.');
    }
    final ids = <String>{};
    for (final document in documents) {
      final id = document['id'];
      final title = document['title'];
      final content = document['content'];
      if (id is! String ||
          id.trim().isEmpty ||
          id.length > maxDocumentIdLength ||
          !ids.add(id) ||
          title is! String ||
          title.trim().isEmpty ||
          title.length > maxDocumentTitleLength ||
          (content is! String && content is! List)) {
        throw const FormatException('Invalid Writer document record.');
      }
      if (content is List) {
        for (final operation in content) {
          if (operation is! Map || !operation.containsKey('insert')) {
            throw const FormatException('Writer document contains an invalid text operation.');
          }
          final insert = operation['insert'];
          if (insert is! String && insert is! Map) {
            throw const FormatException('Writer document contains an unsupported insert operation.');
          }
          final attributes = operation['attributes'];
          if (attributes != null && attributes is! Map) {
            throw const FormatException('Writer text attributes must be an object.');
          }
          if (insert is Map) {
            final payload = decodeWriterCustomEmbed(insert);
            final isImage = insert.length == 1 && insert['image'] is String;
            final isTable = payload?.length == 1 && payload?['offynexbd-writer-table'] is String;
            final isPageBreak = payload?.length == 1 && payload?[WriterPageBreakEmbed.embedType] is String;
            final isShape = payload?.length == 1 && payload?[WriterShapeEmbed.embedType] is String;
            if (!isImage && !isTable && !isPageBreak && !isShape) {
              throw const FormatException('Writer document contains an unsupported embedded object.');
            }
          }
        }
      }
    }
    return documents;
  }
}
