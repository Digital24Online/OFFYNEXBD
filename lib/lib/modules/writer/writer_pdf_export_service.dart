import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:bangla_pdf/widgets.dart' as pw;
import 'package:image/image.dart' as img;
import 'writer_document_format_service.dart';
import 'writer_page_break.dart';

/// Builds Writer print/PDF output with HarfBuzz-compatible OpenType Bengali shaping.
class WriterPdfExportService {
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
    required int pageBackgroundColor,
    bool showPageBorder = false,
    String headerText = '',
    String footerText = '',
  }) async {
    final sansFont = pw.Font.ttf(sansFontData);
    final serifFont = pw.Font.ttf(serifFontData);
    final latinFont = pw.Font.ttf(latinFontData);
    final titleAlreadyInBody = _firstParagraphText(delta).trim() == title.trim() &&
        title.trim().isNotEmpty;
    final widgets = <pw.Widget>[];
    var totalImageBytes = 0;
    var imageCount = 0;
    if (!titleAlreadyInBody && title.trim().isNotEmpty) {
      widgets
        ..add(pw.Text(title, style: pw.TextStyle(
          font: _containsBangla(title) ? sansFont : latinFont,
          fontFallback: _containsBangla(title) ? [latinFont] : const [],
          fontSize: 18,
        )))
        ..add(pw.SizedBox(height: 14));
    }
    final spans = <pw.TextSpan>[];
    final orderedListNumbers = <int, int>{};

    pw.Font fontFor(Map<String, dynamic> attributes, String text) {
      final serif = attributes['font']?.toString() == 'serif';
      if (_containsBangla(text)) return serif ? serifFont : sansFont;
      return serif ? serifFont : latinFont;
    }

    pw.TextStyle styleFor(Map<String, dynamic> attributes, String text) {
      final rawSize = double.tryParse(attributes['size']?.toString() ?? '');
      final size = rawSize == null || !rawSize.isFinite
          ? 12.0
          : (rawSize * 0.75).clamp(5.0, 144.0).toDouble();
      final link = _safeLink(attributes['link']?.toString());
      final decoration = attributes['underline'] == true || link != null
          ? pw.TextDecoration.underline
          : attributes['strike'] == true
              ? pw.TextDecoration.lineThrough
              : null;
      final backgroundColor = _parseColor(attributes['background']?.toString());
      return pw.TextStyle(
        font: fontFor(attributes, text),
        fontFallback: [latinFont],
        fontSize: size,
        fontWeight: attributes['bold'] == true
            ? pw.FontWeight.bold
            : pw.FontWeight.normal,
        fontStyle: attributes['italic'] == true
            ? pw.FontStyle.italic
            : pw.FontStyle.normal,
        color: _parseColor(attributes['color']?.toString()) ??
            (link == null ? PdfColors.black : PdfColors.blue),
        background: backgroundColor == null
            ? null
            : pw.BoxDecoration(color: backgroundColor),
        decoration: decoration,
      );
    }

    void flushParagraph([
      Map<String, dynamic>? paragraphAttributes,
      bool includeEmpty = true,
    ]) {
      final attributes = paragraphAttributes ?? const <String, dynamic>{};
      final listType = attributes['list']?.toString();
      final isBullet = listType == 'bullet';
      final isOrdered = listType == 'ordered';
      final rawIndent = attributes['indent'];
      final indentLevel = (rawIndent is num
              ? rawIndent.toInt()
              : int.tryParse(rawIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
      var orderedListNumber = 0;
      if (isOrdered) {
        orderedListNumbers.removeWhere((level, _) => level > indentLevel);
        orderedListNumber = (orderedListNumbers[indentLevel] ?? 0) + 1;
        orderedListNumbers[indentLevel] = orderedListNumber;
      } else if (isBullet) {
        orderedListNumbers.removeWhere((level, _) => level >= indentLevel);
      } else {
        orderedListNumbers.clear();
      }

      if (spans.isEmpty && !isBullet && !isOrdered) {
        if (includeEmpty) widgets.add(pw.SizedBox(height: 8));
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
        paragraphSpans.addAll(spans);
        widgets.add(
          pw.Padding(
            padding: pw.EdgeInsets.only(
              bottom: 5,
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
      if (value.isNotEmpty) {
        final link = _safeLink(attributes['link']?.toString());
        spans.add(pw.TextSpan(
          text: value,
          style: styleFor(attributes, value),
          annotation: link == null ? null : pw.AnnotationUrl(link),
        ));
      }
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
        flushParagraph(attributes, false);
        if (insert.containsKey('image')) {
          final path = insert['image']?.toString() ?? '';
          final file = File(path);
          if (!await file.exists()) {
            throw StateError('Writer image file is missing: $path');
          }
          if (file.lengthSync() <= 0 || file.lengthSync() > 15 * 1024 * 1024) {
            throw const FormatException('Writer image is empty or exceeds the 15 MB PDF export limit.');
          }
          final imageBytes = await file.readAsBytes();
          if (imageBytes.isEmpty || imageBytes.length > 15 * 1024 * 1024) {
            throw const FormatException('Writer image is empty or exceeds the 15 MB PDF export limit.');
          }
          imageCount++;
          if (imageCount > 1900) {
            throw const FormatException('Writer PDF contains too many image assets.');
          }
          totalImageBytes += imageBytes.length;
          if (totalImageBytes > WriterDocumentFormatService.maxExpandedBytes) {
            throw const FormatException('Writer PDF images exceed the 60 MB combined export limit.');
          }
          final extension =
              WriterDocumentFormatService.detectImageExtension(imageBytes);
          if (extension == null) {
            throw FormatException('Writer image format is unsupported or corrupt: $path');
          }
          var pdfImageBytes = imageBytes;
          if (extension != 'jpg' && extension != 'png') {
            final decoded = switch (extension) {
              'webp' => (img.WebPDecoder()..maxPixels = 40000000)
                  .decode(imageBytes),
              'gif' => (img.GifDecoder()..maxPixels = 40000000)
                  .decode(imageBytes),
              'bmp' => img.BmpDecoder(maxPixels: 40000000)
                  .decode(imageBytes, frame: 0),
              _ => null,
            };
            if (decoded == null) {
              throw FormatException('Writer image could not be converted for PDF export: $path');
            }
            pdfImageBytes = img.encodePng(decoded, singleFrame: true);
          }
          {
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 8),
                child: pw.Image(
                  pw.MemoryImage(pdfImageBytes),
                  width: (pageFormat.width - marginLeft - marginRight)
                      .clamp(1.0, pageFormat.width)
                      .toDouble(),
                  fit: pw.BoxFit.contain,
                ),
              ),
            );
          }
        } else if (insert.containsKey(WriterPageBreakEmbed.embedType)) {
          widgets.add(pw.NewPage());
        } else if (insert.containsKey('offynexbd-writer-table')) {
          widgets.add(_tableWidget(
            insert['offynexbd-writer-table']?.toString() ?? '{}',
            sansFont,
            latinFont,
          ));
        }
      }
    }
    if (spans.isNotEmpty) flushParagraph();

    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.fromLTRB(
            marginLeft, marginTop, marginRight, marginBottom,
          ),
          buildBackground: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(
              decoration: pw.BoxDecoration(
                color: _parseIntColor(pageBackgroundColor) ?? PdfColors.white,
                border: showPageBorder
                    ? pw.Border.all(
                        color: PdfColor(217 / 255, 224 / 255, 234 / 255),
                        width: 0.75,
                      )
                    : null,
              ),
            ),
          ),
        ),
        pageFormat: pageFormat,
        margin: pw.EdgeInsets.fromLTRB(
          marginLeft, marginTop, marginRight, marginBottom,
        ),
        maxPages: 1000,
        header: headerText.trim().isEmpty
            ? null
            : (context) {
                final rendered = headerText
                    .replaceAll('{page}', context.pageNumber.toString())
                    .replaceAll('{pages}', context.pagesCount.toString());
                return pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text(
                    rendered,
                    style: pw.TextStyle(
                      font: _containsBangla(rendered) ? sansFont : latinFont,
                      fontFallback: _containsBangla(rendered) ? [latinFont] : const [],
                      fontSize: 9,
                      color: PdfColors.grey700,
                    ),
                  ),
                );
              },
        footer: footerText.trim().isEmpty
            ? null
            : (context) {
                final rendered = footerText
                    .replaceAll('{page}', context.pageNumber.toString())
                    .replaceAll('{pages}', context.pagesCount.toString());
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
    final encoded = await document.save();
    if (encoded.isEmpty || encoded.length > 100 * 1024 * 1024) {
      throw const FormatException('Writer PDF export exceeds the 100 MB limit.');
    }
    return Uint8List.fromList(encoded);
  }

  static pw.Widget _tableWidget(String raw, pw.Font font, pw.Font latinFont) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['rows'] is! List) {
      throw const FormatException('Writer table data is malformed.');
    }
    final rawRows = decoded['rows'] as List;
    if (rawRows.isEmpty) {
      return pw.Text('Table data unavailable', style: pw.TextStyle(font: latinFont));
    }
    if (rawRows.length > 20) {
      throw const FormatException('Writer table exceeds the 20-row PDF export limit.');
    }
    final rows = rawRows.map<List<String>>((row) {
      if (row is! List || row.length > 10) {
        throw const FormatException('Writer table exceeds the 10-column PDF export limit or has an invalid row.');
      }
      return row.map<String>((cell) {
        final value = cell?.toString() ?? '';
        if (value.length > 20000) {
          throw const FormatException('Writer table cell exceeds the 20,000-character PDF export limit.');
        }
        return value;
      }).toList(growable: false);
    }).toList(growable: false);
    final columns = rows.fold<int>(
      1, (maximum, row) => row.length > maximum ? row.length : maximum,
    );
    final borderColor = _parseIntColor(decoded['borderColor']) ?? PdfColors.grey;
    final backgroundColor =
        _parseIntColor(decoded['backgroundColor']) ?? PdfColors.white;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 8),
      child: pw.Table(
        border: pw.TableBorder.all(color: borderColor, width: 0.6),
        children: List.generate(rows.length, (rowIndex) {
          return pw.TableRow(
            repeat: rowIndex == 0 && decoded['headerRow'] == true,
            children: List.generate(columns, (columnIndex) {
              final value = columnIndex < rows[rowIndex].length
                  ? rows[rowIndex][columnIndex]
                  : '';
              return pw.Container(
                color: backgroundColor,
                padding: const pw.EdgeInsets.all(5),
                child: pw.Text(
                  value,
                  style: pw.TextStyle(
                    font: _containsBangla(value) ? font : latinFont,
                    fontFallback: _containsBangla(value) ? [latinFont] : const [],
                    fontSize: 9,
                    fontWeight: rowIndex == 0 && decoded['headerRow'] == true
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                ),
              );
            }),
          );
        }),
      ),
    );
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

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    final normalized = uri.toString();
    final lower = normalized.toLowerCase();
    if (normalized.contains(RegExp(r'[\r\n]')) ||
        lower.contains('%0d') ||
        lower.contains('%0a')) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (const {'http', 'https'}.contains(scheme) && uri.host.isNotEmpty) {
      return normalized;
    }
    if (scheme == 'mailto' && uri.path.isNotEmpty) {
      return normalized;
    }
    return null;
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
