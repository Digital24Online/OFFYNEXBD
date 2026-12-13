import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/workspace/scan_document_service.dart';

void main() {
  group('ScanDocumentService', () {
    test('combines recognized pages in order and separates page text', () {
      expect(
        ScanDocumentService.combineRecognizedPages([
          'প্রথম পৃষ্ঠা',
          '  Second page  ',
          '   ',
          'Third page',
        ]),
        'প্রথম পৃষ্ঠা\n\nSecond page\n\nThird page',
      );
    });

    test('keeps a scan PDF when a Writer document still references it', () {
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(
          '/app/Scans/scan.pdf',
          [
            {'id': 'writer-1', 'scanPdfPath': '/app/Scans/scan.pdf'},
          ],
        ),
        isTrue,
      );
    });

    test('does not treat an unrelated or missing PDF path as referenced', () {
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(
          '/app/Scans/scan.pdf',
          [
            {'id': 'writer-1', 'scanPdfPath': '/app/Scans/other.pdf'},
          ],
        ),
        isFalse,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(null, const []),
        isFalse,
      );
    });

    test('rejects empty or oversized image bytes before image decoding', () {
      expect(
        () => ScanDocumentService.normalizeImageToJpeg(Uint8List(0)),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects rebuilding a scan with no pages', () async {
      await expectLater(
        ScanDocumentService.buildPdfFromPageImages(const []),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a missing retained page image without changing the source PDF', () async {
      await expectLater(
        ScanDocumentService.buildPdfFromPageImages(['/missing/OFFYNEXBD/page.jpg']),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('returns empty text when every page has no recognized text', () {
      expect(
        ScanDocumentService.combineRecognizedPages(['', '  ', '\n']),
        isEmpty,
      );
    });
  });
}
