import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:docx_creator/docx_creator.dart';
import 'package:image/image.dart' as img;
import 'writer_page_break.dart';
import 'writer_document_format_service.dart';

/// Converts supported OFFYNEX Writer Quill content into a real DOCX file.
/// Images are embedded as bytes; device-local file paths are never exported.
class WriterDocxExportService {
  static Future<List<int>> build({
    required String title,
    required List<Map<String, dynamic>> delta,
    Map<String, dynamic>? pageLayout,
    String headerText = '',
    String footerText = '',
  }) async {
    const pageSizes = <String, List<double>>{
      'A4': [8.27, 11.69],
      'A5': [5.83, 8.27],
      'Letter': [8.5, 11.0],
      'Legal': [8.5, 14.0],
    };
    final effectiveLayout = pageLayout ?? const <String, dynamic>{};
    final page = List<double>.from(
      pageSizes[effectiveLayout['pageSize']?.toString()] ??
          pageSizes['A4']!,
    );
    if (effectiveLayout['orientation'] == 'Landscape') {
      final oldWidth = page[0];
      page[0] = page[1];
      page[1] = oldWidth;
    }
    double marginInches(String key) {
      final raw = effectiveLayout[key];
      return raw is num && raw.isFinite
          ? raw.toDouble().clamp(0.25, 2.5).toDouble()
          : 1.0;
    }
    final maxImageWidthPx = (page[0] -
            marginInches('left') -
            marginInches('right')) *
        96;
    final maxImageHeightPx = (page[1] -
            marginInches('top') -
            marginInches('bottom')) *
        96;
    // The document title is separate metadata in Writer. Avoid adding it as a
    // second visible heading when the user's first body paragraph already is
    // the same title; otherwise keep the convenient title heading on export.
    final firstParagraph = StringBuffer();
    var firstParagraphEnded = false;
    for (final operation in delta) {
      final insert = operation['insert'];
      if (insert is String && !firstParagraphEnded) {
        final newline = insert.indexOf('\n');
        firstParagraph.write(newline < 0 ? insert : insert.substring(0, newline));
        if (newline >= 0) firstParagraphEnded = true;
      } else if (insert is Map && !firstParagraphEnded) {
        if (insert.containsKey(WriterPageBreakEmbed.embedType) ||
            insert.containsKey('offynexbd-writer-table') ||
            insert.containsKey('image')) {
          firstParagraphEnded = true;
        }
      }
      if (firstParagraphEnded) break;
    }
    final titleAlreadyInBody = firstParagraph.toString().trim() == title.trim();
    final html = StringBuffer();
    if (!titleAlreadyInBody && title.trim().isNotEmpty) {
      html.write('<h1>${_escape(title)}</h1>');
    }
    final line = StringBuffer();
    final listTags = <String>[];
    final listItemOpen = <bool>[];
    var pageBreakCount = 0;
    var totalImageBytes = 0;
    var imageCount = 0;
    final pageBreakToken = DateTime.now().microsecondsSinceEpoch;

    void closeDeepestListLevel() {
      if (listTags.isEmpty) return;
      if (listItemOpen.last) html.write('</li>');
      html.write('</${listTags.removeLast()}>');
      listItemOpen.removeLast();
    }

    void closeAllLists() {
      while (listTags.isNotEmpty) {
        closeDeepestListLevel();
      }
    }

    void flushLine(Map<String, dynamic> attributes) {
      final content = line.toString();
      line.clear();
      final heading = attributes['header'];
      final list = attributes['list'];
      final paragraphCss = <String>[];
      final alignment = switch (attributes['align']?.toString()) {
        'center' => 'center',
        'right' => 'right',
        'justify' => 'justify',
        'left' => 'left',
        _ => null,
      };
      if (alignment != null) paragraphCss.add('text-align:$alignment');
      final rawIndent = attributes['indent'];
      final indent = (rawIndent is num
              ? rawIndent.toDouble()
              : double.tryParse(rawIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
      if (indent > 0 && list != 'bullet' && list != 'ordered') {
        paragraphCss.add('margin-left:${indent * 24}px');
      }
      final styleAttribute = paragraphCss.isEmpty
          ? ''
          : ' style="${paragraphCss.join(';')}"';
      if (list == 'bullet' || list == 'ordered') {
        final tag = list == 'bullet' ? 'ul' : 'ol';
        final rawIndent = attributes['indent'];
        final requestedLevel = rawIndent is num
            ? rawIndent.toInt()
            : int.tryParse(rawIndent?.toString() ?? '') ?? 0;
        final level = requestedLevel.clamp(0, 8).toInt();

        while (listTags.length - 1 > level) {
          closeDeepestListLevel();
        }
        if (listTags.isNotEmpty && listTags.length - 1 == level &&
            listTags.last != tag) {
          closeDeepestListLevel();
        }
        if (listTags.isNotEmpty && listTags.length - 1 == level &&
            listItemOpen.last) {
          html.write('</li>');
          listItemOpen[listItemOpen.length - 1] = false;
        }

        while (listTags.length <= level) {
          html.write('<$tag>');
          listTags.add(tag);
          listItemOpen.add(false);
        }
        html.write('<li$styleAttribute>$content');
        listItemOpen[listItemOpen.length - 1] = true;
      } else {
        closeAllLists();
        final tag = heading == 1 ? 'h1' : heading == 2 ? 'h2' : heading == 3 ? 'h3' : 'p';
        html.write('<$tag$styleAttribute>$content</$tag>');
      }
    }

    for (final operation in delta) {
      final insert = operation['insert'];
      final rawAttributes = operation['attributes'];
      final attributes = rawAttributes is Map
          ? Map<String, dynamic>.from(rawAttributes)
          : <String, dynamic>{};

      if (insert is String) {
        final segments = insert.split('\n');
        for (var index = 0; index < segments.length; index++) {
          if (segments[index].isNotEmpty) {
            line.write(_styledText(segments[index], attributes));
          }
          if (index < segments.length - 1) flushLine(attributes);
        }
      } else if (insert is Map) {
        if (insert.containsKey('image')) {
          if (line.isNotEmpty) flushLine(attributes);
          closeAllLists();
          final path = insert['image']?.toString() ?? '';
          final file = File(path);
          if (!await file.exists()) throw StateError('Writer image file is missing: $path');
          if (file.lengthSync() <= 0 || file.lengthSync() > 15 * 1024 * 1024) {
            throw FormatException('Writer image is empty or exceeds the 15 MB export limit: $path');
          }
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty || bytes.length > 15 * 1024 * 1024) {
            throw FormatException('Writer image is empty or exceeds the 15 MB export limit: $path');
          }
          imageCount++;
          if (imageCount > 1900) {
            throw const FormatException('Writer DOCX contains too many image assets.');
          }
          totalImageBytes += bytes.length;
          if (totalImageBytes > WriterDocumentFormatService.maxExpandedBytes) {
            throw const FormatException('Writer DOCX images exceed the 60 MB combined export limit.');
          }
          final filename = path.split(Platform.pathSeparator).last;
          final dot = filename.lastIndexOf('.');
          final declaredExtension =
              dot > 0 ? filename.substring(dot + 1).toLowerCase() : '';
          const supportedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};
          final detectedExtension =
              WriterDocumentFormatService.detectImageExtension(bytes);
          if (detectedExtension == null ||
              (declaredExtension.isNotEmpty &&
                  (!supportedExtensions.contains(declaredExtension) ||
                      detectedExtension !=
                          (declaredExtension == 'jpeg' ? 'jpg' : declaredExtension)))) {
            throw FormatException('Writer image format is unsupported or does not match its saved file extension: $path');
          }
          final extension = detectedExtension;
          final imageDecoder = switch (extension) {
            'jpg' => img.JpegDecoder(),
            'png' => img.PngDecoder(maxPixels: 40000000),
            'webp' => img.WebPDecoder()..maxPixels = 40000000,
            'gif' => img.GifDecoder()..maxPixels = 40000000,
            'bmp' => img.BmpDecoder(maxPixels: 40000000),
            _ => null,
          };
          final imageInfo = imageDecoder?.startDecode(bytes);
          if (imageInfo == null) {
            throw FormatException('Writer image dimensions could not be read for DOCX export: $path');
          }
          var exportBytes = bytes;
          final mime = extension == 'jpg' ? 'image/jpeg' : 'image/png';
          if (extension != 'jpg' && extension != 'png') {
            final decoded = imageDecoder!.decode(bytes);
            if (decoded == null) {
              throw FormatException('Writer image could not be converted for DOCX export: $path');
            }
            exportBytes = img.encodePng(decoded, singleFrame: true);
          }
          var imageScale = 1.0;
          final widthScale = maxImageWidthPx / imageInfo.width;
          final heightScale = maxImageHeightPx / imageInfo.height;
          if (widthScale < imageScale) imageScale = widthScale;
          if (heightScale < imageScale) imageScale = heightScale;
          final imageWidthPx =
              (imageInfo.width * imageScale).round().clamp(1, 100000);
          final imageHeightPx =
              (imageInfo.height * imageScale).round().clamp(1, 100000);
          html.write(
            '<p><img src="data:$mime;base64:${base64Encode(exportBytes)}" width="$imageWidthPx" height="$imageHeightPx" /></p>',
          );
        } else if (insert.containsKey(WriterPageBreakEmbed.embedType)) {
          if (line.isNotEmpty) flushLine(attributes);
          closeAllLists();
          html.write('<p>OFFYNEXBD_WRITER_PAGE_BREAK_${pageBreakToken}_${pageBreakCount++}</p>');
        } else if (insert.containsKey('offynexbd-writer-table')) {
          if (line.isNotEmpty) flushLine(attributes);
          closeAllLists();
          html.write(_tableHtml(insert['offynexbd-writer-table']?.toString() ?? '{}'));
        }
      }
    }
    if (line.length > 0) flushLine(<String, dynamic>{});
    closeAllLists();

    final nodes = await DocxParser.fromHtml(html.toString());
    final document = DocxBuiltDocument(elements: nodes);
    final originalBytes = await DocxExporter().exportToBytes(document);
    final bytes = _applyPageAndHeaderFooter(
      originalBytes,
      pageLayout: pageLayout ?? const {},
      headerText: headerText,
      footerText: footerText,
      pageBreakCount: pageBreakCount,
      pageBreakToken: pageBreakToken,
    );
    if (bytes.isEmpty || bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw StateError('DOCX export did not produce a valid ZIP-based document.');
    }
    return bytes;
  }


