import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Estimates Writer's continuous editing canvas height from the actual Quill
/// operations, including inline formatting, block spacing, images, tables and
/// explicit page breaks. This is a layout estimate, not a replacement for the
/// final PDF renderer's pagination.
class WriterContentMetrics {
  const WriterContentMetrics._();

  static double pageBreakGapBeforeOffset({
    required List<Map<String, dynamic>> delta,
    required int documentOffset,
    required double maxWidth,
    required double pageContentHeight,
    TextDirection textDirection = TextDirection.ltr,
    double defaultFontSize = 16,
  }) {
    var remaining = documentOffset < 0 ? 0 : documentOffset;
    final prefix = <Map<String, dynamic>>[];
    for (final operation in delta) {
      if (remaining <= 0) break;
      final insert = operation['insert'];
      final operationLength = insert is String ? insert.length : insert is Map ? 1 : 0;
      if (operationLength == 0) continue;
      if (remaining >= operationLength) {
        prefix.add(operation);
        remaining -= operationLength;
      } else if (insert is String) {
        prefix.add({
          ...operation,
          'insert': insert.substring(0, remaining),
        });
        remaining = 0;
      } else {
        break;
      }
    }
    final precedingHeight = estimateHeight(
      delta: prefix,
      maxWidth: maxWidth,
      pageContentHeight: pageContentHeight,
      textDirection: textDirection,
      defaultFontSize: defaultFontSize,
    );
    if (prefix.isEmpty) return pageContentHeight;
    final remainder = precedingHeight % pageContentHeight;
    if (remainder > 0.5) return pageContentHeight - remainder;
    final previousBreak = prefix.last['insert'] is Map &&
        (prefix.last['insert'] as Map)
            .containsKey('offynexbd-writer-page-break');
    return previousBreak ? pageContentHeight : 0;
  }

  static double estimateHeight({
    required List<Map<String, dynamic>> delta,
    required double maxWidth,
    required double pageContentHeight,
    TextDirection textDirection = TextDirection.ltr,
    double defaultFontSize = 16,
  }) {
    if (!maxWidth.isFinite ||
        !pageContentHeight.isFinite ||
        maxWidth <= 0 ||
        pageContentHeight <= 0 ||
        !defaultFontSize.isFinite ||
        defaultFontSize <= 0) {
      throw ArgumentError('Writer content dimensions must be positive.');
    }

    var totalHeight = 0.0;
    var previousWasPageBreak = false;
    final paragraph = <InlineSpan>[];
    var paragraphAttributes = <String, dynamic>{};

    void flushParagraph({bool includeEmpty = true}) {
      if (paragraph.isEmpty && !includeEmpty) return;
      final indentValue = paragraphAttributes['indent'];
      final indent = indentValue is num
          ? indentValue.toDouble()
          : double.tryParse(indentValue?.toString() ?? '') ?? 0;
      final width = math.max(24.0, maxWidth - indent.clamp(0, 8) * 24).toDouble();
      final spans = paragraph.isEmpty
          ? <InlineSpan>[TextSpan(text: ' ', style: TextStyle(fontSize: defaultFontSize))]
          : List<InlineSpan>.of(paragraph);
      final painter = TextPainter(
        text: TextSpan(children: spans),
        textDirection: textDirection,
      )..layout(maxWidth: width);
      final height = math.max(defaultFontSize * 1.35, painter.height).toDouble();
      totalHeight += height + 4;
      paragraph.clear();
      paragraphAttributes = <String, dynamic>{};
      previousWasPageBreak = false;
    }

    void addText(String value, Map<String, dynamic> attributes) {
      if (value.isEmpty) return;
      previousWasPageBreak = false;
      final rawSize = attributes['size'];
      final parsedSize = rawSize is num
          ? rawSize.toDouble()
          : double.tryParse(rawSize?.toString() ?? '');
      final fontSize = parsedSize != null && parsedSize.isFinite
          ? (parsedSize * 0.75).clamp(6.0, 96.0).toDouble()
          : defaultFontSize;
      final color = _parseColor(attributes['color']);
      final background = _parseColor(attributes['background']);
      final font = attributes['font']?.toString();
      paragraph.add(TextSpan(
        text: value,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: attributes['bold'] == true ? FontWeight.bold : FontWeight.normal,
          fontStyle: attributes['italic'] == true ? FontStyle.italic : FontStyle.normal,
          decoration: _decoration(attributes),
          color: color,
          backgroundColor: background,
          fontFamily: font == 'serif' ? 'serif' : 'sans-serif',
        ),
      ));
    }

