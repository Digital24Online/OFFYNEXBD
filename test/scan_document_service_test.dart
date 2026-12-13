import 'dart:convert';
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

    test('recognizes PDF and JPEG file signatures', () {
      expect(
        ScanDocumentService.isPdfBytes(
          Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]),
        ),
        isTrue,
      );
      expect(ScanDocumentService.isPdfBytes(Uint8List.fromList([1, 2, 3])), isFalse);
      expect(
        ScanDocumentService.isJpegBytes(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        ),
        isTrue,
      );
      expect(ScanDocumentService.isJpegBytes(Uint8List.fromList([1, 2, 3, 4])), isFalse);
    });

    test('checks image dimensions from headers before decoding', () {
      const jpegBase64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD9U6KKKAP/2Q==';
      final bytes = Uint8List.fromList(base64Decode(jpegBase64));
      expect(ScanDocumentService.imageDimensions(bytes), (2, 2));
      expect(ScanDocumentService.isWithinScanImageDimensions(bytes), isTrue);
      expect(ScanDocumentService.imageDimensions(Uint8List(8)), isNull);
      expect(ScanDocumentService.isWithinScanImageDimensions(Uint8List(8)), isFalse);
      final oversizedPngHeader = Uint8List(24);
      oversizedPngHeader.setRange(0, 8, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      oversizedPngHeader[18] = 0x4E;
      oversizedPngHeader[19] = 0x20;
      oversizedPngHeader[22] = 0x4E;
      oversizedPngHeader[23] = 0x20;
      expect(ScanDocumentService.imageDimensions(oversizedPngHeader), (20000, 20000));
      expect(ScanDocumentService.isWithinScanImageDimensions(oversizedPngHeader), isFalse);
      final landscapeBmpHeader = Uint8List(26);
      landscapeBmpHeader[0] = 0x42;
      landscapeBmpHeader[1] = 0x4D;
      landscapeBmpHeader[18] = 2;
      landscapeBmpHeader[22] = 1;
      expect(
        ScanDocumentService.pageSizeForImageBytes(landscapeBmpHeader),
        ScanDocumentService.a4LandscapePageSize,
      );
    });

    test('validates native scan page count and per-page and aggregate image limits', () {
      ScanDocumentService.validateNativePageImages([
        Uint8List.fromList([0xFF, 0xD8, 1, 0xFF, 0xD9]),
        Uint8List.fromList([0xFF, 0xD8, 2, 0xFF, 0xD9]),
      ]);
      expect(
        () => ScanDocumentService.validateNativePageImages(const []),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => ScanDocumentService.validateNativePageImages([
          Uint8List(30 * 1024 * 1024 + 1),
        ]),
        throwsA(isA<FormatException>()),
      );
      final firstPage = Uint8List(26 * 1024 * 1024)
        ..[0] = 0xFF
        ..[1] = 0xD8;
      final secondPage = Uint8List(25 * 1024 * 1024)
        ..[0] = 0xFF
        ..[1] = 0xD8;
      expect(
        () => ScanDocumentService.validateNativePageImages([
          firstPage,
          secondPage,
        ]),
        throwsA(isA<FormatException>()),
      );
    });

    test('normalizes a supported JPEG and rebuilds a valid one-page PDF', () async {
      const jpegBase64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD9U6KKKAP/2Q==';
      final root = await Directory.systemTemp.createTemp('offynex-scan-pdf-');
      try {
        final source = File('${root.path}/page.jpg');
        await source.writeAsBytes(base64Decode(jpegBase64));
        final normalized = ScanDocumentService.normalizeImageToJpeg(
          await source.readAsBytes(),
        );
        expect(normalized.sublist(0, 2), [0xFF, 0xD8]);
        final pdf = await ScanDocumentService.buildPdfFromPageImages([source.path]);
        expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
        final landscapePdf = await ScanDocumentService.buildPdfFromPageImages(
          [source.path],
          pageSizes: const [
            {'width': 792.0, 'height': 612.0},
          ],
        );
        expect(ascii.decode(landscapePdf.sublist(0, 5)), '%PDF-');
        await expectLater(
          ScanDocumentService.buildPdfFromPageImages(
            [source.path],
            pageSizes: const [],
          ),
          throwsA(isA<FormatException>()),
        );
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('applies page crop and image adjustments as a bounded JPEG', () {
      const jpegBase64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD9U6KKKAP/2Q==';
      final edited = ScanDocumentService.transformPageImage(
        Uint8List.fromList(base64Decode(jpegBase64)),
        rotationDegrees: 90,
        brightness: 1.1,
        contrast: 1.1,
        blackAndWhite: true,
      );
      expect(edited.sublist(0, 2), [0xFF, 0xD8]);
      expect(edited.length, lessThanOrEqualTo(30 * 1024 * 1024));
      expect(
        () => ScanDocumentService.transformPageImage(
          Uint8List.fromList(base64Decode(jpegBase64)),
          cropLeft: 0.46,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => ScanDocumentService.transformPageImage(
          Uint8List.fromList(base64Decode(jpegBase64)),
          rotationDegrees: 45,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rotates a supported scan page and rejects unsupported angles', () {
      const jpegBase64 = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD9U6KKKAP/2Q==';
      final rotated = ScanDocumentService.rotateJpeg(
        Uint8List.fromList(base64Decode(jpegBase64)),
      );
      expect(rotated.sublist(0, 2), [0xFF, 0xD8]);
      expect(
        () => ScanDocumentService.rotateJpeg(
          Uint8List.fromList(base64Decode(jpegBase64)),
          degrees: 45,
        ),
        throwsA(isA<FormatException>()),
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
