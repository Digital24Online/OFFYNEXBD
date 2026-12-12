import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart'
    show PdfCompressor, PdfCompressionPreset, PdfDocument, PdfMerger, PdfSplitter;

import 'pdf_to_document_service.dart';

/// Result of compressing one source PDF without modifying its bytes.
class PdfBatchCompressionResult {
  const PdfBatchCompressionResult({
    required this.originalBytes,
    required this.compressedBytes,
  });

  final Uint8List originalBytes;
  final Uint8List compressedBytes;

  int get bytesSaved => originalBytes.length - compressedBytes.length;
  bool get reduced => bytesSaved > 0;
}

class PdfBatchSplitResult {
  const PdfBatchSplitResult({
    required this.sourceIndex,
    required this.parts,
  });

  final int sourceIndex;
  final List<Uint8List> parts;
}

/// Bounded, source-preserving operations for a selected batch of PDFs.
class PdfBatchProcessingService {
  PdfBatchProcessingService._();

  /// Merges two or more validated PDFs in the order selected by the user.
  /// The inputs are never mutated; the caller receives a new PDF byte buffer.
  static const int maxFiles = 20;
  static const int maxTotalBytes = 200 * 1024 * 1024;
  static const int maxTotalPages = 1000;

  /// Compresses each validated PDF independently, preserving source order.
  static List<PdfBatchCompressionResult> compress(
    List<Uint8List> documents, {
    required PdfCompressionPreset preset,
  }) {
    if (documents.isEmpty || documents.length > maxFiles) {
      throw FormatException('Select 1 to $maxFiles PDF files to compress.');
    }
    var totalBytes = 0;
    var totalPages = 0;
    final results = <PdfBatchCompressionResult>[];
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
        throw FormatException('Batch exceeds $maxTotalPages total pages.');
      }
      final optimized = PdfCompressor.optimize(document, options: preset.options);
      final output = Uint8List.fromList(optimized.bytes);
      PdfToDocumentService.validatePdfBytes(output);
      if (PdfDocument.open(output).pageCount != document.pageCount) {
        throw FormatException('PDF ${index + 1}: compression changed its page count.');
      }
      results.add(PdfBatchCompressionResult(
        originalBytes: Uint8List.fromList(bytes),
        compressedBytes: output,
      ));
    }
    return List.unmodifiable(results);
  }

  /// Splits several source PDFs using the same one-based range expression.
  /// Each comma-separated range becomes a separate output PDF.
  static List<PdfBatchSplitResult> splitBatch(
    List<Uint8List> documents, {
    required String pageRanges,
  }) {
    if (documents.isEmpty || documents.length > maxFiles) {
      throw FormatException('Select 1 to $maxFiles PDF files to split.');
    }
    if (pageRanges.trim().isEmpty) {
      throw const FormatException('Enter one or more page ranges, e.g. 1-3,5.');
    }
    var totalBytes = 0;
    var totalPages = 0;
    final results = <PdfBatchSplitResult>[];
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
        throw FormatException('Batch exceeds $maxTotalPages total pages.');
      }
      final expectedPartPageCounts = _expectedSplitPartPageCounts(
        pageRanges,
        document.pageCount,
      );
      final parts = PdfSplitter.splitExpression(bytes, pageRanges.trim());
      if (parts.length != expectedPartPageCounts.length) {
        throw FormatException(
          'PDF ${index + 1}: split output count does not match the selected ranges.',
        );
      }
      for (var partIndex = 0; partIndex < parts.length; partIndex++) {
        final part = parts[partIndex];
        PdfToDocumentService.validatePdfBytes(part);
        final actualPartPageCount = PdfDocument.open(part).pageCount;
        if (actualPartPageCount != expectedPartPageCounts[partIndex]) {
          throw FormatException(
            'PDF ${index + 1}, output ${partIndex + 1}: expected '
            '${expectedPartPageCounts[partIndex]} pages, found $actualPartPageCount.',
          );
        }
      }
      results.add(PdfBatchSplitResult(
        sourceIndex: index,
        parts: List.unmodifiable(parts.map(Uint8List.fromList)),
      ));
    }
    return List.unmodifiable(results);
  }

  static List<int> _expectedSplitPartPageCounts(
    String expression,
    int sourcePageCount,
  ) {
    final counts = <int>[];
    for (final token in expression.split(',')) {
      final part = token.trim();
      final match = RegExp(r'^(\\d+)(?:\\s*-\\s*(\\d+))?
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
).firstMatch(part);
      if (match == null) {
        throw const FormatException('Invalid PDF page range expression.');
      }
      final first = int.parse(match.group(1)!);
      final last = int.parse(match.group(2) ?? match.group(1)!);
      if (first < 1 || last < first || last > sourcePageCount) {
        throw FormatException(
          'PDF page range must be between 1 and $sourcePageCount.',
        );
      }
      counts.add(last - first + 1);
    }
    return counts;
  }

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
