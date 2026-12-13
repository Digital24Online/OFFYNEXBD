import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:image/image.dart' as img;
import 'package:offynexbd/lib/modules/pdf/pdf_to_document_service.dart';
import 'package:offynexbd/lib/modules/workspace/scan_document_service.dart';

void main() {
  group('ScanDocumentService', () {
    test('keeps a scan PDF referenced anywhere in a Writer record', () {
      const path = '/OFFYNEXBD/Scans/scan-1.pdf';
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, [
          {'id': 'writer-1', 'scanPdfPath': path},
        ]),
        isTrue,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, [
          {
            'id': 'writer-2',
            'content': [
              {'insert': {'image': path}},
            ],
          },
        ]),
        isTrue,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, [
          {
            'id': 'writer-3',
            'content': {
              'ops': [
                {'insert': {'file': 'file:///OFFYNEXBD/Scans/scan-1.pdf'}},
              ],
            },
          },
        ]),
        isTrue,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, [
          {'id': 'writer-4', 'content': ' /OFFYNEXBD/Scans/scan-1.pdf '},
        ]),
        isTrue,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, [
          {'id': 'writer-5', 'scanPdfPath': '/OFFYNEXBD/Scans/other.pdf'},
        ]),
        isFalse,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments(path, const []),
        isFalse,
      );
      expect(
        ScanDocumentService.isPdfReferencedByWriterDocuments('  ', [
          {'id': 'writer-6', 'scanPdfPath': path},
        ]),
        isFalse,
      );
    });


    test('keeps shared Scan PDFs and page images while another record references them', () {
      const pdf = '/OFFYNEXBD/Scans/shared.pdf';
      const image = '/OFFYNEXBD/Scans/PageImages/shared.png';
      final records = [
        {
          'id': 'scan-remaining',
          'scanPdfPath': pdf,
          'pageImagePaths': [image, null],
        },
      ];
      expect(ScanDocumentService.isPdfReferencedByScanRecords(pdf, records), isTrue);
      expect(ScanDocumentService.isPageImageReferencedByScanRecords(image, records), isTrue);
      expect(ScanDocumentService.isPdfReferencedByScanRecords(pdf, const []), isFalse);
      expect(
        ScanDocumentService.isPdfReferencedByScanRecords(pdf, [
          {'id': 'edited-scan', 'sourceScanPdfPath': pdf},
        ]),
        isTrue,
      );
      expect(ScanDocumentService.isPageImageReferencedByScanRecords(image, const []), isFalse);
      expect(ScanDocumentService.isPdfReferencedByScanRecords(' ', records), isFalse);
      expect(ScanDocumentService.isPageImageReferencedByScanRecords(' ', records), isFalse);
      expect(
        ScanDocumentService.isPageImageReferencedByWriterDocuments(image, [
          {
            'content': [
              {'insert': {'image': image}},
            ],
          },
        ]),
        isTrue,
      );
      expect(
        ScanDocumentService.isPageImageReferencedByWriterDocuments(image, const []),
        isFalse,
      );
    });

    test('rebuilds a multi-page PDF from edited page images in page order', () async {
      final first = img.Image(width: 8, height: 4);
      first.setPixelRgb(1, 1, 20, 40, 60);
      final second = img.Image(width: 4, height: 8);
      second.setPixelRgb(1, 1, 80, 100, 120);
      final firstBytes = Uint8List.fromList(img.encodePng(first));
      final secondBytes = Uint8List.fromList(img.encodePng(second));
      final pdf = await ScanDocumentService.buildPdfFromPageImages([
        firstBytes,
        secondBytes,
      ]);
      expect(await PdfToDocumentService.readPageCount(pdf), 2);
      expect(
        () => ScanDocumentService.validateCapturedPdf(pdf, 2),
        returnsNormally,
      );
      expect(
        () => ScanDocumentService.buildPdfFromPageImages(const []),
        throwsFormatException,
      );
    });

    test('removes only the final PDF extension from scan display titles', () {
      expect(ScanDocumentService.displayTitleFromPdfFileName('scan.pdf'), 'scan');
      expect(ScanDocumentService.displayTitleFromPdfFileName('SCAN.PDF'), 'SCAN');
      expect(ScanDocumentService.displayTitleFromPdfFileName('my.scan.pdf'), 'my.scan');
      expect(ScanDocumentService.displayTitleFromPdfFileName('scan.jpg'), 'scan.jpg');
      expect(ScanDocumentService.displayTitleFromPdfFileName('  scan.pdf  '), 'scan');
    });

    test('extracts plain OCR text from Writer Delta without losing line breaks', () {
      expect(
        ScanDocumentService.recognizedTextFromDelta([
          {'insert': 'বাংলা প্রথম লাইন\n'},
          {'insert': 'English second line\n'},
          {'insert': {'image': '/tmp/ignored.png'}},
          {'insert': '  '},
        ]),
        'বাংলা প্রথম লাইন\nEnglish second line',
      );
    });

    test('returns empty OCR text for image-only or empty Writer Delta', () {
      expect(
        ScanDocumentService.recognizedTextFromDelta([
          {'insert': {'image': '/tmp/scan.png'}},
        ]),
        isEmpty,
      );
      expect(ScanDocumentService.recognizedTextFromDelta(const []), isEmpty);
    });

    test('aligns page OCR results with the PDF page count', () {
      expect(
        ScanDocumentService.alignRecognizedPages(['Page one', ''], 3),
        ['Page one', '', ''],
      );
      expect(
        ScanDocumentService.alignRecognizedPages(
          ['Page one', 'Page two', 'extra'],
          2,
        ),
        ['Page one', 'Page two'],
      );
      expect(
        () => ScanDocumentService.alignRecognizedPages([], 51),
        throwsA(isA<RangeError>()),
      );
    });

    test('does not include OCR text beyond the PDF page count', () {
      final aligned = ScanDocumentService.alignRecognizedPages(
        ['Page one', 'Page two', 'stale extra image text'],
        2,
      );
      expect(ScanDocumentService.combineRecognizedPages(aligned),
          'Page one\n\nPage two');
    });

    test('aligns per-page OCR confidence without inventing unavailable scores', () {
      expect(
        ScanDocumentService.alignRecognizedPageConfidence([91.5, null], 3),
        [91.5, null, null],
      );
      expect(
        ScanDocumentService.alignRecognizedPageConfidence(
          [105, -1, double.nan, 72],
          4,
        ),
        [null, null, null, 72],
      );
      expect(
        ScanDocumentService.alignRecognizedPageConfidence([1, 2, 3], 2),
        [1, 2],
      );
      expect(
        () => ScanDocumentService.alignRecognizedPageConfidence([], 51),
        throwsA(isA<RangeError>()),
      );
    });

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

    test('preserves recognized page order while ignoring blank OCR pages', () {
      expect(
        ScanDocumentService.combineRecognizedPages([
          'Page one', '', '  ', 'Page three',
        ]),
        'Page one\n\nPage three',
      );
    });

    test('returns empty text when every page has no recognized text', () {
      expect(
        ScanDocumentService.combineRecognizedPages(['', '  ', '\n']),
        isEmpty,
      );
    });

    test('accepts multiple supported image pages for imported scans', () {
      expect(
        () => ScanDocumentService.validateImportedImages([
          (name: 'page-1.jpg', bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])),
          (name: 'page-2.PNG', bytes: Uint8List.fromList([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          ])),
        ]),
        returnsNormally,
      );
    });

    test('rejects empty, excessive, unsupported and empty imported pages', () {
      expect(
        () => ScanDocumentService.validateImportedImages([]),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.validateImportedImages(
          List.generate(
            ScanDocumentService.maxPages + 1,
            (index) => (name: 'page-$index.jpg', bytes: Uint8List.fromList([1])),
          ),
        ),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.validateImportedImages([
          (name: 'page.gif', bytes: Uint8List.fromList([1])),
        ]),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.validateImportedImages([
          (name: 'page.png', bytes: Uint8List(0)),
        ]),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.validateImportedImages([
          (name: 'mislabelled.jpg', bytes: Uint8List.fromList([1, 2, 3, 4])),
        ]),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.validateImportedImages([
          (name: 'mislabelled.png', bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF])),
        ]),
        throwsFormatException,
      );
    });

    test('rotates and crops imported PDF page images independently', () {
      final source = img.Image(width: 4, height: 2);
      final bytes = Uint8List.fromList(img.encodePng(source));

      final rotated = ScanDocumentService.transformPageImage(
        bytes,
        rotationDegrees: 90,
      );
      final rotatedImage = img.decodeImage(rotated)!;
      expect(rotatedImage.width, 2);
      expect(rotatedImage.height, 4);

      final cropped = ScanDocumentService.transformPageImage(
        bytes,
        cropLeft: 0.25,
        cropRight: 0.25,
      );
      final croppedImage = img.decodeImage(cropped)!;
      expect(croppedImage.width, 2);
      expect(croppedImage.height, 2);
    });

    test('applies brightness, contrast and monochrome document enhancement', () {
      final source = img.Image(width: 4, height: 2);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgb(x, y, 90, 120, 150);
        }
      }
      final original = Uint8List.fromList(img.encodePng(source));
      final enhanced = ScanDocumentService.transformPageImage(
        original,
        brightness: 1.2,
        contrast: 1.3,
        blackAndWhite: true,
      );
      final decoded = img.decodeImage(enhanced)!;
      final pixel = decoded.getPixel(0, 0);
      expect(pixel.r, pixel.g);
      expect(pixel.g, pixel.b);
      expect(enhanced, isNot(original));
    });

    test('reduces broad paper shadow gradients without shifting page geometry', () {
      final source = img.Image(width: 128, height: 64);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          final shade = 100 + (x * 1.0);
          source.setPixelRgb(x, y, shade, shade, shade);
        }
      }
      final originalLeft = source.getPixel(10, 32).r.toDouble();
      final originalRight = source.getPixel(118, 32).r.toDouble();
      final correctedBytes = ScanDocumentService.transformPageImage(
        Uint8List.fromList(img.encodePng(source)),
        removeShadows: true,
      );
      final corrected = img.decodeImage(correctedBytes)!;
      final correctedLeft = corrected.getPixel(10, 32).r.toDouble();
      final correctedRight = corrected.getPixel(118, 32).r.toDouble();
      expect(
        (correctedLeft - correctedRight).abs(),
        lessThan((originalLeft - originalRight).abs()),
      );
      expect(corrected.width, source.width);
      expect(corrected.height, source.height);
    });

    test('reduces isolated clipped glare spots without changing page dimensions', () {
      final source = img.Image(width: 24, height: 24);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgb(x, y, 80, 80, 80);
        }
      }
      for (var y = 11; y <= 13; y++) {
        for (var x = 11; x <= 13; x++) {
          source.setPixelRgb(x, y, 255, 255, 255);
        }
      }
      final correctedBytes = ScanDocumentService.transformPageImage(
        Uint8List.fromList(img.encodePng(source)),
        reduceGlare: true,
      );
      final corrected = img.decodeImage(correctedBytes)!;
      expect(corrected.getPixel(12, 12).r, lessThan(255));
      expect(corrected.width, source.width);
      expect(corrected.height, source.height);
    });

    test('rejects unsafe imported PDF page crop and rotation settings', () {
      final source = img.Image(width: 4, height: 2);
      final bytes = Uint8List.fromList(img.encodePng(source));
      expect(
        () => ScanDocumentService.transformPageImage(
          bytes,
          rotationDegrees: 45,
        ),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.transformPageImage(
          bytes,
          cropLeft: 0.45,
          cropRight: 0.45,
        ),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.transformPageImage(
          bytes,
          brightness: 2,
        ),
        throwsFormatException,
      );
      expect(
        () => ScanDocumentService.transformPageImage(
          bytes,
          contrast: double.nan,
        ),
        throwsFormatException,
      );
    });

    test('validates actual scan PDF structure and declared page count', () async {
      final document = pw.Document();
      document.addPage(
        pw.Page(build: (_) => pw.Center(child: pw.Text('Scan page'))),
      );
      final valid = Uint8List.fromList(await document.save());

      expect(() => ScanDocumentService.validateCapturedPdf(valid, 1), returnsNormally);
      expect(
        () => ScanDocumentService.validateCapturedPdf(valid, 2),
        throwsFormatException,
      );
      expect(() => ScanDocumentService.validateCapturedPdf(valid, 0), throwsFormatException);
      expect(
        () => ScanDocumentService.validateCapturedPdf(
          Uint8List.fromList('%PDF-9.9'.codeUnits), 1,
        ),
        throwsFormatException,
      );
      expect(() => ScanDocumentService.validateCapturedPdf(valid, 51), throwsFormatException);
      expect(() => ScanDocumentService.validateCapturedPdf(Uint8List(0), 1), throwsFormatException);
      expect(
        () => ScanDocumentService.validateCapturedPdf(
          Uint8List(ScanDocumentService.maxPdfBytes + 1),
          1,
        ),
        throwsFormatException,
      );
    });

  });
}
