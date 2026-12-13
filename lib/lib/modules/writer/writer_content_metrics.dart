import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'writer_table.dart';
import 'writer_paragraph_metrics.dart';
import 'writer_custom_embed.dart';

/// Estimates Writer's continuous editing canvas height from the actual Quill
/// operations, including inline formatting, block spacing, images, tables and
/// explicit page breaks. This is a layout estimate, not a replacement for the
/// final PDF renderer's pagination.
class WriterContentMetrics {
  const WriterContentMetrics._();

  /// Returns the exact custom font family saved in a Quill Delta. Built-in
  /// generic families remain unchanged; imported font names are not reduced
  /// to a serif/sans-serif approximation when estimating Writer layout.
  static String fontFamilyFromAttributes(Map<String, dynamic> attributes) {
    final family = attributes['font']?.toString().trim();
    if (family == null || family.isEmpty) return 'sans-serif';
    if (family.toLowerCase() == 'serif') return 'serif';
    if (family.toLowerCase() == 'sans-serif') return 'sans-serif';
    return family;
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
    final paragraph = <InlineSpan>[];
    var paragraphAttributes = <String, dynamic>{};

    double paragraphMetric(String key, {double fallback = 0}) {
      final raw = paragraphAttributes[key];
      final value = key == 'spaceBefore' || key == 'spaceAfter'
          ? writerParagraphMetric(paragraphAttributes, key)
          : raw is num
              ? raw.toDouble()
              : double.tryParse(raw?.toString() ?? '');
      if (value == null || !value.isFinite) return fallback;
      final bounded = value.clamp(0.0, 240.0).toDouble();
      return key == 'spaceBefore' || key == 'spaceAfter'
          ? bounded * (4.0 / 3.0)
          : bounded;
    }

    void flushParagraph() {
      final spaceBefore = paragraphMetric('spaceBefore');
      final spaceAfter = paragraphMetric('spaceAfter');
      final rawLineHeight =
          paragraphAttributes['line-height'] ?? paragraphAttributes['lineHeight'];
      final parsedLineHeight = rawLineHeight is num
          ? rawLineHeight.toDouble()
          : double.tryParse(rawLineHeight?.toString() ?? '');
      final lineHeightFactor = parsedLineHeight != null && parsedLineHeight.isFinite
          ? parsedLineHeight.clamp(0.75, 3.0).toDouble()
          : null;
      totalHeight += spaceBefore;
      final indentValue = paragraphAttributes['indent'];
      final indent = indentValue is num
          ? indentValue.toDouble()
          : double.tryParse(indentValue?.toString() ?? '') ?? 0;
      final listIndent = paragraphAttributes['list'] == null ? 0.0 : 1.0;
      final width = math.max(
        24.0,
        maxWidth - (indent.clamp(0, 8) + listIndent) * 24,
      ).toDouble();
      final paragraphDirection = paragraphAttributes['direction'] == 'rtl'
          ? TextDirection.rtl
          : paragraphAttributes['direction'] == 'ltr'
              ? TextDirection.ltr
              : textDirection;
      final alignment = switch (paragraphAttributes['align']?.toString()) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        'justify' => TextAlign.justify,
        _ => TextAlign.start,
      };
      final header = int.tryParse(
        paragraphAttributes['header']?.toString() ?? '',
      );
      final headerScale = switch (header) {
        1 => 2.0,
        2 => 1.5,
        3 => 1.17,
        _ => 1.0,
      };
      final spans = paragraph.isEmpty
          ? <InlineSpan>[
              TextSpan(
                text: ' ',
                style: TextStyle(
                  fontSize: defaultFontSize * headerScale,
                  height: lineHeightFactor ?? 1.0,
                ),
              ),
            ]
          : paragraph.map((span) {
              if (span is! TextSpan) return span;
              return TextSpan(
                text: span.text,
                children: span.children,
                style: span.style?.copyWith(height: lineHeightFactor),
                recognizer: span.recognizer,
                mouseCursor: span.mouseCursor,
                onEnter: span.onEnter,
                onExit: span.onExit,
                semanticsLabel: span.semanticsLabel,
                locale: span.locale,
                spellOut: span.spellOut,
              );
            }).toList(growable: false);
      final painter = TextPainter(
        text: TextSpan(children: spans),
        textDirection: paragraphDirection,
        textAlign: alignment,
      );
      try {
        painter.layout(maxWidth: width);
        final height = math.max(
          defaultFontSize * headerScale * 1.35,
          painter.height,
        ).toDouble();
        totalHeight += height + spaceAfter + 4;
      } finally {
        painter.dispose();
      }
      paragraph.clear();
      paragraphAttributes = <String, dynamic>{};
    }

