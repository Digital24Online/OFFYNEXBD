import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_docx_export_service.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';
import 'package:offynexbd/lib/modules/writer/writer_table.dart';
import 'package:offynexbd/lib/modules/writer/writer_shapes.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_break.dart';

Future<List<int>> _validPngBytes() => File('assets/branding/offynexbd_app_icon.png').readAsBytes();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Writer DOCX export rejects invalid and over-limit decoded image dimensions', () {
    expect(
      () => WriterDocxExportService.validateImageDimensions(8000, 5000),
      returnsNormally,
    );
    for (final dimensions in [(0, 1), (1, 0), (-1, 10), (8001, 5000)]) {
      expect(
        () => WriterDocxExportService.validateImageDimensions(
          dimensions.$1,
          dimensions.$2,
        ),
        throwsA(isA<FormatException>()),
      );
    }
  });
  test('Writer DOCX export produces a valid Office document with formatted text', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'বাংলা Report',
      pageLayout: {'pageSize': 'A5', 'orientation': 'Landscape', 'top': 0.5, 'bottom': 0.75, 'left': 1.0, 'right': 1.25},
      headerText: 'পরীক্ষার Header · {page}/{pages} · { PAGE }/{NUMPAGES}',
      footerText: 'Footer text · {page} of {pages}',
      delta: [
        {'insert': 'শিরোনাম\n', 'attributes': {'header': 1}},
        {'insert': 'বাংলা ও English ', 'attributes': {'bold': true}},
        {'insert': 'লেখা', 'attributes': {'italic': true, 'color': '#123456'}},
        {'insert': 'Custom font text', 'attributes': {'font': 'SolaimanLipi'}},
        {'insert': 'বাংলা ফন্টের লেখা', 'attributes': {'font': 'সোলাইমানলিপি'}},
        {'insert': '\nশেষ অনুচ্ছেদ\n'},
      ],
    );

    expect(bytes.length, greaterThan(1000));
    expect(bytes[0], 0x50);
    expect(bytes[1], 0x4B);
    final archive = ZipDecoder().decodeBytes(bytes);
    final documentXml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(documentXml, contains('<w:pgSz w:w="11906" w:h="8391" w:orient="landscape"/>'));
    expect(documentXml, contains('w:top="720"'));
    expect(documentXml, contains('<w:header w:type="default"'));
    expect(documentXml, contains('<w:footer w:type="default"'));
    expect(documentXml, contains('Custom font text'));
    expect(documentXml, contains('w:ascii="SolaimanLipi"'));
    expect(documentXml, contains('w:eastAsia="SolaimanLipi"'));
    expect(documentXml, contains('w:cs="SolaimanLipi"'));
    expect(documentXml, contains('w:cs="সোলাইমানলিপি"'));
    final headerXml = utf8.decode(archive.findFile('word/header1.xml')!.readBytes()!);
    final footerXml = utf8.decode(archive.findFile('word/footer1.xml')!.readBytes()!);
    expect(headerXml, contains('পরীক্ষার Header'));
    expect(headerXml, contains('w:instr=" PAGE "'));
    expect(headerXml, contains('w:instr=" NUMPAGES "'));
    expect(RegExp('w:instr=" PAGE "').allMatches(headerXml).length, 2);
    expect(RegExp('w:instr=" NUMPAGES "').allMatches(headerXml).length, 2);
    expect(footerXml, contains('Footer text'));
    expect(footerXml, contains('w:instr=" PAGE "'));
    expect(footerXml, contains('w:instr=" NUMPAGES "'));
  });

  test('DOCX export converts Writer pixel size back to the original point size', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Font size fidelity',
      delta: [
        {'insert': 'Sixteen point text', 'attributes': {'size': '21.33'}},
        {'insert': '\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final documentXml = utf8.decode(
      archive.findFile('word/document.xml')!.readBytes()!,
    );
    expect(documentXml, contains('w:sz w:val="32"'));
    expect(documentXml, contains('w:szCs w:val="32"'));
  });

  test('DOCX export writes paragraph spacing, line height and alignment to Word XML', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Paragraph metrics',
      delta: [
        {'insert': 'Measured paragraph\n', 'attributes': {'spaceBefore': 12, 'spaceAfter': 18, 'lineHeight': 1.5, 'align': 'justify'}},
        {'insert': 'Second paragraph\n', 'attributes': {'spaceAfter': 6, 'align': 'center'}},
        {'insert': 'Canonical line-height paragraph\n', 'attributes': {'line-height': 2.0}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('<w:spacing w:before="240" w:after="360" w:line="360" w:lineRule="auto"/>'));
    expect(document, contains('<w:jc w:val="both"/>'));
    expect(document, contains('<w:spacing w:after="120"/>'));
    expect(document, contains('<w:spacing w:line="480" w:lineRule="auto"/>'));
    expect(document, contains('<w:jc w:val="center"/>'));
    expect(document, isNot(contains('OFFYNEXBD_WRITER_PARAGRAPH_')));
  });

  test('DOCX exports paragraph spacing preserved in Quill style metadata', () async {
    final style = encodeWriterParagraphMetrics(
      const {},
      {'spaceBefore': 8.0, 'spaceAfter': 16.0},
    );
    final bytes = await WriterDocxExportService.build(
      title: 'Preserved paragraph spacing',
      delta: [
        {'insert': 'Spaced paragraph\n', 'attributes': {'style': style}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('w:before="160"'));
    expect(document, contains('w:after="320"'));
  });

  test('Writer DOCX export preserves heading levels four through six', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Heading levels',
      delta: [
        {'insert': 'Heading four\n', 'attributes': {'header': 4}},
        {'insert': 'Heading five\n', 'attributes': {'header': 5}},
        {'insert': 'Heading six\n', 'attributes': {'header': 6}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('<w:pStyle w:val="Heading4"/>'));
    expect(document, contains('<w:pStyle w:val="Heading5"/>'));
    expect(document, contains('<w:pStyle w:val="Heading6"/>'));
  });

  test('Writer DOCX export keeps consecutive numbered items in one numbering sequence', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'List test',
      delta: [
        {'insert': 'First\n', 'attributes': {'list': 'ordered'}},
        {'insert': 'Second\n', 'attributes': {'list': 'ordered'}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(RegExp(r'<w:numPr>').allMatches(document).length, 2);
    final ids = RegExp(r'<w:numId w:val="(\d+)"').allMatches(document).map((m) => m.group(1)).toSet();
    expect(ids.length, 1);
  });

  test('Writer DOCX export preserves nested list levels', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Nested list',
      delta: [
        {'insert': 'Parent one\n', 'attributes': {'list': 'ordered'}},
        {'insert': 'Nested child\n', 'attributes': {'list': 'bullet', 'indent': 1}},
        {'insert': 'Parent two\n', 'attributes': {'list': 'ordered'}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(RegExp(r'<w:numPr>').allMatches(document).length, 3);
    expect(document, contains('<w:ilvl w:val="1"/>'));
    expect(document, contains('<w:ilvl w:val="0"/>'));
  });

  test('Writer DOCX export preserves paragraph indentation', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Indented paragraphs',
      delta: [
        {'insert': 'Indented paragraph\n', 'attributes': {'indent': 2}},
        {'insert': 'Normal paragraph\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(
      archive.findFile('word/document.xml')!.readBytes()!,
    );
    expect(document, contains('Indented paragraph'));
    expect(document, contains('w:ind'));
    expect(document, contains('w:left='));
  });

  test('Writer DOCX export rejects missing local image instead of creating broken link', () async {
    expect(
      () => WriterDocxExportService.build(
        title: 'Image test',
        delta: [
          {'insert': {'image': '/missing/offynex-image.png'}},
        ],
      ),
      throwsA(isA<StateError>()),
    );
  });
  test('Writer DOCX export embeds local image bytes', () async {
    final pngBytes = await _validPngBytes();
    final directory = await Directory.systemTemp.createTemp('writer-docx-test-');
    try {
      final image = File('${directory.path}/pixel.png');
      await image.writeAsBytes(pngBytes);
      final bytes = await WriterDocxExportService.build(
        title: 'Image report',
        delta: [{'insert': {'image': image.path}}],
      );
      expect(bytes.length, greaterThan(1000));
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    } finally {
      await directory.delete(recursive: true);
    }
  });


  test('Writer DOCX export detects legacy image content by signature', () async {
    final directory = await Directory.systemTemp.createTemp('writer-docx-webp-');
    try {
      final image = File('${directory.path}/legacy.webp');
      await image.writeAsBytes(await File('assets/branding/offynexbd_app_icon.png').readAsBytes());
      final bytes = await WriterDocxExportService.build(
        title: 'Legacy image format',
        delta: [{'insert': {'image': image.path}}],
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      final embedded = archive.findFile('word/media/offynexbd-image-1.png');
      expect(embedded, isNotNull);
      final contentTypes = utf8.decode(
        archive.findFile('[Content_Types].xml')!.readBytes()!,
      );
      expect(contentTypes, contains('Extension="png" ContentType="image/png"'));
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('DOCX export handles Quill custom table shape and page-break embeds', () async {
    final table = WriterTableBlockEmbed.fromData({
      'rows': <List<String>>[['Custom DOCX table']],
      'headerRow': true,
    });
    final shape = WriterShapeEmbed.fromData({'type': 'arrow', 'text': 'Custom DOCX shape'});
    final pageBreak = WriterPageBreakEmbed().toJsonString();
    final bytes = await WriterDocxExportService.build(
      title: 'Custom embeds',
      delta: [
        {'insert': {'custom': table.toJsonString()}},
        {'insert': '\n'},
        {'insert': {'custom': shape.toJsonString()}},
        {'insert': {'custom': pageBreak}},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(xml, contains('Custom DOCX table'));
    expect(xml, contains('Custom DOCX shape'));
    expect(xml, contains('w:type="page"'));
  });

  test('DOCX export preserves merged table cell spans', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Merged cells',
      delta: [
        {'insert': {
          'offynexbd-writer-table': jsonEncode({
            'rows': [['Wide', '', 'Top'], ['', '', 'Bottom']],
            'merges': [
              {'row': 0, 'column': 0, 'rowSpan': 1, 'columnSpan': 2},
              {'row': 0, 'column': 2, 'rowSpan': 2, 'columnSpan': 1},
            ],
          }),
        }},
        {'insert': '\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('gridSpan'));
    expect(document, contains('vMerge'));
  });

  test('DOCX export does not duplicate a title already present as the first body paragraph', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Annual Report',
      delta: [
        {'insert': 'Annual Report\n', 'attributes': {'header': 1}},
        {'insert': 'Body text\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(RegExp(r'Annual Report').allMatches(document).length, 1);
    expect(document, contains('<w:pStyle w:val="Heading1"/>'));
  });

  test('DOCX export still adds the document title when the body starts with different text', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Annual Report',
      delta: [{'insert': 'Introduction\n'}],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(RegExp(r'Annual Report').allMatches(document).length, 1);
    expect(document, contains('Introduction'));
  });

  test('DOCX export writes a real Word hard page break', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Page break test',
      delta: [
        {'insert': 'Before\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'After\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('<w:br w:type="page"/>'));
    expect(document, isNot(contains('OFFYNEXBD_WRITER_PAGE_BREAK')));
  });
  test('DOCX table export applies no-wrap only to selected tables and keeps explicit line breaks', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'No-wrap table',
      delta: [
        {'insert': {
          'offynexbd-writer-table': jsonEncode({
            'rows': [['Wrapping stays enabled']],
            'wrapText': true,
          }),
        }},
        {'insert': {
          'offynexbd-writer-table': jsonEncode({
            'rows': [['First line\nSecond line', 'Second cell']],
            'wrapText': false,
          }),
        }},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(document, contains('Wrapping stays enabled'));
    expect(document, contains('First line'));
    expect(document, contains('Second line'));
    expect(document, contains('<w:br/>'));
    expect(RegExp(r'<w:noWrap/>').allMatches(document).length, 2);
  });
  test('DOCX refreshes live page fields when opened in Word-compatible editors', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Page field refresh',
      headerText: 'Header {page} of {pages}',
      footerText: 'Footer {page} of {pages}',
      delta: [{'insert': 'Body text\n'}],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final header = utf8.decode(archive.findFile('word/header1.xml')!.readBytes()!);
    final footer = utf8.decode(archive.findFile('word/footer1.xml')!.readBytes()!);
    final settings = utf8.decode(archive.findFile('word/settings.xml')!.readBytes()!);
    final relationships = utf8.decode(
      archive.findFile('word/_rels/document.xml.rels')!.readBytes()!,
    );

    expect(header, contains('<w:fldSimple w:instr=" PAGE "'));
    expect(header, contains('<w:fldSimple w:instr=" NUMPAGES "'));
    expect(footer, contains('<w:fldSimple w:instr=" PAGE "'));
    expect(footer, contains('<w:fldSimple w:instr=" NUMPAGES "'));
    expect(settings, contains('<w:updateFields w:val="true"/>'));
    expect(
      relationships,
      contains('/officeDocument/2006/relationships/settings'),
    );
  });

  test('DOCX field refresh normalizes self-closing and paired settings elements', () {
    const paired = '<w:settings><w:updateFields w:val="false"></w:updateFields></w:settings>';
    const selfClosing = '<w:settings><w:updateFields w:val="false"/></w:settings>';
    const missing = '<w:settings></w:settings>';

    for (final input in [paired, selfClosing, missing]) {
      final updated = WriterDocxExportService.ensureFieldUpdatesEnabled(input);
      expect(updated, contains('<w:updateFields w:val="true"/>'));
      expect(RegExp(r'<w:updateFields\b').allMatches(updated).length, 1);
      expect(updated, isNot(contains('</w:updateFields>')));
    }

    expect(
      () => WriterDocxExportService.ensureFieldUpdatesEnabled('<w:settings>'),
      throwsFormatException,
    );
  });

  test('Writer DOCX exports aligned editable shape geometry and label', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Shape export',
      delta: [
        {'insert': {'offynexbd-writer-shape': jsonEncode({
          'type': 'roundedRectangle', 'width': 220, 'height': 100,
          'alignment': 'center', 'textAlignment': 'right', 'fillColor': 0xFFEAF2FF,
          'strokeColor': 0xFF2457A6, 'strokeWidth': 2,
          'text': 'Centered shape label',
        })}},
        {'insert': '\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(xml, contains('Centered shape label'));
    expect(xml.toUpperCase(), contains('EAF2FF'));
    expect(xml.toUpperCase(), contains('W:JC W:VAL="END"'));
  });

  test('DOCX exports rotated line and arrow shape elements', () async {
    final bytes = await WriterDocxExportService.build(
      title: 'Rotated line and arrow',
      delta: [
        {'insert': {'offynexbd-writer-shape': jsonEncode({
          'type': 'line', 'width': 180, 'height': 2,
          'rotation': 35, 'strokeColor': 0xFF2457A6,
          'strokeWidth': 3, 'fillColor': 0x00000000,
        })}},
        {'insert': '\n'},
        {'insert': {'offynexbd-writer-shape': jsonEncode({
          'type': 'arrow', 'width': 160, 'height': 2,
          'rotation': -25, 'strokeColor': 0xFF2457A6,
          'strokeWidth': 2, 'fillColor': 0x00000000,
        })}},
        {'insert': '\n'},
      ],
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    expect(xml, contains('➜'));
  });

  test('DOCX image export preserves escaped Bengali alternative text', () async {
    final pngBytes = await _validPngBytes();
    final directory = await Directory.systemTemp.createTemp('offynex-docx-alt-');
    addTearDown(() => directory.delete(recursive: true));
    final image = File('${directory.path}/pixel.png');
    await image.writeAsBytes(pngBytes);
    final bytes = await WriterDocxExportService.build(
      title: 'Alt text',
      delta: [{'insert': {'image': image.path}}],
      imageAltTexts: {image.path: 'বাংলা "ছবি" & দৃশ্য'},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    final relationships = utf8.decode(
      archive.findFile('word/_rels/document.xml.rels')!.readBytes()!,
    );
    final contentTypes = utf8.decode(
      archive.findFile('[Content_Types].xml')!.readBytes()!,
    );

    expect(xml, contains('<w:drawing>'));
    // The 1×1 PNG must remain square when fitted to the 5×3 inch box.
    expect(xml, contains('<wp:extent cx="2743200" cy="2743200"/>'));
    expect(xml, contains('descr="বাংলা &quot;ছবি&quot; &amp; দৃশ্য"'));
    expect(
      archive.findFile('word/media/offynexbd-image-1.png'),
      isNotNull,
    );
    expect(
      relationships,
      contains('Target="media/offynexbd-image-1.png"'),
    );
    expect(
      contentTypes,
      contains('Extension="png" ContentType="image/png"'),
    );
  });
  test('DOCX image export assigns unique media and relationship IDs to repeated images', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-docx-multi-image-');
    addTearDown(() => directory.delete(recursive: true));
    final pngBytes = await _validPngBytes();
    final first = File('${directory.path}/first.png');
    final second = File('${directory.path}/second.png');
    await first.writeAsBytes(pngBytes);
    await second.writeAsBytes(pngBytes);

    final bytes = await WriterDocxExportService.build(
      title: 'Two images',
      delta: [
        {'insert': {'image': first.path}},
        {'insert': '\n'},
        {'insert': {'image': second.path}},
      ],
      imageAltTexts: {
        first.path: 'First image',
        second.path: 'Second image',
      },
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.readBytes()!);
    final relationships = utf8.decode(
      archive.findFile('word/_rels/document.xml.rels')!.readBytes()!,
    );

    expect(RegExp(r'<w:drawing>').allMatches(xml).length, 2);
    expect(xml, contains('descr="First image"'));
    expect(xml, contains('descr="Second image"'));
    expect(
      archive.findFile('word/media/offynexbd-image-1.png'),
      isNotNull,
    );
    expect(
      archive.findFile('word/media/offynexbd-image-2.png'),
      isNotNull,
    );
    expect(
      RegExp(r'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image"')
          .allMatches(relationships).length,
      2,
    );
    expect(
      RegExp(r'r:embed="rId\d+"').allMatches(xml).length,
      2,
    );
  });

}