  static List<int> _applyPageAndHeaderFooter(
    List<int> source, {
    required Map<String, dynamic> pageLayout,
    required String headerText,
    required String footerText,
    int pageBreakCount = 0,
    required int pageBreakToken,
  }) {
    final input = ZipDecoder().decodeBytes(source);
    final files = <String, List<int>>{};
    for (final file in input.files.where((item) => item.isFile)) {
      files[file.name] = file.readBytes() ?? <int>[];
    }

    final sizes = <String, List<int>>{
      'A4': [11906, 16838],
      'A5': [8391, 11906],
      'Letter': [12240, 15840],
      'Legal': [12240, 20160],
    };
    final selected = sizes[pageLayout['pageSize']?.toString()] ?? sizes['A4']!;
    final landscape = pageLayout['orientation'] == 'Landscape';
    final width = landscape ? selected[1] : selected[0];
    final height = landscape ? selected[0] : selected[1];
    int margin(String key) {
      final raw = pageLayout[key];
      final inches = raw is num ? raw.toDouble() : 1.0;
      return (inches.clamp(0.25, 2.5) * 1440).round();
    }

    final relationshipsPath = 'word/_rels/document.xml.rels';
    var relationships = files.containsKey(relationshipsPath)
        ? utf8.decode(files[relationshipsPath]!)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>';
    final contentTypesPath = '[Content_Types].xml';
    var contentTypes = utf8.decode(files[contentTypesPath] ?? <int>[]);
    var nextId = 1;
    for (final match in RegExp(r'Id="rId(\d+)"').allMatches(relationships)) {
      final value = int.tryParse(match.group(1) ?? '');
      if (value != null && value >= nextId) nextId = value + 1;
    }

    final sectionReferences = StringBuffer();
    void addPart(String kind, String text) {
      if (text.trim().isEmpty) return;
      final id = 'rId${nextId++}';
      final fileName = kind == 'header' ? 'header1.xml' : 'footer1.xml';
      final relationType = kind == 'header'
          ? 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header'
          : 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer';
      relationships = relationships.replaceFirst(
        '</Relationships>',
        '<Relationship Id="$id" Type="$relationType" Target="$fileName"/></Relationships>',
      );
      sectionReferences.write('<w:$kind w:type="default" r:id="$id"/>');
      final element = kind == 'header' ? 'hdr' : 'ftr';
      files['word/$fileName'] = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:$element xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' +
        _headerFooterParagraphs(text) +
        '</w:$element>',
      );
      final partType = kind == 'header'
          ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml'
          : 'application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml';
      contentTypes = contentTypes.replaceFirst(
        '</Types>',
        '<Override PartName="/word/$fileName" ContentType="$partType"/></Types>',
      );
    }

