import 'dart:convert';

import 'package:characters/characters.dart';

/// Applies an edit made to one projected page back to the canonical Quill
/// Delta. Page editors work with a UTF-16 range from the original document;
/// this utility splices only that range and preserves all untouched operations,
/// embeds and formatting attributes.
///
/// [replacement] must contain only insert operations. Its content is the
/// exact replacement for [startOffset, endOffset), without an editor-only
/// trailing sentinel newline unless that newline belongs to the source range.
class WriterPageDeltaEditor {
  const WriterPageDeltaEditor._();

  static List<Map<String, dynamic>> replaceRange({
    required List<Map<String, dynamic>> source,
    required int startOffset,
    required int endOffset,
    required List<Map<String, dynamic>> replacement,
  }) {
    final sourceLength = _lengthOf(source);
    if (startOffset < 0 ||
        endOffset < startOffset ||
        endOffset > sourceLength) {
      throw RangeError('Writer page edit range is outside the canonical Delta.');
    }
    _validateGraphemeBoundaries(
      source,
      startOffset: startOffset,
      endOffset: endOffset,
    );
    _validateReplacement(replacement);

    final result = <Map<String, dynamic>>[
      ..._slice(source, 0, startOffset),
      ...replacement.map(_copyOperation),
      ..._slice(source, endOffset, sourceLength),
    ];
    return _coalesceTextOperations(result);
  }

  static int _lengthOf(List<Map<String, dynamic>> operations) {
    var length = 0;
    for (final operation in operations) {
      final insert = operation['insert'];
      if (operation.containsKey('attributes') &&
          operation['attributes'] is! Map) {
        throw const FormatException(
          'Canonical Writer Delta attributes must be a map.',
        );
      }
      if (insert is String && insert.isNotEmpty) {
        length += insert.length;
      } else if (insert is Map &&
          insert.length == 1 &&
          insert.keys.single is String) {
        length++;
      } else {
        throw const FormatException(
          'Canonical Writer Delta must contain non-empty text or one-key embeds.',
        );
      }
    }
    return length;
  }

  /// Quill offsets are UTF-16 based, but an edit must not split a visible
  /// grapheme (including Bengali vowel signs, conjuncts and emoji sequences).
  /// Build the logical source across Delta operation boundaries so formatting
  /// runs cannot accidentally make an interior grapheme offset look valid.
  static void _validateGraphemeBoundaries(
    List<Map<String, dynamic>> source, {
    required int startOffset,
    required int endOffset,
  }) {
    final logicalText = StringBuffer();
    for (final operation in source) {
      final insert = operation['insert'];
      logicalText.write(insert is String ? insert : '\uFFFC');
    }
    final boundaries = <int>{0};
    var offset = 0;
    for (final grapheme in logicalText.toString().characters) {
      offset += grapheme.length;
      boundaries.add(offset);
    }
    if (!boundaries.contains(startOffset) || !boundaries.contains(endOffset)) {
      throw RangeError(
        'Writer page edit offsets must align with complete grapheme clusters.',
      );
    }
  }

  static void _validateReplacement(List<Map<String, dynamic>> operations) {
    for (final operation in operations) {
      final insert = operation['insert'];
      if (!(insert is String && insert.isNotEmpty) &&
          !(insert is Map &&
              insert.length == 1 &&
              insert.keys.single is String)) {
        throw const FormatException(
          'Page replacement must contain non-empty text or one-key embeds.',
        );
      }
      if (operation.containsKey('attributes') &&
          operation['attributes'] is! Map) {
        throw const FormatException(
          'Page replacement attributes must be a map.',
        );
      }
    }
  }

  static Map<String, dynamic> _copyOperation(Map<String, dynamic> operation) =>
      <String, dynamic>{
        'insert': operation['insert'] is Map
            ? Map<String, dynamic>.from(operation['insert'] as Map)
            : operation['insert'],
        if (operation['attributes'] is Map)
          'attributes': Map<String, dynamic>.from(
            operation['attributes'] as Map,
          ),
      };

  static List<Map<String, dynamic>> _slice(
    List<Map<String, dynamic>> source,
    int start,
    int end,
  ) {
    if (start == end) return <Map<String, dynamic>>[];
    final result = <Map<String, dynamic>>[];
    var offset = 0;
    for (final operation in source) {
      final insert = operation['insert'];
      final length = insert is String ? insert.length : 1;
      final operationEnd = offset + length;
      final overlapStart = start > offset ? start : offset;
      final overlapEnd = end < operationEnd ? end : operationEnd;
      if (overlapStart < overlapEnd) {
        if (insert is String) {
          result.add(<String, dynamic>{
            'insert': insert.substring(
              overlapStart - offset,
              overlapEnd - offset,
            ),
            if (operation['attributes'] is Map)
              'attributes': Map<String, dynamic>.from(
                operation['attributes'] as Map,
              ),
          });
        } else {
          // Embeds occupy exactly one Quill UTF-16 document offset and cannot
          // be split. An intersecting range therefore retains the whole node.
          result.add(_copyOperation(operation));
        }
      }
      offset = operationEnd;
      if (offset >= end) break;
    }
    return result;
  }

  static List<Map<String, dynamic>> _coalesceTextOperations(
    List<Map<String, dynamic>> operations,
  ) {
    final result = <Map<String, dynamic>>[];
    for (final operation in operations) {
      if (operation['insert'] is String && result.isNotEmpty) {
        final previous = result.last;
        if (previous['insert'] is String &&
            _sameAttributes(previous['attributes'], operation['attributes'])) {
          result[result.length - 1] = <String, dynamic>{
            'insert': '${previous['insert']}${operation['insert']}',
            if (previous['attributes'] is Map)
              'attributes': Map<String, dynamic>.from(
                previous['attributes'] as Map,
              ),
          };
          continue;
        }
      }
      result.add(_copyOperation(operation));
    }
    return result;
  }

  static bool _sameAttributes(Object? first, Object? second) =>
      jsonEncode(first ?? const <String, dynamic>{}) ==
      jsonEncode(second ?? const <String, dynamic>{});
}
