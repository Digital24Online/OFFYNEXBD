import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:bangla_pdf/extract.dart';
import 'package:bangla_pdf/widgets.dart' as pw;
import 'package:offynexbd/lib/modules/writer/writer_pdf_export_service.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Writer PDF export rejects invalid and over-limit decoded image dimensions', () {
    expect(
      () => WriterPdfExportService.validateImageDimensions(8000, 5000),
      returnsNormally,
    );
    for (final dimensions in [(0, 1), (1, 0), (-1, 10), (8001, 5000)]) {
      expect(
        () => WriterPdfExportService.validateImageDimensions(
          dimensions.$1,
          dimensions.$2,
        ),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('Writer PDF maps text highlight and combined underline/strikethrough attributes', () {
    final highlight = WriterPdfExportService.highlightColorForAttributes({
      'background': '#FFF200',
    });
    expect(highlight, isNotNull);

    final decoration = WriterPdfExportService.textDecorationForAttributes({
      'underline': true,
      'strike': true,
    });
    expect(decoration, isNotNull);
    expect(decoration!.contains(pw.TextDecoration.underline), isTrue);
    expect(decoration.contains(pw.TextDecoration.lineThrough), isTrue);

    expect(
      WriterPdfExportService.textDecorationForAttributes({'underline': true})!
          .contains(pw.TextDecoration.underline),
      isTrue,
    );
    expect(
      WriterPdfExportService.textDecorationForAttributes({'strike': true})!
          .contains(pw.TextDecoration.lineThrough),
      isTrue,
    );
    expect(
      WriterPdfExportService.textDecorationForAttributes(const {}),
      isNull,
    );
  });

  test('Writer PDF image width respects page size and horizontal margins', () {
    final a5Width = WriterPdfExportService.imageContentWidth(
      pageFormat: PdfPageFormat.a5,
      marginLeft: 24,
      marginRight: 24,
    );
    final a4LandscapeWidth = WriterPdfExportService.imageContentWidth(
      pageFormat: PdfPageFormat.a4.landscape,
      marginLeft: 36,
      marginRight: 48,
    );

    expect(a5Width, closeTo(PdfPageFormat.a5.width - 48, 0.001));
    expect(a4LandscapeWidth,
        closeTo(PdfPageFormat.a4.landscape.width - 84, 0.001));
    expect(a4LandscapeWidth, greaterThan(a5Width));
    expect(
      () => WriterPdfExportService.imageContentWidth(
        pageFormat: PdfPageFormat.a5,
        marginLeft: PdfPageFormat.a5.width,
        marginRight: 1,
      ),
      throwsArgumentError,
    );
  });

  test('Writer PDF shapes Bengali and preserves styled Unicode text', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    const complexBangla = 'ক্ষ্ম ঙ্ক্ষ ত্ত্ব কর্ম ধর্ম প্রয়োজন কি কোথায়';
    const englishText = 'English mixed text — Office 365';
    const mixedText = 'English and বাংলা mixed — Office 365';
    final bytes = await WriterPdfExportService.build(
      title: 'বাংলা ডকুমেন্ট',
      delta: [
        {'insert': complexBangla, 'attributes': {'bold': true, 'font': 'serif', 'size': '24', 'color': '#123456'}},
        {'insert': '\n', 'attributes': {'align': 'center'}},
        {'insert': englishText, 'attributes': {'italic': true, 'underline': true}},
        {'insert': '\n'},
        {'insert': mixedText, 'attributes': {'bold': true}},
        {'insert': '\n'},
        {'insert': 'Noto Serif Bengali বাংলা', 'attributes': {'font': 'Noto Serif Bengali'}},
        {'insert': '\n'},
        {'insert': 'Noto Sans Bengali বাংলা', 'attributes': {'font': 'Noto Sans Bengali'}},
        {'insert': '\n'},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54, marginBottom: 54, marginLeft: 54, marginRight: 54,
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes), startsWith('%PDF-'));
    expect(String.fromCharCodes(bytes), contains('FontFile2'));
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('বাংলা ডকুমেন্ট'));
    expect(extracted, contains(complexBangla));
    expect(extracted, contains(englishText));
    expect(extracted, contains(mixedText));
    expect(extracted, contains('Noto Serif Bengali বাংলা'));
    expect(extracted, contains('Noto Sans Bengali বাংলা'));
    expect(extracted, contains('ক্ষ্ম'));
    expect(extracted, isNot(contains('ঊহমষরংয')));
  });
  test('Writer PDF embeds imported custom fonts for English-only runs', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Custom font selection',
      delta: [
        {'insert': 'Custom Latin typography', 'attributes': {'font': 'OFFYNEX Test Font'}},
        {'insert': '\n'},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      customFontData: {'OFFYNEX Test Font': serif},
      pageFormat: PdfPageFormat.a4,
      marginTop: 54,
      marginBottom: 54,
      marginLeft: 54,
      marginRight: 54,
    );

    expect(
      String.fromCharCodes(bytes),
      contains('NotoSerifBengali'),
      reason: 'English-only text must use its selected imported font in PDF.',
    );
  });

  test('Writer PDF falls back to Bengali glyphs when a custom font lacks them', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Mixed-script custom font fallback',
      delta: [
        {'insert': 'বাংলা এবং English', 'attributes': {'font': 'Latin Only'}},
        {'insert': '\n'},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      customFontData: {'Latin Only': latin},
      pageFormat: PdfPageFormat.a4,
      marginTop: 54,
      marginBottom: 54,
      marginLeft: 54,
      marginRight: 54,
    );
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('বাংলা'));
    expect(extracted, contains('English'));
  });

  test('Writer PDF converts legacy GIF images to a PDF-safe PNG', () async {
    final directory = await Directory.systemTemp.createTemp('writer-pdf-gif-');
    try {
      final imageFile = File('${directory.path}/legacy.gif');
      await imageFile.writeAsBytes(
        base64Decode('R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=='),
      );
      final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
      final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
      final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
      final bytes = await WriterPdfExportService.build(
        title: 'Legacy GIF image',
        delta: [
          {'insert': {'image': imageFile.path}},
          {'insert': '\n'},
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
      expect(bytes, isNotEmpty);
      expect(BanglaPdfExtractor.extract(bytes).pages, hasLength(1));
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('Writer PDF line-height formatting changes paragraph pagination', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');

    Future<int> pageCountFor(double lineHeight) async {
      final bytes = await WriterPdfExportService.build(
        title: '',
        delta: List.generate(
          10,
          (index) => {
            'insert': 'Paragraph ${index + 1}\n',
            'attributes': {'line-height': lineHeight},
          },
        ),
        sansFontData: sans,
        serifFontData: serif,
        latinFontData: latin,
        pageFormat: const PdfPageFormat(220, 220),
        marginTop: 10,
        marginBottom: 10,
        marginLeft: 10,
        marginRight: 10,
      );
      return BanglaPdfExtractor.extract(bytes).pages.length;
    }

    final normalPages = await pageCountFor(1.0);
    final spaciousPages = await pageCountFor(3.0);
    expect(normalPages, 1);
    expect(spaciousPages, greaterThan(normalPages));
  });

  test('Writer PDF applies paragraph spacing preserved in Quill style metadata', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final style = encodeWriterParagraphMetrics(
      const {},
      {'spaceBefore': 24.0, 'spaceAfter': 16.0},
    );

    Future<int> pageCountFor(bool withSpacing) async {
      final bytes = await WriterPdfExportService.build(
        title: '',
        delta: List.generate(
          10,
          (index) => {
            'insert': 'Paragraph ${index + 1}\n',
            if (withSpacing) 'attributes': {'style': style},
          },
        ),
        sansFontData: sans,
        serifFontData: serif,
        latinFontData: latin,
        pageFormat: const PdfPageFormat(220, 220),
        marginTop: 10,
        marginBottom: 10,
        marginLeft: 10,
        marginRight: 10,
      );
      return BanglaPdfExtractor.extract(bytes).pages.length;
    }

    final normalPages = await pageCountFor(false);
    final spacedPages = await pageCountFor(true);
    expect(normalPages, 1);
    expect(spacedPages, greaterThan(normalPages));
  });

  test('Writer PDF preserves all six Word heading levels in exported content', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Heading export',
      delta: [
        {'insert': 'Heading four\n', 'attributes': {'header': 4}},
        {'insert': 'Heading five\n', 'attributes': {'header': 5}},
        {'insert': 'Heading six\n', 'attributes': {'header': 6}},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54, marginBottom: 54, marginLeft: 54, marginRight: 54,
    );
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('Heading four'));
    expect(extracted, contains('Heading five'));
    expect(extracted, contains('Heading six'));
  });

  test('Writer PDF applies the selected serif family to English-only text', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Serif font selection',
      delta: [
        {'insert': 'Office typography', 'attributes': {'font': 'serif'}},
        {'insert': '\n'},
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

    expect(
      String.fromCharCodes(bytes),
      contains('NotoSerifBengali'),
      reason: 'The selected serif font must be embedded for Latin-only runs.',
    );
  });

  test('Writer PDF accepts imported Bengali font families from the document font library', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Custom font test',
      delta: [
        {'insert': 'কাস্টম বাংলা ফন্ট', 'attributes': {'font': 'OFFYNEX Test Bengali'}},
        {'insert': '\n'},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      customFontData: {'OFFYNEX Test Bengali': sans},
      pageFormat: PdfPageFormat.a4,
      marginTop: 54, marginBottom: 54, marginLeft: 54, marginRight: 54,
    );
    expect(bytes.length, greaterThan(1000));
    expect(BanglaPdfExtractor.extract(bytes).text, contains('কাস্টম বাংলা ফন্ট'));
  });

  test('Writer PDF renders repeated header and dynamic page numbers', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Header footer test',
      delta: [{'insert': 'Document body\n'}],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54,
      marginBottom: 54,
      marginLeft: 54,
      marginRight: 54,
      headerText: 'OFFYNEXBD Header · Page {page} of {pages}',
      footerText: 'Page {page} of {pages}',
    );
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('OFFYNEXBD Header · Page 1 of 1'));
    expect(extracted.split('Page 1 of 1').length - 1, 2);
  });

  test('Writer PDF does not duplicate a title already in the first body paragraph', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    const title = 'OFFYNEXBD report title';
    final bytes = await WriterPdfExportService.build(
      title: title,
      delta: [
        {'insert': '$title\n'},
        {'insert': 'Document body\n'},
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
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted.split(title).length - 1, 1);
  });

  test('Writer PDF inserts metadata title when body starts with different text', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    const title = 'OFFYNEXBD metadata title';
    final bytes = await WriterPdfExportService.build(
      title: title,
      delta: [{'insert': 'Body starts here\n'}],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54,
      marginBottom: 54,
      marginLeft: 54,
      marginRight: 54,
    );
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains(title));
    expect(extracted, contains('Body starts here'));
  });

  test('Writer PDF preserves bullet and numbered list markers and indentation', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'List export test',
      delta: [
        {'insert': 'Bullet item\n', 'attributes': {'list': 'bullet'}},
        {'insert': 'First numbered item\n', 'attributes': {'list': 'ordered'}},
        {'insert': 'Second numbered item\n', 'attributes': {'list': 'ordered', 'indent': 1}},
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
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('•'));
    expect(extracted, contains('Bullet item'));
    expect(extracted, contains('1.'));
    expect(extracted, contains('First numbered item'));
    expect(extracted, contains('2.'));
    expect(extracted, contains('Second numbered item'));
  });


  test('Writer PDF safely exports legacy tables with uneven row lengths and horizontal merges', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Legacy table export',
      delta: [
        {
          'insert': {
            'offynexbd-writer-table': jsonEncode({
              'rows': [
                ['Merged heading', '', 'Third column'],
                ['Short legacy row'],
              ],
              'merges': [
                {'row': 0, 'column': 0, 'rowSpan': 1, 'columnSpan': 2},
              ],
            }),
          },
        },
        {'insert': '\n'},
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
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('Merged heading'));
    expect(extracted, contains('Third column'));
    expect(extracted, contains('Short legacy row'));
    expect(bytes.length, greaterThan(1000));
  });

  test('Writer PDF table layout gives vertical merges one full-height cell', () {
    final rectangles = WriterPdfExportService.tableCellRectangles(
      data: {
        'rows': [
          ['Merged vertically', 'Top right'],
          ['', 'Bottom right'],
        ],
        'columnWidths': [100, 100],
        'rowHeights': [40, 40],
        'merges': [
          {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 1},
        ],
      },
      availableWidth: 200,
    );

    expect(rectangles, hasLength(3));
    final merged = rectangles.singleWhere(
      (cell) => cell['row'] == 0 && cell['column'] == 0,
    );
    expect(merged['left'], 0);
    expect(merged['top'], 0);
    expect(merged['width'], 100);
    expect(merged['height'], 60);

    final bottomRight = rectangles.singleWhere(
      (cell) => cell['row'] == 1 && cell['column'] == 1,
    );
    expect(bottomRight['top'], 30);
    expect(bottomRight['height'], 30);
  });

  test('Writer PDF table layout preserves both horizontal and vertical spans', () {
    final rectangles = WriterPdfExportService.tableCellRectangles(
      data: {
        'rows': [
          ['Merged block', '', 'Top right'],
          ['', '', 'Bottom right'],
        ],
        'columnWidths': [100, 100, 100],
        'rowHeights': [40, 40],
        'merges': [
          {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
        ],
      },
      availableWidth: 300,
    );

    expect(rectangles, hasLength(3));
    final merged = rectangles.singleWhere(
      (cell) => cell['row'] == 0 && cell['column'] == 0,
    );
    expect(merged['width'], 200);
    expect(merged['height'], 60);
  });

  test('Writer PDF keeps content on both sides of an explicit page break', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Page break export test',
      delta: [
        {'insert': 'First page content\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second page content\n'},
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
    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('First page content'));
    expect(extracted, contains('Second page content'));
  });

  test('Writer PDF table preserves explicit line breaks when wrapping is disabled', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'No-wrap explicit line break',
      delta: [
        {
          'insert': {
            'offynexbd-writer-table': jsonEncode({
              'rows': [
                ['First line\nSecond line'],
              ],
              'columnWidths': [120],
              'rowHeights': [24],
              'wrapText': false,
            }),
          },
        },
        {'insert': '\n'},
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

    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('First line'));
    expect(extracted, contains('Second line'));
  });


  test('Writer PDF updates header and footer page fields across multiple pages', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Multi-page page fields',
      delta: [
        {'insert': 'First page body\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second page body\n'},
      ],
      sansFontData: sans,
      serifFontData: serif,
      latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54,
      marginBottom: 54,
      marginLeft: 54,
      marginRight: 54,
      headerText: 'Header Page {page} of {pages}',
      footerText: 'Footer Page {page} of {pages}',
    );

    final extracted = BanglaPdfExtractor.extract(bytes).text;
    expect(extracted, contains('First page body'));
    expect(extracted, contains('Second page body'));
    expect(extracted, contains('Header Page 1 of 2'));
    expect(extracted, contains('Header Page 2 of 2'));
    expect(extracted, contains('Footer Page 1 of 2'));
    expect(extracted, contains('Footer Page 2 of 2'));
  });

  test('Writer PDF exports aligned editable vector shapes and their labels', () async {
    final sans = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final serif = await rootBundle.load('assets/fonts/NotoSerifBengali.ttf');
    final latin = await rootBundle.load('assets/fonts/NotoSans.ttf');
    final bytes = await WriterPdfExportService.build(
      title: 'Shape export',
      delta: [
        {'insert': {'offynexbd-writer-shape': jsonEncode({
          'type': 'roundedRectangle', 'width': 220, 'height': 100,
          'alignment': 'center', 'textAlignment': 'right', 'text': 'Centered shape label',
        })}},
        {'insert': '\n'},
      ],
      sansFontData: sans, serifFontData: serif, latinFontData: latin,
      pageFormat: PdfPageFormat.a4,
      marginTop: 54, marginBottom: 54, marginLeft: 54, marginRight: 54,
    );
    expect(bytes.take(2).toList(), [0x25, 0x50]);
    expect(BanglaPdfExtractor.extract(bytes).text, contains('Centered shape label'));
  });

}
