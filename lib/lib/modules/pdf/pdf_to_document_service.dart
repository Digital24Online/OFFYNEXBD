import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docx_creator/docx_creator.dart' as dc;
import 'package:pdf_document/pdf_document.dart' as pdfdoc;
import 'package:pdf_graphics/pdf_graphics.dart' show pdfPageLooksScanned;
import 'package:flusseract/tesseract.dart' as flusseract;
import 'package:flusseract/pix_image.dart' show PixImage;
import 'package:bangla_pdf/extract.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../writer/writer_table.dart';

class OcrRecognitionResult {
  const OcrRecognitionResult({required this.text, this.confidence});

  final String text;
  /// Mean Tesseract word confidence from hOCR, 0–100; null when unavailable.
  final double? confidence;
}

class PdfOcrCancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) throw const PdfOcrCancelledException();
  }
}

class PdfOcrCancelledException implements Exception {
  const PdfOcrCancelledException();

  @override
  String toString() => 'PDF OCR was cancelled.';
}

class PdfConversionResult {
  const PdfConversionResult({
    required this.title,
    required this.pageCount,
    required this.imageCount,
    required this.writerDelta,
    required this.docxBytes,
    required this.ocrUsed,
    this.ocrWarning,
    this.ocrPageConfidence = const <int, double?>{},
    Uint8List? baseDocxBytes,
    List<Map<String, dynamic>>? baseWriterDelta,
    this.ocrPages = const <int, OcrRecognitionResult>{},
  }) : baseDocxBytes = baseDocxBytes ?? docxBytes,
       baseWriterDelta = baseWriterDelta ?? writerDelta;
  final String title;
  final int pageCount;
  final int imageCount;
  final List<Map<String, dynamic>> writerDelta;
  final Uint8List docxBytes;
  final bool ocrUsed;
  final String? ocrWarning;
  /// Zero-based PDF page index to mean hOCR confidence (0–100).
  final Map<int, double?> ocrPageConfidence;
  final Uint8List baseDocxBytes;
  final List<Map<String, dynamic>> baseWriterDelta;
  final Map<int, OcrRecognitionResult> ocrPages;

  PdfConversionResult copyWith({
    List<Map<String, dynamic>>? writerDelta,
    Uint8List? docxBytes,
    Map<int, OcrRecognitionResult>? ocrPages,
    String? ocrWarning,
    bool clearOcrWarning = false,
  }) => PdfConversionResult(
    title: title,
    pageCount: pageCount,
    imageCount: imageCount,
    writerDelta: writerDelta ?? this.writerDelta,
    docxBytes: docxBytes ?? this.docxBytes,
    ocrUsed: ocrUsed,
    ocrWarning: clearOcrWarning ? null : ocrWarning ?? this.ocrWarning,
    ocrPageConfidence: ocrPageConfidence,
    baseDocxBytes: baseDocxBytes,
    baseWriterDelta: baseWriterDelta,
    ocrPages: ocrPages ?? this.ocrPages,
  );
}

class PdfToDocumentService {
  static const int maxPdfBytes = 50 * 1024 * 1024;
  static const int maxPdfPages = 1000;
  static const int maxImageBytes = 30 * 1024 * 1024;
  // Keep embedded Writer images within the portable backup service's limit.
  static const int maxWriterImageBytes = 15 * 1024 * 1024;

  static void validatePdfBytes(Uint8List bytes) {
    final header = bytes.length >= 8
        ? String.fromCharCodes(bytes.take(8))
        : '';
    if (bytes.length < 8 ||
        bytes.length > maxPdfBytes ||
        !RegExp(r'^%PDF-(?:1\.[0-7]|2\.0)$').hasMatch(header)) {
      throw const FormatException('PDF is invalid, empty or exceeds the 50 MB limit.');
    }
  }

  static void validatePageCount(int pageCount) {
    if (pageCount < 1 || pageCount > maxPdfPages) {
      throw FormatException('PDF page count must be between 1 and $maxPdfPages.');
    }
  }

