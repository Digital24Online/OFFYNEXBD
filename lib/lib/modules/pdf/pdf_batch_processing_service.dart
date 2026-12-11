import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'pdf_to_document_service.dart';

/// Bounded, source-preserving operations for a selected batch of PDFs.
class PdfBatchProcessingService {
  PdfBatchProcessingService._();

  /// Merges two or more validated PDFs in the order selected by the user.
  /// The inputs are never mutated; the caller receives a new PDF byte buffer.
  static Uint8List merge(List<Uint8List> documents) {
    if (documents.length < 2) {
      throw ArgumentError.value(
        documents.length,
        'documents',
        'At least two PDF files are required.',
      );
    }
    for (var index = 0; index < documents.length; index++) {
      try {
        PdfToDocumentService.validatePdfBytes(documents[index]);
      } on FormatException catch (error) {
        throw FormatException('PDF ${index + 1}: ${error.message}');
      }
    }
    return PdfMerger.merge(documents);
  }
}
