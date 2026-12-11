import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:offynexbd/lib/modules/writer/writer_pdf_export_service.dart';
import 'package:offynexbd/lib/modules/pdf/pdf_to_document_service.dart';
import 'package:offynexbd/lib/modules/pdf/pdf_batch_processing_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('PDF to Writer helpers', () {
    test('rejects malformed PDF signatures and unsupported versions', () {
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List.fromList('%PDF-9.9'.codeUnits),
        ),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List.fromList('%PDX-1.7'.codeUnits),
        ),
        throwsFormatException,
      );
    });

    test('batch merge bounds inputs and preserves source PDFs', () async {
      Future<Uint8List> makePdf(String text) async {
        final document = pw.Document();
        document.addPage(pw.Page(build: (_) => pw.Text(text)));
        return Uint8List.fromList(await document.save());
      }

      final first = await makePdf('First source');
      final second = await makePdf('Second source');
      final originalFirst = Uint8List.fromList(first);
      final merged = PdfBatchProcessingService.merge([first, second]);

      expect(await PdfToDocumentService.readPageCount(merged), 2);
      expect(first, originalFirst);
      expect(
        () => PdfBatchProcessingService.merge([first]),
        throwsFormatException,
      );
      expect(
        () => PdfBatchProcessingService.merge(
          List<Uint8List>.filled(
            PdfBatchProcessingService.maxFiles + 1,
            first,
          ),
        ),
        throwsFormatException,
      );
    });

    test('enforces PDF page-count bounds', () {
      expect(() => PdfToDocumentService.validatePageCount(0), throwsFormatException);
      expect(() => PdfToDocumentService.validatePageCount(1001), throwsFormatException);
      expect(() => PdfToDocumentService.validatePageCount(1000), returnsNormally);
    });

    test('converts Bangla and English text to a Quill delta', () {
      final delta = PdfToDocumentService.plainTextToDelta('বাংলা লেখা\nEnglish text');
      expect(delta.single['insert'], 'বাংলা লেখা\nEnglish text\n');
    });
    test('keeps an existing final newline', () {
      final delta = PdfToDocumentService.plainTextToDelta('Page one\n');
      expect(delta.single['insert'], 'Page one\n');
    });
    test('extracts text and creates DOCX from a generated PDF', () async {
      final source = pw.Document();
      source.addPage(pw.Page(
        build: (_) => pw.Center(child: pw.Text('PDF conversion integration test')),
      ));
      final bytes = Uint8List.fromList(await source.save());
      expect(await PdfToDocumentService.readPageCount(bytes), 1);
      final converted = await PdfToDocumentService.convert(
        bytes,
        sourceName: 'integration.pdf',
        runOcr: false,
      );
      final writerText = converted.writerDelta
          .map((operation) => operation['insert'])
          .whereType<String>()
          .join();
      expect(converted.pageCount, 1);
      expect(writerText, contains('PDF conversion integration test'));
      expect(converted.docxBytes, isNotEmpty);
    });

    test('recovers Bangla text from a Writer-generated Bengali PDF', () async {
      final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
      final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
      final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
      final bytes = await WriterPdfExportService.build(
        title: 'Bangla Writer document',
        delta: <Map<String, dynamic>>[
          {'insert': 'বাংলা ভাষার PDF পরীক্ষা\n'},
        ],
        sansFontData: sans,
        serifFontData: serif,
        latinFontData: latin,
        pageFormat: PdfPageFormat.a4,
        marginTop: 54,
        marginBottom: 54,
        marginLeft: 54,
        marginRight: 54,
      );
      final converted = await PdfToDocumentService.convert(
        bytes,
        sourceName: 'bangla-document.pdf',
        runOcr: false,
      );
      final writerText = converted.writerDelta
          .map((operation) => operation['insert'])
          .whereType<String>()
          .join();
      expect(writerText, contains('বাংলা ভাষার PDF পরীক্ষা'));
    });

    test('Writer-only PDF conversion skips unused DOCX packaging', () async {
      final source = pw.Document();
      source.addPage(
        pw.Page(
          build: (_) => pw.Center(
            child: pw.Text('Writer-only PDF conversion'),
          ),
        ),
      );
      final bytes = Uint8List.fromList(await source.save());
      final converted = await PdfToDocumentService.convert(
        bytes,
        sourceName: 'writer-only.pdf',
        runOcr: false,
        includeDocx: false,
      );
      expect(converted.docxBytes, isEmpty);
      expect(
        converted.writerDelta.map((op) => op['insert']).whereType<String>().join(),
        contains('Writer-only PDF conversion'),
      );
    });

    test('builds a real editable DOCX from Bangla and English OCR text', () async {
      final bytes = await PdfToDocumentService.buildDocxFromPlainText(
        'বাংলা OCR লেখা\nEnglish OCR text',
      );
      expect(bytes, isNotEmpty);
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    });

    test('accepts supported image extensions without case sensitivity', () {
      expect(PdfToDocumentService.isSupportedImageName('scan.JPG'), isTrue);
      expect(PdfToDocumentService.isSupportedImageName('paper.png'), isTrue);
      expect(PdfToDocumentService.isSupportedImageName('photo.webp'), isTrue);
      expect(PdfToDocumentService.isSupportedImageName('file.pdf'), isFalse);
      expect(PdfToDocumentService.isSupportedImageName('file.txt'), isFalse);
    });
    test('validates actual image signatures against file extensions', () {
      expect(PdfToDocumentService.hasValidImageSignature(
        Uint8List.fromList([0xFF, 0xD8, 0xFF]), 'scan.jpg'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), 'scan.png'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(
        Uint8List.fromList([0xFF, 0xD8, 0xFF]), 'scan.png'), isFalse);
    });

    test('OCR rejects image bytes whose signature disagrees with the extension', () async {
      await expectLater(
        PdfToDocumentService.recognizeImageBytes(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00]),
          sourceName: 'spoofed.png',
        ),
        throwsFormatException,
      );
      await expectLater(
        PdfToDocumentService.recognizeImageBytes(
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
          sourceName: 'spoofed.jpg',
        ),
        throwsFormatException,
      );
    });

    test('calculates real mean word confidence from Tesseract hOCR', () {
      expect(
        PdfToDocumentService.confidenceFromHocr(
          "<span title='bbox 1 2 3 4; x_wconf 90'>hello</span>"
          "<span title='bbox 4 5 6 7; x_wconf 70'>world</span>",
        ),
        80,
      );
    });

    test('does not invent OCR confidence when hOCR has no valid word scores', () {
      expect(PdfToDocumentService.confidenceFromHocr('<html>no scores</html>'), isNull);
      expect(
        PdfToDocumentService.confidenceFromHocr(
          "<span title='x_wconf 101'>bad</span>",
        ),
        isNull,
      );
    });

    test('appends scanned-page OCR without dropping existing image embeds', () {
      final delta = PdfToDocumentService.appendOcrPagesToDelta(
        <Map<String, dynamic>>[
          <String, dynamic>{'insert': 'Selectable PDF text\n'},
          <String, dynamic>{'insert': <String, dynamic>{'image': 'page-image'}},
        ],
        <int, OcrRecognitionResult>{
          2: const OcrRecognitionResult(
            text: 'স্ক্যান পৃষ্ঠার লেখা',
            confidence: 91,
          ),
        },
      );
      expect(delta[0]['insert'], 'Selectable PDF text\n');
      expect(delta[1]['insert'], contains('image'));
      expect(delta.last['insert'], contains('Page 3'));
      expect(delta.last['insert'], contains('স্ক্যান পৃষ্ঠার লেখা'));
    });

    test('appends OCR paragraphs and keeps DOCX archive valid', () async {
      final original = await PdfToDocumentService.buildDocxFromPlainText(
        'Original selectable text',
      );
      final appended = await PdfToDocumentService.appendOcrPagesToDocx(
        original,
        <int, OcrRecognitionResult>{
          1: const OcrRecognitionResult(text: 'বাংলা OCR appendix'),
        },
      );
      expect(PdfToDocumentService.isValidDocxBytes(appended), isTrue);
      expect(appended, isNotEmpty);
    });

    test('applies manual OCR corrections to Writer and DOCX without losing base text', () async {
      final baseDocx = await PdfToDocumentService.buildDocxFromPlainText(
        'Original selectable PDF text',
      );
      final baseDelta = PdfToDocumentService.plainTextToDelta(
        'Original selectable PDF text',
      );
      const recognized = <int, OcrRecognitionResult>{
        0: OcrRecognitionResult(text: 'Wrong OCR text', confidence: 72),
      };
      final withOcr = await PdfToDocumentService.appendOcrPagesToDocx(
        baseDocx,
        recognized,
      );
      final current = PdfConversionResult(
        title: 'Correction test',
        pageCount: 1,
        imageCount: 0,
        writerDelta: PdfToDocumentService.appendOcrPagesToDelta(
          baseDelta,
          recognized,
        ),
        docxBytes: withOcr,
        ocrUsed: true,
        baseDocxBytes: baseDocx,
        baseWriterDelta: baseDelta,
        ocrPages: recognized,
      );
      final corrected = await PdfToDocumentService.applyOcrCorrections(
        current,
        const {0: 'Corrected Bangla OCR text'},
      );
      final text = corrected.writerDelta
          .where((operation) => operation['insert'] is String)
          .map((operation) => operation['insert'] as String)
          .join();
      expect(text, contains('Original selectable PDF text'));
      expect(text, contains('Corrected Bangla OCR text'));
      expect(text, isNot(contains('Wrong OCR text')));
      expect(corrected.ocrPages[0]?.confidence, 72);
      expect(PdfToDocumentService.isValidDocxBytes(corrected.docxBytes), isTrue);
      final cleared = await PdfToDocumentService.applyOcrCorrections(
        corrected,
        const {0: ''},
      );
      final clearedText = cleared.writerDelta
          .where((operation) => operation['insert'] is String)
          .map((operation) => operation['insert'] as String)
          .join();
      expect(clearedText, contains('Original selectable PDF text'));
      expect(clearedText, isNot(contains('OCR — scanned PDF pages')));
    });

    test('cancels PDF OCR before rasterizing pages when requested', () async {
      final source = pw.Document();
      source.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text('Cancel OCR'))));
      final bytes = Uint8List.fromList(await source.save());
      final token = PdfOcrCancellationToken()..cancel();
      await expectLater(
        PdfToDocumentService.recognizePdfPagesWithConfidence(
          bytes,
          pageCount: 1,
          cancelToken: token,
        ),
        throwsA(isA<PdfOcrCancelledException>()),
      );
    });

    test('enforces the per-run OCR page selection limit', () {
      expect(
        () => PdfToDocumentService.parseOcrPageSelection('1-51', 100),
        throwsFormatException,
      );
    });

    test('parses inclusive OCR page ranges and removes duplicates', () {
      expect(
        PdfToDocumentService.parseOcrPageSelection('1-3, 3,5', 6),
        [0, 1, 2, 4],
      );
      expect(
        PdfToDocumentService.parseOcrPageSelection('', 6),
        isNull,
      );
    });

    test('rejects malformed and out-of-range OCR page selections', () {
      expect(
        () => PdfToDocumentService.parseOcrPageSelection('3-1', 6),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.parseOcrPageSelection('1,7', 6),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.parseOcrPageSelection('1,,2', 6),
        throwsFormatException,
      );
    });

    test('creates an empty editable paragraph for empty input', () {
      expect(PdfToDocumentService.plainTextToDelta('').single['insert'], '\n');
    });

    test('rejects PDFs larger than the conversion safety limit before parsing', () async {
      final oversized = Uint8List(PdfToDocumentService.maxPdfBytes + 1);
      await expectLater(
        PdfToDocumentService.convert(
          oversized,
          sourceName: 'oversized.pdf',
          runOcr: false,
        ),
        throwsFormatException,
      );
    });


    test('validates WEBP, BMP and both TIFF byte-order signatures', () {
      final webp = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00,
        0x57, 0x45, 0x42, 0x50,
      ]);
      final bmp = Uint8List.fromList([0x42, 0x4D, 0x00, 0x00]);
      final littleEndianTiff =
          Uint8List.fromList([0x49, 0x49, 0x2A, 0x00]);
      final bigEndianTiff =
          Uint8List.fromList([0x4D, 0x4D, 0x00, 0x2A]);

      expect(PdfToDocumentService.hasValidImageSignature(webp, 'scan.webp'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(bmp, 'scan.bmp'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(
        littleEndianTiff, 'scan.tif'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(
        bigEndianTiff, 'scan.tiff'), isTrue);
      expect(PdfToDocumentService.hasValidImageSignature(webp, 'scan.bmp'), isFalse);
      expect(PdfToDocumentService.hasValidImageSignature(bmp, 'scan.webp'), isFalse);
    });

    test('validates PDF page bounds and DOCX ZIP signatures', () {
      expect(() => PdfToDocumentService.validatePageCount(1), returnsNormally);
      expect(() => PdfToDocumentService.validatePageCount(1000), returnsNormally);
      expect(() => PdfToDocumentService.validatePageCount(0), throwsFormatException);
      expect(() => PdfToDocumentService.validatePageCount(1001), throwsFormatException);
      expect(
        PdfToDocumentService.isValidDocxBytes(
          Uint8List.fromList([0x50, 0x4B, 0x03, 0x04]),
        ),
        isTrue,
      );
      expect(
        PdfToDocumentService.isValidDocxBytes(
          Uint8List.fromList([0x50, 0x4B, 0x00, 0x00]),
        ),
        isFalse,
      );
    });


    test('validates PDF byte signature and size for reader input', () {
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List.fromList('%PDF-1.7'.codeUnits),
        ),
        returnsNormally,
      );
      expect(
        () => PdfToDocumentService.validatePdfBytes(Uint8List(0)),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List.fromList('%PDF-9.9'.codeUnits),
        ),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List.fromList('NOT A PDF'.codeUnits),
        ),
        throwsFormatException,
      );
      expect(
        () => PdfToDocumentService.validatePdfBytes(
          Uint8List(PdfToDocumentService.maxPdfBytes + 1),
        ),
        throwsFormatException,
      );
    });

  });
}
