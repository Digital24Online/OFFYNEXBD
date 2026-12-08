import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:xml/xml.dart';
import 'writer_page_break.dart';

class WriterImportedDocument {
  const WriterImportedDocument({required this.delta, required this.title, required this.format, this.pageLayout, this.headerText = '', this.footerText = ''});
  final List<Map<String, dynamic>> delta;
  final String title;
  final String format;
  final Map<String, dynamic>? pageLayout;
  final String headerText;
  final String footerText;
}

/// Safe, bounded DOCX/ODT interchange for editable paragraphs, common
/// formatting, headings, lists, Writer tables and embedded images.
class WriterDocumentFormatService {
  static const int maxInputBytes = 25 * 1024 * 1024;
  static const int maxExpandedBytes = 60 * 1024 * 1024;
  static const int maxEntries = 2000;
  static const int maxImageBytes = 15 * 1024 * 1024;

  static Future<WriterImportedDocument> importFile({
    required Uint8List bytes,
    required String extension,
    required Directory imageDirectory,
    required String title,
  }) async {
    if (bytes.isEmpty || bytes.length > maxInputBytes) {
      throw const FormatException('Document file is empty or exceeds 25 MB.');
    }
    final format = extension.toLowerCase().replaceFirst('.', '');
    if (format != 'docx' && format != 'odt') {
      throw const FormatException('Only DOCX and ODT files are supported.');
    }
    await imageDirectory.create(recursive: true);
    final stagingDirectory = Directory(
      '${imageDirectory.path}/.writer_import_${DateTime.now().microsecondsSinceEpoch}',
    );
    await stagingDirectory.create();
    final committedImages = <File>[];
    try {
      final imported = format == 'docx'
          ? await _importDocx(bytes, stagingDirectory, title)
          : await _importOdt(bytes, stagingDirectory, title);
      final delta = imported.delta.map((operation) {
        return Map<String, dynamic>.from(operation);
      }).toList(growable: false);
      var imageIndex = 0;
      final movedImages = <String, String>{};
      for (final operation in delta) {
        final insert = operation['insert'];
        if (insert is! Map || insert['image'] is! String) continue;
        final sourcePath = insert['image'] as String;
        final existingTarget = movedImages[sourcePath];
        if (existingTarget != null) {
          operation['insert'] = {'image': existingTarget};
          continue;
        }
        final source = File(sourcePath);
        if (!await source.exists()) {
          throw const FormatException('Imported document image disappeared before commit.');
        }
        final extension = source.path.split('.').last.toLowerCase();
        final target = File(
          '${imageDirectory.path}/writer_import_${DateTime.now().microsecondsSinceEpoch}_${imageIndex++}.$extension',
        );
        await source.rename(target.path);
        committedImages.add(target);
        movedImages[sourcePath] = target.path;
        operation['insert'] = {'image': target.path};
      }
      return WriterImportedDocument(
        delta: delta,
        title: imported.title,
        format: imported.format,
        pageLayout: imported.pageLayout,
        headerText: imported.headerText,
        footerText: imported.footerText,
      );
    } catch (_) {
      for (final file in committedImages.reversed) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // Preserve the original import failure.
        }
      }
      rethrow;
    } finally {
      if (await stagingDirectory.exists()) {
        await stagingDirectory.delete(recursive: true);
      }
    }
  }

  static Future<WriterImportedDocument> _importDocx(
    Uint8List bytes, Directory imageDirectory, String title,
  ) async {
    final archive = _decodeArchive(bytes);
    final file = archive.findFile('word/document.xml');
    if (file == null) throw const FormatException('DOCX document.xml is missing.');
    final document = XmlDocument.parse(utf8.decode(_fileBytes(file)));
    final body = _firstDescendant(document, 'body');
    if (body == null) throw const FormatException('DOCX body is missing.');
    const unsupportedDocxElements = {
      'footnoteReference', 'endnoteReference', 'commentRangeStart',
      'commentRangeEnd', 'commentReference', 'fldSimple', 'instrText',
      'fldChar', 'altChunk', 'oleObject', 'object', 'txbxContent',
      'subDoc', 'sym', 'delText', 'moveFrom', 'moveTo', 'ins', 'del',
      'customXml', 'sdt', 'sdtContent', 'altChunkPr', 'softHyphen',
      'noBreakHyphen', 'ptab',
    };
    if (document.descendants.whereType<XmlElement>().any(
      (element) => unsupportedDocxElements.contains(element.name.local),
    )) {
      throw const FormatException(
        'This DOCX contains fields, notes, comments, tracked changes, content controls or embedded constructs that Writer cannot preserve yet. Import is stopped to prevent silent loss.',
      );
    }
    if (document.descendants.whereType<XmlElement>().any(
      (element) => element.name.local == 'anchor' ||
          element.name.local == 'graphicFrame' ||
          element.name.local == 'pict',
    )) {
      throw const FormatException(
        'This DOCX contains floating images, drawing objects or legacy pictures. Writer currently supports inline raster images only, so import is stopped rather than losing object placement.',
      );
    }

    final sections = _descendants(body, 'sectPr').toList(growable: false);
    if (sections.length > 1) {
      throw const FormatException(
        'This DOCX contains multiple sections with different page settings. Import is stopped rather than silently flattening section-specific layout.',
      );
    }
    if (sections.isNotEmpty) {
      final section = sections.single;
      final specialHeaderFooter = _elementChildren(section).where((element) {
        if (element.name.local != 'headerReference' &&
            element.name.local != 'footerReference') return false;
        return _attribute(element, 'type') != null &&
            _attribute(element, 'type') != 'default';
      });
      if (specialHeaderFooter.isNotEmpty) {
        throw const FormatException(
          'This DOCX uses first-page or even-page headers/footers that Writer cannot yet preserve. Import is stopped to prevent silent content loss.',
        );
      }
    }

    final relationships = <String, String>{};
    final relFile = archive.findFile('word/_rels/document.xml.rels');
    if (relFile != null) {
      final relDoc = XmlDocument.parse(utf8.decode(_fileBytes(relFile)));
      for (final rel in _descendants(relDoc, 'Relationship')) {
        final id = _attribute(rel, 'Id');
        final target = _attribute(rel, 'Target');
        if (id != null && target != null) {
          relationships[id] = _attribute(rel, 'TargetMode') == 'External'
              ? target
              : _normalizeZipPath(
                  target.startsWith('/') ? target.substring(1) : 'word/$target',
                );
        }
      }
    }

    await imageDirectory.create(recursive: true);
    final savedImages = <String, String>{};
    Future<String?> saveImage(String id) async {
      if (savedImages.containsKey(id)) return savedImages[id];
      final target = relationships[id];
      if (target == null) {
        throw FormatException('DOCX image relationship $id is missing.');
      }
      if (Uri.tryParse(target)?.hasScheme == true) {
        throw FormatException('DOCX image relationship $id is external and cannot be imported safely.');
      }
      final image = archive.findFile(target);
      if (image == null) {
        throw FormatException('DOCX image asset is missing: $target');
      }
      if (image.size <= 0 || image.size > maxImageBytes) {
        throw FormatException('DOCX image exceeds the supported 15 MB limit: $target');
      }
      final data = _fileBytes(image);
      if (data.isEmpty || data.length != image.size) {
        throw FormatException('DOCX image asset is unreadable: $target');
      }
      final ext = target.split('.').last.toLowerCase().split('?').first;
      if (!const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext)) {
        throw FormatException('DOCX image format is not supported: $ext');
      }
      final detectedExtension = detectImageExtension(data);
      if (detectedExtension == null ||
          detectedExtension != (ext == 'jpeg' ? 'jpg' : ext)) {
        throw FormatException('DOCX image bytes do not match the declared format: $target');
      }
      final path = '${imageDirectory.path}/imported_${DateTime.now().microsecondsSinceEpoch}_${savedImages.length}.$ext';
      await File(path).writeAsBytes(data, flush: true);
      savedImages[id] = path;
      return path;
    }

    final numberingFormats = _docxNumberingFormats(archive);
    final delta = <Map<String, dynamic>>[];
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p') {
        final paragraphProperties = _firstChild(child, 'pPr');
        final pageBreakBefore = paragraphProperties == null
            ? null
            : _firstChild(paragraphProperties, 'pageBreakBefore');
        if (_isOn(pageBreakBefore)) {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
        }
        await _appendDocxParagraph(child, _docxParagraphAttributes(child, numberingFormats), delta, saveImage, relationships);
      } else if (child.name.local == 'tbl') {
        final table = _docxTable(child);
        if (table.rows.isNotEmpty) {
          final data = <String, dynamic>{
            'rows': table.rows,
            'headerRow': table.headerRow,
            'version': 1,
            if (table.borderColor != null) 'borderColor': table.borderColor,
            if (table.backgroundColor != null) 'backgroundColor': table.backgroundColor,
          };
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode(data)}});
          delta.add({'insert': '\n'});
        }
      }
    }
    if (delta.isEmpty) delta.add({'insert': '\n'});
    _ensureTrailingNewline(delta);
    final pageLayout = _docxPageLayout(body);
    final pageBackground = _firstDescendant(document, 'background');
    final pageBackgroundColor = _parseDocxHexColor(
      pageBackground == null ? null : _attribute(pageBackground, 'color'),
    );
    if (pageBackgroundColor != null) {
      pageLayout['pageBackgroundColor'] = pageBackgroundColor;
    }
    final headerFooter = _docxHeaderFooter(archive, body, relationships);
    return WriterImportedDocument(
      delta: delta, title: _safeTitle(title), format: 'DOCX',
      pageLayout: pageLayout, headerText: headerFooter.$1, footerText: headerFooter.$2,
    );
  }

  static Future<void> _appendDocxParagraph(
    XmlElement paragraph,
    Map<String, dynamic> block,
    List<Map<String, dynamic>> delta,
    Future<String?> Function(String) saveImage,
    Map<String, String> relationships,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'rPr' || name == 'pPr') return;
      if (name == 'hyperlink') {
        final id = _attribute(node, 'id');
        final target = id == null ? null : _safeLink(relationships[id]);
        final linked = <String, dynamic>{...attrs, 'link': ?target};
        for (final child in node.children) { await walk(child, linked); }
        return;
      }
      if (name == 'r') {
        final runAttrs = <String, dynamic>{...attrs, ..._docxRunAttributes(_firstChild(node, 'rPr'))};
        for (final child in node.children) { await walk(child, runAttrs); }
        return;
      }
      if (name == 't') { _addText(delta, node.innerText, attrs); return; }
      if (name == 'tab') { _addText(delta, '\t', attrs); return; }
      if (name == 'br' && _attribute(node, 'type') == 'page') {
        delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
        return;
      }
      if (name == 'br' || name == 'cr') { _addText(delta, '\n', attrs); return; }
      if (name == 'blip') {
        final id = _attribute(node, 'embed');
        if (id == null) {
          throw const FormatException('DOCX image has no embedded relationship identifier.');
        }
        final path = await saveImage(id);
        if (path == null) {
          throw FormatException('DOCX image relationship $id could not be imported.');
        }
        delta.add({'insert': {'image': path}});
        return;
      }
      for (final child in node.children) { await walk(child, attrs); }
    }
    for (final child in paragraph.children) { await walk(child, const <String, dynamic>{}); }
    delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
  }

  static Map<String, Map<int, String>> _docxNumberingFormats(Archive archive) {
    final file = archive.findFile('word/numbering.xml');
    if (file == null) return const {};
    final document = XmlDocument.parse(utf8.decode(_fileBytes(file)));
    final abstractFormats = <String, Map<int, String>>{};
    for (final abstractNum in _descendants(document, 'abstractNum')) {
      final abstractId = _attribute(abstractNum, 'abstractNumId');
      if (abstractId == null) continue;
      final levels = <int, String>{};
      for (final level in _descendants(abstractNum, 'lvl')) {
        final levelIndex = (int.tryParse(_attribute(level, 'ilvl') ?? '0') ?? 0).clamp(0, 8).toInt();
        final numFmt = _firstChild(level, 'numFmt');
        final format = numFmt == null ? null : _attribute(numFmt, 'val');
        if (format != null) levels[levelIndex] = format;
      }
      if (levels.isNotEmpty) abstractFormats[abstractId] = levels;
    }
    final result = <String, Map<int, String>>{};
    for (final num in _descendants(document, 'num')) {
      final numId = _attribute(num, 'numId');
      final abstract = _firstChild(num, 'abstractNumId');
      final abstractId = abstract == null ? null : _attribute(abstract, 'val');
      final levels = abstractId == null ? null : abstractFormats[abstractId];
      if (numId == null || levels == null) continue;
      final resolved = Map<int, String>.from(levels);
      for (final override in _elementChildren(num).where((element) => element.name.local == 'lvlOverride')) {
        final levelIndex = (int.tryParse(_attribute(override, 'ilvl') ?? '0') ?? 0).clamp(0, 8).toInt();
        final overrideLevel = _firstChild(override, 'lvl');
        final overrideFormat = overrideLevel == null ? null : _firstChild(overrideLevel, 'numFmt');
        final format = overrideFormat == null ? null : _attribute(overrideFormat, 'val');
        if (format != null) resolved[levelIndex] = format;
      }
      result[numId] = resolved;
    }
    return result;
  }

  static Map<String, dynamic> _docxParagraphAttributes(
    XmlElement paragraph,
    Map<String, Map<int, String>> numberingFormats,
  ) {
    final props = _firstChild(paragraph, 'pPr');
    if (props == null) return {};
    final result = <String, dynamic>{};
    final style = _firstChild(props, 'pStyle');
    final styleId = style == null ? null : _attribute(style, 'val');
    final heading = styleId == null ? null : RegExp(r'heading([1-3])', caseSensitive: false).firstMatch(styleId);
    if (heading != null) result['header'] = int.parse(heading.group(1)!);
    final jc = _firstChild(props, 'jc');
    final align = jc == null ? null : _attribute(jc, 'val');
    const aligns = {
      'start': 'left', 'left': 'left', 'center': 'center',
      'right': 'right', 'end': 'right', 'both': 'justify',
      'distribute': 'justify',
    };
    if (aligns.containsKey(align)) result['align'] = aligns[align];
    final indentation = _firstChild(props, 'ind');
    final leftIndent = indentation == null
        ? null
        : int.tryParse(_attribute(indentation, 'left') ?? '');
    if (leftIndent != null && leftIndent > 0) {
      result['indent'] = (leftIndent / 360).round().clamp(0, 8);
    }
    final numbering = _firstChild(props, 'numPr');
    final numIdElement = numbering == null ? null : _firstChild(numbering, 'numId');
    final levelElement = numbering == null ? null : _firstChild(numbering, 'ilvl');
    final numId = numIdElement == null ? null : _attribute(numIdElement, 'val');
    final level = (int.tryParse(levelElement == null ? '0' : (_attribute(levelElement, 'val') ?? '0')) ?? 0).clamp(0, 8).toInt();
    final format = numId == null ? null : numberingFormats[numId]?[level] ?? numberingFormats[numId]?[0];
    if (format == 'bullet') {
      result['list'] = 'bullet';
    } else if (const {'decimal', 'decimalZero', 'lowerLetter', 'upperLetter', 'lowerRoman', 'upperRoman'}.contains(format)) {
      result['list'] = 'ordered';
    }
    if (level > 0 && result.containsKey('list')) result['indent'] = level;
    return result;
  }

  static Map<String, dynamic> _docxPageLayout(XmlElement body) {
    final section = _firstDescendant(body, 'sectPr');
    final defaults = <String, dynamic>{
      'pageSize': 'A4', 'orientation': 'Portrait', 'marginPreset': 'Normal',
      'top': 1.0, 'bottom': 1.0, 'left': 1.0, 'right': 1.0,
      'pageBackgroundColor': 0xFFFFFFFF,
      'showPageBorder': false,
    };
    if (section == null) return defaults;
    final size = _firstChild(section, 'pgSz');
    if (size != null) {
      final rawWidth = _attribute(size, 'w');
      final rawHeight = _attribute(size, 'h');
      final width = rawWidth == null ? null : double.tryParse(rawWidth);
      final height = rawHeight == null ? null : double.tryParse(rawHeight);
      if (width == null || height == null ||
          !width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
        throw const FormatException('DOCX page size has missing or invalid dimensions.');
      }
      final rawOrientation = _attribute(size, 'orient');
      if (rawOrientation != null &&
          !const {'portrait', 'landscape'}.contains(rawOrientation.toLowerCase())) {
        throw const FormatException('DOCX page orientation is invalid.');
      }
      final w = width / 1440;
      final h = height / 1440;
      final landscape = rawOrientation?.toLowerCase() == 'landscape' || w > h;
      final short = w < h ? w : h;
      final long = w < h ? h : w;
      const pages = <String, List<double>>{
        'A4': [8.27, 11.69], 'A5': [5.83, 8.27], 'Letter': [8.5, 11.0], 'Legal': [8.5, 14.0],
      };
      var closest = 'A4';
      var distance = double.infinity;
      for (final entry in pages.entries) {
        final d = (entry.value[0] - short).abs() + (entry.value[1] - long).abs();
        if (d < distance) { distance = d; closest = entry.key; }
      }
      if (distance > 0.15) {
        throw const FormatException('DOCX uses a custom page size that Writer cannot represent exactly.');
      }
      defaults['pageSize'] = closest;
      defaults['orientation'] = landscape ? 'Landscape' : 'Portrait';
    }
    final margins = _firstChild(section, 'pgMar');
    if (margins != null) {
      for (final key in ['top', 'bottom', 'left', 'right']) {
        final rawValue = _attribute(margins, key);
        final value = rawValue == null ? null : double.tryParse(rawValue);
        if (rawValue != null && (value == null || !value.isFinite)) {
          throw FormatException('DOCX has an invalid $key page margin.');
        }
        if (value != null) {
          final inches = value / 1440;
          if (inches < 0.25 || inches > 2.5) {
            throw FormatException('DOCX $key margin is outside Writer’s supported 0.25–2.50 inch range.');
          }
          defaults[key] = inches;
        }
      }
    }
    final pageBorders = _firstChild(section, 'pgBorders');
    if (pageBorders != null) {
      defaults['showPageBorder'] = _elementChildren(pageBorders).any((edge) {
        if (!const {'top', 'bottom', 'left', 'right'}.contains(edge.name.local)) {
          return false;
        }
        final value = _attribute(edge, 'val')?.toLowerCase();
        return value != null && !const {'none', 'nil'}.contains(value);
      });
    }
    return defaults;
  }

  static (String, String) _docxHeaderFooter(
    Archive archive, XmlElement body, Map<String, String> relationships,
  ) {
    final section = _firstDescendant(body, 'sectPr');
    if (section == null) return ('', '');
    String readPart(String referenceName) {
      final references = _elementChildren(section)
          .where((element) => element.name.local == referenceName)
          .toList(growable: false);
      if (references.length > 1) {
        throw FormatException('DOCX contains multiple $referenceName entries that Writer cannot represent.');
      }
      if (references.isEmpty) return '';
      final id = _attribute(references.single, 'id');
      final path = id == null ? null : relationships[id];
      if (path == null) {
        throw FormatException('DOCX $referenceName relationship is missing.');
      }
      if (Uri.tryParse(path)?.hasScheme == true) {
        throw FormatException('DOCX $referenceName points to an external resource.');
      }
      final file = archive.findFile(path);
      if (file == null || file.size <= 0 || file.size > 2 * 1024 * 1024) {
        throw FormatException('DOCX $referenceName part is missing, empty or exceeds 2 MB.');
      }
      final xml = XmlDocument.parse(utf8.decode(_fileBytes(file)));
      const unsupportedElements = {
        'tbl', 'drawing', 'pict', 'hyperlink', 'instrText',
        'tab', 'br', 'cr',
      };
      final simpleFields = xml.descendants.whereType<XmlElement>()
          .where((element) => element.name.local == 'fldSimple');
      for (final field in simpleFields) {
        final instruction = (_attribute(field, 'instr') ?? '').trim().toUpperCase();
        if (instruction != 'PAGE' && instruction != 'NUMPAGES') {
          throw FormatException('DOCX $referenceName contains a dynamic field that Writer cannot preserve.');
        }
      }
      if (xml.descendants.whereType<XmlElement>().any(
        (element) => unsupportedElements.contains(element.name.local),
      )) {
        throw FormatException('DOCX $referenceName contains tables, images, links or dynamic fields that Writer cannot preserve in its plain-text header/footer model.');
      }
      if (_descendants(xml, 'rPr').any((properties) => _elementChildren(properties).isNotEmpty)) {
        throw FormatException('DOCX $referenceName contains formatted runs that Writer cannot preserve in its plain-text header/footer model.');
      }
      String readNode(XmlNode node) {
        if (node is XmlText) return node.value;
        if (node is XmlElement) {
          if (node.name.local == 'fldSimple') {
            final instruction = (_attribute(node, 'instr') ?? '').trim().toUpperCase();
            return instruction == 'PAGE' ? '{page}' : '{pages}';
          }
          return node.children.map(readNode).join();
        }
        return '';
      }
      return _descendants(xml, 'p')
          .map((paragraph) => paragraph.children.map(readNode).join())
          .join('\n');
    }
    return (readPart('headerReference'), readPart('footerReference'));
  }

  static double? _lengthInches(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(cm|mm|in|pt)$').firstMatch(raw.trim());
    if (match == null) return null;
    final amount = double.tryParse(match.group(1)!);
    if (amount == null || !amount.isFinite) return null;
    return switch (match.group(2)) {
      'cm' => amount / 2.54, 'mm' => amount / 25.4, 'pt' => amount / 72, 'in' => amount, _ => null,
    };
  }

  static Map<String, dynamic> _odtPageLayout(ArchiveFile? stylesFile) {
    final defaults = <String, dynamic>{
      'pageSize': 'A4', 'orientation': 'Portrait', 'marginPreset': 'Normal',
      'top': 1.0, 'bottom': 1.0, 'left': 1.0, 'right': 1.0,
      'pageBackgroundColor': 0xFFFFFFFF,
      'showPageBorder': false,
    };
    if (stylesFile == null) return defaults;
    try {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      final props = _firstDescendant(doc, 'page-layout-properties');
      if (props == null) return defaults;
      final pageBackground = _parseOdtHexColor(
        _attribute(props, 'background-color'),
      );
      if (pageBackground != null) {
        defaults['pageBackgroundColor'] = pageBackground;
      }
      final borderValues = [
        'border',
        'border-top',
        'border-bottom',
        'border-left',
        'border-right',
      ].map((name) => _attribute(props, name)).whereType<String>();
      defaults['showPageBorder'] = borderValues.any(
        (value) => !RegExp(r'\bnone\b', caseSensitive: false).hasMatch(value),
      );
      final rawWidth = _attribute(props, 'page-width');
      final rawHeight = _attribute(props, 'page-height');
      final width = _lengthInches(rawWidth);
      final height = _lengthInches(rawHeight);
      if (rawWidth != null || rawHeight != null) {
        if (width == null || height == null || width <= 0 || height <= 0) {
          throw const FormatException('ODT page size has missing, invalid or unsupported dimensions.');
        }
        final rawOrientation = _attribute(props, 'print-orientation');
        if (rawOrientation != null &&
            !const {'portrait', 'landscape'}.contains(rawOrientation.toLowerCase())) {
          throw const FormatException('ODT page orientation is invalid.');
        }
        final landscape = rawOrientation?.toLowerCase() == 'landscape' || width > height;
        final short = width < height ? width : height;
        final long = width < height ? height : width;
        const pages = <String, List<double>>{
          'A4': [8.27, 11.69], 'A5': [5.83, 8.27], 'Letter': [8.5, 11.0], 'Legal': [8.5, 14.0],
        };
        var closest = 'A4';
        var distance = double.infinity;
        for (final entry in pages.entries) {
          final d = (entry.value[0] - short).abs() + (entry.value[1] - long).abs();
          if (d < distance) { distance = d; closest = entry.key; }
        }
        if (distance > 0.15) {
          throw const FormatException('ODT uses a custom page size that Writer cannot represent exactly.');
        }
        defaults['pageSize'] = closest;
        defaults['orientation'] = landscape ? 'Landscape' : 'Portrait';
      }
      for (final pair in const {'top': 'margin-top', 'bottom': 'margin-bottom', 'left': 'margin-left', 'right': 'margin-right'}.entries) {
        final rawValue = _attribute(props, pair.value);
        final value = _lengthInches(rawValue);
        if (rawValue != null && value == null) {
          throw FormatException('ODT has an invalid ${pair.key} page margin.');
        }
        if (value != null) {
          if (value < 0.25 || value > 2.5) {
            throw FormatException('ODT ${pair.key} margin is outside Writer’s supported 0.25–2.50 inch range.');
          }
          defaults[pair.key] = value;
        }
      }
    }
    return defaults;
  }

  static (String, String) _odtHeaderFooter(ArchiveFile? stylesFile) {
    if (stylesFile == null) return ('', '');
    final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
    final master = _firstDescendant(doc, 'master-page');
    if (master == null) return ('', '');
    String readPart(String name) {
      final part = _firstChild(master, name);
      if (part == null) return '';
      const unsupported = {
        'table', 'image', 'a', 'span', 'list', 's', 'tab', 'line-break',
        'date', 'time',
      };
      if (part.descendants.whereType<XmlElement>().any(
        (element) => unsupported.contains(element.name.local),
      ) || _descendants(part, 'p').any((paragraph) => _attribute(paragraph, 'style-name') != null)) {
        throw FormatException('ODT $name contains rich content that Writer cannot preserve in its plain-text header/footer model.');
      }
      String readNode(XmlNode node) {
        if (node is XmlText) return node.value;
        if (node is XmlElement) {
          if (node.name.local == 'page-number') return '{page}';
          if (node.name.local == 'page-count') return '{pages}';
          return node.children.map(readNode).join();
        }
        return '';
      }
      return _descendants(part, 'p')
          .map((paragraph) => paragraph.children.map(readNode).join())
          .join('\n');
    }
    return (readPart('header'), readPart('footer'));
  }

  static bool _isOn(XmlElement? element) {
    if (element == null) return false;
    final value = _attribute(element, 'val')?.toLowerCase();
    return value == null || !const {'0', 'false', 'off', 'none'}.contains(value);
  }

  static String _fontFamilyCategory(String family) {
    final value = family.toLowerCase().trim().replaceAll('"', '').replaceAll("'", '');
    if (value.isEmpty || value.contains('math')) {
      throw const FormatException('Document font family is empty.');
    }
    if (value.contains('sans') ||
        value.contains('arial') ||
        value.contains('aptos') ||
        value.contains('calibri') ||
        value.contains('helvetica') ||
        value.contains('roboto') ||
        value.contains('verdana') ||
        value.contains('tahoma') ||
        value.contains('segoe') ||
        value.contains('liberation sans') ||
        value.contains('dejavu sans')) {
      return 'sans-serif';
    }
    if (value.contains('serif') ||
        value.contains('times') ||
        value.contains('georgia') ||
        value.contains('cambria') ||
        value.contains('garamond') ||
        value.contains('palatino') ||
        value.contains('book antiqua') ||
        value.contains('liberation serif') ||
        value.contains('dejavu serif')) {
      return 'serif';
    }
    throw FormatException(
      'Document uses the unsupported font family "$family". Import is stopped rather than silently substituting a different font.',
    );
  }

  static String _fontFamilyCategoryFromList(String families) {
    final values = families
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty);
    final categoryValues = values.toList(growable: false);
    if (categoryValues.isEmpty) {
      throw const FormatException('Document font family list is empty.');
    }
    final categories = categoryValues.map(_fontFamilyCategory).toSet();
    if (categories.length != 1) {
      throw const FormatException(
        'Document uses multiple incompatible font families in one text style that Writer cannot preserve.',
      );
    }
    return categories.single;
  }

  static Map<String, dynamic> _docxRunAttributes(XmlElement? props) {
    if (props == null) return {};
    final result = <String, dynamic>{};
    if (_isOn(_firstChild(props, 'b'))) result['bold'] = true;
    if (_isOn(_firstChild(props, 'i'))) result['italic'] = true;
    if (_isOn(_firstChild(props, 'u'))) result['underline'] = true;
    if (_isOn(_firstChild(props, 'strike'))) result['strike'] = true;
    final color = _firstChild(props, 'color');
    final colorValue = color == null ? null : _attribute(color, 'val');
    if (colorValue != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(colorValue)) {
      result['color'] = '#$colorValue';
    }
    const highlightColors = {
      'black': '#000000', 'blue': '#0000FF', 'cyan': '#00FFFF',
      'darkBlue': '#000080', 'darkCyan': '#008080', 'darkGray': '#808080',
      'darkGreen': '#008000', 'darkMagenta': '#800080', 'darkRed': '#800000',
      'darkYellow': '#808000', 'green': '#00FF00', 'lightGray': '#D3D3D3',
      'magenta': '#FF00FF', 'red': '#FF0000', 'white': '#FFFFFF',
      'yellow': '#FFFF00',
    };
    final highlight = _firstChild(props, 'highlight');
    final highlightValue = highlight == null ? null : _attribute(highlight, 'val');
    if (highlightValue != null && highlightColors.containsKey(highlightValue)) {
      result['background'] = highlightColors[highlightValue];
    }
    final shading = _firstChild(props, 'shd');
    final fill = shading == null ? null : _attribute(shading, 'fill');
    if (fill != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(fill)) {
      result['background'] = '#$fill';
    }
    final size = _firstChild(props, 'sz');
    final complexSize = _firstChild(props, 'szCs');
    final halfPoints = size == null
        ? null
        : int.tryParse(_attribute(size, 'val') ?? '');
    final complexHalfPoints = complexSize == null
        ? null
        : int.tryParse(_attribute(complexSize, 'val') ?? '');
    if (halfPoints != null &&
        complexHalfPoints != null &&
        halfPoints != complexHalfPoints) {
      throw const FormatException(
        'DOCX uses different Western and complex-script font sizes that Writer cannot preserve in one text run.',
      );
    }
    final effectiveHalfPoints = complexHalfPoints ?? halfPoints;
    if (effectiveHalfPoints != null &&
        effectiveHalfPoints >= 12 &&
        effectiveHalfPoints <= 192) {
      result['size'] = (effectiveHalfPoints / 2 * 4 / 3).toStringAsFixed(2);
    }
    final fonts = _firstChild(props, 'rFonts');
    if (fonts != null) {
      const themePairs = {
        'ascii': 'asciiTheme',
        'hAnsi': 'hAnsiTheme',
        'eastAsia': 'eastAsiaTheme',
        'cs': 'cstheme',
      };
      for (final pair in themePairs.entries) {
        if (_attribute(fonts, pair.value) != null &&
            (_attribute(fonts, pair.key)?.trim().isNotEmpty != true)) {
          throw const FormatException(
            'DOCX run uses a theme-based font for a script without an explicit family; Writer cannot resolve it safely.',
          );
        }
      }
      if (_attribute(fonts, 'csTheme') != null &&
          (_attribute(fonts, 'cs')?.trim().isNotEmpty != true)) {
        throw const FormatException(
          'DOCX run uses a complex-script theme font that Writer cannot resolve safely.',
        );
      }
      final familyValues = ['ascii', 'hAnsi', 'eastAsia', 'cs']
          .map((key) => _attribute(fonts, key))
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet();
      if (familyValues.isNotEmpty) {
        final categories = familyValues.map(_fontFamilyCategory).toSet();
        if (categories.length != 1) {
          throw const FormatException(
            'DOCX run uses different script-specific font families that Writer cannot preserve in one text run.',
          );
        }
        result['font'] = categories.single;
      }
    }
    return result;
  }

  static ({
    List<List<String>> rows,
    int? borderColor,
    int? backgroundColor,
    bool headerRow,
  }) _docxTable(XmlElement table) {
    if (_descendants(table, 'tbl').isNotEmpty) {
      throw const FormatException(
        'Nested DOCX tables are not supported yet. Import is stopped rather than flattening nested cell content.',
      );
    }
    for (final cell in _descendants(table, 'tc')) {
      final properties = _firstChild(cell, 'tcPr');
      final columnSpan = properties == null ? null : _firstChild(properties, 'gridSpan');
      final span = columnSpan == null ? 1 : (int.tryParse(_attribute(columnSpan, 'val') ?? '1') ?? 1);
      final verticalMerge = properties == null ? null : _firstChild(properties, 'vMerge');
      if (span != 1 || verticalMerge != null) {
        throw const FormatException(
          'This DOCX table contains merged cells. Writer cannot preserve merged-cell structure yet, so import is stopped rather than flattening the table.',
        );
      }
    }
    for (final cell in _descendants(table, 'tc')) {
      final hasRichRuns = _descendants(cell, 'rPr')
          .any((properties) => _elementChildren(properties).isNotEmpty);
      final hasParagraphFormatting = _descendants(cell, 'pPr')
          .any((properties) => _elementChildren(properties).isNotEmpty);
      const unsupportedCellElements = {
        'drawing', 'pict', 'blip', 'hyperlink', 'fldSimple',
        'instrText', 'footnoteReference', 'endnoteReference',
      };
      if (hasRichRuns || hasParagraphFormatting ||
          cell.descendants.whereType<XmlElement>().any(
            (element) => unsupportedCellElements.contains(element.name.local),
          )) {
        throw const FormatException(
          'DOCX table cells contain rich text, paragraph formatting, links, images or fields that Writer cannot preserve yet. Import is stopped rather than flattening cell formatting.',
        );
      }
    }
    int? borderColor;
    int? backgroundColor;
    final tableProperties = _firstChild(table, 'tblPr');
    final borders = tableProperties == null ? null : _firstChild(tableProperties, 'tblBorders');
    if (borders != null) {
      for (final border in _elementChildren(borders)) {
        final value = _attribute(border, 'val');
        if (value == 'nil' || value == 'none') continue;
        final color = _parseDocxHexColor(_attribute(border, 'color'));
        if (color != null) {
          if (borderColor != null && borderColor != color) {
            throw const FormatException('DOCX table uses different border colors that Writer cannot represent uniformly.');
          }
          borderColor = color;
        }
      }
    }
    final rows = <List<String>>[];
    final sourceRows = _elementChildren(table)
        .where((element) => element.name.local == 'tr')
        .toList(growable: false);
    if (sourceRows.length > 20) {
      throw const FormatException('DOCX table exceeds Writer’s 20-row limit.');
    }
    var headerRow = false;
    for (var rowIndex = 0; rowIndex < sourceRows.length; rowIndex++) {
      final row = sourceRows[rowIndex];
      final rowProperties = _firstChild(row, 'trPr');
      if (rowIndex == 0 && rowProperties != null && _isOn(_firstChild(rowProperties, 'tblHeader'))) {
        headerRow = true;
      }
      final sourceCells = _elementChildren(row)
          .where((element) => element.name.local == 'tc')
          .toList(growable: false);
      if (sourceCells.length > 10) {
        throw const FormatException('DOCX table exceeds Writer’s 10-column limit.');
      }
      final cells = <String>[];
      for (final cell in sourceCells) {
        final properties = _firstChild(cell, 'tcPr');
        final shading = properties == null ? null : _firstChild(properties, 'shd');
        final fill = shading == null ? null : _parseDocxHexColor(_attribute(shading, 'fill'));
        if (fill != null) {
          if (backgroundColor != null && backgroundColor != fill) {
            throw const FormatException('DOCX table uses different cell fills that Writer cannot represent uniformly.');
          }
          backgroundColor = fill;
        }
        final value = _descendants(cell, 'p').map(_plainText).join('\n');
        if (value.length > 20000) {
          throw const FormatException('DOCX table cell exceeds Writer’s 20,000-character limit.');
        }
        cells.add(value);
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return (
      rows: rows,
      borderColor: borderColor,
      backgroundColor: backgroundColor,
      headerRow: headerRow,
    );
  }

  static int? _parseDocxHexColor(String? value) {
    if (value == null || value.toLowerCase() == 'auto') return null;
    final match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(value.trim());
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static Future<WriterImportedDocument> _importOdt(
    Uint8List bytes, Directory imageDirectory, String title,
  ) async {
    final archive = _decodeArchive(bytes);
    final file = archive.findFile('content.xml');
    if (file == null) throw const FormatException('ODT content.xml is missing.');
    final content = XmlDocument.parse(utf8.decode(_fileBytes(file)));
    final body = _firstDescendant(content, 'text');
    if (body == null) throw const FormatException('ODT text body is missing.');
    const unsupportedOdtElements = {
      'section', 'note', 'annotation', 'bookmark-start', 'bookmark-end',
      'reference-mark', 'page-number', 'page-count', 'date', 'time',
      'tracked-changes', 'changed-region', 'insertion', 'deletion',
      'change-start', 'change-end', 'text-box', 'object', 'object-ole',
      'plugin', 'applet', 'script', 'event-listeners', 'ruby',
    };
    if (content.descendants.whereType<XmlElement>().any(
      (element) => unsupportedOdtElements.contains(element.name.local),
    )) {
      throw const FormatException(
        'This ODT contains sections, notes, annotations, bookmarks, tracked changes, text boxes, scripts or dynamic fields that Writer cannot preserve yet. Import is stopped to prevent silent loss.',
      );
    }

    final styles = <String, Map<String, dynamic>>{};
    final paragraphStyles = <String, Map<String, dynamic>>{};
    final tableCellStyles = <String, Map<String, dynamic>>{};
    final stylesFile = archive.findFile('styles.xml');
    if (stylesFile != null) {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      final pageLayouts = _descendants(doc, 'page-layout-properties').toList(growable: false);
      final layoutSignatures = pageLayouts.map((props) => [
        'page-width', 'page-height', 'print-orientation', 'background-color',
        'margin-top', 'margin-bottom', 'margin-left', 'margin-right',
      ].map((name) => _attribute(props, name) ?? '').join('|')).toSet();
      if (layoutSignatures.length > 1) {
        throw const FormatException(
          'This ODT uses multiple page layouts. Import is stopped rather than silently flattening section-specific page geometry.',
        );
      }
      final masters = _descendants(doc, 'master-page').toList(growable: false);
      final masterSignatures = masters.map((master) {
        String part(String name) {
          final element = _firstChild(master, name);
          return element == null
              ? ''
              : _descendants(element, 'p').map(_plainText).join('\n');
        }
        return '${part('header')}\\u0000${part('footer')}';
      }).toSet();
      if (masterSignatures.length > 1) {
        throw const FormatException(
          'This ODT uses different master-page headers or footers. Import is stopped to prevent silently dropping page-specific content.',
        );
      }
      for (final style in _descendants(doc, 'style')) {
        final name = _attribute(style, 'name');
        final props = _firstDescendant(style, 'text-properties');
        final paragraphProps = _firstDescendant(style, 'paragraph-properties');
        if (name != null && props != null) styles[name] = _odtTextAttributes(props);
        if (name != null && paragraphProps != null) {
          paragraphStyles[name] = _odtParagraphAttributes(paragraphProps);
        }
        if (name != null && _attribute(style, 'family') == 'table-cell') {
          final cellProps = _firstDescendant(style, 'table-cell-properties');
          if (cellProps != null) {
            final cellStyle = <String, dynamic>{};
            final background = _parseOdtHexColor(_attribute(cellProps, 'background-color'));
            final borderColors = [
              'border', 'border-top', 'border-bottom', 'border-left', 'border-right',
            ].map((key) => _parseOdtBorderColor(_attribute(cellProps, key)))
                .whereType<int>().toSet();
            if (borderColors.length > 1) {
              throw const FormatException('ODT table-cell style uses different border colors that Writer cannot represent uniformly.');
            }
            if (background != null) cellStyle['backgroundColor'] = background;
            if (borderColors.isNotEmpty) cellStyle['borderColor'] = borderColors.single;
            tableCellStyles[name] = cellStyle;
          }
        }
      }
    }

    await imageDirectory.create(recursive: true);
    final delta = <Map<String, dynamic>>[];
    var imageIndex = 0;
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p' || child.name.local == 'h') {
        if (_attribute(child, 'style-name') == 'OFFYNEXPageBreak') {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
          delta.add({'insert': '\n'});
          continue;
        }
        final block = <String, dynamic>{};
        final paragraphStyleName = _attribute(child, 'style-name');
        if (paragraphStyleName != null) {
          block.addAll(paragraphStyles[paragraphStyleName] ?? const {});
        }
        if (block.remove('pageBreakBefore') == true) {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
        }
        if (child.name.local == 'h') {
          final level = int.tryParse(_attribute(child, 'outline-level') ?? '1') ?? 1;
          block['header'] = level.clamp(1, 3).toInt();
        }
        await _appendOdtParagraph(child, styles, delta, archive, imageDirectory, () => imageIndex++);
        delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
      } else if (child.name.local == 'list') {
        Future<void> appendList(XmlElement list, int level) async {
          final listKind = _odtListKind(
            stylesFile,
            _attribute(list, 'style-name'),
          );
          for (final item in _elementChildren(list)
              .where((element) => element.name.local == 'list-item')) {
            for (final node in _elementChildren(item)) {
              if (node.name.local == 'p' || node.name.local == 'h') {
                await _appendOdtParagraph(
                  node, styles, delta, archive, imageDirectory,
                  () => imageIndex++,
                );
                final block = <String, dynamic>{};
                final styleName = _attribute(node, 'style-name');
                if (styleName != null) {
                  block.addAll(paragraphStyles[styleName] ?? const {});
                }
                if (node.name.local == 'h') {
                  final headingLevel =
                      int.tryParse(_attribute(node, 'outline-level') ?? '1') ?? 1;
                  block['header'] = headingLevel.clamp(1, 3).toInt();
                }
                if (block.remove('pageBreakBefore') == true) {
                  delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
                }
                block['list'] = listKind;
                block['indent'] = level;
                delta.add({'insert': '\n', 'attributes': block});
              } else if (node.name.local == 'list') {
                if (level >= 8) {
                  throw const FormatException(
                    'ODT list nesting exceeds Writer’s 9-level limit.',
                  );
                }
                await appendList(node, level + 1);
              }
            }
          }
        }

        await appendList(child, 0);
      } else if (child.name.local == 'table') {
        final table = _odtTable(child, tableCellStyles);
        if (table.rows.isNotEmpty) {
          final data = <String, dynamic>{
            'rows': table.rows,
            'headerRow': table.headerRow,
            'version': 1,
            if (table.borderColor != null) 'borderColor': table.borderColor,
            if (table.backgroundColor != null) 'backgroundColor': table.backgroundColor,
          };
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode(data)}});
          delta.add({'insert': '\n'});
        }
      }
    }
    if (delta.isEmpty) delta.add({'insert': '\n'});
    _ensureTrailingNewline(delta);
    final pageLayout = _odtPageLayout(stylesFile);
    final headerFooter = _odtHeaderFooter(stylesFile);
    return WriterImportedDocument(
      delta: delta, title: _safeTitle(title), format: 'ODT',
      pageLayout: pageLayout, headerText: headerFooter.$1, footerText: headerFooter.$2,
    );
  }

  static Future<void> _appendOdtParagraph(
    XmlElement paragraph,
    Map<String, Map<String, dynamic>> styles,
    List<Map<String, dynamic>> delta,
    Archive archive,
    Directory imageDirectory,
    int Function() nextImage,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is XmlText) { _addText(delta, node.value, attrs); return; }
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'a') {
        final target = _safeLink(_attribute(node, 'href'));
        final linked = <String, dynamic>{...attrs, 'link': ?target};
        for (final child in node.children) { await walk(child, linked); }
        return;
      }
      if (name == 'span') {
        final style = _attribute(node, 'style-name');
        final merged = <String, dynamic>{...attrs, if (style != null && styles.containsKey(style)) ...styles[style]!};
        for (final child in node.children) { await walk(child, merged); }
        return;
      }
      if (name == 's') {
        final count = (int.tryParse(_attribute(node, 'c') ?? '1') ?? 1).clamp(1, 100).toInt();
        _addText(delta, List<String>.filled(count, ' ').join(), attrs);
        return;
      }
      if (name == 'tab') { _addText(delta, '\t', attrs); return; }
      if (name == 'line-break') { _addText(delta, '\n', attrs); return; }
      if (name == 'image') {
        final href = _attribute(node, 'href');
        if (href == null || href.trim().isEmpty ||
            href.startsWith('/') || href.contains('..') ||
            Uri.tryParse(href)?.hasScheme == true) {
          throw const FormatException('ODT contains an unsafe or unsupported image path.');
        }
        final extension = href.split('.').last.toLowerCase().split('?').first;
        if (!const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(extension)) {
          throw FormatException('ODT image format is not supported: $extension');
        }
        final image = archive.findFile(href);
        if (image == null) {
          throw FormatException('ODT image asset is missing: $href');
        }
        if (image.size <= 0 || image.size > maxImageBytes) {
          throw FormatException('ODT image is empty or exceeds the 15 MB limit: $href');
        }
        final data = _fileBytes(image);
        if (data.isEmpty || data.length != image.size) {
          throw FormatException('ODT image asset is unreadable: $href');
        }
        final detectedExtension = detectImageExtension(data);
        if (detectedExtension == null ||
            detectedExtension != (extension == 'jpeg' ? 'jpg' : extension)) {
          throw FormatException('ODT image bytes do not match the declared format: $href');
        }
        final path = '${imageDirectory.path}/odt_${DateTime.now().microsecondsSinceEpoch}_${nextImage()}.$extension';
        await File(path).writeAsBytes(data, flush: true);
        delta.add({'insert': {'image': path}});
        return;
      }
      for (final child in node.children) { await walk(child, attrs); }
    }
    for (final child in paragraph.children) { await walk(child, const <String, dynamic>{}); }
  }

  static String _odtListKind(ArchiveFile? stylesFile, String? styleName) {
    if (stylesFile == null || styleName == null) return 'bullet';
    try {
      final document = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      for (final listStyle in _descendants(document, 'list-style')) {
        if (_attribute(listStyle, 'name') != styleName) continue;
        return _firstDescendant(listStyle, 'list-level-style-number') == null
            ? 'bullet'
            : 'ordered';
      }
    } catch (_) {
      return 'bullet';
    }
    return 'bullet';
  }

  static Map<String, dynamic> _odtParagraphAttributes(XmlElement props) {
    final result = <String, dynamic>{};
    final alignment = _attribute(props, 'text-align');
    const alignments = {
      'start': 'left', 'left': 'left', 'center': 'center',
      'right': 'right', 'end': 'right', 'justify': 'justify',
    };
    if (alignments.containsKey(alignment)) result['align'] = alignments[alignment];
    final margin = _lengthInches(_attribute(props, 'margin-left'));
    if (margin != null && margin > 0) {
      result['indent'] = (margin / 0.25).round().clamp(0, 8);
    }
    if (_attribute(props, 'break-before') == 'page') {
      result['pageBreakBefore'] = true;
    }
    return result;
  }

  static Map<String, dynamic> _odtTextAttributes(XmlElement props) {
    final result = <String, dynamic>{};
    final weight = _attribute(props, 'font-weight');
    if (weight == 'bold' || weight == '700') result['bold'] = true;
    if (_attribute(props, 'font-style') == 'italic') result['italic'] = true;
    final underline = _attribute(props, 'text-underline-style');
    if (underline != null && underline != 'none') result['underline'] = true;
    final color = _attribute(props, 'color');
    if (color != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)) result['color'] = color;
    final strike = _attribute(props, 'text-line-through-style');
    if (strike != null && strike != 'none') result['strike'] = true;
    final background = _attribute(props, 'background-color');
    if (background != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(background)) result['background'] = background;
    double? parseQuillFontSize(String? raw) {
      if (raw == null) return null;
      final match =
          RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px)
    return result;
  }

  static ({
    List<List<String>> rows,
    int? borderColor,
    int? backgroundColor,
    bool headerRow,
  }) _odtTable(
    XmlElement table,
    Map<String, Map<String, dynamic>> cellStyles,
  ) {
    if (_descendants(table, 'table').isNotEmpty) {
      throw const FormatException(
        'Nested ODT tables are not supported yet. Import is stopped rather than flattening nested cell content.',
      );
    }
    final rows = <List<String>>[];
    int? borderColor;
    int? backgroundColor;
    var headerRow = false;
    final sourceRows = _descendants(table, 'table-row').toList(growable: false);
    if (sourceRows.length > 20) {
      throw const FormatException('ODT table exceeds Writer’s 20-row limit.');
    }
    for (var rowIndex = 0; rowIndex < sourceRows.length; rowIndex++) {
      final row = sourceRows[rowIndex];
      final sourceCells = _elementChildren(row)
          .where((element) => element.name.local == 'table-cell' || element.name.local == 'covered-table-cell')
          .toList(growable: false);
      if (sourceCells.length > 10) {
        throw const FormatException('ODT table exceeds Writer’s 10-column limit.');
      }
      final cells = <String>[];
      for (final cell in sourceCells) {
        if (cell.name.local == 'covered-table-cell' ||
            _attribute(cell, 'number-columns-spanned') != null ||
            _attribute(cell, 'number-rows-spanned') != null) {
          throw const FormatException(
            'This ODT table contains merged cells. Writer cannot preserve merged-cell structure yet, so import is stopped rather than flattening the table.',
          );
        }
        const unsupportedCellElements = {'span', 'a', 'list', 'image', 'line-break'};
        if (cell.descendants.whereType<XmlElement>().any(
          (element) => unsupportedCellElements.contains(element.name.local),
        )) {
          throw const FormatException(
            'ODT table cells contain rich text, lists, links, images or line breaks that Writer cannot preserve yet. Import is stopped rather than flattening cell formatting.',
          );
        }
        final styleName = _attribute(cell, 'style-name');
        final style = styleName == null ? null : cellStyles[styleName];
        if (style != null) {
          final nextBorder = style['borderColor'] as int?;
          final nextBackground = style['backgroundColor'] as int?;
          if (borderColor != null && nextBorder != null && borderColor != nextBorder) {
            throw const FormatException('ODT table uses different cell border colors that Writer cannot represent uniformly.');
          }
          if (backgroundColor != null && nextBackground != null && backgroundColor != nextBackground) {
            throw const FormatException('ODT table uses different cell fills that Writer cannot represent uniformly.');
          }
          borderColor ??= nextBorder;
          backgroundColor ??= nextBackground;
          final rowParent = row.parent;
          if (rowIndex == 0 &&
              (styleName?.endsWith('Header') == true ||
                  (rowParent is XmlElement &&
                      rowParent.name.local == 'table-header-rows'))) {
            headerRow = true;
          }
        }
        final value = _descendants(cell, 'p').map(_plainText).join('\n');
        if (value.length > 20000) {
          throw const FormatException('ODT table cell exceeds Writer’s 20,000-character limit.');
        }
        final requestedRepeat = int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1;
        if (requestedRepeat < 1 || requestedRepeat > 10 - cells.length) {
          throw const FormatException('ODT repeated table cells exceed Writer’s 10-column limit.');
        }
        for (var index = 0; index < requestedRepeat; index++) {
          cells.add(value);
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1;
      if (repeatedRows < 1 || repeatedRows > 20 - rows.length) {
        throw const FormatException('ODT repeated table rows exceed Writer’s 20-row limit.');
      }
      for (var index = 0; index < repeatedRows; index++) {
        rows.add(List<String>.from(cells));
      }
    }
    return (
      rows: rows,
      borderColor: borderColor,
      backgroundColor: backgroundColor,
      headerRow: headerRow,
    );
  }

  static int? _parseOdtHexColor(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(value.trim());
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static int? _parseOdtBorderColor(String? value) {
    if (value == null) return null;
    final match = RegExp(r'#([0-9A-Fa-f]{6})').firstMatch(value);
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    const sizes = <String, List<double>>{
      'A4': [21.0, 29.7],
      'A5': [14.8, 21.0],
      'Letter': [21.59, 27.94],
      'Legal': [21.59, 35.56],
    };
    final page = List<double>.from(sizes[pageLayout['pageSize']] ?? sizes['A4']!);
    if (pageLayout['orientation'] == 'Landscape') {
      final oldWidth = page[0];
      page[0] = page[1];
      page[1] = oldWidth;
    }
    double marginCm(String key) {
      final value = pageLayout[key];
      final inches = value is num && value.isFinite
          ? value.toDouble().clamp(0.25, 2.5).toDouble()
          : 1.0;
      return inches * 2.54;
    }
    String margin(String key) => '${marginCm(key).toStringAsFixed(2)}cm';
    final maxImageWidthCm =
        math.max(1.0, page[0] - marginCm('left') - marginCm('right'));
    final maxImageHeightCm =
        math.max(1.0, page[1] - marginCm('top') - marginCm('bottom'));
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final paragraphStyles = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      final alignment = switch (block['align']?.toString()) {
        'center' => 'center',
        'right' => 'end',
        'justify' => 'justify',
        'left' => 'start',
        _ => null,
      };
      if (alignment != null) {
        properties.add('fo:text-align="$alignment"');
      }
      final rawIndent = block['indent'];
      final indent = (rawIndent is num
              ? rawIndent.toDouble()
              : double.tryParse(rawIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
      if (indent > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered') {
        properties.add(
          'fo:margin-left="${(indent * 0.635).toStringAsFixed(3)}cm"',
        );
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return paragraphStyles.putIfAbsent(
        key,
        () => 'P_${paragraphStyles.length + 1}',
      );
    }

    String inlineStyleName(Map<String, dynamic> attrs) {
      final properties = <String>[];
      if (attrs['bold'] == true) properties.add('fo:font-weight="bold"');
      if (attrs['italic'] == true) properties.add('fo:font-style="italic"');
      if (attrs['underline'] == true) properties.add('style:text-underline-style="solid"');
      if (attrs['strike'] == true) properties.add('style:text-line-through-style="solid"');
      final color = attrs['color']?.toString();
      if (color != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)) properties.add('fo:color="$color"');
      final background = attrs['background']?.toString();
      if (background != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(background)) properties.add('fo:background-color="$background"');
      final rawSize = double.tryParse(attrs['size']?.toString() ?? '');
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 192) {
        final sizeInPoints = '${(rawSize * 0.75).toStringAsFixed(2)}pt';
        properties.add('fo:font-size="$sizeInPoints"');
        properties.add('style:font-size-complex="$sizeInPoints"');
      }
      final fontName = attrs['font'] == 'serif'
          ? 'Noto Serif Bengali'
          : attrs['font'] == 'sans-serif'
              ? 'Noto Sans Bengali'
              : null;
      if (fontName != null) {
        properties.add('fo:font-family="$fontName"');
        properties.add('style:font-name="$fontName"');
        properties.add('style:font-name-complex="$fontName"');
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    var totalImageBytes = 0;
    var tableStyleIndex = 0;
    final tableCellStyles = StringBuffer();
    String tableColorHex(Object? value, String fallback) {
      if (value is! int) return fallback;
      return (value & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    }
    final openListKinds = <String>[];
    final openListItems = <bool>[];

    void closeListLevel() {
      if (openListKinds.isEmpty) return;
      if (openListItems.last) content.write('</text:list-item>');
      content.write('</text:list>');
      openListKinds.removeLast();
      openListItems.removeLast();
    }

    void closeList() {
      while (openListKinds.isNotEmpty) {
        closeListLevel();
      }
    }

    void flushParagraph([
      Map<String, dynamic> block = const {},
      bool includeEmpty = true,
    ]) {
      final value = paragraph.toString();
      paragraph.clear();
      if (value.isEmpty && !includeEmpty) {
        closeList();
        return;
      }
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 3 ? 'text:h' : 'text:p';
      final headingLevel = heading is int ? ' text:outline-level="$heading"' : '';
      final paragraphStyle = paragraphStyleName(block);
      final styleAttribute = paragraphStyle.isEmpty
          ? ''
          : ' text:style-name="$paragraphStyle"';
      final element = '<$tag$headingLevel$styleAttribute>$value</$tag>';
      final rawListKind = block['list'];
      if (rawListKind == 'bullet' || rawListKind == 'ordered') {
        final listKind = rawListKind as String;
        final rawIndent = block['indent'];
        final requestedLevel = rawIndent is num
            ? rawIndent.toInt()
            : int.tryParse(rawIndent?.toString() ?? '') ?? 0;
        final listLevel = requestedLevel.clamp(0, 8).toInt();

        while (openListKinds.length > listLevel + 1) {
          closeListLevel();
        }
        if (openListKinds.length == listLevel + 1 &&
            openListKinds.last != listKind) {
          closeListLevel();
        }
        while (openListKinds.length <= listLevel) {
          if (openListKinds.isNotEmpty && !openListItems.last) {
            content.write('<text:list-item><text:p/>');
            openListItems[openListItems.length - 1] = true;
          }
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
          openListKinds.add(listKind);
          openListItems.add(false);
        }
        if (openListItems.last) content.write('</text:list-item>');
        content.write('<text:list-item>$element');
        openListItems[openListItems.length - 1] = true;
      } else {
        closeList();
        content.write(element);
      }
    }

    for (final operation in delta) {
      final insert = operation['insert'];
      final raw = operation['attributes'];
      final attrs = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (insert is String) {
        final parts = insert.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (parts[i].isNotEmpty) {
            var value = _xmlEscape(parts[i]);
            final styleName = inlineStyleName(attrs);
            if (styleName.isNotEmpty) value = '<text:span text:style-name="$styleName">$value</text:span>';
            final link = _safeLink(attrs['link']?.toString());
            if (link != null) value = '<text:a xlink:href="${_xmlEscape(link)}">$value</text:a>';
            paragraph.write(value);
          }
          if (i < parts.length - 1) flushParagraph(attrs);
        }
      } else if (insert is Map && insert['image'] is String) {
        flushParagraph(attrs, false);
        closeList();
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) throw const FormatException('Image exceeds 15 MB.');
        totalImageBytes += data.length;
        if (totalImageBytes > maxExpandedBytes) {
          throw const FormatException('Writer ODT images exceed the 60 MB combined export limit.');
        }
        final filename = source.path.split(Platform.pathSeparator).last;
        final dot = filename.lastIndexOf('.');
        final declaredExtension =
            dot > 0 ? filename.substring(dot + 1).toLowerCase() : '';
        const supportedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};
        final detectedExtension = detectImageExtension(data);
        if (detectedExtension == null ||
            (declaredExtension.isNotEmpty &&
                (!supportedExtensions.contains(declaredExtension) ||
                    detectedExtension !=
                        (declaredExtension == 'jpeg' ? 'jpg' : declaredExtension)))) {
          throw FormatException('Writer image format is unsupported or does not match its saved file extension: ${source.path}');
        }
        final ext = detectedExtension;
        final imageDecoder = switch (ext) {
          'jpg' => img.JpegDecoder(),
          'png' => img.PngDecoder(maxPixels: 40000000),
          'webp' => img.WebPDecoder()..maxPixels = 40000000,
          'gif' => img.GifDecoder()..maxPixels = 40000000,
          'bmp' => img.BmpDecoder(maxPixels: 40000000),
          _ => null,
        };
        final imageInfo = imageDecoder?.startDecode(data);
        if (imageInfo == null) {
          throw FormatException('Writer image could not be decoded for ODT export: ${source.path}');
        }
        var exportData = data;
        var exportExtension = ext;
        if (ext == 'webp') {
          final decodedImage = imageDecoder!.decode(data);
          if (decodedImage == null) {
            throw FormatException('Writer WebP image could not be converted for ODT export: ${source.path}');
          }
          exportData = img.encodePng(decodedImage, singleFrame: true);
          exportExtension = 'png';
        }
        const naturalImageScale = 2.54 / 96;
        final imageScale = math.min(
          naturalImageScale,
          math.min(
            maxImageWidthCm / imageInfo.width,
            maxImageHeightCm / imageInfo.height,
          ),
        );
        final frameWidth =
            (imageInfo.width * imageScale).toStringAsFixed(2);
        final frameHeight =
            (imageInfo.height * imageScale).toStringAsFixed(2);
        if (imageIndex >= 1995) {
          throw const FormatException('Writer ODT contains too many image assets.');
        }
        final name = 'Pictures/image_${imageIndex++}.$exportExtension';
        imageFiles.add(ArchiveFile(name, exportData.length, exportData));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(exportExtension)}"/>');
        content.write(
          '<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char" svg:width="$frameWidth cm" svg:height="$frameHeight cm"><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>',
        );
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph(attrs, false);
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph(attrs, false);
        closeList();
        final rawTable = insert['offynexbd-writer-table'] as String;
        final decodedTable = jsonDecode(rawTable);
        if (decodedTable is! Map) {
          throw const FormatException('Writer table data is malformed.');
        }
        final rows = _decodeTable(rawTable);
        if (rows.isNotEmpty) {
          final styleName = 'WriterTableCell$tableStyleIndex';
          final headerStyleName = '${styleName}Header';
          final borderHex = tableColorHex(decodedTable['borderColor'], '333333');
          final backgroundHex = tableColorHex(decodedTable['backgroundColor'], 'FFFFFF');
          tableCellStyles.write(
            '<style:style style:name="$styleName" style:family="table-cell"><style:table-cell-properties fo:background-color="#$backgroundHex" fo:border="0.5pt solid #$borderHex"/></style:style>',
          );
          if (decodedTable['headerRow'] == true) {
            tableCellStyles.write(
              '<style:style style:name="$headerStyleName" style:family="table-cell"><style:table-cell-properties fo:background-color="#$backgroundHex" fo:border="0.5pt solid #$borderHex"/><style:text-properties fo:font-weight="bold"/></style:style>',
            );
          }
          content.write('<table:table table:name="WriterTable${tableStyleIndex++}">');
          final hasHeaderRow = decodedTable['headerRow'] == true;
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            if (rowIndex == 0 && hasHeaderRow) {
              content.write('<table:table-header-rows>');
            }
            content.write('<table:table-row>');
            for (final cell in rows[rowIndex]) {
              final cellStyle = rowIndex == 0 && hasHeaderRow
                  ? headerStyleName
                  : styleName;
              content.write('<table:table-cell table:style-name="$cellStyle" office:value-type="string"><text:p>${_xmlEscape(cell)}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
            if (rowIndex == 0 && hasHeaderRow) {
              content.write('</table:table-header-rows>');
            }
          }
          content.write('</table:table>');
        }
      }
    }
    if (paragraph.isNotEmpty || delta.isEmpty) flushParagraph();
    closeList();
    content.write('</office:text></office:body></office:document-content>');

    final pageBackgroundHex = tableColorHex(
      pageLayout['pageBackgroundColor'],
      'FFFFFF',
    );
    final pageBorder = pageLayout['showPageBorder'] == true
        ? ' fo:border="0.75pt solid #D9E0EA"'
        : '';
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2">
<office:font-face-decls>
<style:font-face style:name="Noto Sans Bengali" svg:font-family="Noto Sans Bengali"/>
<style:font-face style:name="Noto Serif Bengali" svg:font-family="Noto Serif Bengali"/>
</office:font-face-decls>
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
${tableCellStyles.toString()}
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
${paragraphStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="paragraph"><style:paragraph-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles><style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" fo:background-color="#$pageBackgroundHex" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"$pageBorder/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header>${_odtHeaderFooterParagraphs(headerText)}</style:header><style:footer>${_odtHeaderFooterParagraphs(footerText)}</style:footer></style:master-page></office:master-styles>
</office:document-styles>''';
    final manifest = '''<?xml version="1.0" encoding="UTF-8"?>
<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">
<manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>
<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
<manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>
<manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>
${manifestImages.join('\n')}
</manifest:manifest>''';
    final mime = utf8.encode('application/vnd.oasis.opendocument.text');
    final contentBytes = utf8.encode(content.toString());
    final styleBytes = utf8.encode(styles);
    final manifestBytes = utf8.encode(manifest);
    archive.addFile(ArchiveFile.noCompress('mimetype', mime.length, mime));
    for (final imageFile in imageFiles) { archive.addFile(imageFile); }
    archive.addFile(ArchiveFile('content.xml', contentBytes.length, contentBytes));
    archive.addFile(ArchiveFile('styles.xml', styleBytes.length, styleBytes));
    final meta = utf8.encode('<?xml version="1.0" encoding="UTF-8"?><office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/" office:version="1.2"><office:meta><dc:title>${_xmlEscape(title)}</dc:title></office:meta></office:document-meta>');
    archive.addFile(ArchiveFile('meta.xml', meta.length, meta));
    archive.addFile(ArchiveFile('META-INF/manifest.xml', manifestBytes.length, manifestBytes));
    final encoded = ZipEncoder().encodeBytes(archive);
    if (encoded.isEmpty || encoded.length > maxInputBytes) throw const FormatException('ODT export exceeded the 25 MB limit.');
    return Uint8List.fromList(encoded);
  }

  static Future<void> cleanupImportedImages(
    List<Map<String, dynamic>> delta, {
    required Directory imageDirectory,
  }) async {
    try {
      if (!await imageDirectory.exists()) return;
      final allowedRoot = await imageDirectory.resolveSymbolicLinks();
      final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
      final paths = <String>{};
      for (final operation in delta) {
        final insert = operation['insert'];
        if (insert is! Map || insert['image'] is! String) continue;
        final path = insert['image'] as String;
        final file = File(path);
        if (!file.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('writer_import_')) {
          continue;
        }
        if (!await file.exists()) continue;
        final resolved = await file.resolveSymbolicLinks();
        if (resolved.startsWith(allowedPrefix)) paths.add(file.path);
      }
      for (final path in paths) {
        try {
          await File(path).delete();
        } catch (_) {
          // Best-effort rollback; preserve the original import/store error.
        }
      }
    } catch (_) {
      // Cleanup must never replace the original import/store failure.
    }
  }

  static Archive _decodeArchive(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    if (archive.files.isEmpty || archive.files.length > maxEntries) throw const FormatException('Invalid document archive entry count.');
    var expanded = 0;
    for (final file in archive.files) {
      expanded += file.size;
      if (expanded > maxExpandedBytes) throw const FormatException('Expanded document exceeds 60 MB.');
    }
    return archive;
  }

  static List<int> _fileBytes(ArchiveFile file) => file.readBytes() ?? const <int>[];
  static Iterable<XmlElement> _elementChildren(XmlElement e) => e.children.whereType<XmlElement>();
  static Iterable<XmlElement> _descendants(XmlNode n, String name) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == name);

  static XmlElement? _firstChild(XmlElement e, String name) {
    for (final child in _elementChildren(e)) { if (child.name.local == name) return child; }
    return null;
  }

  static XmlElement? _firstDescendant(XmlNode n, String name) {
    for (final child in n.descendants.whereType<XmlElement>()) { if (child.name.local == name) return child; }
    return null;
  }

  static String? _attribute(XmlElement e, String name) {
    for (final a in e.attributes) { if (a.name.local == name) return a.value; }
    return null;
  }

  static String _plainText(XmlElement e) => e.descendants.whereType<XmlText>().map((x) => x.value).join();
  static void _addText(List<Map<String, dynamic>> delta, String value, Map<String, dynamic> attrs) {
    if (value.isNotEmpty) delta.add({'insert': value, if (attrs.isNotEmpty) 'attributes': Map<String, dynamic>.from(attrs)});
  }

  static void _ensureTrailingNewline(List<Map<String, dynamic>> delta) {
    final last = delta.isEmpty ? null : delta.last['insert'];
    if (last is String && last.endsWith('\n')) return;
    delta.add({'insert': '\n'});
  }

  static String _normalizeZipPath(String path) {
    final parts = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isEmpty) {
          throw const FormatException(
            'Document archive contains a relationship path outside the package root.',
          );
        }
        parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    if (parts.isEmpty) {
      throw const FormatException('Document archive contains an empty relationship path.');
    }
    return parts.join('/');
  }

  static String? detectImageExtension(List<int> bytes) {
    bool startsWithBytes(List<int> signature) {
      if (bytes.length < signature.length) return false;
      for (var index = 0; index < signature.length; index++) {
        if (bytes[index] != signature[index]) return false;
      }
      return true;
    }

    if (startsWithBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'png';
    }
    if (startsWithBytes([0xFF, 0xD8, 0xFF])) return 'jpg';
    if (startsWithBytes([0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
        startsWithBytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
      return 'gif';
    }
    if (bytes.length >= 14 && startsWithBytes([0x42, 0x4D])) return 'bmp';
    if (bytes.length >= 12 &&
        startsWithBytes([0x52, 0x49, 0x46, 0x46]) &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : 'png';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map || value['rows'] is! List) {
      throw const FormatException('Writer table data is malformed.');
    }
    final sourceRows = value['rows'] as List;
    if (sourceRows.length > 20) {
      throw const FormatException('Writer table exceeds the 20-row export limit.');
    }
    return sourceRows.map<List<String>>((rawRow) {
      if (rawRow is! List || rawRow.length > 10) {
        throw const FormatException('Writer table exceeds the 10-column export limit or has an invalid row.');
      }
      return rawRow.map<String>((cell) {
        final text = cell?.toString() ?? '';
        if (text.length > 20000) {
          throw const FormatException('Writer table cell exceeds the 20,000-character export limit.');
        }
        return text;
      }).toList(growable: false);
    }).toList(growable: false);
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    final normalized = uri.toString();
    final lower = normalized.toLowerCase();
    if (normalized.contains(RegExp(r'[\r\n]')) ||
        lower.contains('%0d') ||
        lower.contains('%0a')) {
      return null;
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : normalized;
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty ? null : normalized;
    }
    return null;
  }

  static String _odtHeaderFooterParagraphs(String value) {
    return value
        .split('\n')
        .map((line) => '<text:p>${_odtHeaderFooterRuns(line)}</text:p>')
        .join();
  }

  static String _odtHeaderFooterRuns(String value) {
    final output = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      if (match.start > cursor) {
        output.write(_xmlEscape(value.substring(cursor, match.start)));
      }
      output.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    if (cursor < value.length) {
      output.write(_xmlEscape(value.substring(cursor)));
    }
    return output.toString();
  }

  static String _xmlEscape(String value) => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  static String _safeTitle(String value) {
    var text = value.trim();
    final dot = text.lastIndexOf('.');
    if (dot > 0) {
      final extension = text.substring(dot + 1).toLowerCase();
      if (extension == 'docx' || extension == 'odt') {
        text = text.substring(0, dot).trim();
      }
    }
    if (text.isEmpty) return 'Imported Document';
    return text.length > 180 ? text.substring(0, 180) : text;
  }
}
).firstMatch(raw.trim());
      if (match == null) return null;
      final amount = double.tryParse(match.group(1)!);
      if (amount == null || !amount.isFinite) return null;
      return match.group(2) == 'pt' ? amount * 4 / 3 : amount;
    }

    final westernSize = parseQuillFontSize(_attribute(props, 'font-size'));
    final complexSize =
        parseQuillFontSize(_attribute(props, 'font-size-complex'));
    final effectiveSize = complexSize ?? westernSize;
    if (effectiveSize != null &&
        effectiveSize >= 3.75 &&
        effectiveSize <= 192) {
      result['size'] = effectiveSize.toStringAsFixed(2);
    }

    String familyCategory(String raw) {
      final lower = raw.toLowerCase();
      if (lower == 'roman') return 'serif';
      if (lower == 'swiss') return 'sans-serif';
      return _fontFamilyCategoryFromList(raw);
    }

    final westernFamily = _attribute(props, 'font-family');
    final complexFamily = _attribute(props, 'font-name-complex') ??
        _attribute(props, 'font-family-complex');
    final effectiveFamily = complexFamily ?? westernFamily;
    if (effectiveFamily != null) {
      result['font'] = familyCategory(effectiveFamily);
    }
    return result;
  }

  static ({
    List<List<String>> rows,
    int? borderColor,
    int? backgroundColor,
    bool headerRow,
  }) _odtTable(
    XmlElement table,
    Map<String, Map<String, dynamic>> cellStyles,
  ) {
    if (_descendants(table, 'table').isNotEmpty) {
      throw const FormatException(
        'Nested ODT tables are not supported yet. Import is stopped rather than flattening nested cell content.',
      );
    }
    final rows = <List<String>>[];
    int? borderColor;
    int? backgroundColor;
    var headerRow = false;
    final sourceRows = _descendants(table, 'table-row').toList(growable: false);
    if (sourceRows.length > 20) {
      throw const FormatException('ODT table exceeds Writer’s 20-row limit.');
    }
    for (var rowIndex = 0; rowIndex < sourceRows.length; rowIndex++) {
      final row = sourceRows[rowIndex];
      final sourceCells = _elementChildren(row)
          .where((element) => element.name.local == 'table-cell' || element.name.local == 'covered-table-cell')
          .toList(growable: false);
      if (sourceCells.length > 10) {
        throw const FormatException('ODT table exceeds Writer’s 10-column limit.');
      }
      final cells = <String>[];
      for (final cell in sourceCells) {
        if (cell.name.local == 'covered-table-cell' ||
            _attribute(cell, 'number-columns-spanned') != null ||
            _attribute(cell, 'number-rows-spanned') != null) {
          throw const FormatException(
            'This ODT table contains merged cells. Writer cannot preserve merged-cell structure yet, so import is stopped rather than flattening the table.',
          );
        }
        const unsupportedCellElements = {'span', 'a', 'list', 'image', 'line-break'};
        if (cell.descendants.whereType<XmlElement>().any(
          (element) => unsupportedCellElements.contains(element.name.local),
        )) {
          throw const FormatException(
            'ODT table cells contain rich text, lists, links, images or line breaks that Writer cannot preserve yet. Import is stopped rather than flattening cell formatting.',
          );
        }
        final styleName = _attribute(cell, 'style-name');
        final style = styleName == null ? null : cellStyles[styleName];
        if (style != null) {
          final nextBorder = style['borderColor'] as int?;
          final nextBackground = style['backgroundColor'] as int?;
          if (borderColor != null && nextBorder != null && borderColor != nextBorder) {
            throw const FormatException('ODT table uses different cell border colors that Writer cannot represent uniformly.');
          }
          if (backgroundColor != null && nextBackground != null && backgroundColor != nextBackground) {
            throw const FormatException('ODT table uses different cell fills that Writer cannot represent uniformly.');
          }
          borderColor ??= nextBorder;
          backgroundColor ??= nextBackground;
          final rowParent = row.parent;
          if (rowIndex == 0 &&
              (styleName?.endsWith('Header') == true ||
                  (rowParent is XmlElement &&
                      rowParent.name.local == 'table-header-rows'))) {
            headerRow = true;
          }
        }
        final value = _descendants(cell, 'p').map(_plainText).join('\n');
        if (value.length > 20000) {
          throw const FormatException('ODT table cell exceeds Writer’s 20,000-character limit.');
        }
        final requestedRepeat = int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1;
        if (requestedRepeat < 1 || requestedRepeat > 10 - cells.length) {
          throw const FormatException('ODT repeated table cells exceed Writer’s 10-column limit.');
        }
        for (var index = 0; index < requestedRepeat; index++) {
          cells.add(value);
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1;
      if (repeatedRows < 1 || repeatedRows > 20 - rows.length) {
        throw const FormatException('ODT repeated table rows exceed Writer’s 20-row limit.');
      }
      for (var index = 0; index < repeatedRows; index++) {
        rows.add(List<String>.from(cells));
      }
    }
    return (
      rows: rows,
      borderColor: borderColor,
      backgroundColor: backgroundColor,
      headerRow: headerRow,
    );
  }

  static int? _parseOdtHexColor(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^#?([0-9A-Fa-f]{6})$').firstMatch(value.trim());
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static int? _parseOdtBorderColor(String? value) {
    if (value == null) return null;
    final match = RegExp(r'#([0-9A-Fa-f]{6})').firstMatch(value);
    if (match == null) return null;
    return 0xFF000000 | int.parse(match.group(1)!, radix: 16);
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final paragraphStyles = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      final alignment = switch (block['align']?.toString()) {
        'center' => 'center',
        'right' => 'end',
        'justify' => 'justify',
        'left' => 'start',
        _ => null,
      };
      if (alignment != null) {
        properties.add('fo:text-align="$alignment"');
      }
      final rawIndent = block['indent'];
      final indent = (rawIndent is num
              ? rawIndent.toDouble()
              : double.tryParse(rawIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
      if (indent > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered') {
        properties.add(
          'fo:margin-left="${(indent * 0.635).toStringAsFixed(3)}cm"',
        );
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return paragraphStyles.putIfAbsent(
        key,
        () => 'P_${paragraphStyles.length + 1}',
      );
    }

    String inlineStyleName(Map<String, dynamic> attrs) {
      final properties = <String>[];
      if (attrs['bold'] == true) properties.add('fo:font-weight="bold"');
      if (attrs['italic'] == true) properties.add('fo:font-style="italic"');
      if (attrs['underline'] == true) properties.add('style:text-underline-style="solid"');
      if (attrs['strike'] == true) properties.add('style:text-line-through-style="solid"');
      final color = attrs['color']?.toString();
      if (color != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)) properties.add('fo:color="$color"');
      final background = attrs['background']?.toString();
      if (background != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(background)) properties.add('fo:background-color="$background"');
      final rawSize = double.tryParse(attrs['size']?.toString() ?? '');
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 192) {
        properties.add(
          'fo:font-size="${(rawSize * 0.75).toStringAsFixed(2)}pt"',
        );
      }
      if (attrs['font'] == 'serif') properties.add('fo:font-family="Noto Serif Bengali"');
      if (attrs['font'] == 'sans-serif') properties.add('fo:font-family="Noto Sans Bengali"');
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    var tableStyleIndex = 0;
    final tableCellStyles = StringBuffer();
    String tableColorHex(Object? value, String fallback) {
      if (value is! int) return fallback;
      return (value & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    }
    final openListKinds = <String>[];
    final openListItems = <bool>[];

    void closeListLevel() {
      if (openListKinds.isEmpty) return;
      if (openListItems.last) content.write('</text:list-item>');
      content.write('</text:list>');
      openListKinds.removeLast();
      openListItems.removeLast();
    }

    void closeList() {
      while (openListKinds.isNotEmpty) {
        closeListLevel();
      }
    }

    void flushParagraph([
      Map<String, dynamic> block = const {},
      bool includeEmpty = true,
    ]) {
      final value = paragraph.toString();
      paragraph.clear();
      if (value.isEmpty && !includeEmpty) {
        closeList();
        return;
      }
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 3 ? 'text:h' : 'text:p';
      final headingLevel = heading is int ? ' text:outline-level="$heading"' : '';
      final paragraphStyle = paragraphStyleName(block);
      final styleAttribute = paragraphStyle.isEmpty
          ? ''
          : ' text:style-name="$paragraphStyle"';
      final element = '<$tag$headingLevel$styleAttribute>$value</$tag>';
      final rawListKind = block['list'];
      if (rawListKind == 'bullet' || rawListKind == 'ordered') {
        final listKind = rawListKind as String;
        final rawIndent = block['indent'];
        final requestedLevel = rawIndent is num
            ? rawIndent.toInt()
            : int.tryParse(rawIndent?.toString() ?? '') ?? 0;
        final listLevel = requestedLevel.clamp(0, 8).toInt();

        while (openListKinds.length > listLevel + 1) {
          closeListLevel();
        }
        if (openListKinds.length == listLevel + 1 &&
            openListKinds.last != listKind) {
          closeListLevel();
        }
        while (openListKinds.length <= listLevel) {
          if (openListKinds.isNotEmpty && !openListItems.last) {
            content.write('<text:list-item><text:p/>');
            openListItems[openListItems.length - 1] = true;
          }
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
          openListKinds.add(listKind);
          openListItems.add(false);
        }
        if (openListItems.last) content.write('</text:list-item>');
        content.write('<text:list-item>$element');
        openListItems[openListItems.length - 1] = true;
      } else {
        closeList();
        content.write(element);
      }
    }

    for (final operation in delta) {
      final insert = operation['insert'];
      final raw = operation['attributes'];
      final attrs = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (insert is String) {
        final parts = insert.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (parts[i].isNotEmpty) {
            var value = _xmlEscape(parts[i]);
            final styleName = inlineStyleName(attrs);
            if (styleName.isNotEmpty) value = '<text:span text:style-name="$styleName">$value</text:span>';
            final link = _safeLink(attrs['link']?.toString());
            if (link != null) value = '<text:a xlink:href="${_xmlEscape(link)}">$value</text:a>';
            paragraph.write(value);
          }
          if (i < parts.length - 1) flushParagraph(attrs);
        }
      } else if (insert is Map && insert['image'] is String) {
        flushParagraph(attrs, false);
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) throw const FormatException('Image exceeds 15 MB.');
        final filename = source.path.split(Platform.pathSeparator).last;
        final dot = filename.lastIndexOf('.');
        final declaredExtension =
            dot > 0 ? filename.substring(dot + 1).toLowerCase() : '';
        const supportedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};
        final detectedExtension = detectImageExtension(data);
        if (detectedExtension == null ||
            (declaredExtension.isNotEmpty &&
                (!supportedExtensions.contains(declaredExtension) ||
                    detectedExtension !=
                        (declaredExtension == 'jpeg' ? 'jpg' : declaredExtension)))) {
          throw FormatException('Writer image format is unsupported or does not match its saved file extension: ${source.path}');
        }
        final ext = detectedExtension;
        var exportData = data;
        var exportExtension = ext;
        if (ext == 'webp') {
          final decoder = img.WebPDecoder()..maxPixels = 40000000;
          final decoded = decoder.decode(data, frame: 0);
          if (decoded == null) {
            throw FormatException('Writer WebP image could not be decoded for ODT export: ${source.path}');
          }
          exportData = img.encodePng(decoded, singleFrame: true);
          exportExtension = 'png';
        }
        final name = 'Pictures/image_${imageIndex++}.$exportExtension';
        imageFiles.add(ArchiveFile(name, exportData.length, exportData));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(exportExtension)}"/>');
        content.write('<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char"><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>');
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph(attrs, false);
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph(attrs, false);
        final rawTable = insert['offynexbd-writer-table'] as String;
        final decodedTable = jsonDecode(rawTable);
        if (decodedTable is! Map) {
          throw const FormatException('Writer table data is malformed.');
        }
        final rows = _decodeTable(rawTable);
        if (rows.isNotEmpty) {
          final styleName = 'WriterTableCell$tableStyleIndex';
          final headerStyleName = '${styleName}Header';
          final borderHex = tableColorHex(decodedTable['borderColor'], '333333');
          final backgroundHex = tableColorHex(decodedTable['backgroundColor'], 'FFFFFF');
          tableCellStyles.write(
            '<style:style style:name="$styleName" style:family="table-cell"><style:table-cell-properties fo:background-color="#$backgroundHex" fo:border="0.5pt solid #$borderHex"/></style:style>',
          );
          if (decodedTable['headerRow'] == true) {
            tableCellStyles.write(
              '<style:style style:name="$headerStyleName" style:family="table-cell"><style:table-cell-properties fo:background-color="#$backgroundHex" fo:border="0.5pt solid #$borderHex"/><style:text-properties fo:font-weight="bold"/></style:style>',
            );
          }
          content.write('<table:table table:name="WriterTable${tableStyleIndex++}">');
          final hasHeaderRow = decodedTable['headerRow'] == true;
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            if (rowIndex == 0 && hasHeaderRow) {
              content.write('<table:table-header-rows>');
            }
            content.write('<table:table-row>');
            for (final cell in rows[rowIndex]) {
              final cellStyle = rowIndex == 0 && hasHeaderRow
                  ? headerStyleName
                  : styleName;
              content.write('<table:table-cell table:style-name="$cellStyle" office:value-type="string"><text:p>${_xmlEscape(cell)}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
            if (rowIndex == 0 && hasHeaderRow) {
              content.write('</table:table-header-rows>');
            }
          }
          content.write('</table:table>');
        }
      }
    }
    if (paragraph.isNotEmpty || delta.isEmpty) flushParagraph();
    closeList();
    content.write('</office:text></office:body></office:document-content>');

    const sizes = <String, List<double>>{
      'A4': [21.0, 29.7], 'A5': [14.8, 21.0], 'Letter': [21.59, 27.94], 'Legal': [21.59, 35.56],
    };
    final page = List<double>.from(sizes[pageLayout['pageSize']] ?? sizes['A4']!);
    if (pageLayout['orientation'] == 'Landscape') {
      final oldWidth = page[0]; page[0] = page[1]; page[1] = oldWidth;
    }
    String margin(String key) {
      final value = pageLayout[key];
      final inches = value is num && value.isFinite ? value.toDouble().clamp(0.25, 2.5) : 1.0;
      return '${(inches * 2.54).toStringAsFixed(2)}cm';
    }
    final pageBackgroundHex = tableColorHex(
      pageLayout['pageBackgroundColor'],
      'FFFFFF',
    );
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" office:version="1.2">
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
${tableCellStyles.toString()}
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
${paragraphStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="paragraph"><style:paragraph-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles><style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" fo:background-color="#$pageBackgroundHex" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header>${_odtHeaderFooterParagraphs(headerText)}</style:header><style:footer>${_odtHeaderFooterParagraphs(footerText)}</style:footer></style:master-page></office:master-styles>
</office:document-styles>''';
    final manifest = '''<?xml version="1.0" encoding="UTF-8"?>
<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">
<manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.text"/>
<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
<manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>
<manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>
${manifestImages.join('\n')}
</manifest:manifest>''';
    final mime = utf8.encode('application/vnd.oasis.opendocument.text');
    final contentBytes = utf8.encode(content.toString());
    final styleBytes = utf8.encode(styles);
    final manifestBytes = utf8.encode(manifest);
    archive.addFile(ArchiveFile.noCompress('mimetype', mime.length, mime));
    for (final imageFile in imageFiles) { archive.addFile(imageFile); }
    archive.addFile(ArchiveFile('content.xml', contentBytes.length, contentBytes));
    archive.addFile(ArchiveFile('styles.xml', styleBytes.length, styleBytes));
    final meta = utf8.encode('<?xml version="1.0" encoding="UTF-8"?><office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/" office:version="1.2"><office:meta><dc:title>${_xmlEscape(title)}</dc:title></office:meta></office:document-meta>');
    archive.addFile(ArchiveFile('meta.xml', meta.length, meta));
    archive.addFile(ArchiveFile('META-INF/manifest.xml', manifestBytes.length, manifestBytes));
    final encoded = ZipEncoder().encodeBytes(archive);
    if (encoded.isEmpty || encoded.length > maxInputBytes) throw const FormatException('ODT export exceeded the 25 MB limit.');
    return Uint8List.fromList(encoded);
  }

  static Future<void> cleanupImportedImages(
    List<Map<String, dynamic>> delta, {
    required Directory imageDirectory,
  }) async {
    try {
      if (!await imageDirectory.exists()) return;
      final allowedRoot = await imageDirectory.resolveSymbolicLinks();
      final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
      final paths = <String>{};
      for (final operation in delta) {
        final insert = operation['insert'];
        if (insert is! Map || insert['image'] is! String) continue;
        final path = insert['image'] as String;
        final file = File(path);
        if (!file.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('writer_import_')) {
          continue;
        }
        if (!await file.exists()) continue;
        final resolved = await file.resolveSymbolicLinks();
        if (resolved.startsWith(allowedPrefix)) paths.add(file.path);
      }
      for (final path in paths) {
        try {
          await File(path).delete();
        } catch (_) {
          // Best-effort rollback; preserve the original import/store error.
        }
      }
    } catch (_) {
      // Cleanup must never replace the original import/store failure.
    }
  }

  static Archive _decodeArchive(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    if (archive.files.isEmpty || archive.files.length > maxEntries) throw const FormatException('Invalid document archive entry count.');
    var expanded = 0;
    for (final file in archive.files) {
      expanded += file.size;
      if (expanded > maxExpandedBytes) throw const FormatException('Expanded document exceeds 60 MB.');
    }
    return archive;
  }

  static List<int> _fileBytes(ArchiveFile file) => file.readBytes() ?? const <int>[];
  static Iterable<XmlElement> _elementChildren(XmlElement e) => e.children.whereType<XmlElement>();
  static Iterable<XmlElement> _descendants(XmlNode n, String name) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == name);

  static XmlElement? _firstChild(XmlElement e, String name) {
    for (final child in _elementChildren(e)) { if (child.name.local == name) return child; }
    return null;
  }

  static XmlElement? _firstDescendant(XmlNode n, String name) {
    for (final child in n.descendants.whereType<XmlElement>()) { if (child.name.local == name) return child; }
    return null;
  }

  static String? _attribute(XmlElement e, String name) {
    for (final a in e.attributes) { if (a.name.local == name) return a.value; }
    return null;
  }

  static String _plainText(XmlElement e) => e.descendants.whereType<XmlText>().map((x) => x.value).join();
  static void _addText(List<Map<String, dynamic>> delta, String value, Map<String, dynamic> attrs) {
    if (value.isNotEmpty) delta.add({'insert': value, if (attrs.isNotEmpty) 'attributes': Map<String, dynamic>.from(attrs)});
  }

  static void _ensureTrailingNewline(List<Map<String, dynamic>> delta) {
    final last = delta.isEmpty ? null : delta.last['insert'];
    if (last is String && last.endsWith('\n')) return;
    delta.add({'insert': '\n'});
  }

  static String _normalizeZipPath(String path) {
    final parts = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isEmpty) {
          throw const FormatException(
            'Document archive contains a relationship path outside the package root.',
          );
        }
        parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    if (parts.isEmpty) {
      throw const FormatException('Document archive contains an empty relationship path.');
    }
    return parts.join('/');
  }

  static String? detectImageExtension(List<int> bytes) {
    bool startsWithBytes(List<int> signature) {
      if (bytes.length < signature.length) return false;
      for (var index = 0; index < signature.length; index++) {
        if (bytes[index] != signature[index]) return false;
      }
      return true;
    }

    if (startsWithBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'png';
    }
    if (startsWithBytes([0xFF, 0xD8, 0xFF])) return 'jpg';
    if (startsWithBytes([0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
        startsWithBytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
      return 'gif';
    }
    if (bytes.length >= 14 && startsWithBytes([0x42, 0x4D])) return 'bmp';
    if (bytes.length >= 12 &&
        startsWithBytes([0x52, 0x49, 0x46, 0x46]) &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : 'png';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map || value['rows'] is! List) {
      throw const FormatException('Writer table data is malformed.');
    }
    final sourceRows = value['rows'] as List;
    if (sourceRows.length > 20) {
      throw const FormatException('Writer table exceeds the 20-row export limit.');
    }
    return sourceRows.map<List<String>>((rawRow) {
      if (rawRow is! List || rawRow.length > 10) {
        throw const FormatException('Writer table exceeds the 10-column export limit or has an invalid row.');
      }
      return rawRow.map<String>((cell) {
        final text = cell?.toString() ?? '';
        if (text.length > 20000) {
          throw const FormatException('Writer table cell exceeds the 20,000-character export limit.');
        }
        return text;
      }).toList(growable: false);
    }).toList(growable: false);
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    final normalized = uri.toString();
    final lower = normalized.toLowerCase();
    if (normalized.contains(RegExp(r'[\r\n]')) ||
        lower.contains('%0d') ||
        lower.contains('%0a')) {
      return null;
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : normalized;
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty ? null : normalized;
    }
    return null;
  }

  static String _odtHeaderFooterParagraphs(String value) {
    return value
        .split('\n')
        .map((line) => '<text:p>${_odtHeaderFooterRuns(line)}</text:p>')
        .join();
  }

  static String _odtHeaderFooterRuns(String value) {
    final output = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      if (match.start > cursor) {
        output.write(_xmlEscape(value.substring(cursor, match.start)));
      }
      output.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    if (cursor < value.length) {
      output.write(_xmlEscape(value.substring(cursor)));
    }
    return output.toString();
  }

  static String _xmlEscape(String value) => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  static String _safeTitle(String value) {
    var text = value.trim();
    final dot = text.lastIndexOf('.');
    if (dot > 0) {
      final extension = text.substring(dot + 1).toLowerCase();
      if (extension == 'docx' || extension == 'odt') {
        text = text.substring(0, dot).trim();
      }
    }
    if (text.isEmpty) return 'Imported Document';
    return text.length > 180 ? text.substring(0, 180) : text;
  }
}
