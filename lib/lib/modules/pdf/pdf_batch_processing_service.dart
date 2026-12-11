import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'pdf_to_document_service.dart';

/// Bounded, source-preserving operations for a selected batch of PDFs.
class PdfBatchProcessingService {
  PdfBatchProcessingService._();

  /// Merges two or more validated PDFs in the order selected by the user.
  /// The inputs are never mutated; the caller receives a new PDF byte buffer.
  static const int maxFiles = 20;
  static const int maxTotalBytes = 200 * 1024 * 1024;
  static const int maxTotalPages = 1000;

  static Uint8List merge(List<Uint8List> documents) {
    if (documents.length < 2 || documents.length > maxFiles) {
      throw FormatException('Select 2 to $maxFiles PDF files to merge.');
    }
    var totalBytes = 0;
    var totalPages = 0;
    for (var index = 0; index < documents.length; index++) {
      final bytes = documents[index];
      try {
        PdfToDocumentService.validatePdfBytes(bytes);
      } on FormatException catch (error) {
        throw FormatException('PDF ${index + 1}: ${error.message}');
      }
      totalBytes += bytes.length;
      if (totalBytes > maxTotalBytes) {
        throw const FormatException('Combined PDFs exceed the 200 MB batch limit.');
      }
      final document = PdfDocument.open(bytes);
      totalPages += document.pageCount;
      if (totalPages > maxTotalPages) {
        throw FormatException('Merged PDF exceeds $maxTotalPages pages.');
      }
    }
    final merged = PdfMerger.merge(documents);
    PdfToDocumentService.validatePdfBytes(merged);
    final mergedDocument = PdfDocument.open(merged);
    if (mergedDocument.pageCount != totalPages) {
      throw const FormatException('Merged PDF page count does not match the selected sources.');
    }
    return merged;
  }
}
