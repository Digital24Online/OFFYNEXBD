import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_document/pdf_document.dart' show PdfCompressionPreset, PdfDocument;
import 'package:offynexbd/lib/modules/pdf/pdf_batch_processing_service.dart';

Future<Uint8List> _pdf(String text) async {
  final document = pw.Document();
  document.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text(text))));
  return Uint8List.fromList(await document.save());
}

void main() {
  group('PDF batch processing', () {
    test('merges validated PDFs in selection order without mutating inputs', () async {
      final first = await _pdf('First selected PDF');
      final second = await _pdf('Second selected PDF');
      final firstBefore = Uint8List.fromList(first);
      final secondBefore = Uint8List.fromList(second);

      final merged = PdfBatchProcessingService.merge([first, second]);

      expect(PdfDocument.open(merged).pageCount, 2);
      expect(first, firstBefore);
      expect(second, secondBefore);
    });

    test('rejects fewer than two files and malformed members', () async {
      final valid = await _pdf('Valid PDF');
      expect(
        () => PdfBatchProcessingService.merge([valid]),
        throwsFormatException,
      );
      expect(
        () => PdfBatchProcessingService.merge([
          valid,
          Uint8List.fromList('%PDX-1.7'.codeUnits),
        ]),
        throwsFormatException,
      );
    });

    test('compresses each validated PDF independently and preserves page count', () async {
      final first = await _pdf('First compression fixture');
      final second = await _pdf('Second compression fixture');

      final results = PdfBatchProcessingService.compress(
        [first, second],
        preset: PdfCompressionPreset.lossless,
      );

      expect(results, hasLength(2));
      expect(PdfDocument.open(results[0].compressedBytes).pageCount, 1);
      expect(PdfDocument.open(results[1].compressedBytes).pageCount, 1);
      expect(results[0].originalBytes, first);
      expect(results[1].originalBytes, second);
    });

    test('rejects malformed members before compression', () {
      expect(
        () => PdfBatchProcessingService.compress(
          [Uint8List.fromList('%PDX-1.7'.codeUnits)],
          preset: PdfCompressionPreset.lossless,
        ),
        throwsFormatException,
      );
    });
  });
}