  static bool isValidDocxBytes(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;

  static List<Map<String, dynamic>> plainTextToDelta(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final value = normalized.isEmpty || normalized.endsWith('\n')
        ? normalized.isEmpty ? '\n' : normalized
        : '$normalized\n';
    return <Map<String, dynamic>>[<String, dynamic>{'insert': value}];
  }

  /// Rasterizes PDF pages in document order and performs OCR page by page.
  /// This covers mixed PDFs where some pages contain selectable text and
  /// others are scans. OCR is deliberately capped to the Scan module's
  /// 50-page session limit; remaining page slots stay empty and page indexes
  /// are never shifted when a page fails.
  static const int maxScanPdfOcrPages = 50;

  static Future<List<String>> recognizePdfPages(
    Uint8List bytes, {
    required int pageCount,
    String language = 'ben+eng',
  }) async {
    final results = await recognizePdfPagesWithConfidence(
      bytes,
      pageCount: pageCount,
      language: language,
    );
    return List.unmodifiable(results.map((result) => result.text));
  }

  static Future<List<OcrRecognitionResult>> recognizePdfPagesWithConfidence(
    Uint8List bytes, {
    required int pageCount,
    String language = 'ben+eng',
    List<int>? pageIndices,
    int dpi = 110,
    PdfOcrCancellationToken? cancelToken,
    void Function(int completed, int total)? onProgress,
    Future<void> Function(int pageIndex, Uint8List pngBytes)? onPageImage,
  }) async {
    validatePdfBytes(bytes);
    validatePageCount(pageCount);
    if (dpi < 72 || dpi > 300) {
      throw ArgumentError.value(dpi, 'dpi', 'Must be between 72 and 300.');
    }
    final empty = const OcrRecognitionResult(text: '');
    final pages = List<OcrRecognitionResult>.filled(pageCount, empty);
    final requested = (pageIndices ??
            List<int>.generate(
              pageCount < maxScanPdfOcrPages ? pageCount : maxScanPdfOcrPages,
              (index) => index,
            ))
        .where((index) => index >= 0 && index < pageCount)
        .toSet()
        .take(maxScanPdfOcrPages)
        .toList(growable: false);
    if (requested.isEmpty) return List.unmodifiable(pages);

    cancelToken?.throwIfCancelled();
    var cursor = 0;
    try {
      await for (final raster in Printing.raster(
        bytes,
        pages: requested,
        dpi: dpi,
      )) {
        cancelToken?.throwIfCancelled();
        if (cursor >= requested.length) break;
        final pageIndex = requested[cursor++];
        try {
          final png = await raster.toPng();
          if (onPageImage != null) {
            try {
              await onPageImage(pageIndex, png);
            } catch (_) {
              // Keep OCR and original PDF import available if image archival fails.
            }
          }
          final recognized = await recognizeImageWithConfidence(
            png,
            sourceName: 'pdf_page_${pageIndex + 1}.png',
            language: language,
          );
          cancelToken?.throwIfCancelled();
          pages[pageIndex] = recognized;
        } catch (error) {
          if (error is PdfOcrCancelledException) rethrow;
          // Keep this page's slot empty; later pages retain their true index.
        }
        onProgress?.call(cursor, requested.length);
      }
    } catch (error) {
      if (error is PdfOcrCancelledException) rethrow;
      // A rasterization failure must not prevent preservation/import of the PDF.
    }
    return List.unmodifiable(pages);
  }

  static Future<int> readPageCount(Uint8List bytes) async {
    validatePdfBytes(bytes);
    final dynamic pdf = await dc.PdfReader.loadFromBytes(bytes);
    final count = (pdf.pageCount as int?) ?? 0;
    validatePageCount(count);
    return count;
  }

  static Future<PdfConversionResult> convert(
    Uint8List bytes, {
    required String sourceName,
    bool runOcr = true,
    bool includeDocx = true,
    String ocrLanguage = 'ben+eng',
    bool allowEmptyText = false,
    PdfOcrCancellationToken? ocrCancelToken,
    void Function(int completed, int total)? onOcrProgress,
    List<int>? ocrPageIndices,
  }) async {
    validatePdfBytes(bytes);
    ocrCancelToken?.throwIfCancelled();
    final dynamic pdf = await dc.PdfReader.loadFromBytes(bytes);
    final text = (pdf.text as String? ?? '').trim();
    // Prefer the Bangla-aware extractor for Bijoy/ANSI PDFs, where generic
    // PDF readers often return legacy font glyph codes instead of Unicode.
    final banglaExtraction = BanglaPdfExtractor.extract(bytes);
    final banglaText = banglaExtraction.text.trim();
    final pageCount = (pdf.pageCount as int?) ?? 0;
    validatePageCount(pageCount);
    final images = ((pdf.images as Iterable?) ?? const []).toList();
    var docxBytes = Uint8List(0);
    if (includeDocx) {
      final dynamic docx = pdf.toDocx();
      final dynamic exported = await dc.DocxExporter().exportToBytes(docx);
      docxBytes = exported is Uint8List
          ? exported
          : Uint8List.fromList(List<int>.from(exported as List));
      if (!isValidDocxBytes(docxBytes)) {
        throw const FormatException('PDF conversion did not produce a valid DOCX archive.');
      }
    }

    var delta = await _toWriterDelta(pdf.elements);
    final hasLegacyBanglaEncoding =
        banglaExtraction.encodingDetected == BanglaTextEncoding.bijoy ||
        banglaExtraction.encodingDetected == BanglaTextEncoding.mixed;
    final banglaExtractorHasBangla =
        RegExp(r'[\u0980-\u09FF]').hasMatch(banglaText);
    final genericTextHasBangla =
        RegExp(r'[\u0980-\u09FF]').hasMatch(text);
    final banglaExtractorHasLatin = RegExp(r'[A-Za-z]').hasMatch(banglaText);
    final genericTextHasLatin = RegExp(r'[A-Za-z]').hasMatch(text);
    final genericTextHasControlCharacters =
        RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]').hasMatch(text);
    final preferBanglaExtraction = banglaText.isNotEmpty &&
        (hasLegacyBanglaEncoding ||
            text.isEmpty ||
            genericTextHasControlCharacters ||
            (banglaExtractorHasBangla &&
                !genericTextHasBangla &&
                (!genericTextHasLatin || banglaExtractorHasLatin)));
    if (preferBanglaExtraction) {
      // Correct the editable Writer text without replacing the PDF parser's
      // layout-preserving DOCX conversion or dropping its embedded objects.
      final preservedEmbeds = delta
          .where((operation) => operation['insert'] is! String)
          .map((operation) => Map<String, dynamic>.from(operation))
          .toList(growable: false);
      delta = <Map<String, dynamic>>[
        ...plainTextToDelta(banglaText),
        ...preservedEmbeds,
      ];
    }
    if (_isEmpty(delta) && text.isNotEmpty) {
      delta = plainTextToDelta(text);
    }
    final baseDocxBytes = Uint8List.fromList(docxBytes);
    final baseWriterDelta = delta
        .map((operation) => Map<String, dynamic>.from(operation))
        .toList(growable: false);
    var ocrUsed = false;
    String? warning;
    final ocrPageConfidence = <int, double?>{};
    final ocrPages = <int, OcrRecognitionResult>{};
    if (runOcr) {
      final scannedPages = <int>[];
      try {
        final semanticDocument = pdfdoc.PdfDocument.open(bytes);
        final semanticPageCount = semanticDocument.pageCount;
        final commonPageCount = pageCount < semanticPageCount
            ? pageCount
            : semanticPageCount;
        for (var pageIndex = 0; pageIndex < commonPageCount; pageIndex++) {
          ocrCancelToken?.throwIfCancelled();
          try {
            if (pdfPageLooksScanned(semanticDocument, pageIndex)) {
              scannedPages.add(pageIndex);
            }
          } catch (_) {
            // One malformed page must not prevent conversion of other pages.
          }
        }
      } catch (_) {
        // Keep the established DOCX/Writer extraction path if the secondary
        // page classifier cannot parse a PDF accepted by docx_creator.
      }

      ocrCancelToken?.throwIfCancelled();
      if (ocrPageIndices != null) {
        final selected = ocrPageIndices.toSet();
        scannedPages.removeWhere((index) => !selected.contains(index));
      }
      if (scannedPages.isNotEmpty) {
        final recognizedPages = await recognizePdfPagesWithConfidence(
          bytes,
          pageCount: pageCount,
          pageIndices: scannedPages,
          dpi: 150,
          language: ocrLanguage,
          cancelToken: ocrCancelToken,
          onProgress: onOcrProgress,
        );
        final successfulPages = <int, OcrRecognitionResult>{};
        for (final pageIndex in scannedPages.take(maxScanPdfOcrPages)) {
          final recognized = recognizedPages[pageIndex];
          if (recognized.text.trim().isEmpty) continue;
          successfulPages[pageIndex] = recognized;
          ocrPageConfidence[pageIndex] = recognized.confidence;
        }
        if (successfulPages.isNotEmpty) {
          ocrPages.addAll(successfulPages);
          delta = appendOcrPagesToDelta(delta, successfulPages);
          ocrUsed = true;
          if (includeDocx) {
            try {
              docxBytes = await appendOcrPagesToDocx(
                docxBytes,
                successfulPages,
              );
            } catch (error) {
              warning = 'OCR Writer-এ যোগ হয়েছে, কিন্তু DOCX-এ যোগ করা যায়নি: $error';
            }
          }
        }
        final failedCount = scannedPages.take(maxScanPdfOcrPages).length -
            successfulPages.length;
        final omittedCount = scannedPages.length > maxScanPdfOcrPages
            ? scannedPages.length - maxScanPdfOcrPages
            : 0;
        if (failedCount > 0 || omittedCount > 0) {
          warning = 'OCR ${successfulPages.length}/${scannedPages.length} '
              'স্ক্যান পৃষ্ঠা শনাক্ত করেছে; বাকি পৃষ্ঠাগুলোতে ফল পাওয়া যায়নি'
              '${omittedCount > 0 ? ' (প্রতি রানে সর্বোচ্চ $maxScanPdfOcrPages পৃষ্ঠা)' : ''}.';
        }
      } else if (ocrPageIndices == null &&
          text.isEmpty && banglaText.isEmpty && images.isNotEmpty) {
        // Fallback for PDFs whose parser does not expose a page-sized scan
        // image (for example, a page built from many small image XObjects).
        try {
          final recognized = await _ocrImages(
            images,
            language: ocrLanguage,
            cancelToken: ocrCancelToken,
            onProgress: onOcrProgress,
          );
          if (recognized.trim().isNotEmpty) {
            final appendix = <int, OcrRecognitionResult>{
              -1: OcrRecognitionResult(text: recognized.trim()),
            };
            ocrPages.addAll(appendix);
            delta = appendOcrPagesToDelta(delta, appendix);
            ocrUsed = true;
            if (includeDocx) {
              try {
                docxBytes = await appendOcrPagesToDocx(docxBytes, appendix);
              } catch (error) {
                warning = 'OCR Writer-এ যোগ হয়েছে, কিন্তু DOCX-এ যোগ করা যায়নি: $error';
              }
            }
          } else {
            warning = 'OCR কোনো লেখা শনাক্ত করতে পারেনি।';
          }
        } catch (error) {
          if (error is PdfOcrCancelledException) rethrow;
          warning = 'OCR সম্পন্ন হয়নি: $error';
        }
      } else if (text.isEmpty && banglaText.isEmpty) {
        warning = 'স্ক্যান পৃষ্ঠা শনাক্ত হয়নি; OCR করার মতো পৃষ্ঠা-ছবি পাওয়া যায়নি।';
      }
    }
    if (_isEmpty(delta) && text.isNotEmpty) delta = plainTextToDelta(text);
    if (_isEmpty(delta) && !allowEmptyText) {
      throw const FormatException('PDF থেকে সম্পাদনাযোগ্য লেখা পাওয়া যায়নি।');
    }
    final title = sourceName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false), '',
    );
    return PdfConversionResult(
      title: title.isEmpty ? 'Converted PDF' : title,
      pageCount: pageCount,
      imageCount: images.length,
      writerDelta: delta,
      docxBytes: docxBytes,
      ocrUsed: ocrUsed,
      ocrWarning: warning,
      ocrPageConfidence: Map.unmodifiable(ocrPageConfidence),
      baseDocxBytes: baseDocxBytes,
      baseWriterDelta: baseWriterDelta,
      ocrPages: Map.unmodifiable(ocrPages),
    );
  }

  /// Adds OCR text after the preserved PDF content. Existing formatted text,
  /// tables and image embeds are not replaced by the OCR appendix.
  static List<Map<String, dynamic>> appendOcrPagesToDelta(
    List<Map<String, dynamic>> original,
    Map<int, OcrRecognitionResult> pages,
  ) {
    if (pages.values.every((page) => page.text.trim().isEmpty)) {
      return original
          .map((operation) => Map<String, dynamic>.from(operation))
          .toList(growable: false);
    }
    final ordered = pages.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final appendix = StringBuffer('\n\nOCR — scanned PDF pages\n');
    for (final entry in ordered) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      appendix
        ..write(entry.key < 0 ? '\nEmbedded images\n' : '\nPage ${entry.key + 1}\n')
        ..write(text)
        ..write('\n');
    }
    if (appendix.toString().trim().isEmpty) return original;
    return <Map<String, dynamic>>[
      ...original.map((operation) => Map<String, dynamic>.from(operation)),
      <String, dynamic>{'insert': appendix.toString()},
    ];
  }

  static Future<PdfConversionResult> applyOcrCorrections(
    PdfConversionResult current,
    Map<int, String> correctedText,
  ) async {
    final correctedPages = <int, OcrRecognitionResult>{};
    for (final entry in current.ocrPages.entries) {
      final text = correctedText[entry.key] ?? entry.value.text;
      correctedPages[entry.key] = OcrRecognitionResult(
        text: text.trim(),
        confidence: entry.value.confidence,
      );
    }
    final nonEmpty = correctedPages.entries
        .where((entry) => entry.value.text.isNotEmpty)
        .toList(growable: false);
    final corrected = Map<int, OcrRecognitionResult>.fromEntries(nonEmpty);
    final delta = appendOcrPagesToDelta(current.baseWriterDelta, corrected);
    var docx = current.baseDocxBytes;
    String? warning;
    if (nonEmpty.isNotEmpty && isValidDocxBytes(docx)) {
      try {
        docx = await appendOcrPagesToDocx(docx, corrected);
      } catch (error) {
        warning = 'OCR সংশোধন Writer-এ রাখা হয়েছে, DOCX আপডেট হয়নি: $error';
      }
    }
    return current.copyWith(
      writerDelta: delta,
      docxBytes: docx,
      ocrPages: Map.unmodifiable(correctedPages),
      ocrWarning: warning,
    );
  }

  /// Appends OCR as structured paragraphs to the existing DOCX AST. This
  /// preserves the original conversion's tables, images, styles and sections.
  static Future<Uint8List> appendOcrPagesToDocx(
    Uint8List originalBytes,
    Map<int, OcrRecognitionResult> pages,
  ) async {
    if (!isValidDocxBytes(originalBytes)) {
      throw const FormatException('Cannot append OCR to an invalid DOCX archive.');
    }
    final original = await dc.DocxReader.loadFromBytes(originalBytes);
    final elements = List<dc.DocxNode>.from(original.elements);
    elements.add(dc.DocxParagraph.heading2('OCR text extracted from PDF'));
    final ordered = pages.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in ordered) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      elements.add(dc.DocxParagraph.heading3(
        entry.key < 0 ? 'Embedded images' : 'Page ${entry.key + 1}',
      ));
      for (final line in text.split('\n')) {
        elements.add(dc.DocxParagraph.text(line));
      }
    }
    final edited = dc.DocxBuiltDocument(
      elements: elements,
      section: original.section,
      stylesXml: original.stylesXml,
      numberingXml: original.numberingXml,
    );
    final output = await dc.DocxExporter().exportToBytes(edited);
    if (!isValidDocxBytes(output)) {
      throw StateError('OCR DOCX update did not produce a valid DOCX archive.');
    }
    return output;
  }

  /// Builds an editable DOCX from OCR text, retaining paragraph breaks.
  /// This is used when the source PDF contains only page images.
  static Future<Uint8List> buildDocxFromPlainText(String text) async {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = normalized.split('\n');
    final html = paragraphs
        .map((paragraph) => '<p>${_escapeHtml(paragraph)}</p>')
        .join();
    final nodes = await dc.DocxParser.fromHtml(html);
    final document = dc.DocxBuiltDocument(elements: nodes);
    final Uint8List bytes =
        await dc.DocxExporter().exportToBytes(document);
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw StateError('OCR DOCX export did not produce a valid DOCX file.');
    }
    return bytes;
  }

  static String _escapeHtml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  /// Parses user-selected 1-based page numbers/ranges such as "1-3,5".
  /// Empty input selects all pages. Invalid, reversed or out-of-range values
  /// are rejected instead of silently selecting a different page.
  static List<int>? parseOcrPageSelection(String input, int pageCount) {
    validatePageCount(pageCount);
    final value = input.trim();
    if (value.isEmpty) return null;
    final selected = <int>{};
    for (final token in value.split(',')) {
      final part = token.trim();
      if (part.isEmpty) {
        throw const FormatException('পৃষ্ঠা নির্বাচন সঠিক নয়।');
      }
      final match = RegExp(r'^(\d+)(?:\s*-\s*(\d+))?$').firstMatch(part);
      if (match == null) {
        throw const FormatException('পৃষ্ঠা লিখুন: 1-3,5');
      }
      final first = int.parse(match.group(1)!);
      final last = int.parse(match.group(2) ?? match.group(1)!);
      if (first < 1 || last < first || last > pageCount) {
        throw FormatException('পৃষ্ঠা নম্বর 1 থেকে $pageCount-এর মধ্যে হতে হবে।');
      }
      for (var page = first; page <= last; page++) {
        selected.add(page - 1);
        if (selected.length > maxScanPdfOcrPages) {
          throw FormatException('একবারে সর্বোচ্চ $maxScanPdfOcrPages পৃষ্ঠা OCR করা যাবে।');
        }
      }
    }
    return selected.toList()..sort();
  }

  static bool isSupportedImageName(String name) =>
      RegExp(r'\.(png|jpe?g|webp|bmp|tif?f)$', caseSensitive: false)
          .hasMatch(name);

  /// Validates image container bytes independently of the file extension.
  static bool hasValidImageSignature(Uint8List bytes, String sourceName) {
    if (bytes.isEmpty) return false;
    switch (sourceName.split('.').last.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return bytes.length >= 3 && bytes[0] == 0xFF &&
            bytes[1] == 0xD8 && bytes[2] == 0xFF;
      case 'png':
        return bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 &&
            bytes[2] == 0x4E && bytes[3] == 0x47 && bytes[4] == 0x0D &&
            bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A;
      case 'webp':
        return bytes.length >= 12 &&
            String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
            String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
      case 'bmp':
        return bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D;
      case 'tif':
      case 'tiff':
        return bytes.length >= 4 &&
            ((bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0) ||
             (bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0 && bytes[3] == 0x2A));
      default:
        return false;
    }
  }

  static Future<PdfConversionResult> convertImage(
    Uint8List imageBytes, {
    required String sourceName,
  }) async {
    if (imageBytes.isEmpty || imageBytes.length > maxImageBytes ||
        !isSupportedImageName(sourceName) ||
        !hasValidImageSignature(imageBytes, sourceName)) {
      throw const FormatException(
        'সমর্থিত ছবি নির্বাচন করুন: JPG, JPEG, PNG, WEBP, BMP বা TIFF।',
      );
    }
    final recognized = await recognizeImageWithConfidence(
      imageBytes,
      sourceName: sourceName,
    );
    final fontData = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final font = pw.Font.ttf(fontData);
    final intermediatePdf = pw.Document();
    intermediatePdf.addPage(
      pw.MultiPage(
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => [
          pw.Text(recognized.text.trim(), style: pw.TextStyle(font: font, fontSize: 11)),
        ],
      ),
    );
    final pdfBytes = Uint8List.fromList(await intermediatePdf.save());
    final title = sourceName.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final converted = await convert(
      pdfBytes,
      sourceName: '${title.isEmpty ? 'Image Document' : title}.pdf',
      runOcr: false,
    );
    final imageOcr = <int, OcrRecognitionResult>{
      -1: recognized,
    };
    final baseDocx = await buildDocxFromPlainText('');
    return PdfConversionResult(
      title: title.isEmpty ? 'Image Document' : title,
      pageCount: converted.pageCount,
      imageCount: 1,
      writerDelta: plainTextToDelta(recognized.text.trim()),
      docxBytes: converted.docxBytes,
      ocrUsed: true,
      ocrPageConfidence: <int, double?>{-1: recognized.confidence},
      baseDocxBytes: baseDocx,
      baseWriterDelta: plainTextToDelta(''),
      ocrPages: Map.unmodifiable(imageOcr),
    );
  }

  /// Returns the arithmetic mean of Tesseract's per-word hOCR confidence
  /// values (x_wconf, 0–100). Returns null when the engine supplied none.
  static double? confidenceFromHocr(String hocr) {
    final scores = RegExp(r'x_wconf\s+(\d+)')
        .allMatches(hocr)
        .map((match) => double.tryParse(match.group(1) ?? ''))
        .whereType<double>()
        .where((score) => score >= 0 && score <= 100)
        .toList(growable: false);
    if (scores.isEmpty) return null;
    return scores.reduce((a, b) => a + b) / scores.length;
  }

  static Future<String> recognizeImageBytes(
    Uint8List imageBytes, {
    required String sourceName,
    String language = 'ben+eng',
  }) async =>
      (await recognizeImageWithConfidence(
        imageBytes,
        sourceName: sourceName,
        language: language,
      )).text;

  static Future<OcrRecognitionResult> recognizeImageWithConfidence(
    Uint8List imageBytes, {
    required String sourceName,
    String language = 'ben+eng',
  }) async {
    if (imageBytes.isEmpty ||
        !isSupportedImageName(sourceName) ||
        !hasValidImageSignature(imageBytes, sourceName)) {
      throw const FormatException(
        'ছবির ফাইলের ধরন ও প্রকৃত ডেটা মিলছে না অথবা ছবি বৈধ নয়।',
      );
    }
    if (imageBytes.length > maxImageBytes) {
      throw const FormatException('ছবির সর্বোচ্চ সাইজ ৩০ MB।');
    }

    if (Platform.isWindows || Platform.isMacOS || Platform.isIOS || Platform.isLinux) {
      try {
        final tessDataPath = await _initializeSandboxTesseract();
      final image = PixImage.fromBytes(imageBytes);
      flusseract.Tesseract? engine;
      try {
        engine = flusseract.Tesseract(
          languages: language.split('+').where((part) => part.isNotEmpty).toList(),
          tessDataPath: tessDataPath,
        );
        final text = (await engine.utf8Text(image)).trim();
        if (text.isEmpty) {
          throw const FormatException(
            'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
          );
        }
        double? confidence;
        try {
          final hocr = await engine.hocrText(image);
          confidence = confidenceFromHocr(hocr);
        } catch (_) {
          // Text remains usable; confidence is omitted if hOCR is unavailable.
        }
        return OcrRecognitionResult(text: text, confidence: confidence);
      } finally {
        engine?.dispose();
        image.dispose();
      }
      } catch (_) {
        if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) rethrow;
        // iOS retains its existing OCR engine as a fallback if native FFI
        // initialization fails. Android intentionally uses its existing OCR
        // engine so the app can continue supporting minSdk 24.
      }
    }

    final temp = await getTemporaryDirectory();
    final extension = sourceName.split('.').last.toLowerCase();
    final imageFile = File(
      '${temp.path}/offynex_image_ocr_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    try {
      await imageFile.writeAsBytes(imageBytes, flush: true);
      final recognized = await TesseractOcr.extractText(
        imageFile.path,
        config: OCRConfig(
          language: language,
          engine: OCREngine.tesseract,
          options: const {'preserve_interword_spaces': '1'},
        ),
      );
      if (recognized.trim().isEmpty) {
        throw const FormatException(
          'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
        );
      }
      return OcrRecognitionResult(text: recognized.trim());
    } finally {
      if (await imageFile.exists()) await imageFile.delete();
    }
  }

  static Future<String>? _sandboxTesseractInitialization;

  /// Copies bundled Bengali and English models into the app-owned documents
  /// container. Tesseract is loaded through in-process FFI; no shell process,
  /// external executable or App Sandbox exception is required.
  static Future<String> _initializeSandboxTesseract() =>
      _sandboxTesseractInitialization ??= _copySandboxTessData();

  static Future<String> _copySandboxTessData() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/OFFYNEXBD/tessdata');
    await directory.create(recursive: true);
    for (final language in const ['ben', 'eng']) {
      final asset = await rootBundle.load('assets/tessdata/$language.traineddata');
      final target = File('${directory.path}/$language.traineddata');
      final expectedLength = asset.lengthInBytes;
      final needsCopy = !await target.exists() ||
          await target.length() != expectedLength;
      if (!needsCopy) continue;
      final pending = File('${target.path}.pending');
      try {
        await pending.writeAsBytes(
          asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
          flush: true,
        );
        if (await pending.length() != expectedLength) {
          throw const FileSystemException('Tesseract language data copy was incomplete.');
        }
        if (await target.exists()) await target.delete();
        await pending.rename(target.path);
      } catch (_) {
        if (await pending.exists()) await pending.delete();
        rethrow;
      }
    }
    return directory.path;
  }

  /// Detects the actual image container before passing embedded PDF images
  /// to OCR. PDF parsers may return JPEG, PNG, WEBP, BMP or TIFF bytes.
  static String? _imageExtensionFromSignature(Uint8List bytes) {
    for (final extension in const ['jpg', 'png', 'webp', 'bmp', 'tif', 'tiff']) {
      if (hasValidImageSignature(bytes, 'image.$extension')) return extension;
    }
    return null;
  }

  static bool _isEmpty(List<Map<String, dynamic>> delta) =>
      delta.every((op) =>
          op['insert'] is String && (op['insert'] as String).trim().isEmpty);

  static Future<String> _ocrImages(
    List<dynamic> images, {
    String language = 'ben+eng',
    PdfOcrCancellationToken? cancelToken,
    void Function(int completed, int total)? onProgress,
  }) async {
    final results = <String>[];
    for (var i = 0; i < images.length; i++) {
      cancelToken?.throwIfCancelled();
      final bytes = Uint8List.fromList(List<int>.from(images[i].bytes as List));
      if (bytes.isNotEmpty && bytes.length <= maxImageBytes) {
        final extension = _imageExtensionFromSignature(bytes);
        if (extension != null) {
          try {
            final text = await recognizeImageBytes(
              bytes,
              sourceName: 'embedded_pdf_image_$i.$extension',
              language: language,
            );
            cancelToken?.throwIfCancelled();
            if (text.trim().isNotEmpty) results.add(text.trim());
          } catch (error) {
            if (error is PdfOcrCancelledException) rethrow;
            // One unsupported or unreadable embedded image must not block others.
          }
        }
      }
      onProgress?.call(i + 1, images.length);
    }
    return results.join('\n\n');
  }

  static Future<List<Map<String, dynamic>>> _toWriterDelta(
    dynamic elements,
  ) async {
    final delta = <Map<String, dynamic>>[];
    void addText(String value, [Map<String, dynamic>? attrs]) {
      if (value.isEmpty) return;
      delta.add(<String, dynamic>{
        'insert': value,
        if (attrs != null && attrs.isNotEmpty) 'attributes': attrs,
      });
    }
    String paragraph(dynamic paragraph) {
      final buffer = StringBuffer();
      for (final dynamic child in (paragraph.children as Iterable?) ?? const []) {
        if (!child.runtimeType.toString().contains('DocxText')) continue;
        final value = child.content?.toString() ?? '';
        final attrs = <String, dynamic>{};
        try {
          if (child.fontWeight?.toString().toLowerCase().contains('bold') == true) attrs['bold'] = true;
          if (child.fontStyle?.toString().toLowerCase().contains('italic') == true) attrs['italic'] = true;
          if (child.decoration?.toString().toLowerCase().contains('underline') == true) attrs['underline'] = true;
          if (child.fontSize is num && child.fontSize > 0) attrs['size'] = child.fontSize.toString();
          final color = child.color?.hex?.toString();
          if (color != null && color.isNotEmpty) attrs['color'] = color.startsWith('#') ? color : '#$color';
        } catch (_) {}
        addText(value, attrs);
        buffer.write(value);
      }
      return buffer.toString();
    }
    for (final dynamic element in (elements as Iterable?) ?? const []) {
      final type = element.runtimeType.toString();
      if (type.contains('DocxParagraph')) {
        paragraph(element);
        addText('\n');
      } else if (type.contains('DocxImage')) {
        final imageBytes = Uint8List.fromList(List<int>.from(element.bytes as List));
        final extension = _imageExtensionFromSignature(imageBytes);
        if (imageBytes.isNotEmpty &&
            imageBytes.length <= maxWriterImageBytes &&
            (extension == 'png' ||
                extension == 'jpg' ||
                extension == 'jpeg')) {
          final support = await getApplicationSupportDirectory();
          final imageDir = Directory('${support.path}/offynexbd_images');
          await imageDir.create(recursive: true);
          final path = '${imageDir.path}/offynex_pdf_${DateTime.now().microsecondsSinceEpoch}.$extension';
          await File(path).writeAsBytes(imageBytes, flush: true);
          delta.add(<String, dynamic>{'insert': <String, dynamic>{'image': path}});
          addText('\n');
        }
      } else if (type.contains('DocxTable')) {
        final rows = <List<String>>[];
        for (final dynamic row in (element.rows as Iterable?) ?? const []) {
          final cells = <String>[];
          for (final dynamic cell in (row.cells as Iterable?) ?? const []) {
            final cellBuffer = StringBuffer();
            for (final dynamic node in (cell.children as Iterable?) ?? const []) {
              if (node.runtimeType.toString().contains('DocxParagraph')) {
                cellBuffer.write(paragraph(node));
              } else if (node.runtimeType.toString().contains('DocxText')) {
                cellBuffer.write(node.content?.toString() ?? '');
              }
            }
            cells.add(cellBuffer.toString().trim());
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) {
          final data = <String, dynamic>{
            'rows': rows, 'headerRow': true, 'version': 1,
            'borderColor': 0xFF333333, 'backgroundColor': 0xFFFFFFFF,
          };
          delta.add(<String, dynamic>{
            'insert': <String, dynamic>{WriterTableBlockEmbed.embedType: jsonEncode(data)},
          });
          addText('\n');
        }
      }
    }
    if (delta.isNotEmpty &&
        (delta.last['insert'] is! String ||
            !(delta.last['insert'] as String).endsWith('\n'))) {
      addText('\n');
    }
    return delta;
  }
}
).firstMatch(part);
      if (match == null) {
        throw const FormatException('পৃষ্ঠা লিখুন: 1-3,5');
      }
      final first = int.parse(match.group(1)!);
      final last = int.parse(match.group(2) ?? match.group(1)!);
      if (first < 1 || last < first || last > pageCount) {
        throw FormatException('পৃষ্ঠা নম্বর 1 থেকে $pageCount-এর মধ্যে হতে হবে।');
      }
      for (var page = first; page <= last; page++) {
        selected.add(page - 1);
        if (selected.length > maxScanPdfOcrPages) {
          throw FormatException('একবারে সর্বোচ্চ $maxScanPdfOcrPages পৃষ্ঠা OCR করা যাবে।');
        }
      }
    }
    return selected.toList()..sort();
  }

  static bool isSupportedImageName(String name) =>
      RegExp(r'\.(png|jpe?g|webp|bmp|tif?f)$', caseSensitive: false)
          .hasMatch(name);

  /// Validates image container bytes independently of the file extension.
  static bool hasValidImageSignature(Uint8List bytes, String sourceName) {
    if (bytes.isEmpty) return false;
    switch (sourceName.split('.').last.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return bytes.length >= 3 && bytes[0] == 0xFF &&
            bytes[1] == 0xD8 && bytes[2] == 0xFF;
      case 'png':
        return bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 &&
            bytes[2] == 0x4E && bytes[3] == 0x47 && bytes[4] == 0x0D &&
            bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A;
      case 'webp':
        return bytes.length >= 12 &&
            String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
            String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
      case 'bmp':
        return bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D;
      case 'tif':
      case 'tiff':
        return bytes.length >= 4 &&
            ((bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0) ||
             (bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0 && bytes[3] == 0x2A));
      default:
        return false;
    }
  }

  static Future<PdfConversionResult> convertImage(
    Uint8List imageBytes, {
    required String sourceName,
  }) async {
    if (imageBytes.isEmpty || imageBytes.length > maxImageBytes ||
        !isSupportedImageName(sourceName) ||
        !hasValidImageSignature(imageBytes, sourceName)) {
      throw const FormatException(
        'সমর্থিত ছবি নির্বাচন করুন: JPG, JPEG, PNG, WEBP, BMP বা TIFF।',
      );
    }
    final recognized = await recognizeImageBytes(
      imageBytes,
      sourceName: sourceName,
    );
    final fontData = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final font = pw.Font.ttf(fontData);
    final intermediatePdf = pw.Document();
    intermediatePdf.addPage(
      pw.MultiPage(
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => [
          pw.Text(recognized.trim(), style: pw.TextStyle(font: font, fontSize: 11)),
        ],
      ),
    );
    final pdfBytes = Uint8List.fromList(await intermediatePdf.save());
    final title = sourceName.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final converted = await convert(
      pdfBytes,
      sourceName: '${title.isEmpty ? 'Image Document' : title}.pdf',
      runOcr: false,
    );
    return PdfConversionResult(
      title: title.isEmpty ? 'Image Document' : title,
      pageCount: converted.pageCount,
      imageCount: 1,
      writerDelta: plainTextToDelta(recognized.trim()),
      docxBytes: converted.docxBytes,
      ocrUsed: true,
    );
  }

  /// Returns the arithmetic mean of Tesseract's per-word hOCR confidence
  /// values (x_wconf, 0–100). Returns null when the engine supplied none.
  static double? confidenceFromHocr(String hocr) {
    final scores = RegExp(r'x_wconf\s+(\d+)')
        .allMatches(hocr)
        .map((match) => double.tryParse(match.group(1) ?? ''))
        .whereType<double>()
        .where((score) => score >= 0 && score <= 100)
        .toList(growable: false);
    if (scores.isEmpty) return null;
    return scores.reduce((a, b) => a + b) / scores.length;
  }

  static Future<String> recognizeImageBytes(
    Uint8List imageBytes, {
    required String sourceName,
    String language = 'ben+eng',
  }) async =>
      (await recognizeImageWithConfidence(
        imageBytes,
        sourceName: sourceName,
        language: language,
      )).text;

  static Future<OcrRecognitionResult> recognizeImageWithConfidence(
    Uint8List imageBytes, {
    required String sourceName,
    String language = 'ben+eng',
  }) async {
    if (imageBytes.isEmpty ||
        !isSupportedImageName(sourceName) ||
        !hasValidImageSignature(imageBytes, sourceName)) {
      throw const FormatException(
        'ছবির ফাইলের ধরন ও প্রকৃত ডেটা মিলছে না অথবা ছবি বৈধ নয়।',
      );
    }
    if (imageBytes.length > maxImageBytes) {
      throw const FormatException('ছবির সর্বোচ্চ সাইজ ৩০ MB।');
    }

    if (Platform.isWindows || Platform.isMacOS || Platform.isIOS || Platform.isLinux) {
      try {
        final tessDataPath = await _initializeSandboxTesseract();
      final image = PixImage.fromBytes(imageBytes);
      flusseract.Tesseract? engine;
      try {
        engine = flusseract.Tesseract(
          languages: language.split('+').where((part) => part.isNotEmpty).toList(),
          tessDataPath: tessDataPath,
        );
        final text = (await engine.utf8Text(image)).trim();
        if (text.isEmpty) {
          throw const FormatException(
            'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
          );
        }
        double? confidence;
        try {
          final hocr = await engine.hocrText(image);
          confidence = confidenceFromHocr(hocr);
        } catch (_) {
          // Text remains usable; confidence is omitted if hOCR is unavailable.
        }
        return OcrRecognitionResult(text: text, confidence: confidence);
      } finally {
        engine?.dispose();
        image.dispose();
      }
      } catch (_) {
        if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) rethrow;
        // iOS retains its existing OCR engine as a fallback if native FFI
        // initialization fails. Android intentionally uses its existing OCR
        // engine so the app can continue supporting minSdk 24.
      }
    }

    final temp = await getTemporaryDirectory();
    final extension = sourceName.split('.').last.toLowerCase();
    final imageFile = File(
      '${temp.path}/offynex_image_ocr_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    try {
      await imageFile.writeAsBytes(imageBytes, flush: true);
      final recognized = await TesseractOcr.extractText(
        imageFile.path,
        config: OCRConfig(
          language: language,
          engine: OCREngine.tesseract,
          options: const {'preserve_interword_spaces': '1'},
        ),
      );
      if (recognized.trim().isEmpty) {
        throw const FormatException(
          'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
        );
      }
      return OcrRecognitionResult(text: recognized.trim());
    } finally {
      if (await imageFile.exists()) await imageFile.delete();
    }
  }

  static Future<String>? _sandboxTesseractInitialization;

  /// Copies bundled Bengali and English models into the app-owned documents
  /// container. Tesseract is loaded through in-process FFI; no shell process,
  /// external executable or App Sandbox exception is required.
  static Future<String> _initializeSandboxTesseract() =>
      _sandboxTesseractInitialization ??= _copySandboxTessData();

  static Future<String> _copySandboxTessData() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/OFFYNEXBD/tessdata');
    await directory.create(recursive: true);
    for (final language in const ['ben', 'eng']) {
      final asset = await rootBundle.load('assets/tessdata/$language.traineddata');
      final target = File('${directory.path}/$language.traineddata');
      final expectedLength = asset.lengthInBytes;
      final needsCopy = !await target.exists() ||
          await target.length() != expectedLength;
      if (!needsCopy) continue;
      final pending = File('${target.path}.pending');
      try {
        await pending.writeAsBytes(
          asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
          flush: true,
        );
        if (await pending.length() != expectedLength) {
          throw const FileSystemException('Tesseract language data copy was incomplete.');
        }
        if (await target.exists()) await target.delete();
        await pending.rename(target.path);
      } catch (_) {
        if (await pending.exists()) await pending.delete();
        rethrow;
      }
    }
    return directory.path;
  }

  /// Detects the actual image container before passing embedded PDF images
  /// to OCR. PDF parsers may return JPEG, PNG, WEBP, BMP or TIFF bytes.
  static String? _imageExtensionFromSignature(Uint8List bytes) {
    for (final extension in const ['jpg', 'png', 'webp', 'bmp', 'tif', 'tiff']) {
      if (hasValidImageSignature(bytes, 'image.$extension')) return extension;
    }
    return null;
  }

  static bool _isEmpty(List<Map<String, dynamic>> delta) =>
      delta.every((op) =>
          op['insert'] is String && (op['insert'] as String).trim().isEmpty);

  static Future<String> _ocrImages(
    List<dynamic> images, {
    String language = 'ben+eng',
    PdfOcrCancellationToken? cancelToken,
    void Function(int completed, int total)? onProgress,
  }) async {
    final results = <String>[];
    for (var i = 0; i < images.length; i++) {
      cancelToken?.throwIfCancelled();
      final bytes = Uint8List.fromList(List<int>.from(images[i].bytes as List));
      if (bytes.isNotEmpty && bytes.length <= maxImageBytes) {
        final extension = _imageExtensionFromSignature(bytes);
        if (extension != null) {
          try {
            final text = await recognizeImageBytes(
              bytes,
              sourceName: 'embedded_pdf_image_$i.$extension',
              language: language,
            );
            if (text.trim().isNotEmpty) results.add(text.trim());
          } catch (error) {
            if (error is PdfOcrCancelledException) rethrow;
            // One unsupported or unreadable embedded image must not block others.
          }
        }
      }
      onProgress?.call(i + 1, images.length);
    }
    return results.join('\n\n');
  }

  static Future<List<Map<String, dynamic>>> _toWriterDelta(
    dynamic elements,
  ) async {
    final delta = <Map<String, dynamic>>[];
    void addText(String value, [Map<String, dynamic>? attrs]) {
      if (value.isEmpty) return;
      delta.add(<String, dynamic>{
        'insert': value,
        if (attrs != null && attrs.isNotEmpty) 'attributes': attrs,
      });
    }
    String paragraph(dynamic paragraph) {
      final buffer = StringBuffer();
      for (final dynamic child in (paragraph.children as Iterable?) ?? const []) {
        if (!child.runtimeType.toString().contains('DocxText')) continue;
        final value = child.content?.toString() ?? '';
        final attrs = <String, dynamic>{};
        try {
          if (child.fontWeight?.toString().toLowerCase().contains('bold') == true) attrs['bold'] = true;
          if (child.fontStyle?.toString().toLowerCase().contains('italic') == true) attrs['italic'] = true;
          if (child.decoration?.toString().toLowerCase().contains('underline') == true) attrs['underline'] = true;
          if (child.fontSize is num && child.fontSize > 0) attrs['size'] = child.fontSize.toString();
          final color = child.color?.hex?.toString();
          if (color != null && color.isNotEmpty) attrs['color'] = color.startsWith('#') ? color : '#$color';
        } catch (_) {}
        addText(value, attrs);
        buffer.write(value);
      }
      return buffer.toString();
    }
    for (final dynamic element in (elements as Iterable?) ?? const []) {
      final type = element.runtimeType.toString();
      if (type.contains('DocxParagraph')) {
        paragraph(element);
        addText('\n');
      } else if (type.contains('DocxImage')) {
        final imageBytes = Uint8List.fromList(List<int>.from(element.bytes as List));
        final extension = _imageExtensionFromSignature(imageBytes);
        if (imageBytes.isNotEmpty &&
            imageBytes.length <= maxWriterImageBytes &&
            (extension == 'png' ||
                extension == 'jpg' ||
                extension == 'jpeg')) {
          final support = await getApplicationSupportDirectory();
          final imageDir = Directory('${support.path}/offynexbd_images');
          await imageDir.create(recursive: true);
          final path = '${imageDir.path}/offynex_pdf_${DateTime.now().microsecondsSinceEpoch}.$extension';
          await File(path).writeAsBytes(imageBytes, flush: true);
          delta.add(<String, dynamic>{'insert': <String, dynamic>{'image': path}});
          addText('\n');
        }
      } else if (type.contains('DocxTable')) {
        final rows = <List<String>>[];
        for (final dynamic row in (element.rows as Iterable?) ?? const []) {
          final cells = <String>[];
          for (final dynamic cell in (row.cells as Iterable?) ?? const []) {
            final cellBuffer = StringBuffer();
            for (final dynamic node in (cell.children as Iterable?) ?? const []) {
              if (node.runtimeType.toString().contains('DocxParagraph')) {
                cellBuffer.write(paragraph(node));
              } else if (node.runtimeType.toString().contains('DocxText')) {
                cellBuffer.write(node.content?.toString() ?? '');
              }
            }
            cells.add(cellBuffer.toString().trim());
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) {
          final data = <String, dynamic>{
            'rows': rows, 'headerRow': true, 'version': 1,
            'borderColor': 0xFF333333, 'backgroundColor': 0xFFFFFFFF,
          };
          delta.add(<String, dynamic>{
            'insert': <String, dynamic>{WriterTableBlockEmbed.embedType: jsonEncode(data)},
          });
          addText('\n');
        }
      }
    }
    if (delta.isNotEmpty &&
        (delta.last['insert'] is! String ||
            !(delta.last['insert'] as String).endsWith('\n'))) {
      addText('\n');
    }
    return delta;
  }
}