    addPart('header', headerText);
    addPart('footer', footerText);
    final pageBorders = pageLayout['showPageBorder'] == true
        ? '<w:pgBorders w:offsetFrom="page" w:display="allPages">'
            '<w:top w:val="single" w:sz="6" w:space="24" w:color="D9E0EA"/>'
            '<w:bottom w:val="single" w:sz="6" w:space="24" w:color="D9E0EA"/>'
            '<w:left w:val="single" w:sz="6" w:space="24" w:color="D9E0EA"/>'
            '<w:right w:val="single" w:sz="6" w:space="24" w:color="D9E0EA"/>'
            '</w:pgBorders>'
        : '';
    final section = '<w:sectPr>${sectionReferences.toString()}'
        '<w:pgSz w:w="$width" w:h="$height"${landscape ? ' w:orient="landscape"' : ''}/>'
        '<w:pgMar w:top="${margin('top')}" w:bottom="${margin('bottom')}" '
        'w:left="${margin('left')}" w:right="${margin('right')}" w:header="720" w:footer="720" w:gutter="0"/>'
        '$pageBorders'
        '</w:sectPr>';
    var documentXml = utf8.decode(files['word/document.xml'] ?? <int>[]);
    final rawPageBackground = pageLayout['pageBackgroundColor'];
    if (rawPageBackground is int &&
        (rawPageBackground & 0x00FFFFFF) != 0x00FFFFFF) {
      final backgroundHex = (rawPageBackground & 0x00FFFFFF)
          .toRadixString(16)
          .padLeft(6, '0')
          .toUpperCase();
      final documentRoot = RegExp(r'<w:document\b[^>]*>');
      if (!documentRoot.hasMatch(documentXml)) {
        throw StateError('DOCX document root was not found while applying page background.');
      }
      documentXml = documentXml.replaceFirst(
        documentRoot,
        '${documentRoot.firstMatch(documentXml)!.group(0)}'
        '<w:background w:color="$backgroundHex"/>',
      );
    }
    for (var index = 0; index < pageBreakCount; index++) {
      final marker = 'OFFYNEXBD_WRITER_PAGE_BREAK_${pageBreakToken}_$index';
      final markerPattern = RegExp('<w:t(?: [^>]*)?>${RegExp.escape(marker)}</w:t>');
      if (!markerPattern.hasMatch(documentXml)) {
        throw StateError('DOCX page break marker $index was not found.');
      }
      documentXml = documentXml.replaceFirst(markerPattern, '<w:br w:type="page"/>');
    }
    final sectionPattern = RegExp(r'<w:sectPr\b[\s\S]*?</w:sectPr>|<w:sectPr\b[^>]*/>');
    if (sectionPattern.hasMatch(documentXml)) {
      documentXml = documentXml.replaceFirst(sectionPattern, section);
    } else {
      documentXml = documentXml.replaceFirst('</w:body>', '$section</w:body>');
    }
    if (!documentXml.contains('<w:sectPr>')) {
      throw StateError('DOCX page settings could not be written.');
    }
    files['word/document.xml'] = utf8.encode(documentXml);
    files[relationshipsPath] = utf8.encode(relationships);
    if (contentTypes.isNotEmpty) files[contentTypesPath] = utf8.encode(contentTypes);

