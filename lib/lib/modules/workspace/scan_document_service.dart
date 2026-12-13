import 'dart:io';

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
    required this.recognizedPages,
  });

  final Uint8List pdfBytes;
  final String pdfPath;
  final String fileName;
  final int pageCount;
  final String recognizedText;
  /// OCR text in capture order; an empty entry preserves a page with failed OCR.
  final List<String> recognizedPages;
}

/// Android's native ML Kit document scanner: auto capture, edge detection,
/// crop/perspective correction, rotation, filters and multi-page PDF output.
class ScanDocumentService {
  static const int maxPages = 50;
  static const int maxPdfBytes = 50 * 1024 * 1024;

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

  static String combineRecognizedPages(Iterable<String> pages) => pages
      .map((page) => page.trim())
      .where((page) => page.isNotEmpty)
      .join('\n\n');

  static Future<ScanCaptureResult?> captureAndroid() async {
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
    final pdfBytes = await sourcePdf.readAsBytes();
    if (pdfBytes.isEmpty || pdfBytes.length > maxPdfBytes) {
      throw const FormatException('স্ক্যান PDF খালি অথবা ৫০ MB-এর বেশি।');
    }

    // Preserve the captured PDF before OCR, so a recognition failure cannot
    // discard the user's scan.
    // Save the PDF before OCR so recognition failures cannot discard the scan.
    final documents = await getApplicationDocumentsDirectory();
    final scansDirectory = Directory('${documents.path}/OFFYNEXBD/Scans');
    await scansDirectory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final fileName = 'OFFYNEXBD_Scan_$stamp.pdf';
    final savedFile = File('${scansDirectory.path}/$fileName');
    await savedFile.writeAsBytes(pdfBytes, flush: true);

    final recognizedPages = <String>[];
    final imagePaths = (result.images ?? const <String>[]).take(pdf.pageCount);
    for (var index = 0; index < imagePaths.length; index++) {
      try {
        final imageFile = File(imagePaths.elementAt(index));
        if (!await imageFile.exists()) {
          recognizedPages.add('');
          continue;
        }
        final imageBytes = await imageFile.readAsBytes();
        if (imageBytes.isEmpty || imageBytes.length > 30 * 1024 * 1024) {
          recognizedPages.add('');
          continue;
        }
        final text = await PdfToDocumentService.recognizeImageBytes(
          imageBytes,
          sourceName: 'scan_page_${index + 1}.jpg',
        );
        recognizedPages.add(text.trim());
      } catch (_) {
        // Preserve the PDF and page alignment when any single page fails OCR.
        recognizedPages.add('');
      }
    }

    while (recognizedPages.length < pdf.pageCount) {
      recognizedPages.add('');
    }

    return ScanCaptureResult(
      pdfBytes: pdfBytes,
      pdfPath: savedFile.path,
      fileName: fileName,
      pageCount: pdf.pageCount,
      recognizedText: combineRecognizedPages(recognizedPages),
      recognizedPages: List<String>.unmodifiable(recognizedPages),
    );
  }
}
