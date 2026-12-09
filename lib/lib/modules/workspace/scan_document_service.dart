import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../pdf/pdf_to_document_service.dart';

class ScanCaptureResult {
  const ScanCaptureResult({
    required this.pdfBytes,
    required this.pdfPath,
    required this.fileName,
    required this.pageCount,
    required this.recognizedText,
    this.recognizedPages = const [],
    this.recognizedPageConfidence = const [],
  });

  final Uint8List pdfBytes;
  final String pdfPath;
  final String fileName;
  final int pageCount;
  final String recognizedText;
  final List<String> recognizedPages;
  final List<double?> recognizedPageConfidence;
}

/// Android's native ML Kit document scanner: auto capture, edge detection,
/// crop/perspective correction, rotation, filters and multi-page PDF output.
class ScanDocumentService {
  static const int maxPages = 50;
  static const int maxPdfBytes = 50 * 1024 * 1024;
  static const int maxOcrImageBytes = 30 * 1024 * 1024;

  static void validateCapturedPdf(Uint8List bytes, int pageCount) {
    if (pageCount < 1 || pageCount > maxPages) {
      throw FormatException('Scan page count must be between 1 and $maxPages.');
    }
    if (bytes.length > maxPdfBytes) {
      throw const FormatException('Scan output exceeds the 50 MB limit.');
    }
    PdfToDocumentService.validatePdfBytes(bytes);
  }

  /// A scan PDF may also be the source file linked from a Writer document.
  /// Keep the file while any Writer record still references it.
  static bool isPdfReferencedByWriterDocuments(
    String pdfPath,
    Iterable<Map<String, dynamic>> writerDocuments,
  ) {
    final normalizedPath = pdfPath.trim();
    if (normalizedPath.isEmpty) return false;
    return writerDocuments.any(
      (document) => _containsPathReference(document, normalizedPath),
    );
  }

  /// Writer records may store a scan PDF path in legacy metadata or inside a
  /// Quill Delta embed (for example, an image/file source). Walk the complete
  /// JSON-compatible record instead of checking only one metadata key.
  static bool _containsPathReference(Object? value, String targetPath) {
    if (value is String) {
      final candidate = value.trim();
      if (candidate == targetPath) return true;
      if (candidate.startsWith('file://')) {
        try {
          if (Uri.parse(candidate).toFilePath() == targetPath) return true;
        } catch (_) {
          // An invalid file URI is not a usable reference.
        }
      }
      return false;
    }
    if (value is Map) {
      return value.entries.any(
        (entry) =>
            _containsPathReference(entry.key, targetPath) ||
            _containsPathReference(entry.value, targetPath),
      );
    }
    if (value is Iterable) {
      return value.any(
        (item) => _containsPathReference(item, targetPath),
      );
    }
    return false;
  }

  /// Removes only a final PDF extension for a clean scan-library title.
  /// The original file name and path remain untouched for file operations.
  static String displayTitleFromPdfFileName(String fileName) {
    final trimmed = fileName.trim();
    return trimmed.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  static void validateImportedImages(
    List<({String name, Uint8List bytes})> images,
  ) {
    if (images.isEmpty || images.length > maxPages) {
      throw FormatException('Imported scan must contain 1 to $maxPages images.');
    }
    var totalBytes = 0;
    for (final image in images) {
      final extension = image.name.split('.').last.toLowerCase();
      if (extension != 'jpg' && extension != 'jpeg' && extension != 'png') {
        throw const FormatException('Imported scan supports JPEG and PNG images only.');
      }
      if (image.bytes.isEmpty || image.bytes.length > maxOcrImageBytes) {
        throw const FormatException('Each scan image must be between 1 byte and 30 MB.');
      }
      final validSignature = PdfToDocumentService.hasValidImageSignature(
        image.bytes,
        image.name,
      );
      if (!validSignature) {
        throw const FormatException('Imported image content does not match its JPEG or PNG extension.');
      }
      totalBytes += image.bytes.length;
      if (totalBytes > maxPdfBytes) {
        throw const FormatException('Combined scan images exceed 50 MB.');
      }
    }
  }

  /// Creates a multi-page scan PDF from imported images on platforms where
  /// the native ML Kit scanner is unavailable. JPEG/PNG originals are embedded
  /// in the PDF; OCR failures never discard the saved scan.
  static Future<ScanCaptureResult> captureImportedImages(
    List<({String name, Uint8List bytes})> images, {
    String ocrLanguage = 'ben+eng',
  }) async {
    validateImportedImages(images);

    final document = pw.Document();
    for (final image in images) {
      final memoryImage = pw.MemoryImage(image.bytes);
      document.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Center(
          child: pw.Image(memoryImage, fit: pw.BoxFit.contain),
        ),
      ));
    }
    final pdfBytes = Uint8List.fromList(await document.save());
    validateCapturedPdf(pdfBytes, images.length);