    final output = Archive();
    for (final entry in files.entries) {
      output.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    final encoded = ZipEncoder().encodeBytes(output);
    if (encoded.isEmpty ||
        encoded.length > WriterDocumentFormatService.maxInputBytes) {
      throw const FormatException('DOCX export exceeded the 25 MB limit.');
    }
    return encoded;
  }


  /// Converts Writer's {page}/{pages} placeholders into live Word fields.
  /// Ordinary text remains XML-escaped and editable in the header/footer.
  static String _headerFooterParagraphs(String value) {
    return value
        .split('\n')
        .map((line) => '<w:p>${_headerFooterRuns(line)}</w:p>')
        .join();
  }

  static String _headerFooterRuns(String value) {
    final output = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    var wroteAny = false;
    for (final match in fields.allMatches(value)) {
      if (match.start > cursor) {
        output.write('<w:r><w:t xml:space="preserve">${_escape(value.substring(cursor, match.start))}</w:t></w:r>');
        wroteAny = true;
      }
      final instruction = match.group(1) == 'page' ? ' PAGE ' : ' NUMPAGES ';
      output.write('<w:fldSimple w:instr="$instruction"><w:r><w:t>1</w:t></w:r></w:fldSimple>');
      wroteAny = true;
      cursor = match.end;
    }
    if (cursor < value.length || !wroteAny) {
      output.write('<w:r><w:t xml:space="preserve">${_escape(value.substring(cursor))}</w:t></w:r>');
    }
    return output.toString();
  }

