import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../pdf/pdf_to_document_service.dart';

class ScanCaptureResult {
  const ScanCaptureResult({
    required this.pdfBytes,
    required this.pdfPath,
    required this.fileName,
    required this.pageCount,
    required this.recognizedText,
    required this.recognizedPages,
    required this.pageImagePaths,
    this.pageSizes = const [],
    this.hasSelectableText = false,
  });

  final Uint8List pdfBytes;
  final String pdfPath;
  final String fileName;
  final int pageCount;
  final String recognizedText;
  /// OCR text in capture order; an empty entry preserves a page with failed OCR.
  final List<String> recognizedPages;
  final List<String> pageImagePaths;
  /// Original PDF page sizes in points, aligned with pageImagePaths when set.
  final List<Map<String, double>> pageSizes;
  final bool hasSelectableText;
}

/// Android's native ML Kit document scanner: auto capture, edge detection,
/// crop/perspective correction, rotation, filters and multi-page PDF output.
class ScanDocumentService {
  static const int maxPages = 50;
  static const int maxPdfBytes = 50 * 1024 * 1024;
  static const int maxOcrImageBytes = 30 * 1024 * 1024;

  /// Confirms a local asset resolves inside the app-managed Scan folder.
  /// Resolving symlinks prevents imported paths from targeting unrelated files.
  static Future<bool> isManagedScanAsset(
    String rawPath, {
    required Set<String> allowedExtensions,
  }) async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      final root = Directory('${documents.path}/OFFYNEXBD/Scans');
      if (!await root.exists()) return false;
      final canonicalRoot = await root.resolveSymbolicLinks();
      final file = File(rawPath);
      if (!await file.exists()) return false;
      final canonicalFile = await file.resolveSymbolicLinks();
      if (!canonicalFile.startsWith('$canonicalRoot${Platform.pathSeparator}')) {
        return false;
      }
      final extension = canonicalFile.split('.').last.toLowerCase();
      return allowedExtensions.contains(extension);
    } catch (_) {
      return false;
    }
  }

  /// A scan PDF may also be linked from the Writer document created by OCR.
  /// Removing its Scan history entry must not break that Writer document.
  static bool isPdfReferencedByWriterDocuments(
    String? pdfPath,
    Iterable<Map<String, dynamic>> writerDocuments,
  ) {
    final path = pdfPath?.trim();
    if (path == null || path.isEmpty) return false;
    return writerDocuments.any((document) => document['scanPdfPath'] == path);
  }

  /// Decodes supported image formats and normalizes them to JPEG for PDF pages.
  static Uint8List normalizeImageToJpeg(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 30 * 1024 * 1024) {
      throw const FormatException('Image must be between 1 byte and 30 MB.');
    }
    if (!isWithinScanImageDimensions(bytes)) {
      throw const FormatException('Image dimensions exceed the supported 20-megapixel limit.');
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null ||
        decoded.width < 1 ||
        decoded.height < 1 ||
        decoded.width > 20000 ||
        decoded.height > 20000 ||
        decoded.width * decoded.height > 20000000) {
      throw const FormatException('Image is invalid or exceeds supported dimensions.');
    }
    final normalized = Uint8List.fromList(img.encodeJpg(decoded, quality: 90));
    if (normalized.isEmpty || normalized.length > 30 * 1024 * 1024) {
      throw const FormatException('Normalized scan page exceeds the 30 MB limit.');
    }
    return normalized;
  }

  /// Reads image dimensions from the file header before full decode/allocation.
  static (int, int)? imageDimensions(Uint8List bytes) {
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 && bytes[1] == 0x50 &&
        bytes[2] == 0x4E && bytes[3] == 0x47 &&
        bytes[4] == 0x0D && bytes[5] == 0x0A &&
        bytes[6] == 0x1A && bytes[7] == 0x0A) {
      final width = (bytes[16] << 24) | (bytes[17] << 16) |
          (bytes[18] << 8) | bytes[19];
      final height = (bytes[20] << 24) | (bytes[21] << 16) |
          (bytes[22] << 8) | bytes[23];
      return width > 0 && height > 0 ? (width, height) : null;
    }
    if (bytes.length >= 26 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      final width = bytes[18] | (bytes[19] << 8) |
          (bytes[20] << 16) | (bytes[21] << 24);
      final rawHeight = bytes[22] | (bytes[23] << 8) |
          (bytes[24] << 16) | (bytes[25] << 24);
      final height = rawHeight > 0x7FFFFFFF ? 0x100000000 - rawHeight : rawHeight;
      return width > 0 && height > 0 ? (width, height) : null;
    }
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
      return null;
    }
    var offset = 2;
    while (offset < bytes.length - 4) {
      while (offset < bytes.length && bytes[offset] != 0xFF) {
        offset++;
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) return null;
      final marker = bytes[offset++];
      if (marker == 0xD9 || marker == 0xDA) return null;
      if (marker == 0xD8 || marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        continue;
      }
      if (offset + 2 > bytes.length) return null;
      final segmentLength = (bytes[offset] << 8) | bytes[offset + 1];
      if (segmentLength < 2 || offset + segmentLength > bytes.length) {
        return null;
      }
      const startOfFrameMarkers = {
        0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
        0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF,
      };
      if (startOfFrameMarkers.contains(marker)) {
        if (segmentLength < 7) return null;
        final height = (bytes[offset + 3] << 8) | bytes[offset + 4];
        final width = (bytes[offset + 5] << 8) | bytes[offset + 6];
        return width > 0 && height > 0 ? (width, height) : null;
      }
      offset += segmentLength;
    }
    return null;
  }

  static const Map<String, double> a4PortraitPageSize = {
    'width': 595.28,
    'height': 841.89,
  };
  static const Map<String, double> a4LandscapePageSize = {
    'width': 841.89,
    'height': 595.28,
  };

  static Map<String, double> pageSizeForImageBytes(Uint8List bytes) {
    if (!isWithinScanImageDimensions(bytes)) {
      throw const FormatException('Cannot determine page orientation from an invalid or oversized image.');
    }
    final dimensions = imageDimensions(bytes)!;
    return dimensions.$1 > dimensions.$2
        ? Map<String, double>.from(a4LandscapePageSize)
        : Map<String, double>.from(a4PortraitPageSize);
  }

  static bool isWithinScanImageDimensions(Uint8List bytes) {
    final dimensions = imageDimensions(bytes);
    return dimensions != null &&
        dimensions.$1 <= 20000 &&
        dimensions.$2 <= 20000 &&
        dimensions.$1 * dimensions.$2 <= 20000000;
  }

  static bool isPdfBytes(Uint8List bytes) =>
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;

  static bool isJpegBytes(Uint8List bytes) =>
      bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  /// Validates retained native-scan page bytes before they are written to disk.
  /// The aggregate cap prevents a multi-page scan from exhausting app memory/storage.
  static void validateNativePageImages(List<Uint8List> pages) {
    if (pages.isEmpty || pages.length > maxPages) {
      throw FormatException('A scan must contain 1 to $maxPages page images.');
    }
    var totalBytes = 0;
    for (final page in pages) {
      if (page.length > 30 * 1024 * 1024 ||
          !isJpegBytes(page) ||
          !isWithinScanImageDimensions(page)) {
        throw const FormatException('A scan page image is not a valid JPEG or exceeds 30 MB.');
      }
      if (page.length > 50 * 1024 * 1024 - totalBytes) {
        throw const FormatException('Scan page images exceed the 50 MB combined limit.');
      }
      totalBytes += page.length;
    }
  }

  /// Rotates a retained scan page clockwise and stores it as a normalized JPEG.
  static Uint8List rotateJpeg(Uint8List bytes, {int degrees = 90}) {
    if (![90, 180, 270].contains(degrees)) {
      throw const FormatException('Rotation must be 90, 180 or 270 degrees.');
    }
    final normalized = normalizeImageToJpeg(bytes);
    final decoded = img.decodeImage(normalized);
    if (decoded == null) {
      throw const FormatException('Scan page image could not be decoded.');
    }
    final rotated = img.copyRotate(decoded, angle: degrees);
    final output = Uint8List.fromList(img.encodeJpg(rotated, quality: 90));
    if (output.isEmpty || output.length > 30 * 1024 * 1024) {
      throw const FormatException('Rotated scan page exceeds the 30 MB limit.');
    }
    return output;
  }

  /// Applies page rotation, normalized crop margins and local image cleanup.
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
    if (![0, 90, 180, 270].contains(rotationDegrees) ||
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
    if (!isWithinScanImageDimensions(sourceBytes)) {
      throw const FormatException('Scan page image exceeds the supported 20-megapixel editing limit.');
    }
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null ||
        decoded.width < 1 ||
        decoded.height < 1 ||
        decoded.width > 20000 ||
        decoded.height > 20000 ||
        decoded.width * decoded.height > 20000000) {
      throw const FormatException('Scan page image could not be decoded.');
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
    final cropped = left == 0 && top == 0 && right == 0 && bottom == 0
        ? rotated
        : img.copyCrop(
            rotated,
            x: left,
            y: top,
            width: width,
            height: height,
          );
    final shadowCorrected = removeShadows ? _flattenPageShadows(cropped) : cropped;
    final glareReduced = reduceGlare ? _reduceSmallGlare(shadowCorrected) : shadowCorrected;
    final adjusted = img.adjustColor(
      glareReduced,
      brightness: brightness,
      contrast: contrast,
      saturation: blackAndWhite || removeShadows ? 0 : 1,
    );
    final output = Uint8List.fromList(img.encodeJpg(adjusted, quality: 92));
    if (output.isEmpty || output.length > maxOcrImageBytes) {
      throw const FormatException('Edited Scan page image exceeds 30 MB.');
    }
    return output;
  }

  static img.Image _reduceSmallGlare(img.Image source) {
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

  static img.Image _flattenPageShadows(img.Image source) {
    final grayscale = img.grayscale(img.Image.from(source));
    final radius = math.max(
      4,
      math.min(32, math.min(source.width, source.height) ~/ 12),
    ).toInt();
    final background = img.gaussianBlur(img.Image.from(grayscale), radius: radius);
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

  /// Rebuilds a scanned PDF from its retained page images in the supplied order.
  static Future<Uint8List> buildPdfFromPageImages(
    List<String> imagePaths, {
    List<Map<String, double>>? pageSizes,
  }) async {
    if (imagePaths.isEmpty || imagePaths.length > maxPages) {
      throw FormatException('A scan must contain 1 to $maxPages pages.');
    }
    if (pageSizes != null && pageSizes.length != imagePaths.length) {
      throw const FormatException('Scan page size metadata does not match the page count.');
    }
    final pdf = pw.Document();
    var totalImageBytes = 0;
    for (var index = 0; index < imagePaths.length; index++) {
      final path = imagePaths[index];
      final file = File(path);
      if (!await file.exists()) {
        throw FileSystemException('A scan page image is missing.', path);
      }
      final fileLength = await file.length();
      if (fileLength <= 0 || fileLength > 30 * 1024 * 1024) {
        throw FormatException('A scan page image is empty or exceeds 30 MB: $path');
      }
      if (fileLength > 50 * 1024 * 1024 - totalImageBytes) {
        throw const FormatException('Combined Scan page images exceed 50 MB.');
      }
      totalImageBytes += fileLength;
      final bytes = await file.readAsBytes();
      if (bytes.length != fileLength || !isWithinScanImageDimensions(bytes)) {
        throw FileSystemException('A scan page image changed or has unsupported dimensions.', path);
      }
      final rawSize = pageSizes == null ? null : pageSizes[index];
      final width = rawSize?['width'] ?? PdfPageFormat.a4.width;
      final height = rawSize?['height'] ?? PdfPageFormat.a4.height;
      if (!width.isFinite ||
          !height.isFinite ||
          width < 72 ||
          height < 72 ||
          width > 1440 ||
          height > 1440) {
        throw const FormatException('Scan page size is outside the supported 1–20 inch range.');
      }
      final image = pw.MemoryImage(bytes);
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(width, height),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Center(
          child: pw.Image(image, fit: pw.BoxFit.contain),
        ),
      ));
    }
    final bytes = Uint8List.fromList(await pdf.save());
    if (bytes.isEmpty || bytes.length > maxPdfBytes) {
      throw const FormatException('Rebuilt scan PDF is empty or exceeds 50 MB.');
    }
    return bytes;
  }

  static void validateImportedImages(
    List<({String name, Uint8List bytes})> images,
  ) {
    if (images.isEmpty || images.length > maxPages) {
      throw FormatException('A scan must contain 1 to $maxPages images.');
    }
    var totalBytes = 0;
    for (final image in images) {
      final extension = image.name.split('.').last.toLowerCase();
      if (!const {'jpg', 'jpeg', 'png', 'bmp'}.contains(extension)) {
        throw FormatException('Unsupported scan image type: $extension');
      }
      if (image.bytes.isEmpty ||
          image.bytes.length > 30 * 1024 * 1024 ||
          !isWithinScanImageDimensions(image.bytes)) {
        throw const FormatException('Each scan image must be between 1 byte and 30 MB.');
      }
      if (image.bytes.length > 50 * 1024 * 1024 - totalBytes) {
        throw const FormatException('Combined scan images exceed 50 MB.');
      }
      totalBytes += image.bytes.length;
    }
  }

  /// Saves a set of desktop/gallery images as one editable multi-page scan.
  /// Page images and PDF are committed together; OCR failures never discard
  /// the original image pages or generated PDF.
  static Future<ScanCaptureResult> captureImportedImages(
    List<({String name, Uint8List bytes})> images, {
    String ocrLanguage = 'ben+eng',
  }) async {
    validateImportedImages(images);
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final baseName = 'OFFYNEXBD_Scan_$stamp';
    final pdfFile = File('${scansDirectory.path}/$baseName.pdf');
    final pageFiles = <File>[];
    final normalizedPages = <Uint8List>[];
    final pageSizes = <Map<String, double>>[];
    final pdf = pw.Document();
    late final Uint8List pdfBytes;
    var totalNormalizedBytes = 0;

    try {
      for (var index = 0; index < images.length; index++) {
        final normalized = normalizeImageToJpeg(images[index].bytes);
        if (normalized.length > 30 * 1024 * 1024 ||
            normalized.length > 50 * 1024 * 1024 - totalNormalizedBytes) {
          throw const FormatException('Normalized scan pages exceed the 50 MB combined limit.');
        }
        totalNormalizedBytes += normalized.length;
        normalizedPages.add(normalized);
        final pageSize = pageSizeForImageBytes(normalized);
        pageSizes.add(pageSize);
        final pageFile = File(
          '${scansDirectory.path}/${baseName}_page_${index + 1}.jpg',
        );
        final pendingPage = File('${pageFile.path}.pending');
        try {
          await pendingPage.writeAsBytes(normalized, flush: true);
          if (await pendingPage.length() != normalized.length) {
            throw FileSystemException('Scan page image was not fully written.', pageFile.path);
          }
          await pendingPage.rename(pageFile.path);
          pageFiles.add(pageFile);
        } catch (_) {
          if (await pendingPage.exists()) await pendingPage.delete();
          if (await pageFile.exists()) await pageFile.delete();
          rethrow;
        }
        final image = pw.MemoryImage(normalized);
        pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat(pageSize['width']!, pageSize['height']!),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(
            child: pw.Image(image, fit: pw.BoxFit.contain),
          ),
        ));
      }

      pdfBytes = Uint8List.fromList(await pdf.save());
      if (!isPdfBytes(pdfBytes) || pdfBytes.length > maxPdfBytes) {
        throw const FormatException('Generated multi-page scan PDF is invalid or exceeds 50 MB.');
      }
      final pendingPdf = File('${pdfFile.path}.pending');
      try {
        await pendingPdf.writeAsBytes(pdfBytes, flush: true);
        if (await pendingPdf.length() != pdfBytes.length) {
          throw const FileSystemException('Generated multi-page Scan PDF was not fully written.');
        }
        await pendingPdf.rename(pdfFile.path);
      } catch (_) {
        if (await pendingPdf.exists()) await pendingPdf.delete();
        if (await pdfFile.exists()) await pdfFile.delete();
        rethrow;
      }
    } catch (_) {
      for (final file in pageFiles) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
      try {
        if (await pdfFile.exists()) await pdfFile.delete();
      } catch (_) {}
      rethrow;
    }

    final recognizedPages = <String>[];
    for (var index = 0; index < normalizedPages.length; index++) {
      try {
        recognizedPages.add((await PdfToDocumentService.recognizeImageBytes(
          normalizedPages[index],
          sourceName: 'scan_page_${index + 1}.jpg',
          language: ocrLanguage,
        )).trim());
      } catch (_) {
        recognizedPages.add('');
      }
    }
    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: pdfFile.path,
      fileName: '$baseName.pdf',
      pageCount: pageFiles.length,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: List<String>.unmodifiable(recognizedPages),
      pageImagePaths: List<String>.unmodifiable(
        pageFiles.map((file) => file.path),
      ),
      pageSizes: List<Map<String, double>>.unmodifiable(pageSizes),
    );
  }

  /// Imports an existing PDF as a Scan record while preserving the
  /// original PDF bytes. Selectable text and image OCR are extracted best-effort.
  static Future<ScanCaptureResult> captureImportedPdf(
    Uint8List bytes, {
    required String sourceName,
    String ocrLanguage = 'ben+eng',
  }) async {
    if (bytes.length < 8 ||
        bytes.length > maxPdfBytes ||
        !isPdfBytes(bytes)) {
      throw const FormatException('Selected PDF is invalid or exceeds 50 MB.');
    }
    final pageCount = await PdfToDocumentService.readPageCount(bytes);
    if (pageCount > maxPages) {
      throw FormatException('A Scan PDF can contain at most $maxPages pages.');
    }
    final conversion = await PdfToDocumentService.convert(
      bytes,
      sourceName: sourceName,
      runOcr: false,
      ocrLanguage: ocrLanguage,
      allowEmptyText: true,
    );
    if (conversion.pageCount != pageCount) {
      throw const FormatException('Imported PDF page count changed during processing.');
    }
    final extractedText = conversion.writerDelta
        .map((operation) => operation['insert'])
        .whereType<String>()
        .join()
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = 'OFFYNEXBD_Imported_Scan_$stamp.pdf';
    final pdfFile = File('${scansDirectory.path}/$fileName');
    final pending = File('${pdfFile.path}.pending');
    try {
      await pending.writeAsBytes(bytes, flush: true);
      if (await pending.length() != bytes.length) {
        throw const FileSystemException('Imported Scan PDF was not fully written.');
      }
      await pending.rename(pdfFile.path);
    } catch (_) {
      if (await pending.exists()) await pending.delete();
      if (await pdfFile.exists()) await pdfFile.delete();
      rethrow;
    }

    final pageImagePaths = List<String>.filled(pageCount, '');
    final recognizedPages = List<String>.filled(pageCount, '');
    final pageSizes = <Map<String, double>>[];
    final createdPageFiles = <File>[];
    final pendingPageFiles = <File>[];
    const shouldRasterizePages = true;
    if (shouldRasterizePages) {
      var totalImageBytes = 0;
      var pageIndex = 0;
      try {
        await for (final rasterPage in Printing.raster(bytes, dpi: 120)) {
          if (pageIndex >= pageCount) {
            throw const FormatException('PDF rasterizer returned more pages than the PDF contains.');
          }
          final pixelCount = rasterPage.width * rasterPage.height;
          final pageWidthPoints = rasterPage.width * 72 / 120;
          final pageHeightPoints = rasterPage.height * 72 / 120;
          if (rasterPage.width < 1 ||
              rasterPage.height < 1 ||
              rasterPage.width > 20000 ||
              rasterPage.height > 20000 ||
              pixelCount > 20000000 ||
              pageWidthPoints < 72 ||
              pageHeightPoints < 72 ||
              pageWidthPoints > 1440 ||
              pageHeightPoints > 1440) {
            throw const FormatException('Imported PDF page exceeds the supported image or page-size limits.');
          }
          final pngBytes = await rasterPage.toPng();
          if (pngBytes.isEmpty || pngBytes.length > 30 * 1024 * 1024) {
            throw const FormatException('Rasterized PDF page exceeds the 30 MB image limit.');
          }
          final jpegBytes = normalizeImageToJpeg(pngBytes);
          if (jpegBytes.length > 50 * 1024 * 1024 - totalImageBytes) {
            throw const FormatException('Rasterized PDF pages exceed the combined 50 MB image limit.');
          }
          totalImageBytes += jpegBytes.length;
          final pageFile = File(
            '${scansDirectory.path}/OFFYNEXBD_Imported_Scan_$stamp_page_${pageIndex + 1}.jpg',
          );
          final pendingPage = File('${pageFile.path}.pending');
          pendingPageFiles.add(pendingPage);
          await pendingPage.writeAsBytes(jpegBytes, flush: true);
          if (await pendingPage.length() != jpegBytes.length) {
            throw FileSystemException('Rasterized PDF page was not fully written.', pageFile.path);
          }
          await pendingPage.rename(pageFile.path);
          pendingPageFiles.remove(pendingPage);
          createdPageFiles.add(pageFile);
          pageImagePaths[pageIndex] = pageFile.path;
          pageSizes.add({
            'width': pageWidthPoints,
            'height': pageHeightPoints,
          });
          if (extractedText.isEmpty) {
            try {
              recognizedPages[pageIndex] = (await PdfToDocumentService.recognizeImageBytes(
                jpegBytes,
                sourceName: 'imported_pdf_page_${pageIndex + 1}.jpg',
                language: ocrLanguage,
              )).trim();
            } catch (_) {
              // Retain the rendered page even when the local OCR engine is unavailable.
            }
          }
          pageIndex++;
        }
        if (pageIndex != pageCount) {
          throw const FormatException('PDF rasterizer did not return every page.');
        }
      } catch (_) {
        for (final pendingFile in pendingPageFiles) {
          try {
            if (await pendingFile.exists()) await pendingFile.delete();
          } catch (_) {}
        }
        for (final file in createdPageFiles) {
          try {
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }
        pageImagePaths.fillRange(0, pageCount, '');
        pageSizes.clear();
      }
    }

    final pageText = combineRecognizedPages(recognizedPages);
    final recognizedText = extractedText.isNotEmpty ? extractedText : pageText;
    return ScanCaptureResult(
      pdfBytes: bytes,
      pdfPath: pdfFile.path,
      fileName: fileName,
      pageCount: pageCount,
      recognizedText: recognizedText,
      recognizedPages: List<String>.unmodifiable(recognizedPages),
      pageImagePaths: List<String>.unmodifiable(pageImagePaths),
      pageSizes: List<Map<String, double>>.unmodifiable(pageSizes),
      hasSelectableText: extractedText.isNotEmpty,
    );
  }

  static String combineRecognizedPages(Iterable<String> pages) => pages
      .map((page) => page.trim())
      .where((page) => page.isNotEmpty)
      .join('\n\n');

  static const MethodChannel _iosScannerChannel =
      MethodChannel('com.offynexbd/document_scanner');

  /// Uses Apple's VisionKit document camera for native iOS multi-page capture.
  static Future<ScanCaptureResult?> captureIOS({
    String ocrLanguage = 'ben+eng',
  }) async {
    if (!Platform.isIOS) {
      throw UnsupportedError('VisionKit document scanning is available on iOS only.');
    }
    final result = await _iosScannerChannel.invokeMapMethod<String, dynamic>(
      'captureDocument',
    );
    if (result == null) return null;
    final pdfValue = result['pdf'];
    final rawImages = result['images'];
    if (pdfValue is! Uint8List ||
        !isPdfBytes(pdfValue) ||
        rawImages is! List ||
        rawImages.isEmpty) {
      throw const FormatException('iOS scanner returned an invalid document.');
    }
    if (rawImages.length > maxPages ||
        pdfValue.isEmpty ||
        pdfValue.length > maxPdfBytes) {
      throw const FormatException('iOS scan exceeds the supported page or PDF size limit.');
    }
    final imageBytes = rawImages.whereType<Uint8List>().toList(growable: false);
    if (imageBytes.length != rawImages.length || imageBytes.length > maxPages) {
      throw const FormatException('iOS scanner returned an invalid page image.');
    }
    validateNativePageImages(imageBytes);
    final pdfPageCount = await PdfToDocumentService.readPageCount(pdfValue);
    if (pdfPageCount != imageBytes.length) {
      throw const FormatException('iOS scanner PDF page count does not match its page images.');
    }
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = 'OFFYNEXBD_Scan_$stamp.pdf';
    final pdfFile = File('${scansDirectory.path}/$fileName');
    final pendingPdf = File('${pdfFile.path}.pending');
    try {
      await pendingPdf.writeAsBytes(pdfValue, flush: true);
      if (await pendingPdf.length() != pdfValue.length) {
        throw const FileSystemException('iOS Scan PDF was not fully written.');
      }
      await pendingPdf.rename(pdfFile.path);
    } catch (_) {
      if (await pendingPdf.exists()) await pendingPdf.delete();
      if (await pdfFile.exists()) await pdfFile.delete();
      rethrow;
    }

    final pagePaths = <String>[];
    final recognizedPages = <String>[];
    final pageSizes = <Map<String, double>>[];
    for (var index = 0; index < imageBytes.length; index++) {
      final bytes = imageBytes[index];
      if (bytes.isEmpty || bytes.length > 30 * 1024 * 1024) {
        pagePaths.add('');
        recognizedPages.add('');
        pageSizes.add(Map<String, double>.from(a4PortraitPageSize));
        continue;
      }
      final pageSize = pageSizeForImageBytes(bytes);
      File? pendingPage;
      try {
        final pageFile = File('${scansDirectory.path}/OFFYNEXBD_Scan_$stamp_page_${index + 1}.jpg');
        pendingPage = File('${pageFile.path}.pending');
        await pendingPage.writeAsBytes(bytes, flush: true);
        if (await pendingPage.length() != bytes.length) {
          throw FileSystemException('iOS Scan page was not fully written.', pageFile.path);
        }
        await pendingPage.rename(pageFile.path);
        pagePaths.add(pageFile.path);
        pageSizes.add(pageSize);
        try {
          recognizedPages.add((await PdfToDocumentService.recognizeImageBytes(
            bytes,
            sourceName: 'scan_page_${index + 1}.jpg',
            language: ocrLanguage,
          )).trim());
        } catch (_) {
          recognizedPages.add('');
        }
      } catch (_) {
        if (pendingPage != null && await pendingPage.exists()) {
          await pendingPage.delete();
        }
        pagePaths.add('');
        recognizedPages.add('');
        pageSizes.add(Map<String, double>.from(a4PortraitPageSize));
      }
    }
    return ScanCaptureResult(
      pdfBytes: pdfValue,
      pdfPath: pdfFile.path,
      fileName: fileName,
      pageCount: imageBytes.length,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: List<String>.unmodifiable(recognizedPages),
      pageImagePaths: List<String>.unmodifiable(pagePaths),
      pageSizes: List<Map<String, double>>.unmodifiable(pageSizes),
    );
  }

  /// Imports one image as a one-page scan on platforms without native capture.
  /// OCR failure does not discard the original page or its generated PDF.
  static Future<ScanCaptureResult> captureImageBytes(
    Uint8List imageBytes, {
    required String sourceName,
    String ocrLanguage = 'ben+eng',
  }) async {
    if (imageBytes.isEmpty || imageBytes.length > 30 * 1024 * 1024) {
      throw const FormatException('Image must be between 1 byte and 30 MB.');
    }
    final extension = sourceName.split('.').last.toLowerCase();
    const allowed = {'jpg', 'jpeg', 'png', 'bmp'};
    if (!allowed.contains(extension)) {
      throw const FormatException('Unsupported scan image type.');
    }
    final normalizedBytes = normalizeImageToJpeg(imageBytes);
    final pageSize = pageSizeForImageBytes(normalizedBytes);
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final baseName = 'OFFYNEXBD_Scan_$stamp';
    final pageFile = File('${scansDirectory.path}/${baseName}_page.jpg');
    final fileName = '$baseName.pdf';
    final pdfFile = File('${scansDirectory.path}/$fileName');
    late final Uint8List pdfBytes;
    try {
      final pdf = pw.Document();
      final image = pw.MemoryImage(normalizedBytes);
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(pageSize['width']!, pageSize['height']!),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Center(
          child: pw.Image(image, fit: pw.BoxFit.contain),
        ),
      ));
      pdfBytes = Uint8List.fromList(await pdf.save());
      if (!isPdfBytes(pdfBytes) || pdfBytes.length > maxPdfBytes) {
        throw const FormatException('Generated scan PDF is empty or exceeds 50 MB.');
      }
      final pendingPage = File('${pageFile.path}.pending');
      final pendingPdf = File('${pdfFile.path}.pending');
      await pendingPage.writeAsBytes(normalizedBytes, flush: true);
      if (await pendingPage.length() != normalizedBytes.length) {
        throw const FileSystemException('Scan page image was not fully written.');
      }
      await pendingPage.rename(pageFile.path);
      await pendingPdf.writeAsBytes(pdfBytes, flush: true);
      if (await pendingPdf.length() != pdfBytes.length) {
        throw const FileSystemException('Scan PDF was not fully written.');
      }
      await pendingPdf.rename(pdfFile.path);
    } catch (_) {
      final pendingPage = File('${pageFile.path}.pending');
      final pendingPdf = File('${pdfFile.path}.pending');
      if (await pendingPage.exists()) await pendingPage.delete();
      if (await pendingPdf.exists()) await pendingPdf.delete();
      if (await pageFile.exists()) await pageFile.delete();
      if (await pdfFile.exists()) await pdfFile.delete();
      rethrow;
    }

    var recognizedText = '';
    try {
      recognizedText = await PdfToDocumentService.recognizeImageBytes(
        normalizedBytes,
        sourceName: 'scan_page.jpg',
        language: ocrLanguage,
      );
    } catch (_) {
      // The original page and PDF remain available when platform OCR is absent.
    }
    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: pdfFile.path,
      fileName: fileName,
      pageCount: 1,
      recognizedText: recognizedText,
      recognizedPages: List<String>.unmodifiable([recognizedText]),
      pageImagePaths: List<String>.unmodifiable([pageFile.path]),
      pageSizes: List<Map<String, double>>.unmodifiable([pageSize]),
    );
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
      if (error.message?.toLowerCase().contains('operation cancelled') == true) {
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

    if (pdf.pageCount < 1 || pdf.pageCount > maxPages) {
      throw FormatException('স্ক্যানের পৃষ্ঠা সংখ্যা ১ থেকে $maxPages-এর মধ্যে হতে হবে।');
    }

    final sourcePdf = File(pdf.uri);
    if (!await sourcePdf.exists()) {
      throw const FileSystemException('স্ক্যান করা PDF ফাইল পাওয়া যায়নি।');
    }
    final pdfLength = await sourcePdf.length();
    if (pdfLength <= 0 || pdfLength > maxPdfBytes) {
      throw const FormatException('স্ক্যান PDF খালি অথবা ৫০ MB-এর বেশি।');
    }
    final pdfBytes = await sourcePdf.readAsBytes();
    if (pdfBytes.length != pdfLength ||
        !isPdfBytes(pdfBytes) ||
        pdfBytes.length > maxPdfBytes) {
      throw const FormatException('স্ক্যান PDF খালি অথবা ৫০ MB-এর বেশি।');
    }
    final parsedPageCount = await PdfToDocumentService.readPageCount(pdfBytes);
    if (parsedPageCount != pdf.pageCount) {
      throw const FormatException('Android scanner PDF page count does not match its metadata.');
    }

    // Save the PDF before OCR so recognition failures cannot discard the scan.
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = 'OFFYNEXBD_Scan_$stamp.pdf';
    final savedFile = File('${scansDirectory.path}/$fileName');
    final pendingPdf = File('${savedFile.path}.pending');
    try {
      await pendingPdf.writeAsBytes(pdfBytes, flush: true);
      if (await pendingPdf.length() != pdfBytes.length) {
        throw const FileSystemException('Android Scan PDF was not fully written.');
      }
      await pendingPdf.rename(savedFile.path);
    } catch (_) {
      if (await pendingPdf.exists()) await pendingPdf.delete();
      if (await savedFile.exists()) await savedFile.delete();
      rethrow;
    }

    final recognizedPages = <String>[];
    final savedPageImages = <String>[];
    final savedPageSizes = <Map<String, double>>[];
    var retainedImageBytes = 0;
    final imagePaths = (result.images ?? const <String>[]).take(pdf.pageCount);
    for (var index = 0; index < imagePaths.length; index++) {
      String? retainedPagePath;
      var retainedPageSize = Map<String, double>.from(a4PortraitPageSize);
      try {
        final imageFile = File(imagePaths.elementAt(index));
        if (!await imageFile.exists()) {
          recognizedPages.add('');
          savedPageImages.add('');
          savedPageSizes.add(retainedPageSize);
          continue;
        }
        final imageLength = await imageFile.length();
        if (imageLength < 4 ||
            imageLength > 30 * 1024 * 1024 ||
            imageLength > 50 * 1024 * 1024 - retainedImageBytes) {
          recognizedPages.add('');
          savedPageImages.add('');
          savedPageSizes.add(retainedPageSize);
          continue;
        }
        final imageBytes = await imageFile.readAsBytes();
        if (imageBytes.length != imageLength ||
            !isJpegBytes(imageBytes) ||
            !isWithinScanImageDimensions(imageBytes) ||
            imageBytes.length > 30 * 1024 * 1024 ||
            imageBytes.length > 50 * 1024 * 1024 - retainedImageBytes) {
          recognizedPages.add('');
          savedPageImages.add('');
          savedPageSizes.add(retainedPageSize);
          continue;
        }
        retainedImageBytes += imageBytes.length;
        retainedPageSize = pageSizeForImageBytes(imageBytes);
        final pageCopy = File('${scansDirectory.path}/${fileName.replaceFirst('.pdf', '')}_page_${index + 1}.jpg');
        final pendingPage = File('${pageCopy.path}.pending');
        try {
          await pendingPage.writeAsBytes(imageBytes, flush: true);
          if (await pendingPage.length() != imageBytes.length) {
            throw FileSystemException('Android Scan page was not fully written.', pageCopy.path);
          }
          await pendingPage.rename(pageCopy.path);
          retainedPagePath = pageCopy.path;
        } catch (_) {
          if (await pendingPage.exists()) await pendingPage.delete();
          if (await pageCopy.exists()) await pageCopy.delete();
          rethrow;
        }
        final text = await PdfToDocumentService.recognizeImageBytes(
          imageBytes,
          sourceName: 'scan_page_${index + 1}.jpg',
          language: ocrLanguage,
        );
        recognizedPages.add(text.trim());
        savedPageImages.add(retainedPagePath ?? '');
        savedPageSizes.add(retainedPageSize);
      } catch (_) {
        // Preserve the PDF and page alignment when any single page fails OCR.
        recognizedPages.add('');
        savedPageImages.add(retainedPagePath ?? '');
        savedPageSizes.add(retainedPageSize);
      }
    }

    while (recognizedPages.length < pdf.pageCount) {
      recognizedPages.add('');
      savedPageImages.add('');
      savedPageSizes.add(Map<String, double>.from(a4PortraitPageSize));
    }

    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: savedFile.path,
      fileName: fileName,
      pageCount: pdf.pageCount,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: List<String>.unmodifiable(recognizedPages),
      pageImagePaths: List<String>.unmodifiable(savedPageImages),
      pageSizes: List<Map<String, double>>.unmodifiable(savedPageSizes),
    );
  }
}