    void addText(String value, Map<String, dynamic> attributes) {
      if (value.isEmpty) return;
      final rawSize = attributes['size'];
      final parsedSize = rawSize is num
          ? rawSize.toDouble()
          : double.tryParse(rawSize?.toString() ?? '');
      final fontSize = parsedSize != null && parsedSize.isFinite
          ? (parsedSize * 0.75).clamp(6.0, 96.0).toDouble()
          : defaultFontSize;
      final color = _parseColor(attributes['color']);
      final background = _parseColor(attributes['background']);
      final fontFamily = fontFamilyFromAttributes(attributes);
      paragraph.add(TextSpan(
        text: value,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: attributes['bold'] == true ? FontWeight.bold : FontWeight.normal,
          fontStyle: attributes['italic'] == true ? FontStyle.italic : FontStyle.normal,
          decoration: _decoration(attributes),
          color: color,
          backgroundColor: background,
          fontFamily: fontFamily,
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
        final payload = decodeWriterCustomEmbed(insert) ?? insert;
        if (payload.containsKey('image')) {
          flushParagraph();
          // The image embed builder constrains the rendered image; reserve a
          // conservative editing height until the image's intrinsic size is
          // measured by the actual widget layout.
          totalHeight += 224;
        } else if (payload.containsKey('offynexbd-writer-table')) {
          flushParagraph();
          totalHeight += _estimateTableHeight(
            payload['offynexbd-writer-table'],
            textDirection,
            defaultFontSize,
          );
        } else if (payload.containsKey('offynexbd-writer-shape')) {
          flushParagraph();
          try {
            final rawShape = payload['offynexbd-writer-shape'];
            final shape = rawShape is String ? jsonDecode(rawShape) : rawShape;
            final rawHeight = shape is Map ? shape['height'] : null;
            final shapeHeight = rawHeight is num && rawHeight.isFinite
                ? rawHeight.toDouble().clamp(24.0, 600.0)
                : 120.0;
            totalHeight += shapeHeight + 16;
          } catch (_) {
            totalHeight += 136;
          }
        } else if (payload.containsKey('offynexbd-writer-page-break')) {
          flushParagraph();
          final remainder = totalHeight % pageContentHeight;
          if (remainder > 0.5) totalHeight += pageContentHeight - remainder;
        }
      }
    }

    if (paragraph.isNotEmpty || totalHeight == 0) flushParagraph();
    return math.max(totalHeight, defaultFontSize * 1.35).toDouble();
  }

  /// Content-aware page estimate for the editing canvas. PDF export performs
  /// its own final pagination.
  static int estimatePageCount({
    required List<Map<String, dynamic>> delta,
    required double maxWidth,
    required double pageContentHeight,
    TextDirection textDirection = TextDirection.ltr,
    double defaultFontSize = 16,
  }) {
    final height = estimateHeight(
      delta: delta,
      maxWidth: maxWidth,
      pageContentHeight: pageContentHeight,
      textDirection: textDirection,
      defaultFontSize: defaultFontSize,
    );

    // A manual page break is a structural boundary, not merely a height
    // contribution. Counting the boundaries separately prevents consecutive
    // breaks (or a break in an otherwise empty document) from disappearing
    // when the estimated content height rounds down to one page.
    final explicitBreaks = delta.where((operation) {
      final insert = operation['insert'];
      return insert is Map && writerHasCustomEmbed(insert, 'offynexbd-writer-page-break');
    }).length;

    final contentPages = (height / pageContentHeight).ceil();
    final structurallyRequiredPages = explicitBreaks + 1;
    return math.max(1, math.max(contentPages, structurallyRequiredPages));
  }

  static double _estimateTableHeight(
    Object? raw,
    TextDirection direction,
    double defaultFontSize,
  ) {
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map || decoded['rows'] is! List) return 48;
      // Bound malformed/oversized embeds while keeping the table preview and
      // page-flow estimator on the same merged-cell measurement algorithm.
      final rows = (decoded['rows'] as List)
          .take(1000)
          .map<List<String>>((row) => row is List
              ? row.take(100).map((cell) => cell?.toString() ?? '').toList()
              : <String>[row?.toString() ?? ''])
          .toList(growable: false);
      if (rows.isEmpty) return 48;

      final columnCount = rows.fold<int>(
        1,
        (maximum, row) => math.max(maximum, row.length).toInt(),
      );
      final rawWidths = decoded['columnWidths'];
      final widths = List<double>.generate(columnCount, (column) {
        final value = rawWidths is List && column < rawWidths.length
            ? (rawWidths[column] as num?)?.toDouble()
            : null;
        return value != null && value.isFinite && value > 0
            ? value.clamp(70.0, 480.0).toDouble()
            : 150.0;
      });
      final rawHeights = decoded['rowHeights'];
      final minimumHeights = List<double>.generate(rows.length, (row) {
        final value = rawHeights is List && row < rawHeights.length
            ? (rawHeights[row] as num?)?.toDouble()
            : null;
        return value != null && value.isFinite && value > 0
            ? value.clamp(36.0, 240.0).toDouble()
            : 56.0;
      });
      final rawMerges = decoded['merges'];
      final merges = rawMerges is List
          ? rawMerges.whereType<Map>().map((merge) {
              return <String, int>{
                for (final key in const [
                  'row', 'column', 'rowSpan', 'columnSpan',
                ])
                  if (merge[key] is int) key: merge[key] as int,
              };
            }).toList(growable: false)
          : const <Map<String, int>>[];
      final heights = measureWriterTableRowHeights(
        rows: rows,
        columnWidths: widths,
        minimumHeights: minimumHeights,
        textStyle: TextStyle(fontSize: defaultFontSize),
        textDirection: direction,
        merges: merges,
        wrapText: decoded['wrapText'] != false,
      );
      return heights.fold<double>(0, (sum, height) => sum + height) + 8;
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
