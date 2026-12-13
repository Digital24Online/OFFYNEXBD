import 'dart:io';
import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf_document/pdf_document.dart' show PdfDocument;
import 'package:pdf/widgets.dart' as pw;

import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image/image.dart' as img;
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
    this.pageImagePaths = const [],
  });

  final Uint8List pdfBytes;
  final String pdfPath;
  final String fileName;
  final int pageCount;
  final String recognizedText;
  final List<String> recognizedPages;
  final List<double?> recognizedPageConfidence;
  final List<String?> pageImagePaths;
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
    final actualPageCount = PdfDocument.open(bytes).pageCount;
    if (actualPageCount != pageCount) {
      throw FormatException(
        'Scan page count mismatch: expected $pageCount, found $actualPageCount.',
      );
    }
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

  static bool isPageImageReferencedByWriterDocuments(
    String imagePath,
    Iterable<Map<String, dynamic>> writerDocuments,
  ) {
    final normalizedPath = imagePath.trim();
    if (normalizedPath.isEmpty) return false;
    return writerDocuments.any(
      (document) => _containsPathReference(document, normalizedPath),
    );
  }

  static bool _sameManagedPath(String first, String second) {
    if (Platform.isWindows) {
      return first.toLowerCase() == second.toLowerCase();
    }
    return first == second;
  }

  /// Shared archive assets may be referenced by more than one Scan record.
  /// Keep their canonical PDF and page images until the final record is removed.
  static bool isPdfReferencedByScanRecords(
    String pdfPath,
    Iterable<Map<String, dynamic>> scanRecords,
  ) {
    final normalizedPath = pdfPath.trim();
    if (normalizedPath.isEmpty) return false;
    return scanRecords.any((record) {
      final currentPath = record['scanPdfPath'];
      final originalPath = record['sourceScanPdfPath'];
      return (currentPath is String &&
              _sameManagedPath(currentPath.trim(), normalizedPath)) ||
          (originalPath is String &&
              _sameManagedPath(originalPath.trim(), normalizedPath));
    });
  }

  static bool isPageImageReferencedByScanRecords(
    String imagePath,
    Iterable<Map<String, dynamic>> scanRecords,
  ) {
    final normalizedPath = imagePath.trim();
    if (normalizedPath.isEmpty) return false;
    return scanRecords.any((record) {
      final paths = record['pageImagePaths'];
      return paths is List && paths.any((path) => path is String &&
          _sameManagedPath(path.trim(), normalizedPath));
    });
  }

  /// Writer records may store a scan PDF path in legacy metadata or inside a
  /// Quill Delta embed (for example, an image/file source). Walk the complete
  /// JSON-compatible record instead of checking only one metadata key.
  static bool _containsPathReference(Object? value, String targetPath) {
    if (value is String) {
      final candidate = value.trim();
      if (_sameManagedPath(candidate, targetPath)) return true;
      final uri = Uri.tryParse(candidate);
      if (uri?.scheme.toLowerCase() == 'file') {
        try {
          if (_sameManagedPath(uri!.toFilePath(), targetPath)) return true;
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
      final decoded = img.decodeImage(image.bytes);
      if (decoded == null) {
        throw FormatException('Imported page image could not be decoded: ${image.name}');
      }
      final pageFormat = decoded.width > decoded.height
          ? PdfPageFormat.a4.landscape
          : PdfPageFormat.a4;
      final memoryImage = pw.MemoryImage(image.bytes);
      document.addPage(pw.Page(
        pageFormat: pageFormat,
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
    final pageImagePaths = List<String?>.filled(images.length, null);
    for (var index = 0; index < images.length; index++) {
      // Preserve each imported/native capture as a managed page image so
      // iOS, desktop webcam/scanner and gallery scans remain editable later.
      try {
        final decodedPage = img.decodeImage(images[index].bytes);
        if (decodedPage != null &&
            decodedPage.width > 0 &&
            decodedPage.height > 0 &&
            decodedPage.width <= 20000 &&
            decodedPage.height <= 20000 &&
            decodedPage.width * decodedPage.height <= 40000000) {
          final pngBytes = Uint8List.fromList(img.encodePng(decodedPage));
          pageImagePaths[index] = await savePageImageCopy(
            pngBytes,
            pageNumber: index + 1,
          );
        }
      } catch (_) {
        // The source PDF and OCR remain available without an editable copy.
      }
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
      pageImagePaths: List.unmodifiable(pageImagePaths),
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
    final importedPageCount = await PdfToDocumentService.readPageCount(bytes);
    validateCapturedPdf(bytes, importedPageCount);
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
    if (conversion.pageCount != importedPageCount) {
      throw FormatException(
        'Imported Scan page count mismatch: expected $importedPageCount, '
        'found ${conversion.pageCount}.',
      );
    }
    // The page-image/OCR pipeline is intentionally bounded by the same
    // public Scan limit before any page rasterization or image allocation.
    if (importedPageCount < 1 || importedPageCount > maxPages) {
      throw FormatException(
        'Imported Scan page count must be between 1 and $maxPages.',
      );
    }
    final pageImagePaths = List<String?>.filled(importedPageCount, null);
    final pageOcrResults =
        await PdfToDocumentService.recognizePdfPagesWithConfidence(
      bytes,
      pageCount: conversion.pageCount,
      language: ocrLanguage,
      onPageImage: (pageIndex, pngBytes) async {
        try {
          pageImagePaths[pageIndex] = await savePageImageCopy(
            pngBytes,
            pageNumber: pageIndex + 1,
          );
        } catch (_) {
          // Original PDF and OCR remain available if a page-image copy fails.
        }
      },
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
    late final File savedFile;
    try {
      savedFile = await _savePdf(bytes, preferredName: sourceName);
    } catch (_) {
      // Page-image copies are derived data. If the canonical source PDF
      // cannot be committed, roll back those copies rather than leaving
      // orphaned page files that look like a successfully imported scan.
      await deletePageImageCopies(pageImagePaths);
      rethrow;
    }
    return ScanCaptureResult(
      pdfBytes: bytes,
      pdfPath: savedFile.path,
      fileName: savedFile.uri.pathSegments.last,
      pageCount: conversion.pageCount,
      recognizedText: recognizedText,
      recognizedPages: recognizedPages,
      recognizedPageConfidence: recognizedPageConfidence,
      pageImagePaths: List.unmodifiable(pageImagePaths),
    );
  }

  /// Deletes a saved scan PDF only when its canonical path remains inside
  /// OFFYNEXBD's managed Scans directory. Symlink escapes and external files
  /// are deliberately left untouched.
  static bool _isPathInsideManagedDirectory(String candidate, String root) {
    final prefix = root.endsWith(Platform.pathSeparator)
        ? root
        : '$root${Platform.pathSeparator}';
    if (Platform.isWindows) {
      return candidate.toLowerCase().startsWith(prefix.toLowerCase());
    }
    return candidate.startsWith(prefix);
  }

  static Future<String?> _resolveManagedScanRoot({bool create = false}) async {
    final documents = await getApplicationDocumentsDirectory();
    final appDirectory = Directory('${documents.path}/OFFYNEXBD');
    final scanDirectory = Directory('${appDirectory.path}/Scans');
    if (create) await scanDirectory.create(recursive: true);
    if (!await scanDirectory.exists()) return null;
    final documentsRoot = await Directory(documents.path).resolveSymbolicLinks();
    final appRoot = await appDirectory.resolveSymbolicLinks();
    final appParent = await Directory(appRoot).parent.resolveSymbolicLinks();
    if (!_sameManagedPath(appParent, documentsRoot)) return null;
    final scanRoot = await scanDirectory.resolveSymbolicLinks();
    final scanParent = await Directory(scanRoot).parent.resolveSymbolicLinks();
    return _sameManagedPath(scanParent, appRoot) ? scanRoot : null;
  }

  static Future<String?> _resolveManagedPageImagesRoot({
    bool create = false,
  }) async {
    final scanRoot = await _resolveManagedScanRoot(create: create);
    if (scanRoot == null) return null;
    final pageDirectory = Directory(
      '$scanRoot${Platform.pathSeparator}PageImages',
    );
    if (create) await pageDirectory.create(recursive: true);
    if (!await pageDirectory.exists()) return null;
    final pageRoot = await pageDirectory.resolveSymbolicLinks();
    final pageParent = await Directory(pageRoot).parent.resolveSymbolicLinks();
    return _sameManagedPath(pageParent, scanRoot) ? pageRoot : null;
  }

  /// Resolves a Scan PDF only when it is a real PDF inside the managed
  /// OFFYNEXBD Scans directory. Used by open/share/print as well as deletion.
  static Future<File?> resolveManagedScanPdf(String? rawPath) async {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    try {
      final root = await _resolveManagedScanRoot();
      if (root == null) return null;
      final file = File(rawPath);
      if (!await file.exists()) return null;
      final canonical = await file.resolveSymbolicLinks();
      final parent = await File(canonical).parent.resolveSymbolicLinks();
      if (!_isPathInsideManagedDirectory(canonical, root) ||
          !_sameManagedPath(parent, root) ||
          !canonical.toLowerCase().endsWith('.pdf')) {
        return null;
      }
      return File(canonical);
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteManagedScanPdf(String? rawPath) async {
    final file = await resolveManagedScanPdf(rawPath);
    if (file == null) return;
    try {
      await file.delete();
    } catch (_) {
      // Cleanup must never hide the primary error.
    }
  }

  static Future<File?> resolveManagedPageImageCopy(String? rawPath) async {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    try {
      final root = await _resolveManagedPageImagesRoot();
      if (root == null) return null;
      final file = File(rawPath);
      if (!await file.exists()) return null;
      final canonical = await file.resolveSymbolicLinks();
      final parent = await File(canonical).parent.resolveSymbolicLinks();
      if (!_isPathInsideManagedDirectory(canonical, root) ||
          !_sameManagedPath(parent, root) ||
          !canonical.toLowerCase().endsWith('.png')) {
        return null;
      }
      return File(canonical);
    } catch (_) {
      return null;
    }
  }

  /// Deletes only page-image copies inside OFFYNEXBD's managed Scan folder.
  /// Paths outside that folder (including symlinks escaping it) are never removed.
  static Future<void> deletePageImageCopies(Iterable<Object?> rawPaths) async {
    final root = await _resolveManagedPageImagesRoot();
    if (root == null) return;
    for (final rawPath in rawPaths) {
      if (rawPath is! String || rawPath.trim().isEmpty) continue;
      try {
        final file = File(rawPath);
        if (!await file.exists()) continue;
        final canonical = await file.resolveSymbolicLinks();
        final parent = await File(canonical).parent.resolveSymbolicLinks();
        if (!_isPathInsideManagedDirectory(canonical, root) ||
            !_sameManagedPath(parent, root) ||
            !canonical.toLowerCase().endsWith('.png')) {
          continue;
        }
        await File(canonical).delete();
      } catch (_) {
        // Cleanup is best-effort; never compromise the original PDF or record.
      }
    }
  }

  /// Saves an independent page-image copy without modifying the imported PDF.
  static Future<String> savePageImageCopy(
    Uint8List pngBytes, {
    required int pageNumber,
  }) async {
    if (pageNumber < 1 ||
        pngBytes.isEmpty ||
        pngBytes.length > maxOcrImageBytes ||
        !PdfToDocumentService.hasValidImageSignature(pngBytes, 'page.png')) {
      throw const FormatException('Invalid or oversized Scan page image.');
    }
    final root = await _resolveManagedPageImagesRoot(create: true);
    if (root == null) {
      throw const FileSystemException('Managed Scan PageImages directory is unsafe.');
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final target = File(
      '$root${Platform.pathSeparator}page_${pageNumber}_$stamp.png',
    );
    final pending = File('${target.path}.pending');
    try {
      await pending.writeAsBytes(pngBytes, flush: true);
      if (await pending.length() != pngBytes.length) {
        throw const FileSystemException('Scan page image could not be fully written.');
      }
      return (await pending.rename(target.path)).path;
    } catch (_) {
      if (await pending.exists()) await pending.delete();
      rethrow;
    }
  }

  /// Applies independent rotation and normalized crop margins to one page.
  static Uint8List transformPageImage(
    Uint8List sourceBytes, {
    int rotationDegrees = 0,
    double cropLeft = 0,
    double cropTop = 0,
    double cropRight = 0,
    double cropBottom = 0,
    double brightness = 1,
    double contrast = 1,
    bool blackAndWhite = false,
    bool removeShadows = false,
    bool reduceGlare = false,
  }) {
    if (sourceBytes.isEmpty || sourceBytes.length > maxOcrImageBytes) {
      throw const FormatException('Scan page image is empty or oversized.');
    }
    if (rotationDegrees % 90 != 0 ||
        [cropLeft, cropTop, cropRight, cropBottom]
            .any((value) => !value.isFinite || value < 0 || value > 0.45) ||
        cropLeft + cropRight >= 0.9 ||
        cropTop + cropBottom >= 0.9 ||
        !brightness.isFinite ||
        brightness < 0.5 ||
        brightness > 1.5 ||
        !contrast.isFinite ||
        contrast < 0.5 ||
        contrast > 1.5) {
      throw const FormatException('Invalid Scan crop, rotation or image adjustment settings.');
    }
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const FormatException('Scan page image could not be decoded.');
    }
    if (decoded.width < 1 ||
        decoded.height < 1 ||
        decoded.width > 20000 ||
        decoded.height > 20000 ||
        decoded.width * decoded.height > 40000000) {
      throw const FormatException(
        'Scan page image exceeds the 40-megapixel editing limit.',
      );
    }
    final normalizedRotation = rotationDegrees % 360;
    final rotated = normalizedRotation == 0
        ? decoded
        : img.copyRotate(decoded, angle: normalizedRotation);
    final left = (rotated.width * cropLeft).round();
    final top = (rotated.height * cropTop).round();
    final right = (rotated.width * cropRight).round();
    final bottom = (rotated.height * cropBottom).round();
    final width = rotated.width - left - right;
    final height = rotated.height - top - bottom;
    if (width < 1 || height < 1) {
      throw const FormatException('Crop margins remove the entire Scan page.');
    }
    final cropped = left == 0 && top == 0 &&
            right == 0 && bottom == 0
        ? rotated
        : img.copyCrop(
            rotated,
            x: left,
            y: top,
            width: width,
            height: height,
          );
    final shadowCorrected = removeShadows
        ? _flattenPageShadows(cropped)
        : cropped;
    final glareReduced = reduceGlare
        ? _reduceSmallGlare(shadowCorrected)
        : shadowCorrected;
    final adjusted = img.adjustColor(
      glareReduced,
      brightness: brightness,
      contrast: contrast,
      saturation: blackAndWhite || removeShadows ? 0 : 1,
    );
    final output = Uint8List.fromList(img.encodePng(adjusted));
    if (output.isEmpty || output.length > maxOcrImageBytes) {
      throw const FormatException('Edited Scan page image exceeds 30 MB.');
    }
    return output;
  }

  /// Reduces isolated clipped highlights when nearby darker samples can
  /// provide a conservative local estimate. Large, fully clipped glare areas
  /// cannot be reconstructed and are intentionally left unchanged.
  static img.Image _reduceSmallGlare(img.Image source) {
    // Avoid allocating and sorting a neighbor list for every pixel: scan
    // high-luminance candidates first, then use a bounded local mean only
    // when at least four surrounding samples contain recoverable detail.
    final output = img.Image.from(source);
    const offsets = <(int, int)>[
      (-2, -2), (0, -2), (2, -2), (-2, 0),
      (2, 0), (-2, 2), (0, 2), (2, 2),
    ];
    for (var y = 2; y < source.height - 2; y++) {
      for (var x = 2; x < source.width - 2; x++) {
        final pixel = source.getPixel(x, y);
        final red = pixel.r.toDouble();
        final green = pixel.g.toDouble();
        final blue = pixel.b.toDouble();
        final luminance = 0.299 * red + 0.587 * green + 0.114 * blue;
        if (luminance < 245) continue;
        final chroma = math.max(red, math.max(green, blue)) -
            math.min(red, math.min(green, blue));
        if (chroma > 22) continue;

        var count = 0;
        var redSum = 0.0;
        var greenSum = 0.0;
        var blueSum = 0.0;
        for (final (dx, dy) in offsets) {
          final neighbor = source.getPixel(x + dx, y + dy);
          final nr = neighbor.r.toDouble();
          final ng = neighbor.g.toDouble();
          final nb = neighbor.b.toDouble();
          final neighborLuminance = 0.299 * nr + 0.587 * ng + 0.114 * nb;
          if (neighborLuminance >= 220) continue;
          count++;
          redSum += nr;
          greenSum += ng;
          blueSum += nb;
        }
        if (count < 4) continue;
        output.setPixelRgb(
          x,
          y,
          (red * 0.25 + redSum / count * 0.75).round(),
          (green * 0.25 + greenSum / count * 0.75).round(),
          (blue * 0.25 + blueSum / count * 0.75).round(),
        );
      }
    }
    return output;
  }

  /// Flattens broad illumination gradients using a blurred grayscale
  /// estimate of the paper background. It preserves dark strokes while
  /// bringing shadowed paper closer to a consistent white level.
  static img.Image _flattenPageShadows(img.Image source) {
    final grayscale = img.grayscale(img.Image.from(source));
    final radius = math.max(4, math.min(32, math.min(source.width, source.height) ~/ 12)).toInt();
    final background = img.gaussianBlur(
      img.Image.from(grayscale),
      radius: radius,
    );
    for (var y = 0; y < grayscale.height; y++) {
      for (var x = 0; x < grayscale.width; x++) {
        final foreground = grayscale.getPixel(x, y).r.toDouble();
        final illumination = background.getPixel(x, y).r.toDouble().clamp(48, 255);
        final corrected = (foreground / illumination * 232).clamp(0, 255);
        grayscale.setPixelRgb(x, y, corrected, corrected, corrected);
      }
    }
    return grayscale;
  }

  /// Rebuilds a scan PDF from the current ordered page-image copies.
  /// The caller must only use this when every page image is available.
  static Future<Uint8List> buildPdfFromPageImages(
    List<Uint8List> pageImages,
  ) async {
    if (pageImages.isEmpty || pageImages.length > maxPages) {
      throw FormatException('A rebuilt Scan PDF must contain 1 to $maxPages pages.');
    }
    final document = pw.Document();
    var totalImageBytes = 0;
    for (var index = 0; index < pageImages.length; index++) {
      final bytes = pageImages[index];
      totalImageBytes += bytes.length;
      if (bytes.isEmpty ||
          bytes.length > maxOcrImageBytes ||
          totalImageBytes > maxPdfBytes ||
          !PdfToDocumentService.hasValidImageSignature(bytes, 'page.png')) {
        throw FormatException('Edited Scan page ${index + 1} is invalid or oversized.');
      }
      final decoded = img.decodeImage(bytes);
      if (decoded == null ||
          decoded.width < 1 ||
          decoded.height < 1 ||
          decoded.width > 20000 ||
          decoded.height > 20000 ||
          decoded.width * decoded.height > 40000000) {
        throw FormatException('Edited Scan page ${index + 1} has invalid dimensions.');
      }
      final pageFormat = decoded.width > decoded.height
          ? PdfPageFormat.a4.landscape
          : PdfPageFormat.a4;
      document.addPage(pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Center(
          child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
        ),
      ));
    }
    final pdfBytes = Uint8List.fromList(await document.save());
    validateCapturedPdf(pdfBytes, pageImages.length);
    return pdfBytes;
  }

  static Future<String> saveEditedScanPdf(
    Uint8List bytes, {
    required String sourceName,
  }) async {
    final pageCount = await PdfToDocumentService.readPageCount(bytes);
    validateCapturedPdf(bytes, pageCount);
    final saved = await _savePdf(bytes, preferredName: sourceName);
    return saved.path;
  }

  static Future<File> _savePdf(
    Uint8List bytes, {
    String? preferredName,
  }) async {
    final scanRoot = await _resolveManagedScanRoot(create: true);
    if (scanRoot == null) {
      throw const FileSystemException('Managed Scan directory is unsafe.');
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final requested = preferredName?.trim() ?? '';
    final baseName = requested
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final safeName = baseName.isEmpty ? 'OFFYNEXBD_Scan' : baseName;
    final savedFile = File('$scanRoot${Platform.pathSeparator}${safeName}_$stamp.pdf');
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
    final recognizedPageConfidence = <double?>[];
    final pageImagePaths = List<String?>.filled(pdf.pageCount, null);
    final imagePaths = result.images ?? const <String>[];
    final imagePageCount = imagePaths.length < pdf.pageCount
        ? imagePaths.length
        : pdf.pageCount;
    for (var index = 0; index < imagePageCount; index++) {
      try {
        final imageFile = File(imagePaths[index]);
        if (!await imageFile.exists()) {
          recognizedPages.add('');
          recognizedPageConfidence.add(null);
          continue;
        }
        final imageSize = await imageFile.length();
        if (imageSize <= 0 || imageSize > maxOcrImageBytes) {
          recognizedPages.add('');
          recognizedPageConfidence.add(null);
          continue;
        }
        final imageBytes = await imageFile.readAsBytes();
        if (imageBytes.isEmpty || imageBytes.length > maxOcrImageBytes) {
          recognizedPages.add('');
          recognizedPageConfidence.add(null);
          continue;
        }
        // Keep an editable managed page-image copy alongside the original
        // native PDF. OCR and later page editing then share the same page index.
        try {
          final decodedPage = img.decodeImage(imageBytes);
          if (decodedPage != null &&
              decodedPage.width > 0 &&
              decodedPage.height > 0 &&
              decodedPage.width <= 20000 &&
              decodedPage.height <= 20000 &&
              decodedPage.width * decodedPage.height <= 40000000) {
            final pngBytes = Uint8List.fromList(img.encodePng(decodedPage));
            pageImagePaths[index] = await savePageImageCopy(
              pngBytes,
              pageNumber: index + 1,
            );
          }
        } catch (_) {
          // Keep the PDF and OCR even when an editable image copy cannot be made.
        }
        final recognition = await PdfToDocumentService.recognizeImageWithConfidence(
          imageBytes,
          sourceName: 'scan_page_${index + 1}.jpg',
          language: ocrLanguage,
        );
        recognizedPages.add(recognition.text.trim());
        recognizedPageConfidence.add(recognition.confidence);
      } catch (_) {
        // Preserve page alignment; unavailable confidence is explicitly null.
        if (recognizedPages.length <= index) recognizedPages.add('');
        if (recognizedPageConfidence.length <= index) {
          recognizedPageConfidence.add(null);
        }
      }
    }

    final alignedPages = alignRecognizedPages(recognizedPages, pdf.pageCount);
    final alignedConfidence = alignRecognizedPageConfidence(
      recognizedPageConfidence,
      pdf.pageCount,
    );
    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: savedFile.path,
      fileName: fileName,
      pageCount: pdf.pageCount,
      recognizedText: combineRecognizedPages(alignedPages),
      recognizedPages: alignedPages,
      recognizedPageConfidence: alignedConfidence,
      pageImagePaths: List.unmodifiable(pageImagePaths),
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

  static List<double?> alignRecognizedPageConfidence(
    Iterable<double?> confidence,
    int pageCount,
  ) {
    if (pageCount < 0 || pageCount > maxPages) {
      throw RangeError.range(pageCount, 0, maxPages, 'pageCount');
    }
    final aligned = confidence.take(pageCount).map((score) {
      if (score == null || !score.isFinite || score < 0 || score > 100) {
        return null;
      }
      return score;
    }).toList(growable: true);
    while (aligned.length < pageCount) {
      aligned.add(null);
    }
    return List.unmodifiable(aligned);
  }

  static String combineRecognizedPages(Iterable<String> pages) => pages
      .map((page) => page.trim())
      .where((page) => page.isNotEmpty)
      .join('\n\n');
}