    for (final operation in delta) {
      final rawAttributes = operation['attributes'];
      final attributes = rawAttributes is Map
          ? Map<String, dynamic>.from(rawAttributes)
          : <String, dynamic>{};
      final insert = operation['insert'];

      if (insert is String) {
        final segments = insert.split('\n');
        for (var index = 0; index < segments.length; index++) {
          addText(segments[index], attributes);
          if (index < segments.length - 1) {
            paragraphAttributes = attributes;
            flushParagraph();
          }
        }
      } else if (insert is Map) {
        if (insert.containsKey('image')) {
          flushParagraph(includeEmpty: false);
          // The image embed builder caps images at 600 logical pixels or
          // the available page-content height, whichever is smaller.
          totalHeight += math.min(600.0, pageContentHeight) + 16;
          previousWasPageBreak = false;
        } else if (insert.containsKey('offynexbd-writer-table')) {
          flushParagraph(includeEmpty: false);
          totalHeight += _estimateTableHeight(
            insert['offynexbd-writer-table'],
            maxWidth,
            textDirection,
            defaultFontSize,
          );
          previousWasPageBreak = false;
        } else if (insert.containsKey('offynexbd-writer-page-break')) {
          flushParagraph(includeEmpty: false);
          final remainder = totalHeight % pageContentHeight;
          if (remainder > 0.5) {
            totalHeight += pageContentHeight - remainder;
          } else if (totalHeight <= 0.5 || previousWasPageBreak) {
            // A leading or consecutive hard break skips one complete page.
            totalHeight += pageContentHeight;
          } else {
            // The visible page-break marker still occupies one editor line
            // when the preceding content ends exactly at a page boundary.
            totalHeight += 28;
          }
          previousWasPageBreak = true;
        }
      }
    }

    if (paragraph.isNotEmpty || totalHeight == 0) flushParagraph();
    return math.max(totalHeight, defaultFontSize * 1.35).toDouble();
  }

  static double _estimateTableHeight(
    Object? raw,
    double maxWidth,
    TextDirection direction,
    double defaultFontSize,
  ) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map || decoded['rows'] is! List) return 48;
      final sourceRows = decoded['rows'] as List;
      if (sourceRows.length > 20) return 72;
      var height = 0.0;
      for (final rawRow in sourceRows) {
        if (rawRow is List && rawRow.length > 10) return 72;
        final cells = rawRow is List ? rawRow : <Object?>[rawRow];
        final cellCount = math.max(1, cells.length);
        final cellWidth = math.max(24.0, maxWidth / cellCount - 16).toDouble();
        var rowHeight = 36.0;
        for (final cell in cells) {
          final value = cell?.toString() ?? '';
          if (value.length > 20000) return 72;
          final painter = TextPainter(
            text: TextSpan(
              text: value,
              style: TextStyle(fontSize: defaultFontSize),
            ),
            textDirection: direction,
          )..layout(maxWidth: cellWidth);
          rowHeight = math.max(rowHeight, painter.height + 16).toDouble();
        }
        height += rowHeight;
      }
      // Match the table embed's outer spacing and edit-control row in
      // addition to the measured table-cell heights.
      return height + 64;
    } catch (_) {
      return 48;
    }
  }

  static TextDecoration? _decoration(Map<String, dynamic> attributes) {
    final values = <TextDecoration>[];
    if (attributes['underline'] == true) values.add(TextDecoration.underline);
    if (attributes['strike'] == true) values.add(TextDecoration.lineThrough);
    if (values.isEmpty) return null;
    return TextDecoration.combine(values);
  }

  static Color? _parseColor(Object? value) {
    if (value is! String) return null;
    final raw = value.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(raw)) {
      return null;
    }
    final parsed = int.tryParse(raw, radix: 16);
    if (parsed == null) return null;
    return Color(raw.length == 8 ? parsed : 0xFF000000 | parsed);
  }
}