  static String _styledText(String value, Map<String, dynamic> attributes) {
    var text = _escape(value);
    if (attributes['bold'] == true) text = '<strong>$text</strong>';
    if (attributes['italic'] == true) text = '<em>$text</em>';
    if (attributes['underline'] == true) text = '<u>$text</u>';
    if (attributes['strike'] == true) text = '<s>$text</s>';
    final styles = <String>[];
    final color = _safeColor(attributes['color']);
    final background = _safeColor(attributes['background']);
    final size = double.tryParse(attributes['size']?.toString() ?? '');
    if (color != null) styles.add('color:$color');
    if (background != null) styles.add('background-color:$background');
    if (size != null && size.isFinite && size >= 8 && size <= 192) {
      styles.add('font-size:${size.toStringAsFixed(2)}px');
    }
    final font = attributes['font']?.toString();
    if (font == 'serif') styles.add('font-family:Noto Serif Bengali,serif');
    if (font == 'sans-serif') styles.add('font-family:Noto Sans Bengali,sans-serif');
    final link = attributes['link']?.toString();
    if (link != null && link.length <= 2048) {
      final uri = Uri.tryParse(link);
      final normalized = uri?.toString();
      final lower = normalized?.toLowerCase() ?? '';
      final safeUri = normalized != null &&
          normalized.length <= 2048 &&
          !normalized.contains(RegExp(r'[\r\n]')) &&
          !lower.contains('%0d') &&
          !lower.contains('%0a');
      final isWebLink = uri != null &&
          safeUri &&
          const {'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
          uri.host.isNotEmpty;
      final isMailLink = uri != null &&
          safeUri &&
          uri.scheme.toLowerCase() == 'mailto' &&
          uri.path.isNotEmpty;
      if (isWebLink || isMailLink) {
        text = '<a href="${_escape(normalized)}">$text</a>';
      }
    }
    return styles.isEmpty ? text : '<span style="${styles.join(';')}">$text</span>';
  }

  static String? _safeColor(dynamic raw) {
    if (raw is! String) return null;
    final value = raw.trim();
    return RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value) ? value : null;
  }

  static String _tableHtml(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['rows'] is! List) {
      throw const FormatException('Writer table data is malformed.');
    }
    final rows = decoded['rows'] as List;
    if (rows.length > 20) {
      throw const FormatException('Writer table exceeds the 20-row DOCX export limit.');
    }
    if (rows.isEmpty) return '';
    String colorHex(Object? value, String fallback) {
      if (value is! int) return fallback;
      return (value & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    }
    final borderHex = colorHex(decoded['borderColor'], '333333');
    final backgroundHex = colorHex(decoded['backgroundColor'], 'FFFFFF');
    final hasHeader = decoded['headerRow'] == true;
    final html = StringBuffer(
      '<table border="1" bordercolor="#$borderHex" style="border-collapse:collapse;border:1px solid #$borderHex">',
    );

    void writeRow(int rowIndex, {required bool header}) {
      final row = rows[rowIndex];
      if (row is! List || row.length > 10) {
        throw const FormatException('Writer table exceeds the 10-column DOCX export limit or has an invalid row.');
      }
      html.write('<tr>');
      for (final cell in row) {
        final tag = header ? 'th' : 'td';
        final value = cell?.toString() ?? '';
        if (value.length > 20000) {
          throw const FormatException('Writer table cell exceeds the 20,000-character DOCX export limit.');
        }
        html.write(
          '<$tag bgcolor="#$backgroundHex" style="border:1px solid #$borderHex;background-color:#$backgroundHex;padding:4px">${_escape(value)}</$tag>',
        );
      }
      html.write('</tr>');
    }

    if (hasHeader) {
      html.write('<thead>');
      writeRow(0, header: true);
      html.write('</thead>');
      if (rows.length > 1) {
        html.write('<tbody>');
        for (var rowIndex = 1; rowIndex < rows.length; rowIndex++) {
          writeRow(rowIndex, header: false);
        }
        html.write('</tbody>');
      }
    } else {
      html.write('<tbody>');
      for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        writeRow(rowIndex, header: false);
      }
      html.write('</tbody>');
    }
    html.write('</table>');
    return html.toString();
  }

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}
