import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_document_format_service.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_break.dart';
import 'package:offynexbd/lib/modules/writer/writer_shapes.dart';
import 'package:offynexbd/lib/modules/writer/writer_table.dart';

Uint8List makeZip(Map<String, String> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Map<String, dynamic> tableData(WriterImportedDocument document) {
  final operation = document.delta.firstWhere((item) =>
      item['insert'] is Map &&
      (item['insert'] as Map).containsKey('offynexbd-writer-table'));
  return jsonDecode((operation['insert'] as Map)['offynexbd-writer-table'] as String)
      as Map<String, dynamic>;
}

Map<String, dynamic> paragraphBlock(WriterImportedDocument document, String text) {
  final textIndex = document.delta.indexWhere(
    (operation) => operation['insert'] == text,
  );
  if (textIndex < 0) throw StateError('Imported paragraph text not found: $text');
  for (var index = textIndex + 1; index < document.delta.length; index++) {
    if (document.delta[index]['insert'] == '\n') return document.delta[index];
    if (document.delta[index]['insert'] is Map) break;
  }
  throw StateError('Imported paragraph terminator not found: $text');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Writer document image dimensions enforce the 40-megapixel ceiling', () {
    expect(
      () => WriterDocumentFormatService.validateImageDimensions(8000, 5000),
      returnsNormally,
    );
    for (final dimensions in [(0, 1), (1, 0), (-1, 10), (8001, 5000)]) {
      expect(
        () => WriterDocumentFormatService.validateImageDimensions(
          dimensions.$1,
          dimensions.$2,
        ),
        throwsA(isA<FormatException>()),
      );
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('DOCX gridSpan keeps the logical table columns aligned', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body><w:tbl><w:tr>
            <w:tc><w:tcPr><w:gridSpan w:val="2"/></w:tcPr><w:p><w:r><w:t>Wide</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>Third</w:t></w:r></w:p></w:tc>
          </w:tr></w:tbl></w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'docx', imageDirectory: directory, title: 'Grid.docx',
    );
    expect(tableData(imported)['rows'], [['Wide', '', 'Third']]);
    expect(tableData(imported)['merges'], [
      {'row': 0, 'column': 0, 'rowSpan': 1, 'columnSpan': 2},
    ]);
  });

  test('DOCX import restores non-list paragraph indentation', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p><w:pPr><w:ind w:left="540"/></w:pPr><w:r><w:t>Indented two levels</w:t></w:r></w:p>
            <w:p><w:pPr><w:ind w:left="2700"/></w:pPr><w:r><w:t>Clamped indentation</w:t></w:r></w:p>
            <w:p><w:r><w:t>Normal paragraph</w:t></w:r></w:p>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-indent-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Indent.docx',
    );
    final indented = paragraphBlock(imported, 'Indented two levels');
    final clamped = paragraphBlock(imported, 'Clamped indentation');
    final normal = paragraphBlock(imported, 'Normal paragraph');
    expect((indented['attributes'] as Map)['indent'], 2);
    expect((clamped['attributes'] as Map)['indent'], 8);
    expect((normal['attributes'] as Map?)?.containsKey('indent') ?? false, isFalse);
  });

  test('DOCX import restores paragraph spacing and proportional line height', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p><w:pPr><w:spacing w:before="240" w:after="360" w:line="360" w:lineRule="auto"/></w:pPr><w:r><w:t>Styled spacing</w:t></w:r></w:p>
            <w:p><w:r><w:t>Plain paragraph</w:t></w:r></w:p>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-spacing-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'docx', imageDirectory: directory, title: 'Spacing.docx',
    );
    final attributes = paragraphBlock(imported, 'Styled spacing')['attributes'] as Map;
    expect(attributes['spaceBefore'], 12.0);
    expect(attributes['spaceAfter'], 18.0);
    expect(attributes['lineHeight'], 1.5);
    expect(
      (paragraphBlock(imported, 'Plain paragraph')['attributes'] as Map?)?.containsKey('lineHeight') ?? false,
      isFalse,
    );
  });

  test('ODT paragraph spacing and line height round-trip through styles', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:automatic-styles>
            <style:style style:name="P_Spacing" style:family="paragraph">
              <style:paragraph-properties fo:margin-top="12pt" fo:margin-bottom="18pt" fo:line-height="150%"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:p text:style-name="P_Spacing">Styled spacing</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-spacing-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'odt', imageDirectory: directory, title: 'Spacing.odt',
    );
    final attributes = paragraphBlock(imported, 'Styled spacing')['attributes'] as Map;
    expect(attributes['spaceBefore'], 12.0);
    expect(attributes['spaceAfter'], 18.0);
    expect(attributes['lineHeight'], 1.5);

    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Spacing round trip',
      delta: imported.delta,
      imageDirectory: directory,
      pageLayout: imported.pageLayout ?? const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('fo:margin-top="0.4233cm"'));
    expect(styles, contains('fo:margin-bottom="0.6350cm"'));
    expect(styles, contains('fo:line-height="150%"'));
  });

  test('ODT header and footer export Word-style PAGE and NUMPAGES aliases', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-page-fields-');
    addTearDown(() => directory.delete(recursive: true));
    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Page field aliases',
      delta: [{'insert': 'Body\\n'}],
      imageDirectory: directory,
      pageLayout: const {},
      headerText: 'পৃষ্ঠা { PAGE } / {NUMPAGES}',
      footerText: 'Page {page} / {pages}',
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('পৃষ্ঠা <text:page-number/> / <text:page-count/>'));
    expect(styles, contains('Page <text:page-number/> / <text:page-count/>'));
    expect(RegExp(r'<text:page-number/>').allMatches(styles).length, 2);
    expect(RegExp(r'<text:page-count/>').allMatches(styles).length, 2);
  });

  test('ODT export accepts canonical Quill line-height attributes', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-line-height-');
    addTearDown(() => directory.delete(recursive: true));
    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Canonical line height',
      delta: [
        {'insert': 'Double spaced paragraph\n', 'attributes': {'line-height': 2.0}},
      ],
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('fo:line-height="200%"'));
  });

  test('ODT export converts legacy WebP image paths to PNG', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-webp-');
    addTearDown(() => directory.delete(recursive: true));
    final image = File('${directory.path}/legacy.webp');
    await image.writeAsBytes(
      await File('assets/branding/offynexbd_app_icon.png').readAsBytes(),
    );
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Legacy image format',
      delta: [
        {'insert': {'image': image.path}},
        {'insert': '\n'},
      ],
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.findFile('Pictures/image_1.png'), isNotNull);
    final manifest = utf8.decode(
      archive.findFile('META-INF/manifest.xml')!.readBytes()!,
    );
    expect(manifest, contains('manifest:media-type="image/png"'));
  });

  test('ODT export keeps paragraph spacing stored in Quill style metadata', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-style-spacing-');
    addTearDown(() => directory.delete(recursive: true));
    final style = encodeWriterParagraphMetrics(
      const {},
      {'spaceBefore': 8.0, 'spaceAfter': 16.0},
    );
    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Preserved paragraph spacing',
      delta: [
        {'insert': 'Spaced paragraph\n', 'attributes': {'style': style}},
      ],
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('fo:margin-top="0.2822cm"'));
    expect(styles, contains('fo:margin-bottom="0.5644cm"'));
  });

  test('DOCX vMerge restart and continuation import as a vertical span', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body><w:tbl>
            <w:tr>
              <w:tc><w:tcPr><w:vMerge w:val="restart"/></w:tcPr><w:p><w:r><w:t>Vertical</w:t></w:r></w:p></w:tc>
              <w:tc><w:p><w:r><w:t>Top</w:t></w:r></w:p></w:tc>
            </w:tr>
            <w:tr>
              <w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc>
              <w:tc><w:p><w:r><w:t>Bottom</w:t></w:r></w:p></w:tc>
            </w:tr>
          </w:tbl></w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-vmerge-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'docx', imageDirectory: directory, title: 'Vertical.docx',
    );
    expect(tableData(imported)['merges'], [
      {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 1},
    ]);
    expect(tableData(imported)['rows'], [
      ['Vertical', 'Top'], ['', 'Bottom'],
    ]);
  });

  test('ODT column and row spans import as one merged rectangle', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
          <office:body><office:text><table:table>
            <table:table-row>
              <table:table-cell table:number-columns-spanned="2" table:number-rows-spanned="2"><text:p>Joined</text:p></table:table-cell>
              <table:covered-table-cell/>
              <table:table-cell><text:p>Top</text:p></table:table-cell>
            </table:table-row>
            <table:table-row>
              <table:covered-table-cell/>
              <table:covered-table-cell/>
              <table:table-cell><text:p>Bottom</text:p></table:table-cell>
            </table:table-row>
          </table:table></office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-span-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'odt', imageDirectory: directory, title: 'Merged.odt',
    );
    expect(tableData(imported)['merges'], [
      {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
    ]);
    expect(tableData(imported)['rows'], [
      ['Joined', '', 'Top'], ['', '', 'Bottom'],
    ]);
  });

  test('DOCX header and footer import live page number and page count fields', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document
          xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <w:body>
            <w:p><w:r><w:t>Body</w:t></w:r></w:p>
            <w:sectPr>
              <w:headerReference w:type="default" r:id="rIdHeader"/>
              <w:footerReference w:type="default" r:id="rIdFooter"/>
            </w:sectPr>
          </w:body>
        </w:document>
      ''',
      'word/_rels/document.xml.rels': '''
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rIdHeader" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>
          <Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>
        </Relationships>
      ''',
      'word/header1.xml': '''
        <w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:p>
            <w:r><w:t>Header &amp; </w:t></w:r>
            <w:fldSimple w:instr=" PAGE "><w:r><w:t>1</w:t></w:r></w:fldSimple>
          </w:p>
        </w:hdr>
      ''',
      'word/footer1.xml': '''
        <w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:p>
            <w:r><w:t>পৃষ্ঠা </w:t></w:r>
            <w:fldSimple w:instr=" PAGE "><w:r><w:t>1</w:t></w:r></w:fldSimple>
            <w:r><w:t> / মোট </w:t></w:r>
            <w:r><w:fldChar w:fldCharType="begin"/></w:r>
            <w:r><w:instrText xml:space="preserve"> NUMPAGES </w:instrText></w:r>
            <w:r><w:fldChar w:fldCharType="separate"/></w:r>
            <w:r><w:t>1</w:t></w:r>
            <w:r><w:fldChar w:fldCharType="end"/></w:r>
          </w:p>
        </w:ftr>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-page-fields-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Page fields.docx',
    );
    expect(imported.headerText, 'Header & {page}');
    expect(imported.footerText, 'পৃষ্ঠা {page} / মোট {pages}');
  });

  test('ODT header and footer export live page number and page count fields', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-page-fields-');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Page fields',
      delta: const [],
      imageDirectory: directory,
      pageLayout: {'pageSize': 'A4', 'orientation': 'Portrait'},
      headerText: 'Header & {page}',
      footerText: 'পৃষ্ঠা {page} / মোট {pages}',
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);

    expect(styles, contains('Header &amp; <text:page-number/>'));
    expect(styles, contains('পৃষ্ঠা <text:page-number/> / মোট <text:page-count/>'));
    expect(styles, isNot(contains('{page}')));
    expect(styles, isNot(contains('{pages}')));

    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Page fields.odt',
    );
    expect(imported.headerText, 'Header & {page}');
    expect(imported.footerText, 'পৃষ্ঠা {page} / মোট {pages}');
  });

  test('ODT export preserves Quill custom table shape and page-break embeds', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-custom-embeds-');
    addTearDown(() => directory.delete(recursive: true));
    final table = WriterTableBlockEmbed.fromData({
      'rows': <List<String>>[['Custom table cell']],
      'headerRow': true,
    });
    final shape = WriterShapeEmbed.fromData({'type': 'rectangle', 'text': 'Custom shape label'});
    final pageBreak = WriterPageBreakEmbed().toJsonString();
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Custom embeds',
      delta: [
        {'insert': {'custom': table.toJsonString()}},
        {'insert': '\n'},
        {'insert': {'custom': shape.toJsonString()}},
        {'insert': {'custom': pageBreak}},
      ],
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final content = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    expect(content, contains('Custom table cell'));
    expect(content, contains('Custom shape label'));
    expect(content, contains('OFFYNEXPageBreak'));
  });

  test('ODT export preserves editable Writer shape geometry and formatting', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-shape-');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Shape export',
      delta: [
        for (final type in ['ellipse', 'roundedRectangle', 'arrow', 'line', 'rectangle'])
          {
            'insert': {
              WriterShapeEmbed.embedType: jsonEncode({
                'type': type,
                'width': 320,
                'height': 160,
                'fillColor': 0xFFEAF2FF,
                'strokeColor': 0xFF2457A6,
                'strokeWidth': 3,
                'rotation': 15,
                'text': type == 'ellipse' ? 'বাংলা Shape' : '',
              }),
            },
          },
        {'insert': '\n'},
      ],
      imageDirectory: directory,
      pageLayout: {'pageSize': 'A4', 'orientation': 'Portrait'},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final content = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(content, contains('<draw:ellipse'));
    expect(content, contains('বাংলা Shape'));
    expect(content, contains('draw:transform="rotate('));
    expect(content, contains('svg:width='));
    expect(styles, contains('G_WriterShape1'));
    expect(styles, contains('#EAF2FF'));
    expect(styles, contains('#2457A6'));

    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'shape-round-trip.odt',
    );
    final importedShapes = imported.delta.where(
      (operation) => operation['insert'] is Map &&
          (operation['insert'] as Map).containsKey(WriterShapeEmbed.embedType),
    ).toList();
    expect(importedShapes, hasLength(5));
    final importedData = WriterShapeEmbed.decode(
      (importedShapes.first['insert'] as Map)[WriterShapeEmbed.embedType] as String,
    );
    final importedTypes = importedShapes.map((operation) =>
      WriterShapeEmbed.decode(
        (operation['insert'] as Map)[WriterShapeEmbed.embedType] as String,
      )['type'],
    ).toList();
    expect(importedTypes, ['ellipse', 'roundedRectangle', 'arrow', 'line', 'rectangle']);
    for (final operation in importedShapes) {
      final shape = WriterShapeEmbed.decode(
        (operation['insert'] as Map)[WriterShapeEmbed.embedType] as String,
      );
      expect(((shape['width'] as num).toDouble() - 320).abs(), lessThan(1));
      expect(((shape['height'] as num).toDouble() - 160).abs(), lessThan(1));
    }
    expect(importedData['type'], 'ellipse');
    expect(importedData['text'], 'বাংলা Shape');
    expect(((importedData['width'] as num).toDouble() - 320).abs(), lessThan(1));
    expect(((importedData['height'] as num).toDouble() - 160).abs(), lessThan(1));
    expect(importedData['fillColor'], 0xFFEAF2FF);
    expect(importedData['strokeColor'], 0xFF2457A6);
    expect(((importedData['strokeWidth'] as num).toDouble() - 3).abs(), lessThan(0.05));
    expect(((importedData['rotation'] as num).toDouble() - 15).abs(), lessThan(0.1));
  });

  test('ODT export writes merged-cell row and column spans', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-export-');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Merged table',
      delta: [
        {'insert': {
          'offynexbd-writer-table': jsonEncode({
            'rows': [['Merged', '', 'Right'], ['', '', 'Below']],
            'merges': [
              {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
            ],
          }),
        }},
        {'insert': '\n'},
      ],
      imageDirectory: directory,
      pageLayout: {'pageSize': 'A4', 'orientation': 'Portrait'},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final content = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    expect(content, contains('table:number-columns-spanned="2"'));
    expect(content, contains('table:number-rows-spanned="2"'));
    expect(content, contains('<table:covered-table-cell/>'));
  });

  test('ODT repeated rows and columns expand within table safety limits', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0">
          <office:body><office:text><table:table>
            <table:table-row table:number-rows-repeated="2">
              <table:table-cell table:number-columns-repeated="2"><text:p>A</text:p></table:table-cell>
              <table:covered-table-cell/>
            </table:table-row>
          </table:table></office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'odt', imageDirectory: directory, title: 'Repeated.odt',
    );
    expect(tableData(imported)['rows'], [
      ['A', 'A', ''], ['A', 'A', ''],
    ]);
  });
  test('DOCX import restores image alternative text from drawing metadata', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
          xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
          xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
          <w:body><w:p><w:r><w:drawing><wp:inline>
            <wp:docPr id="1" name="Picture 1" descr="বাংলা ছবি &amp; বর্ণনা"/>
            <a:graphic><a:graphicData><a:blip r:embed="rId1"/></a:graphicData></a:graphic>
          </wp:inline></w:drawing></w:r></w:p></w:body>
        </w:document>
      ''',
      'word/_rels/document.xml.rels': '''
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="image" Target="media/image1.png"/>
        </Relationships>
      ''',
      'word/media/image1.png': 'fake-image-bytes',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-alt-import-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'docx', imageDirectory: directory, title: 'Alt.docx',
    );
    final imagePath = (imported.delta.firstWhere((op) =>
      op['insert'] is Map && (op['insert'] as Map).containsKey('image'))['insert'] as Map)['image'] as String;
    expect(imported.imageAltTexts[imagePath], 'বাংলা ছবি & বর্ণনা');
  });

  test('ODT export preserves image alternative text and escapes XML', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-alt-export-');
    addTearDown(() => directory.delete(recursive: true));
    final image = File('${directory.path}/pixel.png');
    await image.writeAsBytes([1, 2, 3]);
    final bytes = await WriterDocumentFormatService.exportOdt(
      title: 'Alt text',
      delta: [{'insert': {'image': image.path}}, {'insert': '\n'}],
      imageDirectory: directory,
      pageLayout: {'pageSize': 'A4', 'orientation': 'Portrait'},
      imageAltTexts: {image.path: 'বাংলা "ছবি" & বর্ণনা'},
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    expect(xml, contains('draw:desc="বাংলা &quot;ছবি&quot; &amp; বর্ণনা"'));
  });

  test('ODT import restores image alternative text from draw:desc', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
          xmlns:xlink="http://www.w3.org/1999/xlink">
          <office:body><office:text><text:p>
            <draw:frame draw:desc="বাংলা ছবি &amp; বর্ণনা">
              <draw:image xlink:href="Pictures/image1.png"/>
            </draw:frame>
          </text:p></office:text></office:body>
        </office:document-content>
      ''',
      'Pictures/image1.png': 'fake-image-bytes',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-alt-import-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes, extension: 'odt', imageDirectory: directory, title: 'Alt.odt',
    );
    final imagePath = (imported.delta.firstWhere((op) =>
      op['insert'] is Map && (op['insert'] as Map).containsKey('image'))['insert'] as Map)['image'] as String;
    expect(imported.imageAltTexts[imagePath], 'বাংলা ছবি & বর্ণনা');
  });
  test('ODT paragraph indentation round-trips through automatic styles', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:automatic-styles>
            <style:style style:name="P_Indent_2" style:family="paragraph">
              <style:paragraph-properties fo:margin-left="0.95cm"/>
            </style:style>
            <style:style style:name="P_Indent_TooFar" style:family="paragraph">
              <style:paragraph-properties fo:margin-left="10cm"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:p text:style-name="P_Indent_2">Two levels</text:p>
            <text:p text:style-name="P_Indent_TooFar">Clamped</text:p>
            <text:p>Normal</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-indent-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Indent.odt',
    );
    Map<String, dynamic> paragraph(String text) =>
        paragraphBlock(imported, text);
    expect((paragraph('Two levels')['attributes'] as Map)['indent'], 2);
    expect((paragraph('Clamped')['attributes'] as Map)['indent'], 8);
    expect(
      (paragraph('Normal')['attributes'] as Map?)?.containsKey('indent') ?? false,
      isFalse,
    );

    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Indent round trip',
      delta: imported.delta,
      imageDirectory: directory,
      pageLayout: imported.pageLayout ?? const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final content = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(content, contains('xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"'));
    expect(content, contains('xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"'));
    expect(content, contains('text:style-name="P_Indent_2"'));
    expect(content, contains('text:style-name="P_Indent_8"'));
    expect(styles, contains('fo:margin-left="0.95250cm"'));
    expect(styles, contains('fo:margin-left="3.81000cm"'));

    final roundTripped = await WriterDocumentFormatService.importFile(
      bytes: exported,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Indent round trip.odt',
    );
    final restored = paragraphBlock(roundTripped, 'Two levels');
    expect((restored['attributes'] as Map)['indent'], 2);
  });

  test('ODT automatic paragraph styles import without a styles.xml part', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:automatic-styles>
            <style:style style:name="AutoIndent" style:family="paragraph">
              <style:paragraph-properties fo:margin-left="0.95cm"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:p text:style-name="AutoIndent">Automatic style</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-auto-indent-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Automatic style.odt',
    );
    final paragraph = paragraphBlock(imported, 'Automatic style');
    expect((paragraph['attributes'] as Map)['indent'], 2);
  });



  test('ODT export preserves table rows and columns beyond the former 20 by 10 limit', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-large-table-');
    addTearDown(() => directory.delete(recursive: true));
    final rows = List<List<String>>.generate(
      24,
      (row) => List<String>.generate(
        12,
        (column) => 'R${row + 1}C${column + 1}',
      ),
    );
    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Large table',
      delta: [
        {'insert': {'offynexbd-writer-table': jsonEncode({'rows': rows})}},
        {'insert': '\n'},
      ],
      imageDirectory: directory,
      pageLayout: {'pageSize': 'A4', 'orientation': 'Portrait'},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final content = utf8.decode(archive.findFile('content.xml')!.readBytes()!);
    expect(content, contains('R24C12'));
    expect(RegExp(r'<table:table-cell\b').allMatches(content), hasLength(288));

    final imported = await WriterDocumentFormatService.importFile(
      bytes: exported,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Large table.odt',
    );
    final tableOperation = imported.delta.firstWhere((operation) {
      final insert = operation['insert'];
      return insert is Map && insert.containsKey('offynexbd-writer-table');
    });
    final tableData = jsonDecode(
      (tableOperation['insert'] as Map)['offynexbd-writer-table'] as String,
    ) as Map<String, dynamic>;
    final restoredRows = tableData['rows'] as List;
    expect(restoredRows, hasLength(24));
    expect(restoredRows.last, hasLength(12));
    expect(restoredRows.last.last, 'R24C12');
  });

  test('ODT import resolves inherited text and paragraph styles across package parts', () async {
    final bytes = makeZip({
      'styles.xml': '''
        <office:document-styles
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"
          xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0">
          <office:font-face-decls>
            <style:font-face style:name="BanglaSerif" svg:font-family="'Noto Serif Bengali'"/>
          </office:font-face-decls>
          <office:styles>
            <style:style style:name="BaseText" style:family="text">
              <style:text-properties style:font-name-complex="BanglaSerif" fo:font-weight="600" fo:font-size-complex="12pt" fo:color="#123456"/>
            </style:style>
            <style:style style:name="BaseParagraph" style:family="paragraph">
              <style:paragraph-properties fo:margin-left="0.95cm"/>
            </style:style>
          </office:styles>
        </office:document-styles>
      ''',
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:automatic-styles>
            <style:style style:name="ChildText" style:family="text"
              style:parent-style-name="BaseText">
              <style:text-properties fo:font-style="oblique"/>
            </style:style>
            <style:style style:name="ResetText" style:family="text"
              style:parent-style-name="BaseText">
              <style:text-properties fo:font-weight="normal" fo:font-style="normal"/>
            </style:style>
            <style:style style:name="QuotedFont" style:family="text">
              <style:text-properties fo:font-family="'Noto Sans Bengali', sans-serif"/>
            </style:style>
            <style:style style:name="ChildParagraph" style:family="paragraph"
              style:parent-style-name="BaseParagraph">
              <style:paragraph-properties fo:margin-bottom="12pt"/>
            </style:style>
            <style:style style:name="ResetParagraph" style:family="paragraph"
              style:parent-style-name="BaseParagraph">
              <style:paragraph-properties fo:margin-left="0cm" fo:margin-bottom="0pt"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:p text:style-name="ChildParagraph">
              <text:span text:style-name="ChildText">Inherited formatting</text:span>
              <text:span text:style-name="ResetText">Reset formatting</text:span>
              <text:span text:style-name="QuotedFont">Quoted font</text:span>
            </text:p>
            <text:p text:style-name="ResetParagraph">Reset paragraph metrics</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-inherited-style-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Inherited styles.odt',
    );

    final run = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Inherited formatting',
    );
    expect(run['attributes'], containsPair('bold', true));
    expect(run['attributes'], containsPair('italic', true));
    expect(run['attributes'], containsPair('color', '#123456'));
    expect(run['attributes'], containsPair('font', 'Noto Serif Bengali'));
    expect(run['attributes'], containsPair('size', '16.00'));
    final resetRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Reset formatting',
    );
    expect(resetRun['attributes'], containsPair('bold', false));
    expect(resetRun['attributes'], containsPair('italic', false));
    final quotedFontRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Quoted font',
    );
    expect(quotedFontRun['attributes'], containsPair('font', 'Noto Sans Bengali'));
    final paragraph = paragraphBlock(imported, 'Inherited formatting');
    expect((paragraph['attributes'] as Map)['indent'], 2);
    expect((paragraph['attributes'] as Map)['spaceAfter'], 12.0);
    final resetParagraph = paragraphBlock(imported, 'Reset paragraph metrics');
    expect((resetParagraph['attributes'] as Map)['indent'], 0);
    expect((resetParagraph['attributes'] as Map)['spaceAfter'], 0.0);
  });

  test('DOCX import preserves next-page section boundaries', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:pPr><w:sectPr><w:type w:val="nextPage"/></w:sectPr></w:pPr>
              <w:r><w:t>First section</w:t></w:r>
            </w:p>
            <w:p><w:r><w:t>Second section</w:t></w:r></w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-section-break-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Sections.docx',
    );
    final firstText = imported.delta.indexWhere(
      (operation) => operation['insert'] == 'First section',
    );
    final breakIndex = imported.delta.indexWhere((operation) {
      final insert = operation['insert'];
      return insert is Map &&
          insert.containsKey(WriterPageBreakEmbed.embedType);
    });
    final secondText = imported.delta.indexWhere(
      (operation) => operation['insert'] == 'Second section',
    );
    expect(firstText, greaterThanOrEqualTo(0));
    expect(breakIndex, greaterThan(firstText));
    expect(secondText, greaterThan(breakIndex));
  });

  test('DOCX continuous section does not create an artificial page break', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:pPr><w:sectPr><w:type w:val="continuous"/></w:sectPr></w:pPr>
              <w:r><w:t>Continuous section</w:t></w:r>
            </w:p>
            <w:p><w:r><w:t>Following text</w:t></w:r></w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-continuous-section-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Continuous.docx',
    );
    expect(imported.delta.where((operation) {
      final insert = operation['insert'];
      return insert is Map &&
          insert.containsKey(WriterPageBreakEmbed.embedType);
    }), isEmpty);
  });

  test('ODT import applies default text and paragraph styles to unstyled content', () async {
    final bytes = makeZip({
      'styles.xml': '''
        <office:document-styles
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:styles>
            <style:default-style style:family="text">
              <style:text-properties fo:font-weight="bold" fo:color="#654321"/>
            </style:default-style>
            <style:default-style style:family="paragraph">
              <style:paragraph-properties fo:margin-left="0.95cm" fo:margin-bottom="6pt"/>
            </style:default-style>
          </office:styles>
        </office:document-styles>
      ''',
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
          <office:body><office:text>
            <text:p>Default styled paragraph</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-default-style-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Default styles.odt',
    );
    final run = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Default styled paragraph',
    );
    expect(run['attributes'], containsPair('bold', true));
    expect(run['attributes'], containsPair('color', '#654321'));
    final paragraph = paragraphBlock(imported, 'Default styled paragraph');
    expect((paragraph['attributes'] as Map)['indent'], 2);
    expect((paragraph['attributes'] as Map)['spaceAfter'], 6.0);
  });

  test('DOCX import preserves superscript and subscript run formatting', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:t>super</w:t></w:r>
              <w:r><w:rPr><w:vertAlign w:val="subscript"/></w:rPr><w:t>sub</w:t></w:r>
            </w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-script-format-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Script formatting.docx',
    );
    final superRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'super',
    );
    final subRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'sub',
    );
    expect(superRun['attributes'], containsPair('script', 'super'));
    expect(subRun['attributes'], containsPair('script', 'sub'));
  });

  test('ODT import and export preserve superscript and subscript text positions', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
          <office:automatic-styles>
            <style:style style:name="T_Super" style:family="text">
              <style:text-properties style:text-position="super 58%"/>
            </style:style>
            <style:style style:name="T_Sub" style:family="text">
              <style:text-properties style:text-position="sub 58%"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text><text:p>
            <text:span text:style-name="T_Super">super</text:span>
            <text:span text:style-name="T_Sub">sub</text:span>
          </text:p></office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-script-format-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Script formatting.odt',
    );
    final superRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'super',
    );
    final subRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'sub',
    );
    expect(superRun['attributes'], containsPair('script', 'super'));
    expect(subRun['attributes'], containsPair('script', 'sub'));

    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Script formatting',
      delta: imported.delta,
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('style:text-position="super 58%"'));
    expect(styles, contains('style:text-position="sub 58%"'));
  });

  test('ODT export preserves Unicode Bengali font family names', () async {
    final directory = await Directory.systemTemp.createTemp('offynex-odt-unicode-font-');
    addTearDown(() => directory.delete(recursive: true));
    final exported = await WriterDocumentFormatService.exportOdt(
      title: 'Bengali font',
      delta: [
        {'insert': 'বাংলা টাইপফেস', 'attributes': {'font': 'সোলাইমানলিপি', 'size': '21.33'}},
        {'insert': '\n'},
      ],
      imageDirectory: directory,
      pageLayout: const {},
    );
    final archive = ZipDecoder().decodeBytes(exported);
    final styles = utf8.decode(archive.findFile('styles.xml')!.readBytes()!);
    expect(styles, contains('fo:font-family="সোলাইমানলিপি"'));
    expect(styles, contains('style:font-name-complex="OFFYNEX_Font1"'));
    expect(styles, contains('svg:font-family="\'সোলাইমানলিপি\'"'));
    expect(styles, contains('fo:font-size="16.00pt"'));
    expect(styles, contains('fo:font-size-complex="16.00pt"'));

    final reimported = await WriterDocumentFormatService.importFile(
      bytes: exported,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Bengali font round trip.odt',
    );
    final importedRun = reimported.delta.firstWhere(
      (operation) => operation['insert'] == 'বাংলা টাইপফেস',
    );
    expect(importedRun['attributes'], containsPair('font', 'সোলাইমানলিপি'));
    expect(importedRun['attributes'], containsPair('size', '21.33'));
  });

  test('DOCX import resolves inherited paragraph and character styles', () async {
    final bytes = makeZip({
      'word/styles.xml': '''
        <w:styles xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:style w:type="paragraph" w:styleId="BaseParagraph">
            <w:pPr><w:spacing w:after="240"/><w:ind w:left="540"/></w:pPr>
            <w:rPr><w:b/><w:color w:val="123456"/><w:rFonts w:cs="Noto Sans Bengali"/><w:szCs w:val="32"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="ChildParagraph">
            <w:basedOn w:val="BaseParagraph"/>
            <w:pPr><w:jc w:val="center"/></w:pPr>
          </w:style>
          <w:style w:type="character" w:styleId="BaseCharacter">
            <w:rPr><w:i/></w:rPr>
          </w:style>
          <w:style w:type="character" w:styleId="ChildCharacter">
            <w:basedOn w:val="BaseCharacter"/>
            <w:rPr><w:u w:val="single"/></w:rPr>
          </w:style>
        </w:styles>
      ''',
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:pPr><w:pStyle w:val="ChildParagraph"/></w:pPr>
              <w:r>
                <w:rPr><w:rStyle w:val="ChildCharacter"/></w:rPr>
                <w:t>Inherited DOCX style</w:t>
              </w:r>
            </w:p>
            <w:p>
              <w:pPr>
                <w:pStyle w:val="ChildParagraph"/>
                <w:spacing w:after="0"/>
                <w:jc w:val="left"/>
                <w:ind w:left="0"/>
              </w:pPr>
              <w:r><w:t>Reset DOCX paragraph style</w:t></w:r>
            </w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-inherited-style-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Inherited styles.docx',
    );
    final run = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Inherited DOCX style',
    );
    expect(run['attributes'], containsPair('bold', true));
    expect(run['attributes'], containsPair('italic', true));
    expect(run['attributes'], containsPair('underline', true));
    expect(run['attributes'], containsPair('color', '#123456'));
    expect(run['attributes'], containsPair('font', 'Noto Sans Bengali'));
    expect(run['attributes'], containsPair('size', '21.33'));
    final paragraph = paragraphBlock(imported, 'Inherited DOCX style');
    expect((paragraph['attributes'] as Map)['align'], 'center');
    expect((paragraph['attributes'] as Map)['spaceAfter'], 12.0);
    expect((paragraph['attributes'] as Map)['indent'], 2);

    final resetParagraph = paragraphBlock(imported, 'Reset DOCX paragraph style');
    expect((resetParagraph['attributes'] as Map)['align'], 'left');
    expect((resetParagraph['attributes'] as Map)['spaceAfter'], 0.0);
    expect((resetParagraph['attributes'] as Map)['indent'], 0);
  });

  test('DOCX import applies the default paragraph style when no pStyle is present', () async {
    final bytes = makeZip({
      'word/styles.xml': '''
        <w:styles xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
            <w:pPr><w:spacing w:after="120"/></w:pPr>
            <w:rPr><w:i/></w:rPr>
          </w:style>
        </w:styles>
      ''',
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p><w:r><w:t>Default paragraph style</w:t></w:r></w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-default-style-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Default style.docx',
    );
    final run = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Default paragraph style',
    );
    expect(run['attributes'], containsPair('italic', true));
    final paragraph = paragraphBlock(imported, 'Default paragraph style');
    expect((paragraph['attributes'] as Map)['spaceAfter'], 6.0);
  });

  test('DOCX import applies document-default run formatting before direct overrides', () async {
    final bytes = makeZip({
      'word/styles.xml': '''
        <w:styles xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:docDefaults>
            <w:rPrDefault>
              <w:rPr><w:b/><w:color w:val="2468AC"/></w:rPr>
            </w:rPrDefault>
          </w:docDefaults>
        </w:styles>
      ''',
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:r><w:t>Default run</w:t></w:r>
              <w:r><w:rPr><w:b w:val="0"/></w:rPr><w:t>Override bold</w:t></w:r>
            </w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-doc-defaults-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Document defaults.docx',
    );
    final defaultRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Default run',
    );
    final overriddenRun = imported.delta.firstWhere(
      (operation) => operation['insert'] == 'Override bold',
    );
    expect(defaultRun['attributes'], containsPair('bold', true));
    expect(defaultRun['attributes'], containsPair('color', '#2468AC'));
    expect(overriddenRun['attributes'], containsPair('bold', false));
    expect(overriddenRun['attributes'], containsPair('color', '#2468AC'));
  });

  test('DOCX import applies document-default paragraph properties', () async {
    final bytes = makeZip({
      'word/styles.xml': '''
        <w:styles xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:docDefaults>
            <w:pPrDefault>
              <w:pPr>
                <w:spacing w:after="180"/>
                <w:jc w:val="center"/>
              </w:pPr>
            </w:pPrDefault>
          </w:docDefaults>
        </w:styles>
      ''',
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p><w:r><w:t>Document default paragraph</w:t></w:r></w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-ppr-defaults-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Paragraph defaults.docx',
    );
    final paragraph = paragraphBlock(imported, 'Document default paragraph');
    expect((paragraph['attributes'] as Map)['spaceAfter'], 9.0);
    expect((paragraph['attributes'] as Map)['align'], 'center');
  });

  test('ODT import preserves paragraph page-break-before and page-break-after', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0">
          <office:automatic-styles>
            <style:style style:name="BreakAfter" style:family="paragraph">
              <style:paragraph-properties fo:break-after="page"/>
            </style:style>
            <style:style style:name="BreakBefore" style:family="paragraph">
              <style:paragraph-properties fo:break-before="page"/>
            </style:style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:p text:style-name="BreakAfter">First section</text:p>
            <text:p>Middle section</text:p>
            <text:p text:style-name="BreakBefore">Last section</text:p>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-section-breaks-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Section breaks.odt',
    );
    final pageBreaks = imported.delta.where((operation) {
      final insert = operation['insert'];
      return insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType);
    }).toList();
    expect(pageBreaks, hasLength(2));
  });

  test('DOCX import preserves explicit page-break run elements', () async {
    final bytes = makeZip({
      'word/document.xml': '''
        <w:document xmlns:w="urn:schemas-microsoft-com:office:word">
          <w:body>
            <w:p>
              <w:r><w:t>Before break</w:t></w:r>
              <w:r><w:br w:type="page"/></w:r>
              <w:r><w:t>After break</w:t></w:r>
            </w:p>
            <w:sectPr/>
          </w:body>
        </w:document>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-docx-explicit-break-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'docx',
      imageDirectory: directory,
      title: 'Explicit page break.docx',
    );
    final pageBreaks = imported.delta.where((operation) {
      final insert = operation['insert'];
      return insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType);
    }).toList();
    expect(pageBreaks, hasLength(1));
  });

  test('ODT import resolves automatic ordered-list styles from content.xml', () async {
    final bytes = makeZip({
      'content.xml': '''
        <office:document-content
          xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
          xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
          xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0">
          <office:automatic-styles>
            <text:list-style style:name="AutoOrdered">
              <text:list-level-style-number text:level="1" style:num-format="A"/>
            </text:list-style>
          </office:automatic-styles>
          <office:body><office:text>
            <text:list text:style-name="AutoOrdered">
              <text:list-item><text:p>Automatic ordered item</text:p></text:list-item>
            </text:list>
          </office:text></office:body>
        </office:document-content>
      ''',
    });
    final directory = await Directory.systemTemp.createTemp('offynex-odt-auto-list-');
    addTearDown(() => directory.delete(recursive: true));
    final imported = await WriterDocumentFormatService.importFile(
      bytes: bytes,
      extension: 'odt',
      imageDirectory: directory,
      title: 'Automatic list.odt',
    );
    final paragraph = paragraphBlock(imported, 'Automatic ordered item');
    expect((paragraph['attributes'] as Map)['list'], 'ordered');
  });

}
