import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf/pdf.dart';
import 'package:bangla_pdf/widgets.dart' as pw;
import 'writer_page_break.dart';
import 'writer_table.dart';
import 'writer_paragraph_metrics.dart';
import 'writer_shapes.dart';
import 'writer_custom_embed.dart';

/// Builds Writer print/PDF output with HarfBuzz-compatible OpenType Bengali shaping.
class WriterPdfExportService {
  static const int _maxImagePixels = 40 * 1000 * 1000;

  static void validateImageDimensions(int width, int height) {
    if (width <= 0 || height <= 0 || width > _maxImagePixels ~/ height) {
      throw const FormatException(
        'Writer images must not exceed 40 megapixels for PDF export.',
      );
    }
  }

  static Future<Uint8List> _pdfSafeImageBytes(Uint8List bytes) async {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;

    // Imported or legacy documents can bypass the image-insertion guard.
    // Validate decoded dimensions at the export boundary as well.
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      // Keep one decoded frame alive through validation and PNG conversion.
      // Animated codecs may invalidate subsequent frames after disposal.
      final frame = await codec.getNextFrame();
      try {
        validateImageDimensions(frame.image.width, frame.image.height);
        if (isPng || isJpeg) return bytes;
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          throw const FormatException('Image could not be converted for PDF export.');
        }
        final result = pngData.buffer.asUint8List();
        if (result.length > 15 * 1024 * 1024) {
          throw const FormatException('Converted PDF image exceeds 15 MB.');
        }
        return result;
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> build({
    required String title,
    required List<Map<String, dynamic>> delta,
    required ByteData sansFontData,
    required ByteData serifFontData,
    required ByteData latinFontData,
    required PdfPageFormat pageFormat,
    required double marginTop,
    required double marginBottom,
    required double marginLeft,
    required double marginRight,
    String headerText = '',
    String footerText = '',
    Map<String, ByteData> customFontData = const <String, ByteData>{},
  }) async {
    final sansFont = pw.Font.ttf(sansFontData);
    final serifFont = pw.Font.ttf(serifFontData);
    final latinFont = pw.Font.ttf(latinFontData);
    final customFonts = <String, pw.Font>{};
    final customFontSupportsBengali = <String, bool>{};
    for (final entry in customFontData.entries) {
      try {
        customFonts[entry.key] = pw.Font.ttf(entry.value);
        customFontSupportsBengali[entry.key] = _fontSupportsBengali(entry.value);
      } catch (_) {
        // Unsupported optional font files fall back to the bundled Bengali font.
      }
    }
    final titleAlreadyInBody = _firstParagraphText(delta).trim() == title.trim() &&
        title.trim().isNotEmpty;
    final widgets = <pw.Widget>[];
    if (!titleAlreadyInBody && title.trim().isNotEmpty) {
      widgets
        ..add(pw.Text(title, style: pw.TextStyle(
          font: _containsBangla(title) ? sansFont : latinFont,
          fontFallback: _containsBangla(title) ? [latinFont] : const [],
          fontSize: 18,
        )))
        ..add(pw.SizedBox(height: 14));
    }
    final spans = <_WriterPdfTextSegment>[];
    var orderedListNumber = 0;

    pw.Font fontFor(Map<String, dynamic> attributes, String text) {
      final family = attributes['font']?.toString();
      final custom = family == null ? null : customFonts[family];
      // A selected/imported family applies to Latin and Bengali runs alike.
      // Previously English-only runs always fell back to Noto Sans, silently
      // losing the chosen font in PDF/print output.
      if (custom != null) return custom;
      final normalizedFamily = family?.toLowerCase() ?? '';
      if (normalizedFamily == 'serif' ||
          normalizedFamily.contains('noto serif')) {
        return serifFont;
      }
      if (normalizedFamily == 'sans-serif' ||
          normalizedFamily.contains('noto sans')) {
        return sansFont;
      }
      if (!_containsBangla(text)) return latinFont;
      return sansFont;
    }

    pw.TextStyle styleFor(
      Map<String, dynamic> attributes,
      String text, {
      int? heading,
      double lineHeightFactor = 1.0,
    }) {
      final rawSize = double.tryParse(attributes['size']?.toString() ?? '');
      const headingSizes = <int, double>{
        1: 24, 2: 20, 3: 18, 4: 16, 5: 14, 6: 12,
      };
      final size = rawSize != null
          ? (rawSize * 0.75).clamp(5.0, 144.0).toDouble()
          : headingSizes[heading] ?? 12.0;
      final decoration = textDecorationForAttributes(attributes);
      final highlightColor = highlightColorForAttributes(attributes);
      // Quill stores line height as a multiplier. package:pdf/bangla_pdf
      // expresses it as extra leading in points, so convert against this run's
      // actual font size rather than treating the multiplier as points.
      final extraLeading =
          (size * (lineHeightFactor.clamp(0.75, 3.0) - 1.0)).toDouble();
      final selectedFont = fontFor(attributes, text);
      final fontFallback = <pw.Font>[
        if (selectedFont != sansFont) sansFont,
        if (selectedFont != latinFont) latinFont,
      ];
      return pw.TextStyle(
        font: selectedFont,
        fontFallback: fontFallback,
        fontSize: size,
        lineSpacing: extraLeading,
        fontWeight: attributes['bold'] == true || heading != null
            ? pw.FontWeight.bold
            : pw.FontWeight.normal,
        fontStyle: attributes['italic'] == true
            ? pw.FontStyle.italic
            : pw.FontStyle.normal,
        color: _parseColor(attributes['color']?.toString()) ?? PdfColors.black,
        background: highlightColor == null
            ? null
            : pw.BoxDecoration(color: highlightColor),
        decoration: decoration,
      );
    }

    void flushParagraph([Map<String, dynamic>? paragraphAttributes]) {
      final attributes = paragraphAttributes ?? const <String, dynamic>{};
      final rawHeading = attributes['header'];
      final heading = rawHeading is num
          ? rawHeading.toInt().clamp(1, 6).toInt()
          : int.tryParse(rawHeading?.toString() ?? '')?.clamp(1, 6).toInt();
      final listType = attributes['list']?.toString();
      final rawLineHeight =
          attributes['line-height'] ?? attributes['lineHeight'];
      final parsedLineHeight = rawLineHeight is num
          ? rawLineHeight.toDouble()
          : double.tryParse(rawLineHeight?.toString() ?? '');
      final lineHeightFactor = parsedLineHeight != null &&
              parsedLineHeight.isFinite
          ? parsedLineHeight.clamp(0.75, 3.0).toDouble()
          : 1.0;
      final isBullet = listType == 'bullet';
      final isOrdered = listType == 'ordered';
      final rawIndent = attributes['indent'];
      final indentLevel = (rawIndent is num
              ? rawIndent.toInt()
              : int.tryParse(rawIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
      if (isOrdered) {
        orderedListNumber++;
      } else if (!isBullet) {
        orderedListNumber = 0;
      }

      double paragraphSpacing(String key) {
        final value = writerParagraphMetric(attributes, key);
        if (value == null || !value.isFinite) return 0;
        // Imported DOCX/ODT paragraph spacing is stored in points.
        return value.clamp(0.0, 240.0).toDouble();
      }

      final spaceBefore = paragraphSpacing('spaceBefore');
      final spaceAfter = paragraphSpacing('spaceAfter');
      final paragraphFontSize = spans
          .map((segment) => double.tryParse(segment.attributes['size']?.toString() ?? ''))
          .whereType<double>()
          .where((size) => size.isFinite && size > 0)
          .fold<double>(heading == null ? 12.0 : const {1: 24.0, 2: 20.0, 3: 18.0, 4: 16.0, 5: 14.0, 6: 12.0}[heading]!,
              (largest, size) => math.max(largest, (size * 0.75).clamp(5.0, 144.0).toDouble()));
      // Some PDF RichText implementations apply lineSpacing while painting
      // but omit it from their pagination height. Reserve the equivalent
      // leading in the paragraph box as well so page breaks remain correct.
      final paginationLeading =
          paragraphFontSize * (lineHeightFactor - 1.0).clamp(0.0, 2.0);
      if (spans.isEmpty && !isBullet && !isOrdered) {
        widgets.add(pw.SizedBox(
          height: (8.0 * lineHeightFactor + spaceBefore + spaceAfter).toDouble(),
        ));
      } else {
        final alignment = switch (attributes['align']?.toString()) {
          'center' => pw.TextAlign.center,
          'right' => pw.TextAlign.right,
          'justify' => pw.TextAlign.justify,
          _ => pw.TextAlign.left,
        };
        final paragraphSpans = <pw.TextSpan>[];
        if (isBullet || isOrdered) {
          final marker = isBullet ? '•  ' : '$orderedListNumber.  ';
          paragraphSpans.add(
            pw.TextSpan(
              text: marker,
              style: pw.TextStyle(
                font: latinFont,
                fontSize: 12,
                fontWeight: isBullet || isOrdered
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
            ),
          );
        }
        paragraphSpans.addAll(spans.map((segment) => pw.TextSpan(
          text: segment.text,
          style: styleFor(
            segment.attributes,
            segment.text,
            heading: heading,
            lineHeightFactor: lineHeightFactor,
          ),
        )));
        widgets.add(
          pw.Padding(
            padding: pw.EdgeInsets.only(
              top: spaceBefore,
              bottom: 2 + spaceAfter + paginationLeading,
              left: indentLevel * 18.0,
            ),
            child: pw.RichText(
              text: pw.TextSpan(children: paragraphSpans),
              textAlign: alignment,
            ),
          ),
        );
      }
      spans.clear();
    }

    void appendText(String value, Map<String, dynamic> attributes) {
      if (value.isEmpty) return;
      final family = attributes['font']?.toString();
      if (_containsBangla(value) &&
          family != null &&
          customFonts.containsKey(family) &&
          customFontSupportsBengali[family] != true) {
        // Keep the requested custom font for Latin runs while explicitly
        // switching Bengali clusters to the bundled shaping-safe font.
        final clusters = RegExp(
          r'[\u0980-\u09FF\u200C\u200D]+|[^\u0980-\u09FF\u200C\u200D]+',
        );
        for (final match in clusters.allMatches(value)) {
          final segment = match.group(0)!;
          final segmentAttributes = Map<String, dynamic>.from(attributes);
          if (_containsBangla(segment)) segmentAttributes['font'] = 'sans-serif';
          spans.add(_WriterPdfTextSegment(segment, segmentAttributes));
        }
        return;
      }
      spans.add(_WriterPdfTextSegment(value, Map<String, dynamic>.from(attributes)));
    }

    for (final operation in delta) {
      final insert = operation['insert'];
      final rawAttributes = operation['attributes'];
      final attributes = rawAttributes is Map
          ? Map<String, dynamic>.from(rawAttributes)
          : <String, dynamic>{};
      if (insert is String) {
        final pieces = insert
            .replaceAll(String.fromCharCode(13), '')
            .split(String.fromCharCode(10));
        for (var i = 0; i < pieces.length; i++) {
          appendText(pieces[i], attributes);
          if (i < pieces.length - 1) flushParagraph(attributes);
        }
      } else if (insert is Map) {
        flushParagraph();
        final payload = decodeWriterCustomEmbed(insert) ?? insert;
        if (payload.containsKey('image')) {
          final path = payload['image']?.toString() ?? '';
          final file = File(path);
          if (!await file.exists()) {
            throw StateError('Writer image file is missing: $path');
          }
          final imageLength = await file.length();
          if (imageLength <= 0 || imageLength > 15 * 1024 * 1024) {
            throw const FormatException('Writer image is empty or exceeds 15 MB.');
          }
          final imageBytes = await file.readAsBytes();
          if (imageBytes.length != imageLength) {
            throw const FileSystemException('Writer image changed while being exported.');
          }
          if (imageBytes.isNotEmpty) {
            final pdfImageBytes = await _pdfSafeImageBytes(imageBytes);
            if (pdfImageBytes.length > 15 * 1024 * 1024) {
              throw const FormatException('Converted PDF image exceeds 15 MB.');
            }
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 8),
                child: pw.Image(
                  pw.MemoryImage(pdfImageBytes),
                  width: imageContentWidth(
                    pageFormat: pageFormat,
                    marginLeft: marginLeft,
                    marginRight: marginRight,
                  ),
                  fit: pw.BoxFit.contain,
                ),
              ),
            );
          }
        } else if (payload.containsKey(WriterPageBreakEmbed.embedType)) {
          widgets.add(pw.NewPage());
        } else if (payload.containsKey('offynexbd-writer-table')) {
          widgets.add(_tableWidget(
            payload['offynexbd-writer-table']?.toString() ?? '{}',
            sansFont,
            latinFont,
            imageContentWidth(
              pageFormat: pageFormat,
              marginLeft: marginLeft,
              marginRight: marginRight,
            ),
          ));
        } else if (payload.containsKey(WriterShapeEmbed.embedType)) {
          final shape = WriterShapeEmbed.decode(
            payload[WriterShapeEmbed.embedType]?.toString() ?? '{}',
          );
          final type = shape['type'];
          final width = (shape['width'] as num).toDouble() * 0.75;
          final height = (shape['height'] as num).toDouble() * 0.75;
          final fill = _parseIntColor(shape['fillColor']) ?? PdfColors.white;
          final stroke = _parseIntColor(shape['strokeColor']) ?? PdfColors.blue;
          final strokeWidth = (shape['strokeWidth'] as num).toDouble() * 0.75;
          final line = type == 'line' || type == 'arrow';
          final decoration = line
              ? pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: stroke, width: strokeWidth)))
              : pw.BoxDecoration(
                  color: fill,
                  border: pw.Border.all(color: stroke, width: strokeWidth),
                  borderRadius: type == 'roundedRectangle'
                      ? pw.BorderRadius.circular(12)
                      : null,
                  shape: type == 'ellipse' ? pw.BoxShape.circle : pw.BoxShape.rectangle,
                );
          final shapeContent = pw.Container(
            width: width,
            height: height,
            alignment: pw.Alignment.center,
            decoration: decoration,
            child: (shape['text'] as String).isEmpty
                ? (type == 'arrow' ? pw.Text('→', style: pw.TextStyle(font: latinFont, color: stroke)) : null)
                : pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text(
                      shape['text'] as String,
                      textAlign: switch (shape['textAlignment']) {
                        'left' => pw.TextAlign.left,
                        'right' => pw.TextAlign.right,
                        'justify' => pw.TextAlign.justify,
                        _ => pw.TextAlign.center,
                      },
                      style: pw.TextStyle(
                        font: _containsBangla(shape['text'] as String) ? sansFont : latinFont,
                        fontFallback: _containsBangla(shape['text'] as String) ? [latinFont] : const [],
                      ),
                    ),
                  ),
          );
          final alignedShape = pw.Align(
            alignment: switch (shape['alignment']) {
              'center' => pw.Alignment.center,
              'right' => pw.Alignment.centerRight,
              _ => pw.Alignment.centerLeft,
            },
            child: pw.Transform.rotate(
              angle: (shape['rotation'] as num).toDouble() * 3.141592653589793 / 180,
              child: shapeContent,
            ),
          );
          widgets.add(pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            child: alignedShape,
          ));
        }
      }
    }
    if (spans.isNotEmpty) flushParagraph();

    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: pw.EdgeInsets.fromLTRB(
          marginLeft, marginTop, marginRight, marginBottom,
        ),
        maxPages: 1000,
        header: headerText.trim().isEmpty
            ? null
            : (context) {
                final rendered = _renderPageFields(
                  headerText,
                  pageNumber: context.pageNumber,
                  pagesCount: context.pagesCount,
                );
                return pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                  rendered,
                  style: pw.TextStyle(font: _containsBangla(headerText) ? sansFont : latinFont,
                    fontFallback: _containsBangla(headerText) ? [latinFont] : const [],
                    fontSize: 9, color: PdfColors.grey700),
                  ),
                );
              },
        footer: footerText.trim().isEmpty
            ? null
            : (context) {
                final rendered = _renderPageFields(
                  footerText,
                  pageNumber: context.pageNumber,
                  pagesCount: context.pagesCount,
                );
                return pw.Align(
                  alignment: pw.Alignment.center,
                  child: pw.Text(
                    rendered,
                    style: pw.TextStyle(font: _containsBangla(rendered) ? sansFont : latinFont,
                      fontFallback: _containsBangla(rendered) ? [latinFont] : const [],
                      fontSize: 9, color: PdfColors.grey700),
                  ),
                );
              },
        build: (_) => widgets,
      ),
    );
    return Uint8List.fromList(await document.save());
  }

  static String _renderPageFields(
    String value, {
    required int pageNumber,
    required int pagesCount,
  }) =>
      value
          .replaceAll('{page}', pageNumber.toString())
          .replaceAll('{pages}', pagesCount.toString());

  /// Computes physical PDF cell rectangles from the persisted table grid.
  /// Saved editor widths/heights are scaled to the printable page width; merged
  /// cells occupy the full rectangle and covered grid slots are not painted.
  static List<Map<String, double>> tableCellRectangles({
    required Map<String, dynamic> data,
    required double availableWidth,
  }) {
    final rawRows = data['rows'];
    if (rawRows is! List || rawRows.isEmpty ||
        !availableWidth.isFinite || availableWidth <= 0) {
      return <Map<String, double>>[];
    }
    final rows = rawRows.map<List<String>>((row) =>
      row is List ? row.map((cell) => cell?.toString() ?? '').toList()
                  : <String>[row?.toString() ?? '']
    ).toList();
    final columns = rows.fold<int>(1,
      (maximum, row) => row.length > maximum ? row.length : maximum);
    for (final row in rows) {
      while (row.length < columns) { row.add(''); }
    }

    final rawWidths = data['columnWidths'];
    final sourceWidths = List<double>.generate(columns, (index) {
      final value = rawWidths is List && index < rawWidths.length
          ? rawWidths[index]
          : null;
      return value is num && value.isFinite && value > 0
          ? value.toDouble()
          : 150.0;
    });
    final widthTotal = sourceWidths.fold<double>(0, (sum, value) => sum + value);
    final scale = availableWidth / widthTotal;
    final widths = sourceWidths.map((value) => value * scale).toList();
    final rawHeights = data['rowHeights'];
    final heights = List<double>.generate(rows.length, (index) {
      final value = rawHeights is List && index < rawHeights.length
          ? rawHeights[index]
          : null;
      // The editor stores logical pixels; PDF uses points.
      return value is num && value.isFinite && value > 0
          ? (value.toDouble() * 0.75).clamp(24.0, 180.0).toDouble()
          : 42.0;
    });

    final merges = WriterTableBlockEmbed.normalizedMerges(
      data, rowCount: rows.length, columnCount: columns);
    final anchors = <String, Map<String, int>>{
      for (final merge in merges) '${merge['row']}:${merge['column']}': merge,
    };
    final covered = <String>{};
    for (final merge in merges) {
      for (var row = merge['row']!; row < merge['row']! + merge['rowSpan']!; row++) {
        for (var column = merge['column']!; column < merge['column']! + merge['columnSpan']!; column++) {
          if (row != merge['row'] || column != merge['column']) {
            covered.add('$row:$column');
          }
        }
      }
    }

    // Avoid clipping long cell contents. Estimate wrapped lines from the
    // printable cell width, then enlarge the row (or merged row group) before
    // calculating the final cell positions.
    for (var row = 0; row < rows.length; row++) {
      for (var column = 0; column < columns; column++) {
        if (covered.contains('$row:$column')) continue;
        final merge = anchors['$row:$column'];
        final rowSpan = merge?['rowSpan'] ?? 1;
        final columnSpan = merge?['columnSpan'] ?? 1;
        final cellWidth = widths.skip(column).take(columnSpan)
            .fold<double>(0, (sum, value) => sum + value);
        final usableWidth = (cellWidth - 10).clamp(8.0, availableWidth);
        final wrapText = data['wrapText'] != false;
        final charsPerLine = (usableWidth / 5.2).floor().clamp(1, 10000);
        final lines = wrapText
            ? rows[row][column].split('\n').fold<int>(0, (sum, line) =>
                sum + (line.isEmpty ? 1 : (line.length / charsPerLine).ceil()))
            : rows[row][column].split('\n').length;
        final requiredHeight = lines * 11.0 + 10.0;
        final currentHeight = heights.skip(row).take(rowSpan)
            .fold<double>(0, (sum, value) => sum + value);
        if (requiredHeight > currentHeight) {
          heights[row + rowSpan - 1] += requiredHeight - currentHeight;
        }
      }
    }

    final x = List<double>.filled(columns + 1, 0);
    final y = List<double>.filled(rows.length + 1, 0);
    for (var column = 0; column < columns; column++) {
      x[column + 1] = x[column] + widths[column];
    }
    for (var row = 0; row < rows.length; row++) {
      y[row + 1] = y[row] + heights[row];
    }
    final rectangles = <Map<String, double>>[];
    for (var row = 0; row < rows.length; row++) {
      for (var column = 0; column < columns; column++) {
        if (covered.contains('$row:$column')) continue;
        final merge = anchors['$row:$column'];
        final rowSpan = merge?['rowSpan'] ?? 1;
        final columnSpan = merge?['columnSpan'] ?? 1;
        rectangles.add(<String, double>{
          'row': row.toDouble(),
          'column': column.toDouble(),
          'left': x[column],
          'top': y[row],
          'width': x[column + columnSpan] - x[column],
          'height': y[row + rowSpan] - y[row],
        });
      }
    }
    return rectangles;
  }

  static pw.Widget _tableWidget(
    String raw,
    pw.Font font,
    pw.Font latinFont,
    double availableWidth,
  ) {
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      data = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      data = <String, dynamic>{};
    }
    final rawRows = data['rows'];
    if (rawRows is! List || rawRows.isEmpty) {
      return pw.Text('Table data unavailable', style: pw.TextStyle(font: latinFont));
    }
    final rows = rawRows.map<List<String>>((row) =>
      row is List ? row.map((cell) => cell?.toString() ?? '').toList()
                  : <String>[row?.toString() ?? '']
    ).toList();
    final columns = rows.fold<int>(1,
      (maximum, row) => row.length > maximum ? row.length : maximum);
    for (final row in rows) {
      while (row.length < columns) { row.add(''); }
    }
    final rectangles = tableCellRectangles(
      data: data,
      availableWidth: availableWidth,
    );
    if (rectangles.isEmpty) {
      return pw.Text('Table data unavailable', style: pw.TextStyle(font: latinFont));
    }
    final totalHeight = rectangles.fold<double>(0, (maximum, cell) =>
      (cell['top']! + cell['height']!) > maximum
          ? cell['top']! + cell['height']!
          : maximum);
    final borderColor = _parseIntColor(data['borderColor']) ?? PdfColors.grey;
    final backgroundColor =
        _parseIntColor(data['backgroundColor']) ?? PdfColors.white;
    final wrapText = data['wrapText'] != false;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 8),
      child: pw.Container(
        width: availableWidth,
        height: totalHeight,
        child: pw.Stack(
          children: rectangles.map((cell) {
            final row = cell['row']!.toInt();
            final column = cell['column']!.toInt();
            final value = rows[row][column];
            return pw.Positioned(
              left: cell['left'],
              top: cell['top'],
              child: pw.Container(
                width: cell['width'],
                height: cell['height'],
                decoration: pw.BoxDecoration(
                  color: backgroundColor,
                  border: pw.Border.all(color: borderColor, width: 0.6),
                ),
                padding: const pw.EdgeInsets.all(5),
                child: pw.Text(
                  value,
                  style: pw.TextStyle(
                    font: _containsBangla(value) ? font : latinFont,
                    fontFallback: _containsBangla(value) ? [latinFont] : const [],
                    fontSize: 9,
                    fontWeight: row == 0 && data['headerRow'] == true
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                  softWrap: wrapText,
                  maxLines: null,
                  overflow: wrapText ? pw.TextOverflow.visible : pw.TextOverflow.clip,
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Checks the Unicode cmap before choosing an imported font for Bengali.
  /// A font that only has Latin glyphs must never substitute Bengali letters
  /// with unrelated glyph IDs; those runs use the bundled shaping font.
  static bool _fontSupportsBengali(ByteData data) {
    try {
      final bytes = ByteData.view(data.buffer, data.offsetInBytes, data.lengthInBytes);
      if (bytes.lengthInBytes < 12) return false;
      final tableCount = bytes.getUint16(4, Endian.big);
      int? cmapOffset;
      int? cmapLength;
      for (var index = 0; index < tableCount; index++) {
        final record = 12 + index * 16;
        if (record + 16 > bytes.lengthInBytes) return false;
        final tag = String.fromCharCodes(List<int>.generate(
          4, (offset) => bytes.getUint8(record + offset),
        ));
        if (tag == 'cmap') {
          cmapOffset = bytes.getUint32(record + 8, Endian.big);
          cmapLength = bytes.getUint32(record + 12, Endian.big);
          break;
        }
      }
      if (cmapOffset == null || cmapLength == null ||
          cmapOffset + cmapLength > bytes.lengthInBytes || cmapLength < 4) {
        return false;
      }
      final encodingCount = bytes.getUint16(cmapOffset + 2, Endian.big);
      for (var index = 0; index < encodingCount; index++) {
        final record = cmapOffset + 4 + index * 8;
        if (record + 8 > cmapOffset + cmapLength) break;
        final subtable = cmapOffset + bytes.getUint32(record + 4, Endian.big);
        if (subtable + 2 > cmapOffset + cmapLength) continue;
        final format = bytes.getUint16(subtable, Endian.big);
        if (format == 4 && subtable + 16 <= cmapOffset + cmapLength) {
          final segmentCount = bytes.getUint16(subtable + 6, Endian.big) ~/ 2;
          final endCodes = subtable + 14;
          final startCodes = endCodes + segmentCount * 2 + 2;
          for (var segment = 0; segment < segmentCount; segment++) {
            final end = bytes.getUint16(endCodes + segment * 2, Endian.big);
            final start = bytes.getUint16(startCodes + segment * 2, Endian.big);
            if (start <= 0x09FF && end >= 0x0980) return true;
          }
        } else if (format == 12 && subtable + 16 <= cmapOffset + cmapLength) {
          final groups = bytes.getUint32(subtable + 12, Endian.big);
          for (var group = 0; group < groups; group++) {
            final offset = subtable + 16 + group * 12;
            if (offset + 12 > cmapOffset + cmapLength) break;
            final start = bytes.getUint32(offset, Endian.big);
            final end = bytes.getUint32(offset + 4, Endian.big);
            if (start <= 0x09FF && end >= 0x0980) return true;
          }
        }
      }
    } catch (_) {
      return false;
    }
    return false;
  }
  static String _firstParagraphText(List<Map<String, dynamic>> delta) {
    final paragraph = StringBuffer();
    for (final operation in delta) {
      final insert = operation['insert'];
      if (insert is String) {
        final newline = insert.indexOf('\n');
        paragraph.write(newline < 0 ? insert : insert.substring(0, newline));
        if (newline >= 0) break;
      } else if (insert is Map && paragraph.isEmpty) {
        break;
      }
    }
    return paragraph.toString();
  }

  static bool _containsBangla(String value) =>
      RegExp(r'[\u0980-\u09FF]').hasMatch(value);

  static PdfColor? _parseIntColor(dynamic value) {
    if (value is! int) return null;
    return PdfColor(
      ((value >> 16) & 0xFF) / 255,
      ((value >> 8) & 0xFF) / 255,
      (value & 0xFF) / 255,
    );
  }

  /// Returns the printable image width in PDF points after page margins.
  /// This keeps embedded images inside A5, A4, Letter and landscape pages.
  static double imageContentWidth({
    required PdfPageFormat pageFormat,
    required double marginLeft,
    required double marginRight,
  }) {
    final available = pageFormat.width - marginLeft - marginRight;
    if (!available.isFinite || available <= 0) {
      throw ArgumentError('Writer PDF horizontal margins leave no printable width.');
    }
    return available;
  }

  static PdfColor? highlightColorForAttributes(
    Map<String, dynamic> attributes,
  ) {
    return _parseColor(attributes['background']?.toString());
  }

  static pw.TextDecoration? textDecorationForAttributes(
    Map<String, dynamic> attributes,
  ) {
    final decorations = <pw.TextDecoration>[];
    if (attributes['underline'] == true) {
      decorations.add(pw.TextDecoration.underline);
    }
    if (attributes['strike'] == true) {
      decorations.add(pw.TextDecoration.lineThrough);
    }
    if (decorations.isEmpty) return null;
    return pw.TextDecoration.combine(decorations);
  }

  static PdfColor? _parseColor(String? value) {
    if (value == null || value.isEmpty) return null;
    var hex = value.replaceAll('#', '');
    if (hex.length == 8) hex = hex.substring(2);
    if (hex.length != 6) return null;
    final parsed = int.tryParse(hex, radix: 16);
    if (parsed == null) return null;
    return _parseIntColor(0xFF000000 | parsed);
  }
}

class _WriterPdfTextSegment {
  const _WriterPdfTextSegment(this.text, this.attributes);

  final String text;
  final Map<String, dynamic> attributes;
}
