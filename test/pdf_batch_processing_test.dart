import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_document/pdf_document.dart';

import 'package:offynexbd/lib/modules/pdf/pdf_batch_processing_service.dart';
import 'package:offynexbd/lib/modules/pdf/pdf_to_document_service.dart';

Future<Uint8List> _pdf(String text) async {
  final document = pw.Document();
  document.addPage(pw.Page(
    build: (_) => pw.Center(child: pw.Text(text)),
  ));
  return document.save();
}

void main() {
  group('PdfBatchProcessingService', () {
    test('merges selected PDF files in order without mutating the inputs', () async {
      final first = await _pdf('First input');
      final second = await _pdf('Second input');
      final firstSnapshot = Uint8List.fromList(first);
      final secondSnapshot = Uint8List.fromList(second);

      final merged = PdfBatchProcessingService.merge([first, second]);

      expect(PdfDocument.open(merged).pageCount, 2);
      expect(first, firstSnapshot);
      expect(second, secondSnapshot);
    });

    test('converts a merged PDF through the semantic parser fallback', () async {
      final first = await _pdf('First merged page');
      final second = await _pdf('Second merged page');
      final merged = PdfBatchProcessingService.merge([first, second]);

      expect(await PdfToDocumentService.readPageCount(merged), 2);
      final result = await PdfToDocumentService.convert(
        merged,
        sourceName: 'merged.pdf',
        runOcr: false,
      );
      final text = result.writerDelta
          .map((operation) => operation['insert'])
          .whereType<String>()
          .join();
      expect(text, contains('First merged page'));
      expect(text, contains('Second merged page'));
      expect(text, contains('First merged page\n\nSecond merged page'));
      expect(PdfToDocumentService.isValidDocxBytes(result.docxBytes), isTrue);
      expect(result.ocrWarning, contains('বিকল্প পাঠ-পদ্ধতি'));
    });

    test('batch compression returns valid page-preserving copies without mutating sources', () async {
      final first = await _pdf('Batch compression first');
      final second = await _pdf('Batch compression second');
      final firstSnapshot = Uint8List.fromList(first);
      final secondSnapshot = Uint8List.fromList(second);
      final results = PdfBatchProcessingService.compress(
        [first, second],
        preset: PdfCompressionPreset.lossless,
      );
      expect(results, hasLength(2));
      expect(results[0].originalBytes, firstSnapshot);
      expect(results[1].originalBytes, secondSnapshot);
      expect(PdfDocument.open(results[0].compressedBytes).pageCount, 1);
      expect(PdfDocument.open(results[1].compressedBytes).pageCount, 1);
      expect(first, firstSnapshot);
      expect(second, secondSnapshot);
    });

    test('rejects an empty compression batch', () {
      expect(
        () => PdfBatchProcessingService.compress(
          const <Uint8List>[],
          preset: PdfCompressionPreset.lossless,
        ),
        throwsFormatException,
      );
    });

    test('splits multiple PDFs into the selected one-based page ranges', () async {
      final first = await _pdf('First source');
      final second = await _pdf('Second source');
      final firstTwo = PdfMerger.merge([first, first]);
      final secondTwo = PdfMerger.merge([second, second]);
      final results = PdfBatchProcessingService.splitBatch(
        [firstTwo, secondTwo],
        pageRanges: '1,2',
      );
      expect(results, hasLength(2));
      expect(results[0].sourceIndex, 0);
      expect(results[1].sourceIndex, 1);
      expect(results[0].parts, hasLength(2));
      expect(results[1].parts, hasLength(2));
      for (final source in results) {
        for (final part in source.parts) {
          expect(PdfDocument.open(part).pageCount, 1);
        }
      }
      expect(PdfDocument.open(firstTwo).pageCount, 2);
      expect(PdfDocument.open(secondTwo).pageCount, 2);
    });

    test('checks each split output against its requested page range', () async {
      final onePage = await _pdf('Range verification');
      final threePages = PdfMerger.merge([onePage, onePage, onePage]);
      final results = PdfBatchProcessingService.splitBatch(
        [threePages],
        pageRanges: '1-2,3',
      );

      expect(results, hasLength(1));
      expect(results.single.parts, hasLength(2));
      expect(PdfDocument.open(results.single.parts[0]).pageCount, 2);
      expect(PdfDocument.open(results.single.parts[1]).pageCount, 1);
      expect(
        () => PdfBatchProcessingService.splitBatch(
          [threePages],
          pageRanges: '1,,2',
        ),
        throwsFormatException,
      );
    });

    test('rejects out-of-range batch split expressions', () async {
      final onePage = await _pdf('One page only');
      expect(
        () => PdfBatchProcessingService.splitBatch([onePage], pageRanges: '1-2'),
        throwsFormatException,
      );
    });

    test('rejects a one-file batch', () async {
      final only = await _pdf('Only input');
      expect(
        () => PdfBatchProcessingService.merge([only]),
        throwsFormatException,
      );
    });

    test('enforces the selected-file batch limit before parsing inputs', () async {
      final only = await _pdf('Only input');
      expect(
        () => PdfBatchProcessingService.merge(List<Uint8List>.filled(
          PdfBatchProcessingService.maxFiles + 1,
          only,
        )),
        throwsFormatException,
      );
    });

    test('reports PDF/A structural violations for an ordinary PDF', () async {
      final ordinary = await _pdf('Not a PDF/A document');
      final report = validatePdfA(PdfDocument.open(ordinary), part: 2, level: 'B');
      expect(report.isCompliant, isFalse);
      expect(report.errors, isNotEmpty);
      expect(report.summary(), contains('PDF/A-2b'));
    });

    test('rejects an invalid member before merging', () {
      expect(
        () => PdfBatchProcessingService.merge([
          Uint8List.fromList([1, 2, 3]),
          Uint8List.fromList([4, 5, 6]),
        ]),
        throwsFormatException,
      );
    });
  });
}
