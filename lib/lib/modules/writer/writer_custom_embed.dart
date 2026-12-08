import 'dart:convert';

/// Decodes Quill's custom envelope while retaining legacy direct embed maps.
Map<String, dynamic>? decodeWriterCustomEmbed(Map<dynamic, dynamic> insert) {
  if (insert.length != 1 || !insert.containsKey('custom')) return Map<String, dynamic>.from(insert);
  final raw = insert['custom'];
  if (raw is! String) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded.length == 1) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}
String? writerCustomEmbedValue(Map<dynamic, dynamic> insert, String type) {
  final value = decodeWriterCustomEmbed(insert)?[type];
  return value == null ? null : value.toString();
}
bool writerHasCustomEmbed(Map<dynamic, dynamic> insert, String type) =>
    decodeWriterCustomEmbed(insert)?.containsKey(type) == true;