    final savedFile = await _savePdf(pdfBytes);
    final recognizedPages = <String>[];
    final recognizedPageConfidence = <double?>[];
    for (var index = 0; index < images.length; index++) {
      try {
        final result = await PdfToDocumentService.recognizeImageWithConfidence(
          images[index].bytes,
          sourceName: images[index].name,
          language: ocrLanguage,
        );
        recognizedPages.add(result.text.trim());
        recognizedPageConfidence.add(result.confidence);
      } catch (_) {
        // Keep page indexes stable even when OCR fails for an individual image.
        recognizedPages.add('');
        recognizedPageConfidence.add(null);
      }
    }

    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: savedFile.path,
      fileName: savedFile.uri.pathSegments.last,
      pageCount: images.length,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: List.unmodifiable(recognizedPages),
      recognizedPageConfidence: List.unmodifiable(recognizedPageConfidence),
    );
  }

  static String recognizedTextFromDelta(Iterable<Map<String, dynamic>> delta) =>
      delta
          .map((operation) => operation['insert'])
          .whereType<String>()
          .join()
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .trim();

  /// Imports an existing PDF as a first-class scan record without rasterizing
  /// or rewriting its source pages. OCR is best-effort; the original PDF is
  /// saved even when no selectable text can be extracted.
  static Future<ScanCaptureResult> captureImportedPdf(
    Uint8List bytes, {
    required String sourceName,
    String ocrLanguage = 'ben+eng',
  }) async {
    PdfToDocumentService.validatePdfBytes(bytes);
    final conversion = await PdfToDocumentService.convert(
      bytes,
      sourceName: sourceName,
      // Page-aligned OCR below is the single OCR pass for scan imports.
      // Avoid a second full-document OCR pass that duplicates CPU and I/O.
      runOcr: false,
      includeDocx: false,
      ocrLanguage: ocrLanguage,
      allowEmptyText: true,
    );
    final pageOcrResults =
        await PdfToDocumentService.recognizePdfPagesWithConfidence(
      bytes,
      pageCount: conversion.pageCount,
      language: ocrLanguage,
    );
    final recognizedPages =
        pageOcrResults.map((result) => result.text).toList(growable: false);
    final recognizedPageConfidence =
        pageOcrResults.map((result) => result.confidence).toList(growable: false);
    final pageOcrText = combineRecognizedPages(recognizedPages);
    final extractedText = recognizedTextFromDelta(conversion.writerDelta);
    // Preserve selectable/Bangla-aware PDF text when present. Page-aligned
    // OCR remains available for mixed PDFs and manual page-level correction.
    final recognizedText = extractedText.isNotEmpty
        ? extractedText
        : pageOcrText;
    final savedFile = await _savePdf(bytes, preferredName: sourceName);
    return ScanCaptureResult(
      pdfBytes: bytes,
      pdfPath: savedFile.path,
      fileName: savedFile.uri.pathSegments.last,
      pageCount: conversion.pageCount,
      recognizedText: recognizedText,
      recognizedPages: recognizedPages,
      recognizedPageConfidence: recognizedPageConfidence,
    );
  }

  static Future<File> _savePdf(
    Uint8List bytes, {
    String? preferredName,
  }) async {
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final requested = preferredName?.trim() ?? '';
    final baseName = requested
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final safeName = baseName.isEmpty ? 'OFFYNEXBD_Scan' : baseName;
    final savedFile = File('${scansDirectory.path}/${safeName}_$stamp.pdf');
    final pendingFile = File('${savedFile.path}.pending');
    try {
      await pendingFile.writeAsBytes(bytes, flush: true);
      if (await pendingFile.length() != bytes.length) {
        throw const FileSystemException('Scan PDF could not be fully written.');
      }
      return await pendingFile.rename(savedFile.path);
    } catch (_) {
      if (await pendingFile.exists()) await pendingFile.delete();
      rethrow;
    }
  }

  static Future<ScanCaptureResult?> captureAndroid({
    String ocrLanguage = 'ben+eng',
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Native document scanning is currently available on Android only.',
      );
    }

    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg, DocumentFormat.pdf},
        mode: ScannerMode.full,
        pageLimit: maxPages,
        isGalleryImport: true,
      ),
    );

    late final DocumentScanningResult result;
    try {
      result = await scanner.scanDocument();
    } on PlatformException catch (error) {
      if (error.code.toLowerCase().contains('cancel') ||
          error.message?.toLowerCase().contains('operation cancelled') == true) {
        return null;
      }
      rethrow;
    } finally {
      await scanner.close();
    }

    final pdf = result.pdf;
    if (pdf == null || pdf.uri.trim().isEmpty) {
      throw const FormatException('স্ক্যান থেকে PDF তৈরি হয়নি।');
    }

    final sourcePdf = File(pdf.uri);
    if (!await sourcePdf.exists()) {
      throw const FileSystemException('স্ক্যান করা PDF ফাইল পাওয়া যায়নি।');
    }
    final pdfSize = await sourcePdf.length();
    if (pdfSize <= 0 || pdfSize > maxPdfBytes) {
      throw const FormatException('Scan PDF is empty or exceeds the 50 MB limit.');
    }
    final pdfBytes = await sourcePdf.readAsBytes();
    validateCapturedPdf(pdfBytes, pdf.pageCount);

    // Save the PDF before OCR so recognition failures cannot discard the scan.
    final savedFile = await _savePdf(pdfBytes);
    final fileName = savedFile.uri.pathSegments.last;

    final recognizedPages = <String>[];
    final imagePaths = result.images ?? const <String>[];
    for (var index = 0; index < imagePaths.length; index++) {
      try {
        final imageFile = File(imagePaths[index]);
        if (!await imageFile.exists()) {
          recognizedPages.add('');
          continue;
        }
        final imageSize = await imageFile.length();
        if (imageSize <= 0 || imageSize > maxOcrImageBytes) {
          recognizedPages.add('');
          continue;
        }
        final imageBytes = await imageFile.readAsBytes();
        if (imageBytes.isEmpty || imageBytes.length > maxOcrImageBytes) {
          recognizedPages.add('');
          continue;
        }
        final text = await PdfToDocumentService.recognizeImageBytes(
          imageBytes,
          sourceName: 'scan_page_${index + 1}.jpg',
          language: ocrLanguage,
        );
        recognizedPages.add(text.trim());
      } catch (_) {
        // Preserve the page index even if a page is missing, unreadable or OCR fails.
        if (recognizedPages.length <= index) recognizedPages.add('');
      }
    }

    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: savedFile.path,
      fileName: fileName,
      pageCount: pdf.pageCount,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: alignRecognizedPages(recognizedPages, pdf.pageCount),
      recognizedPageConfidence: List<double?>.filled(pdf.pageCount, null),
    );
  }

  static List<String> alignRecognizedPages(
    Iterable<String> pages,
    int pageCount,
  ) {
    if (pageCount < 0 || pageCount > maxPages) {
      throw RangeError.range(pageCount, 0, maxPages, 'pageCount');
    }
    final aligned = pages.take(pageCount).toList(growable: true);
    while (aligned.length < pageCount) {
      aligned.add('');
    }
    return List.unmodifiable(aligned);
  }

  static String combineRecognizedPages(Iterable<String> pages) => pages
      .map((page) => page.trim())
      .where((page) => page.isNotEmpty)
      .join('\n\n');
}
