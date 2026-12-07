import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'writer_page_break.dart';
import 'writer_table.dart';
import 'writer_shapes.dart';
import 'writer_paragraph_metrics.dart';

class WriterImportedDocument {
  const WriterImportedDocument({required this.delta, required this.title, required this.format, this.pageLayout, this.headerText = '', this.footerText = '', this.imageAltTexts = const <String, String>{}});
  final List<Map<String, dynamic>> delta;
  final String title;
  final String format;
  final Map<String, dynamic>? pageLayout;
  final String headerText;
  final String footerText;
  final Map<String, String> imageAltTexts;
}

/// Safe, bounded DOCX/ODT interchange for editable paragraphs, common
/// formatting, headings, lists, Writer tables and embedded images.
class WriterDocumentFormatService {
  static const int maxInputBytes = 25 * 1024 * 1024;
  static const int maxExpandedBytes = 60 * 1024 * 1024;
  static const int maxEntries = 2000;
  static const int maxImageBytes = 15 * 1024 * 1024;
  static const int maxImportedTableRows = 100;
  static const int maxImportedTableColumns = 50;

  static Future<WriterImportedDocument> importFile({
    required Uint8List bytes,
    required String extension,
    required Directory imageDirectory,
    required String title,
  }) async {
    if (bytes.isEmpty || bytes.length > maxInputBytes) {
      throw const FormatException('Document file is empty or exceeds 25 MB.');
    }
    switch (extension.toLowerCase().replaceFirst('.', '')) {
      case 'docx':
        return _importDocx(bytes, imageDirectory, title);
      case 'odt':
        return _importOdt(bytes, imageDirectory, title);
      default:
        throw const FormatException('Only DOCX and ODT files are supported.');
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
    final imageAltTexts = <String, String>{};
    Future<String?> saveImage(String id) async {
      if (savedImages.containsKey(id)) return savedImages[id];
      final target = relationships[id];
      if (target == null) return null;
      final image = archive.findFile(target);
      if (image == null) return null;
      final data = _fileBytes(image);
      if (data.isEmpty || data.length > maxImageBytes) return null;
      final ext = _safeImageExtension(target);
      if (ext.isEmpty) return null;
      final normalized = await _normalizeOfficeImage(Uint8List.fromList(data), ext);
      if (normalized.bytes.length > maxImageBytes) return null;
      final path = '${imageDirectory.path}/imported_${DateTime.now().microsecondsSinceEpoch}_${savedImages.length}.${normalized.extension}';
      await File(path).writeAsBytes(normalized.bytes, flush: true);
      savedImages[id] = path;
      return path;
    }

    final numberingFormats = _docxNumberingFormats(archive);
    final styleDefinitions = _docxStyleDefinitions(archive, numberingFormats);
    final delta = <Map<String, dynamic>>[];
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p') {
        final paragraphProperties = _firstChild(child, 'pPr');
        final paragraphStyleElement = paragraphProperties == null
            ? null
            : _firstChild(paragraphProperties, 'pStyle');
        final paragraphStyleId = paragraphStyleElement == null
            ? null
            : _attribute(paragraphStyleElement, 'val');
        final resolvedParagraphStyle = paragraphStyleId == null
            ? styleDefinitions['__default_paragraph__']
            : styleDefinitions[paragraphStyleId];
        final inheritedParagraph = resolvedParagraphStyle?['paragraph'];
        final paragraphAttributes = <String, dynamic>{
          if (inheritedParagraph is Map) ...Map<String, dynamic>.from(inheritedParagraph),
          ..._docxParagraphAttributes(child, numberingFormats),
        };
        final inheritedRun = resolvedParagraphStyle?['run'];
        final baseRunAttributes = inheritedRun is Map
            ? Map<String, dynamic>.from(inheritedRun)
            : <String, dynamic>{};
        await _appendDocxParagraph(
          child,
          paragraphAttributes,
          delta,
          saveImage,
          relationships,
          imageAltTexts,
          baseRunAttributes: baseRunAttributes,
          characterStyles: styleDefinitions,
        );
        if (_docxParagraphStartsNewSection(child)) {
          final lastInsert = delta.isEmpty ? null : delta.last['insert'];
          final alreadyHasPageBreak = lastInsert is Map &&
              lastInsert.containsKey(WriterPageBreakEmbed.embedType);
          if (!alreadyHasPageBreak) {
            delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
            delta.add({'insert': '\n'});
          }
        }
      } else if (child.name.local == 'tbl') {
        final tableData = _docxTable(child);
        final rows = tableData['rows'] as List<List<String>>;
        if (rows.isNotEmpty) {
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode({
            ...tableData, 'headerRow': true, 'version': 1,
          })}});
          delta.add({'insert': '\n'});
        }
      }
    }
    if (delta.isEmpty) delta.add({'insert': '\n'});
    _ensureTrailingNewline(delta);
    final pageLayout = _docxPageLayout(body);
    final headerFooter = _docxHeaderFooter(archive, body, relationships);
    return WriterImportedDocument(
      delta: delta, title: _safeTitle(title), format: 'DOCX',
      pageLayout: pageLayout, headerText: headerFooter.$1, footerText: headerFooter.$2,
      imageAltTexts: imageAltTexts,
    );
  }

  static Future<void> _appendDocxParagraph(
    XmlElement paragraph,
    Map<String, dynamic> block,
    List<Map<String, dynamic>> delta,
    Future<String?> Function(String) saveImage,
    Map<String, String> relationships,
    Map<String, String> imageAltTexts, {
    required Map<String, dynamic> baseRunAttributes,
    required Map<String, Map<String, dynamic>> characterStyles,
  }) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'rPr' || name == 'pPr') return;
      if (name == 'drawing') {
        final docProperties = _firstDescendant(node, 'docPr');
        final description = docProperties == null ? null : _attribute(docProperties, 'descr');
        final imageAttrs = <String, dynamic>{...attrs, if (description != null && description.trim().isNotEmpty) '_writerImageAltText': description};
        for (final child in node.children) { await walk(child, imageAttrs); }
        return;
      }
      if (name == 'hyperlink') {
        final id = _attribute(node, 'id');
        final target = id == null ? null : _safeLink(relationships[id]);
        final linked = <String, dynamic>{...attrs, 'link': ?target};
        for (final child in node.children) { await walk(child, linked); }
        return;
      }
      if (name == 'r') {
        final runProperties = _firstChild(node, 'rPr');
        final characterStyleElement = runProperties == null
            ? null
            : _firstChild(runProperties, 'rStyle');
        final characterStyleId = characterStyleElement == null
            ? null
            : _attribute(characterStyleElement, 'val');
        final resolvedCharacterStyle = characterStyleId == null
            ? null
            : characterStyles[characterStyleId]?['run'];
        final runAttrs = <String, dynamic>{
          ...attrs,
          if (resolvedCharacterStyle is Map)
            ...Map<String, dynamic>.from(resolvedCharacterStyle),
          ..._docxRunAttributes(runProperties),
        };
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
        if (id != null) {
          final path = await saveImage(id);
          if (path != null) {
            delta.add({'insert': {'image': path}});
            final description = attrs['_writerImageAltText']?.toString().trim();
            if (description != null && description.isNotEmpty) imageAltTexts[path] = description;
          }
        }
        return;
      }
      for (final child in node.children) { await walk(child, attrs); }
    }
    final defaultTextStyle = styles['__writer_default_text__'] ?? const <String, dynamic>{};
    for (final child in paragraph.children) { await walk(child, defaultTextStyle); }
    delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
  }

  /// Resolves Word paragraph/character style inheritance before applying
  /// direct paragraph and run properties. This prevents common DOCX styles
  /// (for example Normal, Heading and named character styles) from losing
  /// formatting merely because it is stored in styles.xml rather than runs.
  static Map<String, Map<String, dynamic>> _docxStyleDefinitions(
    Archive archive,
    Map<String, Map<int, String>> numberingFormats,
  ) {
    final file = archive.findFile('word/styles.xml');
    if (file == null) return const {};
    final document = XmlDocument.parse(utf8.decode(_fileBytes(file)));
    final raw = <String, Map<String, dynamic>>{};
    String? defaultParagraphId;
    for (final style in _descendants(document, 'style')) {
      final id = _attribute(style, 'styleId');
      if (id == null || id.isEmpty) continue;
      final type = _attribute(style, 'type');
      final paragraph = type == 'paragraph'
          ? _docxParagraphAttributes(style, numberingFormats)
          : <String, dynamic>{};
      final heading = RegExp(r'^heading([1-6])$', caseSensitive: false).firstMatch(id);
      if (heading != null) paragraph['header'] = int.parse(heading.group(1)!);
      final run = _docxRunAttributes(_firstChild(style, 'rPr'));
      final basedOn = _firstChild(style, 'basedOn');
      raw[id] = {
        'paragraph': paragraph,
        'run': run,
        'parent': basedOn == null ? null : _attribute(basedOn, 'val'),
        'type': type,
      };
      if (type == 'paragraph' && _attribute(style, 'default') == '1') {
        defaultParagraphId = id;
      }
    }

    final resolved = <String, Map<String, dynamic>>{};
    final resolving = <String>{};
    Map<String, dynamic> resolve(String id) {
      final cached = resolved[id];
      if (cached != null) return cached;
      final own = raw[id];
      if (own == null) return const <String, dynamic>{};
      if (!resolving.add(id)) {
        return <String, dynamic>{
          'paragraph': Map<String, dynamic>.from(own['paragraph'] as Map),
          'run': Map<String, dynamic>.from(own['run'] as Map),
        };
      }
      final parentId = own['parent']?.toString();
      final parent = parentId == null ? const <String, dynamic>{} : resolve(parentId);
      final parentParagraph = parent['paragraph'];
      final parentRun = parent['run'];
      final ownParagraph = own['paragraph'];
      final ownRun = own['run'];
      final result = <String, dynamic>{
        'paragraph': <String, dynamic>{
          if (parentParagraph is Map) ...Map<String, dynamic>.from(parentParagraph),
          if (ownParagraph is Map) ...Map<String, dynamic>.from(ownParagraph),
        },
        'run': <String, dynamic>{
          if (parentRun is Map) ...Map<String, dynamic>.from(parentRun),
          if (ownRun is Map) ...Map<String, dynamic>.from(ownRun),
        },
      };
      resolving.remove(id);
      resolved[id] = result;
      return result;
    }

    for (final id in raw.keys) {
      resolved[id] = resolve(id);
    }
    if (defaultParagraphId != null) {
      resolved['__default_paragraph__'] = resolved[defaultParagraphId]!;
    }
    return resolved;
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

  /// Section properties attached to a paragraph terminate the current
  /// section. Writer currently has one page-layout profile per document, so
  /// preserve the section boundary as a page break instead of silently
  /// concatenating the following section onto the same page.
  static bool _docxParagraphStartsNewSection(XmlElement paragraph) {
    final properties = _firstChild(paragraph, 'pPr');
    final section = properties == null ? null : _firstChild(properties, 'sectPr');
    if (section == null) return false;
    final type = _firstChild(section, 'type');
    final value = type == null ? null : _attribute(type, 'val');
    return value != 'continuous';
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
    final heading = styleId == null ? null : RegExp(r'heading([1-6])', caseSensitive: false).firstMatch(styleId);
    if (heading != null) result['header'] = int.parse(heading.group(1)!);
    final spacing = _firstChild(props, 'spacing');
    if (spacing != null) {
      double? twipsAsPoints(String key) {
        final value = double.tryParse(_attribute(spacing, key) ?? '');
        if (value == null || !value.isFinite || value <= 0) return null;
        return (value / 20).clamp(0.0, 240.0).toDouble();
      }
      final before = twipsAsPoints('before');
      final after = twipsAsPoints('after');
      if (before != null && before > 0) result['spaceBefore'] = before;
      if (after != null && after > 0) result['spaceAfter'] = after;
      final line = double.tryParse(_attribute(spacing, 'line') ?? '');
      final lineRule = _attribute(spacing, 'lineRule');
      if (line != null && line.isFinite && line > 0 &&
          (lineRule == null || lineRule == 'auto')) {
        final factor = (line / 240).clamp(0.75, 3.0).toDouble();
        if ((factor - 1.0).abs() > 0.01) result['lineHeight'] = factor;
      }
    }
    final jc = _firstChild(props, 'jc');
    final align = jc == null ? null : _attribute(jc, 'val');
    const aligns = {'center': 'center', 'right': 'right', 'both': 'justify'};
    if (aligns.containsKey(align)) result['align'] = aligns[align];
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

    // Restore ordinary paragraph indentation as well as nested-list levels.
    // Writer DOCX export uses 18 CSS px per indentation level (270 twips).
    // Keep list nesting authoritative because Word stores it separately in numPr.
    if (!result.containsKey('list')) {
      final indentation = _firstChild(props, 'ind');
      final leftTwips = int.tryParse(
        indentation == null ? '' : (_attribute(indentation, 'left') ?? ''),
      );
      if (leftTwips != null && leftTwips > 0) {
        final indentLevel = (leftTwips / 270).round().clamp(0, 8).toInt();
        if (indentLevel > 0) result['indent'] = indentLevel;
      }
    }
    return result;
  }

  static Map<String, dynamic> _docxPageLayout(XmlElement body) {
    final section = _firstDescendant(body, 'sectPr');
    final defaults = <String, dynamic>{
      'pageSize': 'A4', 'orientation': 'Portrait', 'marginPreset': 'Normal',
      'top': 1.0, 'bottom': 1.0, 'left': 1.0, 'right': 1.0,
    };
    if (section == null) return defaults;
    final size = _firstChild(section, 'pgSz');
    final width = size == null ? null : double.tryParse(_attribute(size, 'w') ?? '');
    final height = size == null ? null : double.tryParse(_attribute(size, 'h') ?? '');
    if (width != null && height != null && width > 0 && height > 0) {
      final w = width / 1440;
      final h = height / 1440;
      final landscape = _attribute(size!, 'orient') == 'landscape' || w > h;
      final short = landscape ? h : w;
      final long = landscape ? w : h;
      const pages = <String, List<double>>{
        'A4': [8.27, 11.69], 'A5': [5.83, 8.27], 'Letter': [8.5, 11.0], 'Legal': [8.5, 14.0],
      };
      var closest = 'A4';
      var distance = double.infinity;
      for (final entry in pages.entries) {
        final d = (entry.value[0] - short).abs() + (entry.value[1] - long).abs();
        if (d < distance) { distance = d; closest = entry.key; }
      }
      defaults['pageSize'] = closest;
      defaults['orientation'] = landscape ? 'Landscape' : 'Portrait';
    }
    final margins = _firstChild(section, 'pgMar');
    if (margins != null) {
      for (final key in ['top', 'bottom', 'left', 'right']) {
        final value = double.tryParse(_attribute(margins, key) ?? '');
        if (value != null && value.isFinite) defaults[key] = (value / 1440).clamp(0.25, 2.5);
      }
    }
    return defaults;
  }

  static (String, String) _docxHeaderFooter(
    Archive archive, XmlElement body, Map<String, String> relationships,
  ) {
    final section = _firstDescendant(body, 'sectPr');
    if (section == null) return ('', '');
    String readPart(String referenceName) {
      final reference = _firstChild(section, referenceName);
      if (reference == null) return '';
      final id = _attribute(reference, 'id');
      final path = id == null ? null : relationships[id];
      if (path == null || path.startsWith('http:') || path.startsWith('https:')) return '';
      final file = archive.findFile(path);
      if (file == null || file.size > 2 * 1024 * 1024) return '';
      try {
        final xml = XmlDocument.parse(utf8.decode(_fileBytes(file)));
        return _descendants(xml, 'p').map(_docxFieldAwareText).map((line) => line.trim()).where((line) => line.isNotEmpty).join('\n');
      } catch (_) { return ''; }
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
    };
    if (stylesFile == null) return defaults;
    try {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      final props = _firstDescendant(doc, 'page-layout-properties');
      if (props == null) return defaults;
      final width = _lengthInches(_attribute(props, 'page-width'));
      final height = _lengthInches(_attribute(props, 'page-height'));
      if (width != null && height != null) {
        final landscape = _attribute(props, 'print-orientation') == 'landscape' || width > height;
        final short = landscape ? height : width;
        final long = landscape ? width : height;
        const pages = <String, List<double>>{
          'A4': [8.27, 11.69], 'A5': [5.83, 8.27], 'Letter': [8.5, 11.0], 'Legal': [8.5, 14.0],
        };
        var closest = 'A4';
        var distance = double.infinity;
        for (final entry in pages.entries) {
          final d = (entry.value[0] - short).abs() + (entry.value[1] - long).abs();
          if (d < distance) { distance = d; closest = entry.key; }
        }
        defaults['pageSize'] = closest;
        defaults['orientation'] = landscape ? 'Landscape' : 'Portrait';
      }
      for (final pair in const {'top': 'margin-top', 'bottom': 'margin-bottom', 'left': 'margin-left', 'right': 'margin-right'}.entries) {
        final value = _lengthInches(_attribute(props, pair.value));
        if (value != null) defaults[pair.key] = value.clamp(0.25, 2.5);
      }
    } catch (_) {}
    return defaults;
  }

  static String _odtFieldAwareText(XmlElement element) {
    final buffer = StringBuffer();
    void visit(XmlNode node) {
      if (node is XmlText) {
        buffer.write(node.value);
        return;
      }
      if (node is! XmlElement) return;
      switch (node.name.local) {
        case 'page-number':
          buffer.write('{page}');
          return;
        case 'page-count':
          buffer.write('{pages}');
          return;
      }
      for (final child in node.children) {
        visit(child);
      }
    }

    for (final child in element.children) {
      visit(child);
    }
    return buffer.toString();
  }

  static (String, String) _odtHeaderFooter(ArchiveFile? stylesFile) {
    if (stylesFile == null) return ('', '');
    try {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      final master = _firstDescendant(doc, 'master-page');
      if (master == null) return ('', '');
      final header = _firstChild(master, 'header');
      final footer = _firstChild(master, 'footer');
      return (
        header == null ? '' : _descendants(header, 'p').map(_odtFieldAwareText).join('\n'),
        footer == null ? '' : _descendants(footer, 'p').map(_odtFieldAwareText).join('\n'),
      );
    } catch (_) { return ('', ''); }
  }

  static bool _isOn(XmlElement? element) {
    if (element == null) return false;
    final value = _attribute(element, 'val')?.toLowerCase();
    return value == null || !const {'0', 'false', 'off', 'none'}.contains(value);
  }

  static String _fontFamilyCategory(String family) {
    final value = family.trim();
    final normalized = value.toLowerCase();
    if (normalized.isEmpty) return 'sans-serif';
    if (normalized == 'serif' || normalized.contains('noto serif') ||
        normalized.contains('times') || normalized.contains('georgia') ||
        normalized.contains('cambria')) {
      return 'serif';
    }
    if (normalized == 'sans-serif' || normalized.contains('sans') ||
        normalized.contains('arial') || normalized.contains('calibri') ||
        normalized.contains('helvetica') || normalized.contains('roboto')) {
      return 'sans-serif';
    }
    return value;
  }

  static Map<String, dynamic> _docxRunAttributes(XmlElement? props) {
    if (props == null) return {};
    final result = <String, dynamic>{};
    if (_isOn(_firstChild(props, 'b'))) result['bold'] = true;
    if (_isOn(_firstChild(props, 'i'))) result['italic'] = true;
    if (_isOn(_firstChild(props, 'u'))) result['underline'] = true;
    if (_isOn(_firstChild(props, 'strike'))) result['strike'] = true;
    final verticalAlignment = _firstChild(props, 'vertAlign');
    final verticalValue = verticalAlignment == null
        ? null
        : _attribute(verticalAlignment, 'val');
    if (verticalValue == 'superscript') {
      result['script'] = 'super';
    } else if (verticalValue == 'subscript') {
      result['script'] = 'sub';
    }
    final color = _firstChild(props, 'color');
    final colorValue = color == null ? null : _attribute(color, 'val');
    if (colorValue != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(colorValue)) result['color'] = '#$colorValue';
    final size = _firstChild(props, 'sz');
    final halfPoints = size == null ? null : int.tryParse(_attribute(size, 'val') ?? '');
    if (halfPoints != null && halfPoints >= 12 && halfPoints <= 192) {
      result['size'] = (halfPoints / 2 * 4 / 3).toStringAsFixed(2);
    }
    final fonts = _firstChild(props, 'rFonts');
    // Bengali/complex-script runs commonly store their typeface in w:cs,
    // while Latin text is stored in w:ascii or w:hAnsi.
    final family = fonts == null
        ? null
        : _attribute(fonts, 'cs') ??
            _attribute(fonts, 'eastAsia') ??
            _attribute(fonts, 'ascii') ??
            _attribute(fonts, 'hAnsi');
    if (family != null) result['font'] = _fontFamilyCategory(family);
    return result;
  }

  static Map<String, dynamic> _docxTable(XmlElement table) {
    final rows = <List<String>>[];
    final merges = <Map<String, int>>[];
    var activeVertical = <int, int>{};
    for (final row in _elementChildren(table).where((e) => e.name.local == 'tr')) {
      if (rows.length >= maxImportedTableRows) {
        throw const FormatException('DOCX table exceeds the 100-row Writer import limit.');
      }
      final rowIndex = rows.length;
      final cells = <String>[];
      final nextVertical = <int, int>{};
      for (final cell in _elementChildren(row).where((e) => e.name.local == 'tc')) {
        if (cells.length >= maxImportedTableColumns) {
          throw const FormatException('DOCX table exceeds the 50-column Writer import limit.');
        }
        final value = _descendants(cell, 'p').map(_plainText).join('\n');
        final properties = _firstChild(cell, 'tcPr');
        final spanNode = properties == null ? null : _firstChild(properties, 'gridSpan');
        final span = (int.tryParse(spanNode == null ? '1' : _attribute(spanNode, 'val') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final verticalNode = properties == null ? null : _firstChild(properties, 'vMerge');
        final column = cells.length;
        if (verticalNode != null) {
          final mergeValue = _attribute(verticalNode, 'val') ?? 'continue';
          if (mergeValue == 'restart') {
            final mergeIndex = merges.length;
            if (span > 1) {
              merges.add(<String, int>{
                'row': rowIndex, 'column': column, 'rowSpan': 1, 'columnSpan': span,
              });
            } else {
              merges.add(<String, int>{
                'row': rowIndex, 'column': column, 'rowSpan': 1, 'columnSpan': 1,
              });
            }
            for (var offset = 0; offset < span; offset++) {
              nextVertical[column + offset] = mergeIndex;
            }
            cells.add(value);
            for (var offset = 1; offset < span; offset++) { cells.add(''); }
          } else {
            final continued = <int>{};
            for (var offset = 0; offset < span; offset++) {
              final mergeIndex = activeVertical[column + offset];
              if (mergeIndex != null) {
                continued.add(mergeIndex);
                nextVertical[column + offset] = mergeIndex;
              }
              cells.add('');
            }
            for (final mergeIndex in continued) {
              merges[mergeIndex]['rowSpan'] = merges[mergeIndex]['rowSpan']! + 1;
            }
            if (continued.isEmpty && value.isNotEmpty) cells[column] = value;
          }
        } else {
          cells.add(value);
          if (span > 1) {
            merges.add(<String, int>{
              'row': rowIndex, 'column': column, 'rowSpan': 1, 'columnSpan': span,
            });
          }
          for (var offset = 1; offset < span; offset++) { cells.add(''); }
        }
      }
      if (cells.isNotEmpty) {
        rows.add(cells);
        activeVertical = nextVertical;
      }
    }
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    final safeMerges = WriterTableBlockEmbed.normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: rows.length,
      columnCount: columnCount,
    );
    return <String, dynamic>{'rows': rows, 'merges': safeMerges};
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

    final styles = <String, Map<String, dynamic>>{};
    final stylesFile = archive.findFile('styles.xml');
    void readStyles(XmlDocument source) {
      final localStyles = <String, Map<String, dynamic>>{};
      final parentNames = <String, String>{};
      final styleElements = <XmlElement>[
        ..._descendants(source, 'style'),
        ..._descendants(source, 'default-style'),
      ];
      for (final style in styleElements) {
        final isDefault = style.name.local == 'default-style';
        final family = _attribute(style, 'family');
        final name = isDefault
            ? family == 'text'
                ? '__writer_default_text__'
                : family == 'paragraph'
                    ? '__writer_default_paragraph__'
                    : null
            : _attribute(style, 'name');
        if (name == null || name.isEmpty) continue;
        final props = _firstDescendant(style, 'text-properties');
        final graphicProps = _firstDescendant(style, 'graphic-properties');
        final paragraphProps = _firstDescendant(style, 'paragraph-properties');
        final marginLeft = paragraphProps == null
            ? null
            : _lengthInches(_attribute(paragraphProps, 'margin-left'));
        double? odtPoints(String? value) {
          if (value == null) return null;
          final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px|in|cm|mm)$').firstMatch(value.trim());
          if (match == null) return null;
          final amount = double.tryParse(match.group(1)!);
          if (amount == null || !amount.isFinite || amount < 0) return null;
          return switch (match.group(2)) {
            'pt' => amount.clamp(0.0, 240.0).toDouble(),
            'px' => (amount * 0.75).clamp(0.0, 240.0).toDouble(),
            'in' => (amount * 72).clamp(0.0, 240.0).toDouble(),
            'cm' => (amount * 72 / 2.54).clamp(0.0, 240.0).toDouble(),
            'mm' => (amount * 72 / 25.4).clamp(0.0, 240.0).toDouble(),
            _ => null,
          };
        }
        final spaceBefore = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-top'));
        final spaceAfter = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-bottom'));
        final rawLineHeight = paragraphProps == null
            ? null
            : _attribute(paragraphProps, 'line-height');
        final parsedLineHeight = rawLineHeight == null
            ? null
            : double.tryParse(rawLineHeight.replaceAll('%', ''));
        final lineHeightFactor = parsedLineHeight == null ||
                !parsedLineHeight.isFinite
            ? null
            : rawLineHeight!.endsWith('%')
                ? parsedLineHeight / 100
                : parsedLineHeight;
        final indent = marginLeft == null
            ? null
            : (marginLeft / 0.1875).round().clamp(0, 8).toInt();
        localStyles[name] = {
          if (props != null) ..._odtTextAttributes(props),
          if (spaceBefore != null && spaceBefore > 0) 'spaceBefore': spaceBefore,
          if (spaceAfter != null && spaceAfter > 0) 'spaceAfter': spaceAfter,
          if (lineHeightFactor != null && lineHeightFactor > 0)
            'lineHeight': lineHeightFactor.clamp(0.75, 3.0),
          if (graphicProps != null) ...{
            '_writerFillColor': _attribute(graphicProps, 'fill-color'),
            '_writerStrokeColor': _attribute(graphicProps, 'stroke-color'),
            '_writerStrokeWidth': _attribute(graphicProps, 'stroke-width'),
          },
          if (indent != null && indent > 0) '_writerParagraphIndent': indent,
        };
        final parentName = _attribute(style, 'parent-style-name');
        if (parentName != null && parentName.isNotEmpty) {
          parentNames[name] = parentName;
        }
      }

      final resolved = <String, Map<String, dynamic>>{};
      final resolving = <String>{};
      Map<String, dynamic> resolve(String name) {
        final cached = resolved[name];
        if (cached != null) return cached;
        final own = localStyles[name];
        if (own == null) return styles[name] ?? const <String, dynamic>{};
        if (!resolving.add(name)) return Map<String, dynamic>.from(own);
        final parentName = parentNames[name];
        final parent = parentName == null
            ? const <String, dynamic>{}
            : localStyles.containsKey(parentName)
                ? resolve(parentName)
                : styles[parentName] ?? const <String, dynamic>{};
        final merged = <String, dynamic>{...parent, ...own};
        resolving.remove(name);
        resolved[name] = merged;
        return merged;
      }

      for (final name in localStyles.keys) {
        styles[name] = Map<String, dynamic>.from(resolve(name));
      }
    }
    if (stylesFile != null) {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      readStyles(doc);
    }
    // LibreOffice and Writer commonly place paragraph styles in
    // content.xml's office:automatic-styles rather than styles.xml.
    readStyles(content);

    await imageDirectory.create(recursive: true);
    final delta = <Map<String, dynamic>>[];
    final imageAltTexts = <String, String>{};
    var imageIndex = 0;
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p' || child.name.local == 'h') {
        if (_attribute(child, 'style-name') == 'OFFYNEXPageBreak') {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
          delta.add({'insert': '\n'});
          continue;
        }
        final block = <String, dynamic>{};
        if (child.name.local == 'h') {
          final level = int.tryParse(_attribute(child, 'outline-level') ?? '1') ?? 1;
          block['header'] = level.clamp(1, 6).toInt();
        }
        final paragraphStyle = <String, dynamic>{
          ...?styles['__writer_default_paragraph__'],
          ...?styles[_attribute(child, 'style-name') ?? ''],
        };
        final paragraphIndent = paragraphStyle['_writerParagraphIndent'];
        if (paragraphIndent is int && paragraphIndent > 0) {
          block['indent'] = paragraphIndent;
        }
        for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
          final value = paragraphStyle[key];
          if (value is num && value.isFinite) block[key] = value;
        }
        await _appendOdtParagraph(child, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
        delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
      } else if (child.name.local == 'list') {
        final listKind = _odtListKind(stylesFile, _attribute(child, 'style-name'));
        for (final item in _elementChildren(child).where((e) => e.name.local == 'list-item')) {
          for (final p in _elementChildren(item).where((e) => e.name.local == 'p' || e.name.local == 'h')) {
            final block = <String, dynamic>{'list': listKind};
            final paragraphStyle = <String, dynamic>{
              ...?styles['__writer_default_paragraph__'],
              ...?styles[_attribute(p, 'style-name') ?? ''],
            };
            final indent = paragraphStyle['_writerParagraphIndent'];
            if (indent is int && indent > 0) block['indent'] = indent;
            for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
              final value = paragraphStyle[key];
              if (value is num && value.isFinite) block[key] = value;
            }
            await _appendOdtParagraph(p, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
            delta.add({'insert': '\n', 'attributes': block});
          }
        }
      } else if (child.name.local == 'table') {
        final tableData = _odtTable(child);
        final rows = tableData['rows'] as List<List<String>>;
        if (rows.isNotEmpty) {
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode({
            ...tableData, 'headerRow': false, 'version': 1,
          })}});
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
      imageAltTexts: imageAltTexts,
    );
  }

  static Future<void> _appendOdtParagraph(
    XmlElement paragraph,
    Map<String, Map<String, dynamic>> styles,
    List<Map<String, dynamic>> delta,
    Archive archive,
    Directory imageDirectory,
    int Function() nextImage,
    Map<String, String> imageAltTexts,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is XmlText) { _addText(delta, node.value, attrs); return; }
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'frame') {
        final description = _attribute(node, 'desc');
        final imageAttrs = <String, dynamic>{...attrs, if (description != null && description.trim().isNotEmpty) '_writerImageAltText': description};
        for (final child in node.children) { await walk(child, imageAttrs); }
        return;
      }
      if (name == 'rect' || name == 'ellipse' || name == 'line') {
        final styleName = _attribute(node, 'style-name');
        final graphicStyle = styleName == null
            ? const <String, dynamic>{}
            : styles[styleName] ?? const <String, dynamic>{};
        double dimension(String? raw, double fallback) {
          if (raw == null) return fallback;
          final number = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
          if (number == null || !number.isFinite) return fallback;
          final factor = raw.endsWith('cm')
              ? 37.7952755906
              : raw.endsWith('mm')
                  ? 3.7795275591
                  : raw.endsWith('in')
                      ? 96.0
                      : raw.endsWith('pt')
                          ? 1.3333333333
                          : 1.0;
          return (number * factor).clamp(1.0, 900.0).toDouble();
        }
        int colorValue(dynamic raw, int fallback) {
          if (raw is! String || !raw.startsWith('#') || raw.length != 7) {
            return fallback;
          }
          final parsed = int.tryParse(raw.substring(1), radix: 16);
          return parsed == null ? fallback : 0xFF000000 | parsed;
        }
        final width = name == 'line'
            ? dimension(_attribute(node, 'x2'), 240)
            : dimension(_attribute(node, 'width'), 240);
        final height = name == 'line'
            ? dimension(_attribute(node, 'y2'), 60) * 2
            : dimension(_attribute(node, 'height'), 120);
        final transform = _attribute(node, 'transform') ?? '';
        var rotation = 0.0;
        final rotateStart = transform.indexOf('rotate(');
        if (rotateStart >= 0) {
          final valueStart = rotateStart + 7;
          final valueEnd = transform.indexOf(')', valueStart);
          if (valueEnd > valueStart) {
            rotation = double.tryParse(
                  transform.substring(valueStart, valueEnd).split(',').first,
                ) ??
                0.0;
          }
        }
        final shapeName = _attribute(node, 'name') ?? '';
        final declaredType = RegExp(
          r'^WriterShape\d+_(rectangle|roundedRectangle|ellipse|line|arrow)$',
        ).firstMatch(shapeName)?.group(1);
        final shape = WriterShapeEmbed.fromData({
          'type': declaredType ??
              (name == 'ellipse'
                  ? 'ellipse'
                  : name == 'line'
                      ? 'line'
                      : 'rectangle'),
          'width': width,
          'height': height,
          'fillColor': colorValue(
            graphicStyle['_writerFillColor'],
            0xFFEAF2FF,
          ),
          'strokeColor': colorValue(
            graphicStyle['_writerStrokeColor'],
            0xFF2457A6,
          ),
          'strokeWidth': (() {
            final raw = graphicStyle['_writerStrokeWidth']?.toString().trim();
            if (raw == null) return 2.0;
            final amount = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
            if (amount == null || !amount.isFinite) return 2.0;
            final factor = raw.endsWith('cm')
                ? 37.7952755906
                : raw.endsWith('mm')
                    ? 3.7795275591
                    : raw.endsWith('in')
                        ? 96.0
                        : raw.endsWith('pt')
                            ? 1.3333333333
                            : 1.0;
            return (amount * factor).clamp(0.0, 20.0).toDouble();
          })(),
          'rotation': rotation * 180 / 3.141592653589793,
          'text': declaredType == 'arrow' && _plainText(node).trim() == '→'
              ? ''
              : _plainText(node).trim(),
        });
        delta.add({'insert': {WriterShapeEmbed.embedType: shape.data}});
        return;
      }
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
        if (href != null && !href.startsWith('/') && !href.contains('..')) {
          final image = archive.findFile(href);
          if (image != null) {
            final data = _fileBytes(image);
            if (data.isNotEmpty && data.length <= maxImageBytes) {
              final ext = _safeImageExtension(href);
              if (ext.isNotEmpty) {
                final normalized = await _normalizeOfficeImage(Uint8List.fromList(data), ext);
                if (normalized.bytes.length <= maxImageBytes) {
                  final path = '${imageDirectory.path}/odt_${DateTime.now().microsecondsSinceEpoch}_${nextImage()}.${normalized.extension}';
                  await File(path).writeAsBytes(normalized.bytes, flush: true);
                  delta.add({'insert': {'image': path}});
                  final description = attrs['_writerImageAltText']?.toString().trim();
                  if (description != null && description.isNotEmpty) imageAltTexts[path] = description;
                }
              }
            }
          }
        }
        return;
      }
      for (final child in node.children) { await walk(child, attrs); }
    }
    for (final child in paragraph.children) { await walk(child, baseRunAttributes); }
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
    final textPosition = _attribute(props, 'text-position')?.trim().toLowerCase();
    if (textPosition != null && textPosition.startsWith('super')) {
      result['script'] = 'super';
    } else if (textPosition != null && textPosition.startsWith('sub')) {
      result['script'] = 'sub';
    }
    final background = _attribute(props, 'background-color');
    if (background != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(background)) result['background'] = background;
    final size = _attribute(props, 'font-size');
    if (size != null) {
      final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px)$').firstMatch(size.trim());
      if (match != null) {
        final amount = double.tryParse(match.group(1)!);
        if (amount != null && amount >= 5 && amount <= 144) {
          result['size'] = (match.group(2) == 'px' ? amount * 0.75 : amount).toStringAsFixed(2);
        }
      }
    }
    final family = _attribute(props, 'font-family');
    if (family != null) result['font'] = _fontFamilyCategory(family);
    return result;
  }

  static Map<String, dynamic> _odtTable(XmlElement table) {
    final rows = <List<String>>[];
    final merges = <Map<String, int>>[];
    for (final row in _descendants(table, 'table-row')) {
      if (rows.length >= maxImportedTableRows) {
        throw const FormatException('ODT table exceeds the 100-row Writer import limit.');
      }
      final cells = <String>[];
      final rowMerges = <Map<String, int>>[];
      for (final cell in _elementChildren(row).where((e) =>
          e.name.local == 'table-cell' || e.name.local == 'covered-table-cell')) {
        if (cells.length >= maxImportedTableColumns) {
          throw const FormatException('ODT table exceeds the 50-column Writer import limit.');
        }
        final covered = cell.name.local == 'covered-table-cell';
        final value = covered ? '' : _descendants(cell, 'p').map(_plainText).join('\n');
        final repeated = (int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final columnSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-columns-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final rowSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-rows-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableRows - rows.length).toInt();
        for (var repeat = 0; repeat < repeated; repeat++) {
          final column = cells.length;
          cells.add(value);
          // ODF emits explicit covered-table-cell nodes for every covered grid slot.
          // Do not expand columnSpan here or those slots would be counted twice.
          if (!covered && (columnSpan > 1 || rowSpan > 1)) {
            rowMerges.add(<String, int>{
              'row': rows.length, 'column': column,
              'rowSpan': rowSpan, 'columnSpan': columnSpan,
            });
          }
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = (int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1)
          .clamp(1, maxImportedTableRows - rows.length).toInt();
      for (var repeat = 0; repeat < repeatedRows; repeat++) {
        final rowIndex = rows.length;
        rows.add(List<String>.from(cells));
        if (repeat == 0) {
          merges.addAll(rowMerges);
        } else {
          merges.addAll(rowMerges.map((merge) => <String, int>{
            ...merge, 'row': rowIndex + (merge['row']! - (rowIndex - repeat)),
          }));
        }
      }
    }
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    return <String, dynamic>{
      'rows': rows,
      'merges': WriterTableBlockEmbed.normalizedMerges(
        <String, dynamic>{'merges': merges},
        rowCount: rows.length,
        columnCount: columnCount,
      ),
    };
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
    Map<String, String> imageAltTexts = const <String, String>{},
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final graphicStyles = <String>[];
    final paragraphIndentStyles = <String>[];
    final paragraphFormatStyles = <String>[];
    final paragraphStyleNames = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      double? metric(String key) {
        final raw = block[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(block, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }
      final indent = block['indent'];
      final indentLevel = (indent is num
          ? indent.toInt()
          : int.tryParse(indent?.toString() ?? '') ?? 0).clamp(0, 8);
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (indentLevel > 0 && block['list'] != 'bullet' && block['list'] != 'ordered') {
        properties.add('fo:margin-left="${(indentLevel * 0.47625).toStringAsFixed(5)}cm"');
      }
      if (before != null && before > 0) {
        properties.add('fo:margin-top="${(before / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (after != null && after > 0) {
        properties.add('fo:margin-bottom="${(after / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (lineHeight != null) {
        properties.add('fo:line-height="${(lineHeight.clamp(0.75, 3.0) * 100).toStringAsFixed(0)}%"');
      }
      final align = block['align']?.toString();
      if (const {'left', 'right', 'center', 'justify'}.contains(align)) {
        properties.add('fo:text-align="$align"');
      }
      if (properties.isEmpty) return '';
      if (indentLevel > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered' &&
          properties.length == 1) {
        return 'P_Indent_$indentLevel';
      }
      final key = properties.join(' ');
      return paragraphStyleNames.putIfAbsent(key, () {
        final name = 'P_Format${paragraphStyleNames.length + 1}';
        paragraphFormatStyles.add(
          '<style:style style:name="$name" style:family="paragraph">'
          '<style:paragraph-properties $key/></style:style>',
        );
        return name;
      });
    }
    for (var level = 1; level <= 8; level++) {
      final marginCm = (0.47625 * level).toStringAsFixed(5);
      paragraphIndentStyles.add(
        '<style:style style:name="P_Indent_$level" style:family="paragraph">'
        '<style:paragraph-properties fo:margin-left="${marginCm}cm"/>'
        '</style:style>',
      );
    }
    var shapeIndex = 0;
    String inlineStyleName(Map<String, dynamic> attrs) {
      final properties = <String>[];
      if (attrs['bold'] == true) properties.add('fo:font-weight="bold"');
      if (attrs['italic'] == true) properties.add('fo:font-style="italic"');
      if (attrs['underline'] == true) properties.add('style:text-underline-style="solid"');
      if (attrs['strike'] == true) properties.add('style:text-line-through-style="solid"');
      if (attrs['script'] == 'super') properties.add('style:text-position="super 58%"');
      if (attrs['script'] == 'sub') properties.add('style:text-position="sub 58%"');
      final color = attrs['color']?.toString();
      if (color != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)) properties.add('fo:color="$color"');
      final background = attrs['background']?.toString();
      if (background != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(background)) properties.add('fo:background-color="$background"');
      final rawSize = double.tryParse(attrs['size']?.toString() ?? '');
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 144) properties.add('fo:font-size="${rawSize.toStringAsFixed(2)}pt"');
      final font = attrs['font']?.toString().trim();
      if (font == 'serif') {
        properties.add('fo:font-family="Noto Serif Bengali"');
      } else if (font == 'sans-serif') {
        properties.add('fo:font-family="Noto Sans Bengali"');
      } else if (font != null) {
        final safeFont = font.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
        if (safeFont.isNotEmpty) properties.add('fo:font-family="${_xmlEscape(safeFont)}"');
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    String? openListKind;
    void closeList() {
      if (openListKind == null) return;
      content.write('</text:list>');
      openListKind = null;
    }

    void flushParagraph([Map<String, dynamic> block = const {}]) {
      final value = paragraph.toString();
      paragraph.clear();
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 6 ? 'text:h' : 'text:p';
      final level = heading is int ? ' text:outline-level="$heading"' : '';
      final styleName = paragraphStyleName(block);
      final paragraphStyle = styleName.isEmpty
          ? ''
          : ' text:style-name="$styleName"';
      final listKind = block['list'];
      final element = '<$tag$level$paragraphStyle>$value</$tag>';
      if (listKind == 'bullet' || listKind == 'ordered') {
        if (openListKind != listKind) {
          closeList();
          openListKind = listKind as String;
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
        }
        content.write('<text:list-item>$element</text:list-item>');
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
        flushParagraph();
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) {
          throw const FormatException('Image exceeds 15 MB.');
        }
        final sourceExtension = _safeImageExtension(source.path);
        if (sourceExtension.isEmpty) {
          throw FormatException('Unsupported ODT image format: ${source.path}');
        }
        final normalized = await _normalizeOfficeImage(data, sourceExtension);
        if (normalized.bytes.length > maxImageBytes) {
          throw const FormatException('Converted image exceeds 15 MB.');
        }
        final ext = normalized.extension;
        final name = 'Pictures/image_${++imageIndex}.$ext';
        imageFiles.add(ArchiveFile(name, normalized.bytes.length, normalized.bytes));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(ext)}"/>');
        final altText = imageAltTexts[source.path]?.trim() ?? '';
        content.write('<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char"${altText.isEmpty ? '' : ' draw:desc="${_xmlEscape(altText)}"'}><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>');
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph();
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph();
        final rawTable = insert['offynexbd-writer-table'] as String;
        final rows = _decodeTable(rawTable);
        Map<String, dynamic> tableData;
        try {
          final decoded = jsonDecode(rawTable);
          tableData = decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{};
        } catch (_) {
          tableData = <String, dynamic>{};
        }
        if (rows.isNotEmpty) {
          final columns = rows.fold<int>(1,
            (max, row) => row.length > max ? row.length : max);
          for (final row in rows) {
            while (row.length < columns) { row.add(''); }
          }
          final merges = WriterTableBlockEmbed.normalizedMerges(
            tableData, rowCount: rows.length, columnCount: columns);
          final anchors = <String, Map<String, int>>{
            for (final merge in merges) '${merge['row']}:${merge['column']}': merge,
          };
          final covered = <String>{};
          for (final merge in merges) {
            for (var r = merge['row']!; r < merge['row']! + merge['rowSpan']!; r++) {
              for (var c = merge['column']!; c < merge['column']! + merge['columnSpan']!; c++) {
                if (r != merge['row'] || c != merge['column']) covered.add('$r:$c');
              }
            }
          }
          content.write('<table:table table:name="WriterTable${imageIndex++}">');
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            content.write('<table:table-row>');
            for (var columnIndex = 0; columnIndex < columns; columnIndex++) {
              final key = '$rowIndex:$columnIndex';
              if (covered.contains(key)) {
                content.write('<table:covered-table-cell/>');
                continue;
              }
              final merge = anchors[key];
              final spans = merge == null ? '' :
                ' table:number-columns-spanned="${merge['columnSpan']}" table:number-rows-spanned="${merge['rowSpan']}"';
              content.write('<table:table-cell$spans office:value-type="string"><text:p>${_xmlEscape(rows[rowIndex][columnIndex])}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
          }
          content.write('</table:table>');
        }
      } else if (insert is Map && insert.containsKey(WriterShapeEmbed.embedType)) {
        flushParagraph();
        closeList();
        final shape = WriterShapeEmbed.decode(
          insert[WriterShapeEmbed.embedType]?.toString() ?? '{}',
        );
        final index = ++shapeIndex;
        final styleName = 'G_WriterShape$index';
        final fill = (shape['fillColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final stroke = (shape['strokeColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final strokeWidth = (shape['strokeWidth'] as num).toDouble() * 0.0264583333;
        graphicStyles.add(
          '<style:style style:name="$styleName" style:family="graphic">'
          '<style:graphic-properties draw:fill="solid" draw:fill-color="#$fill" '
          'draw:stroke="solid" svg:stroke-color="#$stroke" '
          'svg:stroke-width="${strokeWidth.toStringAsFixed(3)}cm"/>'
          '</style:style>',
        );
        final width = ((shape['width'] as num).toDouble() * 0.0264583333)
            .clamp(0.5, 23.0).toStringAsFixed(3);
        final height = ((shape['height'] as num).toDouble() * 0.0264583333)
            .clamp(0.3, 15.0).toStringAsFixed(3);
        final rotation = (shape['rotation'] as num).toDouble() *
            3.141592653589793 / 180;
        final transform = rotation.abs() < 0.000001
            ? ''
            : ' draw:transform="rotate(${rotation.toStringAsFixed(5)})"';
        final shapeName = switch (shape['type']) {
          'ellipse' => 'ellipse',
          'line' || 'arrow' => 'line',
          _ => 'rect',
        };
        final text = _xmlEscape(shape['text'] as String);
        final paragraphText = text.isEmpty
            ? (shape['type'] == 'arrow' ? '→' : '')
            : text;
        final textParagraph = paragraphText.isEmpty
            ? ''
            : '<text:p>$paragraphText</text:p>';
        if (shapeName == 'line') {
          final centerY = (double.parse(height) / 2).toStringAsFixed(3);
          content.write(
            '<text:p><draw:line draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:x1="0cm" svg:y1="${centerY}cm" '
            'svg:x2="${width}cm" svg:y2="${centerY}cm"$transform/>'
            '</text:p>',
          );
        } else {
          content.write(
            '<text:p><draw:$shapeName draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:width="${width}cm" '
            'svg:height="${height}cm"$transform>$textParagraph</draw:$shapeName></text:p>',
          );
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
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2">
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles>${paragraphIndentStyles.join('\n')}${paragraphFormatStyles.join('\n')}${graphicStyles.join('\n')}<style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header><text:p>${_odtTextWithPageFields(headerText)}</text:p></style:header><style:footer><text:p>${_odtTextWithPageFields(footerText)}</text:p></style:footer></style:master-page></office:master-styles>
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

  static String _docxFieldAwareText(XmlElement paragraph) {
    final buffer = StringBuffer();
    final fields = <Map<String, dynamic>>[];

    void writeVisibleText(String value) {
      if (fields.isNotEmpty && fields.last['separated'] == true) {
        final result = fields.last['result'] as StringBuffer;
        result.write(value);
      } else {
        buffer.write(value);
      }
    }

    void finishField() {
      if (fields.isEmpty) return;
      final field = fields.removeLast();
      final instruction = (field['instruction'] as StringBuffer)
          .toString()
          .toUpperCase();
      if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
        writeVisibleText('{page}');
      } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
        writeVisibleText('{pages}');
      } else {
        writeVisibleText((field['result'] as StringBuffer).toString());
      }
    }

    void visit(XmlNode node) {
      if (node is XmlText) {
        // Word XML is commonly pretty-printed. Text between XML elements is
        // indentation, not document content; visible run text lives in w:t.
        final parent = node.parent;
        if (parent is XmlElement &&
            (parent.name.local == 't' || parent.name.local == 'delText')) {
          writeVisibleText(node.value);
        }
        return;
      }
      if (node is! XmlElement) return;

      if (node.name.local == 'fldSimple') {
        final instruction = (_attribute(node, 'instr') ?? '').toUpperCase();
        if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
          writeVisibleText('{page}');
        } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
          writeVisibleText('{pages}');
        } else {
          for (final child in node.children) {
            visit(child);
          }
        }
        return;
      }

      if (node.name.local == 'fldChar') {
        switch (_attribute(node, 'fldCharType')) {
          case 'begin':
            fields.add({
              'instruction': StringBuffer(),
              'result': StringBuffer(),
              'separated': false,
            });
            break;
          case 'separate':
            if (fields.isNotEmpty) fields.last['separated'] = true;
            break;
          case 'end':
            finishField();
            break;
        }
        return;
      }

      if (node.name.local == 'instrText') {
        if (fields.isNotEmpty && fields.last['separated'] != true) {
          (fields.last['instruction'] as StringBuffer).write(_plainText(node));
        }
        return;
      }

      for (final child in node.children) {
        visit(child);
      }
    }

    visit(paragraph);
    while (fields.isNotEmpty) {
      finishField();
    }
    return buffer.toString();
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

  static Future<({Uint8List bytes, String extension})> _normalizeOfficeImage(
    Uint8List bytes, [
    String fallbackExtension = 'png',
  ]) async {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return (bytes: bytes, extension: 'png');
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    if (isJpeg) return (bytes: bytes, extension: 'jpg');
    final safeFallback = switch (fallbackExtension.toLowerCase()) {
      'jpg' || 'jpeg' => 'jpg',
      'png' || 'gif' || 'webp' || 'bmp' => fallbackExtension.toLowerCase(),
      _ => 'png',
    };
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      try {
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          return (bytes: bytes, extension: safeFallback);
        }
        return (bytes: pngData.buffer.asUint8List(), extension: 'png');
      } finally {
        frame.image.dispose();
      }
    } catch (_) {
      // Keep legacy/corrupt image bytes and their original safe extension;
      // dropping the embed would also discard its alternative text/anchor.
      return (bytes: bytes, extension: safeFallback);
    } finally {
      codec?.dispose();
    }
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : '';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['rows'] is! List) return [];
      // Writer-owned tables may be larger than the conservative import limits.
      // Export every stored row and cell; silently truncating at 20×10 loses
      // user content when saving an existing document as ODT.
      return (value['rows'] as List).map<List<String>>((row) {
        if (row is List) {
          return row.map((cell) => cell?.toString() ?? '').toList();
        }
        return <String>[row?.toString() ?? ''];
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : uri.toString();
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty || uri.path.contains(RegExp(r'[\\r\\n]')) ? null : uri.toString();
    }
    return null;
  }

  static String _odtTextWithPageFields(String value) {
    final buffer = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      buffer.write(_xmlEscape(value.substring(cursor, match.start)));
      buffer.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    buffer.write(_xmlEscape(value.substring(cursor)));
    return buffer.toString();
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
)
              .firstMatch(value.trim());
          if (match == null) return null;
          final amount = double.tryParse(match.group(1)!);
          if (amount == null || !amount.isFinite || amount < 0) return null;
          return switch (match.group(2)) {
            'pt' => amount.clamp(0.0, 240.0).toDouble(),
            'px' => (amount * 0.75).clamp(0.0, 240.0).toDouble(),
            'in' => (amount * 72).clamp(0.0, 240.0).toDouble(),
            'cm' => (amount * 72 / 2.54).clamp(0.0, 240.0).toDouble(),
            'mm' => (amount * 72 / 25.4).clamp(0.0, 240.0).toDouble(),
            _ => null,
          };
        }
        final spaceBefore = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-top'));
        final spaceAfter = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-bottom'));
        final rawLineHeight = paragraphProps == null
            ? null
            : _attribute(paragraphProps, 'line-height');
        final parsedLineHeight = rawLineHeight == null
            ? null
            : double.tryParse(rawLineHeight.replaceAll('%', ''));
        final lineHeightFactor = parsedLineHeight == null ||
                !parsedLineHeight.isFinite
            ? null
            : rawLineHeight!.endsWith('%')
                ? parsedLineHeight / 100
                : parsedLineHeight;
        final indent = marginLeft == null
            ? null
            : (marginLeft / 0.1875).round().clamp(0, 8).toInt();
        localStyles[name] = {
          if (props != null) ..._odtTextAttributes(props),
          if (spaceBefore != null && spaceBefore > 0) 'spaceBefore': spaceBefore,
          if (spaceAfter != null && spaceAfter > 0) 'spaceAfter': spaceAfter,
          if (lineHeightFactor != null && lineHeightFactor > 0)
            'lineHeight': lineHeightFactor.clamp(0.75, 3.0),
          if (graphicProps != null) ...{
            '_writerFillColor': _attribute(graphicProps, 'fill-color'),
            '_writerStrokeColor': _attribute(graphicProps, 'stroke-color'),
            '_writerStrokeWidth': _attribute(graphicProps, 'stroke-width'),
          },
          if (indent != null && indent > 0) '_writerParagraphIndent': indent,
        };
        final parentName = _attribute(style, 'parent-style-name');
        if (parentName != null && parentName.isNotEmpty) {
          parentNames[name] = parentName;
        }
      }

      final resolved = <String, Map<String, dynamic>>{};
      final resolving = <String>{};
      Map<String, dynamic> resolve(String name) {
        final cached = resolved[name];
        if (cached != null) return cached;
        final own = localStyles[name];
        if (own == null) return styles[name] ?? const <String, dynamic>{};
        if (!resolving.add(name)) return Map<String, dynamic>.from(own);
        final parentName = parentNames[name];
        final parent = parentName == null
            ? const <String, dynamic>{}
            : localStyles.containsKey(parentName)
                ? resolve(parentName)
                : styles[parentName] ?? const <String, dynamic>{};
        final merged = <String, dynamic>{...parent, ...own};
        resolving.remove(name);
        resolved[name] = merged;
        return merged;
      }

      for (final name in localStyles.keys) {
        styles[name] = Map<String, dynamic>.from(resolve(name));
      }
    }
    if (stylesFile != null) {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      readStyles(doc);
    }
    // LibreOffice and Writer commonly place paragraph styles in
    // content.xml's office:automatic-styles rather than styles.xml.
    readStyles(content);

    await imageDirectory.create(recursive: true);
    final delta = <Map<String, dynamic>>[];
    final imageAltTexts = <String, String>{};
    var imageIndex = 0;
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p' || child.name.local == 'h') {
        if (_attribute(child, 'style-name') == 'OFFYNEXPageBreak') {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
          delta.add({'insert': '\n'});
          continue;
        }
        final block = <String, dynamic>{};
        if (child.name.local == 'h') {
          final level = int.tryParse(_attribute(child, 'outline-level') ?? '1') ?? 1;
          block['header'] = level.clamp(1, 6).toInt();
        }
        final paragraphStyle = styles[_attribute(child, 'style-name') ?? ''];
        final paragraphIndent = paragraphStyle?['_writerParagraphIndent'];
        if (paragraphIndent is int && paragraphIndent > 0) {
          block['indent'] = paragraphIndent;
        }
        if (paragraphStyle != null) {
          for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
            final value = paragraphStyle[key];
            if (value is num && value.isFinite) block[key] = value;
          }
        }
        await _appendOdtParagraph(child, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
        delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
      } else if (child.name.local == 'list') {
        final listKind = _odtListKind(stylesFile, _attribute(child, 'style-name'));
        for (final item in _elementChildren(child).where((e) => e.name.local == 'list-item')) {
          for (final p in _elementChildren(item).where((e) => e.name.local == 'p' || e.name.local == 'h')) {
            final block = <String, dynamic>{'list': listKind};
            final paragraphStyle = styles[_attribute(p, 'style-name') ?? ''];
            final indent = paragraphStyle?['_writerParagraphIndent'];
            if (indent is int && indent > 0) block['indent'] = indent;
            if (paragraphStyle != null) {
              for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
                final value = paragraphStyle[key];
                if (value is num && value.isFinite) block[key] = value;
              }
            }
            await _appendOdtParagraph(p, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
            delta.add({'insert': '\n', 'attributes': block});
          }
        }
      } else if (child.name.local == 'table') {
        final tableData = _odtTable(child);
        final rows = tableData['rows'] as List<List<String>>;
        if (rows.isNotEmpty) {
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode({
            ...tableData, 'headerRow': false, 'version': 1,
          })}});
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
      imageAltTexts: imageAltTexts,
    );
  }

  static Future<void> _appendOdtParagraph(
    XmlElement paragraph,
    Map<String, Map<String, dynamic>> styles,
    List<Map<String, dynamic>> delta,
    Archive archive,
    Directory imageDirectory,
    int Function() nextImage,
    Map<String, String> imageAltTexts,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is XmlText) { _addText(delta, node.value, attrs); return; }
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'frame') {
        final description = _attribute(node, 'desc');
        final imageAttrs = <String, dynamic>{...attrs, if (description != null && description.trim().isNotEmpty) '_writerImageAltText': description};
        for (final child in node.children) { await walk(child, imageAttrs); }
        return;
      }
      if (name == 'rect' || name == 'ellipse' || name == 'line') {
        final styleName = _attribute(node, 'style-name');
        final graphicStyle = styleName == null
            ? const <String, dynamic>{}
            : styles[styleName] ?? const <String, dynamic>{};
        double dimension(String? raw, double fallback) {
          if (raw == null) return fallback;
          final number = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
          if (number == null || !number.isFinite) return fallback;
          final factor = raw.endsWith('cm')
              ? 37.7952755906
              : raw.endsWith('mm')
                  ? 3.7795275591
                  : raw.endsWith('in')
                      ? 96.0
                      : raw.endsWith('pt')
                          ? 1.3333333333
                          : 1.0;
          return (number * factor).clamp(1.0, 900.0).toDouble();
        }
        int colorValue(dynamic raw, int fallback) {
          if (raw is! String || !raw.startsWith('#') || raw.length != 7) {
            return fallback;
          }
          final parsed = int.tryParse(raw.substring(1), radix: 16);
          return parsed == null ? fallback : 0xFF000000 | parsed;
        }
        final width = name == 'line'
            ? dimension(_attribute(node, 'x2'), 240)
            : dimension(_attribute(node, 'width'), 240);
        final height = name == 'line'
            ? dimension(_attribute(node, 'y2'), 60) * 2
            : dimension(_attribute(node, 'height'), 120);
        final transform = _attribute(node, 'transform') ?? '';
        var rotation = 0.0;
        final rotateStart = transform.indexOf('rotate(');
        if (rotateStart >= 0) {
          final valueStart = rotateStart + 7;
          final valueEnd = transform.indexOf(')', valueStart);
          if (valueEnd > valueStart) {
            rotation = double.tryParse(
                  transform.substring(valueStart, valueEnd).split(',').first,
                ) ??
                0.0;
          }
        }
        final shapeName = _attribute(node, 'name') ?? '';
        final declaredType = RegExp(
          r'^WriterShape\d+_(rectangle|roundedRectangle|ellipse|line|arrow)$',
        ).firstMatch(shapeName)?.group(1);
        final shape = WriterShapeEmbed.fromData({
          'type': declaredType ??
              (name == 'ellipse'
                  ? 'ellipse'
                  : name == 'line'
                      ? 'line'
                      : 'rectangle'),
          'width': width,
          'height': height,
          'fillColor': colorValue(
            graphicStyle['_writerFillColor'],
            0xFFEAF2FF,
          ),
          'strokeColor': colorValue(
            graphicStyle['_writerStrokeColor'],
            0xFF2457A6,
          ),
          'strokeWidth': (() {
            final raw = graphicStyle['_writerStrokeWidth']?.toString().trim();
            if (raw == null) return 2.0;
            final amount = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
            if (amount == null || !amount.isFinite) return 2.0;
            final factor = raw.endsWith('cm')
                ? 37.7952755906
                : raw.endsWith('mm')
                    ? 3.7795275591
                    : raw.endsWith('in')
                        ? 96.0
                        : raw.endsWith('pt')
                            ? 1.3333333333
                            : 1.0;
            return (amount * factor).clamp(0.0, 20.0).toDouble();
          })(),
          'rotation': rotation * 180 / 3.141592653589793,
          'text': declaredType == 'arrow' && _plainText(node).trim() == '→'
              ? ''
              : _plainText(node).trim(),
        });
        delta.add({'insert': {WriterShapeEmbed.embedType: shape.data}});
        return;
      }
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
        if (href != null && !href.startsWith('/') && !href.contains('..')) {
          final image = archive.findFile(href);
          if (image != null) {
            final data = _fileBytes(image);
            if (data.isNotEmpty && data.length <= maxImageBytes) {
              final ext = _safeImageExtension(href);
              if (ext.isNotEmpty) {
                final normalized = await _normalizeOfficeImage(Uint8List.fromList(data), ext);
                if (normalized.bytes.length <= maxImageBytes) {
                  final path = '${imageDirectory.path}/odt_${DateTime.now().microsecondsSinceEpoch}_${nextImage()}.${normalized.extension}';
                  await File(path).writeAsBytes(normalized.bytes, flush: true);
                  delta.add({'insert': {'image': path}});
                  final description = attrs['_writerImageAltText']?.toString().trim();
                  if (description != null && description.isNotEmpty) imageAltTexts[path] = description;
                }
              }
            }
          }
        }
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
    final size = _attribute(props, 'font-size');
    if (size != null) {
      final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px)$').firstMatch(size.trim());
      if (match != null) {
        final amount = double.tryParse(match.group(1)!);
        if (amount != null && amount >= 5 && amount <= 144) {
          result['size'] = (match.group(2) == 'px' ? amount * 0.75 : amount).toStringAsFixed(2);
        }
      }
    }
    final family = _attribute(props, 'font-family');
    if (family != null) result['font'] = _fontFamilyCategory(family);
    return result;
  }

  static Map<String, dynamic> _odtTable(XmlElement table) {
    final rows = <List<String>>[];
    final merges = <Map<String, int>>[];
    for (final row in _descendants(table, 'table-row')) {
      if (rows.length >= maxImportedTableRows) {
        throw const FormatException('ODT table exceeds the 100-row Writer import limit.');
      }
      final cells = <String>[];
      final rowMerges = <Map<String, int>>[];
      for (final cell in _elementChildren(row).where((e) =>
          e.name.local == 'table-cell' || e.name.local == 'covered-table-cell')) {
        if (cells.length >= maxImportedTableColumns) {
          throw const FormatException('ODT table exceeds the 50-column Writer import limit.');
        }
        final covered = cell.name.local == 'covered-table-cell';
        final value = covered ? '' : _descendants(cell, 'p').map(_plainText).join('\n');
        final repeated = (int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final columnSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-columns-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final rowSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-rows-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableRows - rows.length).toInt();
        for (var repeat = 0; repeat < repeated; repeat++) {
          final column = cells.length;
          cells.add(value);
          // ODF emits explicit covered-table-cell nodes for every covered grid slot.
          // Do not expand columnSpan here or those slots would be counted twice.
          if (!covered && (columnSpan > 1 || rowSpan > 1)) {
            rowMerges.add(<String, int>{
              'row': rows.length, 'column': column,
              'rowSpan': rowSpan, 'columnSpan': columnSpan,
            });
          }
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = (int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1)
          .clamp(1, maxImportedTableRows - rows.length).toInt();
      for (var repeat = 0; repeat < repeatedRows; repeat++) {
        final rowIndex = rows.length;
        rows.add(List<String>.from(cells));
        if (repeat == 0) {
          merges.addAll(rowMerges);
        } else {
          merges.addAll(rowMerges.map((merge) => <String, int>{
            ...merge, 'row': rowIndex + (merge['row']! - (rowIndex - repeat)),
          }));
        }
      }
    }
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    return <String, dynamic>{
      'rows': rows,
      'merges': WriterTableBlockEmbed.normalizedMerges(
        <String, dynamic>{'merges': merges},
        rowCount: rows.length,
        columnCount: columnCount,
      ),
    };
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
    Map<String, String> imageAltTexts = const <String, String>{},
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final graphicStyles = <String>[];
    final paragraphIndentStyles = <String>[];
    final paragraphFormatStyles = <String>[];
    final paragraphStyleNames = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      double? metric(String key) {
        final raw = block[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(block, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }
      final indent = block['indent'];
      final indentLevel = (indent is num
          ? indent.toInt()
          : int.tryParse(indent?.toString() ?? '') ?? 0).clamp(0, 8);
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (indentLevel > 0 && block['list'] != 'bullet' && block['list'] != 'ordered') {
        properties.add('fo:margin-left="${(indentLevel * 0.47625).toStringAsFixed(5)}cm"');
      }
      if (before != null && before > 0) {
        properties.add('fo:margin-top="${(before / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (after != null && after > 0) {
        properties.add('fo:margin-bottom="${(after / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (lineHeight != null) {
        properties.add('fo:line-height="${(lineHeight.clamp(0.75, 3.0) * 100).toStringAsFixed(0)}%"');
      }
      final align = block['align']?.toString();
      if (const {'left', 'right', 'center', 'justify'}.contains(align)) {
        properties.add('fo:text-align="$align"');
      }
      if (properties.isEmpty) return '';
      if (indentLevel > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered' &&
          properties.length == 1) {
        return 'P_Indent_$indentLevel';
      }
      final key = properties.join(' ');
      return paragraphStyleNames.putIfAbsent(key, () {
        final name = 'P_Format${paragraphStyleNames.length + 1}';
        paragraphFormatStyles.add(
          '<style:style style:name="$name" style:family="paragraph">'
          '<style:paragraph-properties $key/></style:style>',
        );
        return name;
      });
    }
    for (var level = 1; level <= 8; level++) {
      final marginCm = (0.47625 * level).toStringAsFixed(5);
      paragraphIndentStyles.add(
        '<style:style style:name="P_Indent_$level" style:family="paragraph">'
        '<style:paragraph-properties fo:margin-left="${marginCm}cm"/>'
        '</style:style>',
      );
    }
    var shapeIndex = 0;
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
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 144) properties.add('fo:font-size="${rawSize.toStringAsFixed(2)}pt"');
      final font = attrs['font']?.toString().trim();
      if (font == 'serif') {
        properties.add('fo:font-family="Noto Serif Bengali"');
      } else if (font == 'sans-serif') {
        properties.add('fo:font-family="Noto Sans Bengali"');
      } else if (font != null) {
        final safeFont = font.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
        if (safeFont.isNotEmpty) properties.add('fo:font-family="${_xmlEscape(safeFont)}"');
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    String? openListKind;
    void closeList() {
      if (openListKind == null) return;
      content.write('</text:list>');
      openListKind = null;
    }

    void flushParagraph([Map<String, dynamic> block = const {}]) {
      final value = paragraph.toString();
      paragraph.clear();
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 6 ? 'text:h' : 'text:p';
      final level = heading is int ? ' text:outline-level="$heading"' : '';
      final styleName = paragraphStyleName(block);
      final paragraphStyle = styleName.isEmpty
          ? ''
          : ' text:style-name="$styleName"';
      final listKind = block['list'];
      final element = '<$tag$level$paragraphStyle>$value</$tag>';
      if (listKind == 'bullet' || listKind == 'ordered') {
        if (openListKind != listKind) {
          closeList();
          openListKind = listKind as String;
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
        }
        content.write('<text:list-item>$element</text:list-item>');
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
        flushParagraph();
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) {
          throw const FormatException('Image exceeds 15 MB.');
        }
        final sourceExtension = _safeImageExtension(source.path);
        if (sourceExtension.isEmpty) {
          throw FormatException('Unsupported ODT image format: ${source.path}');
        }
        final normalized = await _normalizeOfficeImage(data, sourceExtension);
        if (normalized.bytes.length > maxImageBytes) {
          throw const FormatException('Converted image exceeds 15 MB.');
        }
        final ext = normalized.extension;
        final name = 'Pictures/image_${++imageIndex}.$ext';
        imageFiles.add(ArchiveFile(name, normalized.bytes.length, normalized.bytes));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(ext)}"/>');
        final altText = imageAltTexts[source.path]?.trim() ?? '';
        content.write('<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char"${altText.isEmpty ? '' : ' draw:desc="${_xmlEscape(altText)}"'}><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>');
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph();
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph();
        final rawTable = insert['offynexbd-writer-table'] as String;
        final rows = _decodeTable(rawTable);
        Map<String, dynamic> tableData;
        try {
          final decoded = jsonDecode(rawTable);
          tableData = decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{};
        } catch (_) {
          tableData = <String, dynamic>{};
        }
        if (rows.isNotEmpty) {
          final columns = rows.fold<int>(1,
            (max, row) => row.length > max ? row.length : max);
          for (final row in rows) {
            while (row.length < columns) { row.add(''); }
          }
          final merges = WriterTableBlockEmbed.normalizedMerges(
            tableData, rowCount: rows.length, columnCount: columns);
          final anchors = <String, Map<String, int>>{
            for (final merge in merges) '${merge['row']}:${merge['column']}': merge,
          };
          final covered = <String>{};
          for (final merge in merges) {
            for (var r = merge['row']!; r < merge['row']! + merge['rowSpan']!; r++) {
              for (var c = merge['column']!; c < merge['column']! + merge['columnSpan']!; c++) {
                if (r != merge['row'] || c != merge['column']) covered.add('$r:$c');
              }
            }
          }
          content.write('<table:table table:name="WriterTable${imageIndex++}">');
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            content.write('<table:table-row>');
            for (var columnIndex = 0; columnIndex < columns; columnIndex++) {
              final key = '$rowIndex:$columnIndex';
              if (covered.contains(key)) {
                content.write('<table:covered-table-cell/>');
                continue;
              }
              final merge = anchors[key];
              final spans = merge == null ? '' :
                ' table:number-columns-spanned="${merge['columnSpan']}" table:number-rows-spanned="${merge['rowSpan']}"';
              content.write('<table:table-cell$spans office:value-type="string"><text:p>${_xmlEscape(rows[rowIndex][columnIndex])}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
          }
          content.write('</table:table>');
        }
      } else if (insert is Map && insert.containsKey(WriterShapeEmbed.embedType)) {
        flushParagraph();
        closeList();
        final shape = WriterShapeEmbed.decode(
          insert[WriterShapeEmbed.embedType]?.toString() ?? '{}',
        );
        final index = ++shapeIndex;
        final styleName = 'G_WriterShape$index';
        final fill = (shape['fillColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final stroke = (shape['strokeColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final strokeWidth = (shape['strokeWidth'] as num).toDouble() * 0.0264583333;
        graphicStyles.add(
          '<style:style style:name="$styleName" style:family="graphic">'
          '<style:graphic-properties draw:fill="solid" draw:fill-color="#$fill" '
          'draw:stroke="solid" svg:stroke-color="#$stroke" '
          'svg:stroke-width="${strokeWidth.toStringAsFixed(3)}cm"/>'
          '</style:style>',
        );
        final width = ((shape['width'] as num).toDouble() * 0.0264583333)
            .clamp(0.5, 23.0).toStringAsFixed(3);
        final height = ((shape['height'] as num).toDouble() * 0.0264583333)
            .clamp(0.3, 15.0).toStringAsFixed(3);
        final rotation = (shape['rotation'] as num).toDouble() *
            3.141592653589793 / 180;
        final transform = rotation.abs() < 0.000001
            ? ''
            : ' draw:transform="rotate(${rotation.toStringAsFixed(5)})"';
        final shapeName = switch (shape['type']) {
          'ellipse' => 'ellipse',
          'line' || 'arrow' => 'line',
          _ => 'rect',
        };
        final text = _xmlEscape(shape['text'] as String);
        final paragraphText = text.isEmpty
            ? (shape['type'] == 'arrow' ? '→' : '')
            : text;
        final textParagraph = paragraphText.isEmpty
            ? ''
            : '<text:p>$paragraphText</text:p>';
        if (shapeName == 'line') {
          final centerY = (double.parse(height) / 2).toStringAsFixed(3);
          content.write(
            '<text:p><draw:line draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:x1="0cm" svg:y1="${centerY}cm" '
            'svg:x2="${width}cm" svg:y2="${centerY}cm"$transform/>'
            '</text:p>',
          );
        } else {
          content.write(
            '<text:p><draw:$shapeName draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:width="${width}cm" '
            'svg:height="${height}cm"$transform>$textParagraph</draw:$shapeName></text:p>',
          );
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
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2">
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles>${paragraphIndentStyles.join('\n')}${paragraphFormatStyles.join('\n')}${graphicStyles.join('\n')}<style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header><text:p>${_odtTextWithPageFields(headerText)}</text:p></style:header><style:footer><text:p>${_odtTextWithPageFields(footerText)}</text:p></style:footer></style:master-page></office:master-styles>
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

  static String _docxFieldAwareText(XmlElement paragraph) {
    final buffer = StringBuffer();
    final fields = <Map<String, dynamic>>[];

    void writeVisibleText(String value) {
      if (fields.isNotEmpty && fields.last['separated'] == true) {
        final result = fields.last['result'] as StringBuffer;
        result.write(value);
      } else {
        buffer.write(value);
      }
    }

    void finishField() {
      if (fields.isEmpty) return;
      final field = fields.removeLast();
      final instruction = (field['instruction'] as StringBuffer)
          .toString()
          .toUpperCase();
      if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
        writeVisibleText('{page}');
      } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
        writeVisibleText('{pages}');
      } else {
        writeVisibleText((field['result'] as StringBuffer).toString());
      }
    }

    void visit(XmlNode node) {
      if (node is XmlText) {
        // Word XML is commonly pretty-printed. Text between XML elements is
        // indentation, not document content; visible run text lives in w:t.
        final parent = node.parent;
        if (parent is XmlElement &&
            (parent.name.local == 't' || parent.name.local == 'delText')) {
          writeVisibleText(node.value);
        }
        return;
      }
      if (node is! XmlElement) return;

      if (node.name.local == 'fldSimple') {
        final instruction = (_attribute(node, 'instr') ?? '').toUpperCase();
        if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
          writeVisibleText('{page}');
        } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
          writeVisibleText('{pages}');
        } else {
          for (final child in node.children) {
            visit(child);
          }
        }
        return;
      }

      if (node.name.local == 'fldChar') {
        switch (_attribute(node, 'fldCharType')) {
          case 'begin':
            fields.add({
              'instruction': StringBuffer(),
              'result': StringBuffer(),
              'separated': false,
            });
            break;
          case 'separate':
            if (fields.isNotEmpty) fields.last['separated'] = true;
            break;
          case 'end':
            finishField();
            break;
        }
        return;
      }

      if (node.name.local == 'instrText') {
        if (fields.isNotEmpty && fields.last['separated'] != true) {
          (fields.last['instruction'] as StringBuffer).write(_plainText(node));
        }
        return;
      }

      for (final child in node.children) {
        visit(child);
      }
    }

    visit(paragraph);
    while (fields.isNotEmpty) {
      finishField();
    }
    return buffer.toString();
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

  static Future<({Uint8List bytes, String extension})> _normalizeOfficeImage(
    Uint8List bytes, [
    String fallbackExtension = 'png',
  ]) async {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return (bytes: bytes, extension: 'png');
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    if (isJpeg) return (bytes: bytes, extension: 'jpg');
    final safeFallback = switch (fallbackExtension.toLowerCase()) {
      'jpg' || 'jpeg' => 'jpg',
      'png' || 'gif' || 'webp' || 'bmp' => fallbackExtension.toLowerCase(),
      _ => 'png',
    };
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      try {
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          return (bytes: bytes, extension: safeFallback);
        }
        return (bytes: pngData.buffer.asUint8List(), extension: 'png');
      } finally {
        frame.image.dispose();
      }
    } catch (_) {
      // Keep legacy/corrupt image bytes and their original safe extension;
      // dropping the embed would also discard its alternative text/anchor.
      return (bytes: bytes, extension: safeFallback);
    } finally {
      codec?.dispose();
    }
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : '';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['rows'] is! List) return [];
      // Writer-owned tables may be larger than the conservative import limits.
      // Export every stored row and cell; silently truncating at 20×10 loses
      // user content when saving an existing document as ODT.
      return (value['rows'] as List).map<List<String>>((row) {
        if (row is List) {
          return row.map((cell) => cell?.toString() ?? '').toList();
        }
        return <String>[row?.toString() ?? ''];
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : uri.toString();
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty || uri.path.contains(RegExp(r'[\\r\\n]')) ? null : uri.toString();
    }
    return null;
  }

  static String _odtTextWithPageFields(String value) {
    final buffer = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      buffer.write(_xmlEscape(value.substring(cursor, match.start)));
      buffer.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    buffer.write(_xmlEscape(value.substring(cursor)));
    return buffer.toString();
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
)
              .firstMatch(value.trim());
          if (match == null) return null;
          final amount = double.tryParse(match.group(1)!);
          if (amount == null || !amount.isFinite || amount < 0) return null;
          return switch (match.group(2)) {
            'pt' => amount.clamp(0.0, 240.0).toDouble(),
            'px' => (amount * 0.75).clamp(0.0, 240.0).toDouble(),
            'in' => (amount * 72).clamp(0.0, 240.0).toDouble(),
            'cm' => (amount * 72 / 2.54).clamp(0.0, 240.0).toDouble(),
            'mm' => (amount * 72 / 25.4).clamp(0.0, 240.0).toDouble(),
            _ => null,
          };
        }
        final spaceBefore = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-top'));
        final spaceAfter = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-bottom'));
        final rawLineHeight = paragraphProps == null
            ? null
            : _attribute(paragraphProps, 'line-height');
        final parsedLineHeight = rawLineHeight == null
            ? null
            : double.tryParse(rawLineHeight.replaceAll('%', ''));
        final lineHeightFactor = parsedLineHeight == null ||
                !parsedLineHeight.isFinite
            ? null
            : rawLineHeight!.endsWith('%')
                ? parsedLineHeight / 100
                : parsedLineHeight;
        final indent = marginLeft == null
            ? null
            : (marginLeft / 0.1875).round().clamp(0, 8).toInt();
        localStyles[name] = {
          if (props != null) ..._odtTextAttributes(props),
          if (spaceBefore != null && spaceBefore > 0) 'spaceBefore': spaceBefore,
          if (spaceAfter != null && spaceAfter > 0) 'spaceAfter': spaceAfter,
          if (lineHeightFactor != null && lineHeightFactor > 0)
            'lineHeight': lineHeightFactor.clamp(0.75, 3.0),
          if (graphicProps != null) ...{
            '_writerFillColor': _attribute(graphicProps, 'fill-color'),
            '_writerStrokeColor': _attribute(graphicProps, 'stroke-color'),
            '_writerStrokeWidth': _attribute(graphicProps, 'stroke-width'),
          },
          if (indent != null && indent > 0) '_writerParagraphIndent': indent,
        };
        final parentName = _attribute(style, 'parent-style-name');
        if (parentName != null && parentName.isNotEmpty) {
          parentNames[name] = parentName;
        }
      }

      final resolved = <String, Map<String, dynamic>>{};
      final resolving = <String>{};
      Map<String, dynamic> resolve(String name) {
        final cached = resolved[name];
        if (cached != null) return cached;
        final own = localStyles[name];
        if (own == null) return styles[name] ?? const <String, dynamic>{};
        if (!resolving.add(name)) return Map<String, dynamic>.from(own);
        final parentName = parentNames[name];
        final parent = parentName == null
            ? const <String, dynamic>{}
            : localStyles.containsKey(parentName)
                ? resolve(parentName)
                : styles[parentName] ?? const <String, dynamic>{};
        final merged = <String, dynamic>{...parent, ...own};
        resolving.remove(name);
        resolved[name] = merged;
        return merged;
      }

      for (final name in localStyles.keys) {
        styles[name] = Map<String, dynamic>.from(resolve(name));
      }
    }
    if (stylesFile != null) {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      readStyles(doc);
    }
    // LibreOffice and Writer commonly place paragraph styles in
    // content.xml's office:automatic-styles rather than styles.xml.
    readStyles(content);

    await imageDirectory.create(recursive: true);
    final delta = <Map<String, dynamic>>[];
    final imageAltTexts = <String, String>{};
    var imageIndex = 0;
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p' || child.name.local == 'h') {
        if (_attribute(child, 'style-name') == 'OFFYNEXPageBreak') {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
          delta.add({'insert': '\n'});
          continue;
        }
        final block = <String, dynamic>{};
        if (child.name.local == 'h') {
          final level = int.tryParse(_attribute(child, 'outline-level') ?? '1') ?? 1;
          block['header'] = level.clamp(1, 6).toInt();
        }
        final paragraphStyle = <String, dynamic>{
          ...?styles['__writer_default_paragraph__'],
          ...?styles[_attribute(child, 'style-name') ?? ''],
        };
        final paragraphIndent = paragraphStyle['_writerParagraphIndent'];
        if (paragraphIndent is int && paragraphIndent > 0) {
          block['indent'] = paragraphIndent;
        }
        for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
          final value = paragraphStyle[key];
          if (value is num && value.isFinite) block[key] = value;
        }
        await _appendOdtParagraph(child, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
        delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
      } else if (child.name.local == 'list') {
        final listKind = _odtListKind(stylesFile, _attribute(child, 'style-name'));
        for (final item in _elementChildren(child).where((e) => e.name.local == 'list-item')) {
          for (final p in _elementChildren(item).where((e) => e.name.local == 'p' || e.name.local == 'h')) {
            final block = <String, dynamic>{'list': listKind};
            final paragraphStyle = <String, dynamic>{
              ...?styles['__writer_default_paragraph__'],
              ...?styles[_attribute(p, 'style-name') ?? ''],
            };
            final indent = paragraphStyle['_writerParagraphIndent'];
            if (indent is int && indent > 0) block['indent'] = indent;
            for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
              final value = paragraphStyle[key];
              if (value is num && value.isFinite) block[key] = value;
            }
            await _appendOdtParagraph(p, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
            delta.add({'insert': '\n', 'attributes': block});
          }
        }
      } else if (child.name.local == 'table') {
        final tableData = _odtTable(child);
        final rows = tableData['rows'] as List<List<String>>;
        if (rows.isNotEmpty) {
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode({
            ...tableData, 'headerRow': false, 'version': 1,
          })}});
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
      imageAltTexts: imageAltTexts,
    );
  }

  static Future<void> _appendOdtParagraph(
    XmlElement paragraph,
    Map<String, Map<String, dynamic>> styles,
    List<Map<String, dynamic>> delta,
    Archive archive,
    Directory imageDirectory,
    int Function() nextImage,
    Map<String, String> imageAltTexts,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is XmlText) { _addText(delta, node.value, attrs); return; }
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'frame') {
        final description = _attribute(node, 'desc');
        final imageAttrs = <String, dynamic>{...attrs, if (description != null && description.trim().isNotEmpty) '_writerImageAltText': description};
        for (final child in node.children) { await walk(child, imageAttrs); }
        return;
      }
      if (name == 'rect' || name == 'ellipse' || name == 'line') {
        final styleName = _attribute(node, 'style-name');
        final graphicStyle = styleName == null
            ? const <String, dynamic>{}
            : styles[styleName] ?? const <String, dynamic>{};
        double dimension(String? raw, double fallback) {
          if (raw == null) return fallback;
          final number = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
          if (number == null || !number.isFinite) return fallback;
          final factor = raw.endsWith('cm')
              ? 37.7952755906
              : raw.endsWith('mm')
                  ? 3.7795275591
                  : raw.endsWith('in')
                      ? 96.0
                      : raw.endsWith('pt')
                          ? 1.3333333333
                          : 1.0;
          return (number * factor).clamp(1.0, 900.0).toDouble();
        }
        int colorValue(dynamic raw, int fallback) {
          if (raw is! String || !raw.startsWith('#') || raw.length != 7) {
            return fallback;
          }
          final parsed = int.tryParse(raw.substring(1), radix: 16);
          return parsed == null ? fallback : 0xFF000000 | parsed;
        }
        final width = name == 'line'
            ? dimension(_attribute(node, 'x2'), 240)
            : dimension(_attribute(node, 'width'), 240);
        final height = name == 'line'
            ? dimension(_attribute(node, 'y2'), 60) * 2
            : dimension(_attribute(node, 'height'), 120);
        final transform = _attribute(node, 'transform') ?? '';
        var rotation = 0.0;
        final rotateStart = transform.indexOf('rotate(');
        if (rotateStart >= 0) {
          final valueStart = rotateStart + 7;
          final valueEnd = transform.indexOf(')', valueStart);
          if (valueEnd > valueStart) {
            rotation = double.tryParse(
                  transform.substring(valueStart, valueEnd).split(',').first,
                ) ??
                0.0;
          }
        }
        final shapeName = _attribute(node, 'name') ?? '';
        final declaredType = RegExp(
          r'^WriterShape\d+_(rectangle|roundedRectangle|ellipse|line|arrow)$',
        ).firstMatch(shapeName)?.group(1);
        final shape = WriterShapeEmbed.fromData({
          'type': declaredType ??
              (name == 'ellipse'
                  ? 'ellipse'
                  : name == 'line'
                      ? 'line'
                      : 'rectangle'),
          'width': width,
          'height': height,
          'fillColor': colorValue(
            graphicStyle['_writerFillColor'],
            0xFFEAF2FF,
          ),
          'strokeColor': colorValue(
            graphicStyle['_writerStrokeColor'],
            0xFF2457A6,
          ),
          'strokeWidth': (() {
            final raw = graphicStyle['_writerStrokeWidth']?.toString().trim();
            if (raw == null) return 2.0;
            final amount = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
            if (amount == null || !amount.isFinite) return 2.0;
            final factor = raw.endsWith('cm')
                ? 37.7952755906
                : raw.endsWith('mm')
                    ? 3.7795275591
                    : raw.endsWith('in')
                        ? 96.0
                        : raw.endsWith('pt')
                            ? 1.3333333333
                            : 1.0;
            return (amount * factor).clamp(0.0, 20.0).toDouble();
          })(),
          'rotation': rotation * 180 / 3.141592653589793,
          'text': declaredType == 'arrow' && _plainText(node).trim() == '→'
              ? ''
              : _plainText(node).trim(),
        });
        delta.add({'insert': {WriterShapeEmbed.embedType: shape.data}});
        return;
      }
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
        if (href != null && !href.startsWith('/') && !href.contains('..')) {
          final image = archive.findFile(href);
          if (image != null) {
            final data = _fileBytes(image);
            if (data.isNotEmpty && data.length <= maxImageBytes) {
              final ext = _safeImageExtension(href);
              if (ext.isNotEmpty) {
                final normalized = await _normalizeOfficeImage(Uint8List.fromList(data), ext);
                if (normalized.bytes.length <= maxImageBytes) {
                  final path = '${imageDirectory.path}/odt_${DateTime.now().microsecondsSinceEpoch}_${nextImage()}.${normalized.extension}';
                  await File(path).writeAsBytes(normalized.bytes, flush: true);
                  delta.add({'insert': {'image': path}});
                  final description = attrs['_writerImageAltText']?.toString().trim();
                  if (description != null && description.isNotEmpty) imageAltTexts[path] = description;
                }
              }
            }
          }
        }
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
    final size = _attribute(props, 'font-size');
    if (size != null) {
      final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px)$').firstMatch(size.trim());
      if (match != null) {
        final amount = double.tryParse(match.group(1)!);
        if (amount != null && amount >= 5 && amount <= 144) {
          result['size'] = (match.group(2) == 'px' ? amount * 0.75 : amount).toStringAsFixed(2);
        }
      }
    }
    final family = _attribute(props, 'font-family');
    if (family != null) result['font'] = _fontFamilyCategory(family);
    return result;
  }

  static Map<String, dynamic> _odtTable(XmlElement table) {
    final rows = <List<String>>[];
    final merges = <Map<String, int>>[];
    for (final row in _descendants(table, 'table-row')) {
      if (rows.length >= maxImportedTableRows) {
        throw const FormatException('ODT table exceeds the 100-row Writer import limit.');
      }
      final cells = <String>[];
      final rowMerges = <Map<String, int>>[];
      for (final cell in _elementChildren(row).where((e) =>
          e.name.local == 'table-cell' || e.name.local == 'covered-table-cell')) {
        if (cells.length >= maxImportedTableColumns) {
          throw const FormatException('ODT table exceeds the 50-column Writer import limit.');
        }
        final covered = cell.name.local == 'covered-table-cell';
        final value = covered ? '' : _descendants(cell, 'p').map(_plainText).join('\n');
        final repeated = (int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final columnSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-columns-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final rowSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-rows-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableRows - rows.length).toInt();
        for (var repeat = 0; repeat < repeated; repeat++) {
          final column = cells.length;
          cells.add(value);
          // ODF emits explicit covered-table-cell nodes for every covered grid slot.
          // Do not expand columnSpan here or those slots would be counted twice.
          if (!covered && (columnSpan > 1 || rowSpan > 1)) {
            rowMerges.add(<String, int>{
              'row': rows.length, 'column': column,
              'rowSpan': rowSpan, 'columnSpan': columnSpan,
            });
          }
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = (int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1)
          .clamp(1, maxImportedTableRows - rows.length).toInt();
      for (var repeat = 0; repeat < repeatedRows; repeat++) {
        final rowIndex = rows.length;
        rows.add(List<String>.from(cells));
        if (repeat == 0) {
          merges.addAll(rowMerges);
        } else {
          merges.addAll(rowMerges.map((merge) => <String, int>{
            ...merge, 'row': rowIndex + (merge['row']! - (rowIndex - repeat)),
          }));
        }
      }
    }
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    return <String, dynamic>{
      'rows': rows,
      'merges': WriterTableBlockEmbed.normalizedMerges(
        <String, dynamic>{'merges': merges},
        rowCount: rows.length,
        columnCount: columnCount,
      ),
    };
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
    Map<String, String> imageAltTexts = const <String, String>{},
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final graphicStyles = <String>[];
    final paragraphIndentStyles = <String>[];
    final paragraphFormatStyles = <String>[];
    final paragraphStyleNames = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      double? metric(String key) {
        final raw = block[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(block, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }
      final indent = block['indent'];
      final indentLevel = (indent is num
          ? indent.toInt()
          : int.tryParse(indent?.toString() ?? '') ?? 0).clamp(0, 8);
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (indentLevel > 0 && block['list'] != 'bullet' && block['list'] != 'ordered') {
        properties.add('fo:margin-left="${(indentLevel * 0.47625).toStringAsFixed(5)}cm"');
      }
      if (before != null && before > 0) {
        properties.add('fo:margin-top="${(before / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (after != null && after > 0) {
        properties.add('fo:margin-bottom="${(after / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (lineHeight != null) {
        properties.add('fo:line-height="${(lineHeight.clamp(0.75, 3.0) * 100).toStringAsFixed(0)}%"');
      }
      final align = block['align']?.toString();
      if (const {'left', 'right', 'center', 'justify'}.contains(align)) {
        properties.add('fo:text-align="$align"');
      }
      if (properties.isEmpty) return '';
      if (indentLevel > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered' &&
          properties.length == 1) {
        return 'P_Indent_$indentLevel';
      }
      final key = properties.join(' ');
      return paragraphStyleNames.putIfAbsent(key, () {
        final name = 'P_Format${paragraphStyleNames.length + 1}';
        paragraphFormatStyles.add(
          '<style:style style:name="$name" style:family="paragraph">'
          '<style:paragraph-properties $key/></style:style>',
        );
        return name;
      });
    }
    for (var level = 1; level <= 8; level++) {
      final marginCm = (0.47625 * level).toStringAsFixed(5);
      paragraphIndentStyles.add(
        '<style:style style:name="P_Indent_$level" style:family="paragraph">'
        '<style:paragraph-properties fo:margin-left="${marginCm}cm"/>'
        '</style:style>',
      );
    }
    var shapeIndex = 0;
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
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 144) properties.add('fo:font-size="${rawSize.toStringAsFixed(2)}pt"');
      final font = attrs['font']?.toString().trim();
      if (font == 'serif') {
        properties.add('fo:font-family="Noto Serif Bengali"');
      } else if (font == 'sans-serif') {
        properties.add('fo:font-family="Noto Sans Bengali"');
      } else if (font != null) {
        final safeFont = font.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
        if (safeFont.isNotEmpty) properties.add('fo:font-family="${_xmlEscape(safeFont)}"');
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    String? openListKind;
    void closeList() {
      if (openListKind == null) return;
      content.write('</text:list>');
      openListKind = null;
    }

    void flushParagraph([Map<String, dynamic> block = const {}]) {
      final value = paragraph.toString();
      paragraph.clear();
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 6 ? 'text:h' : 'text:p';
      final level = heading is int ? ' text:outline-level="$heading"' : '';
      final styleName = paragraphStyleName(block);
      final paragraphStyle = styleName.isEmpty
          ? ''
          : ' text:style-name="$styleName"';
      final listKind = block['list'];
      final element = '<$tag$level$paragraphStyle>$value</$tag>';
      if (listKind == 'bullet' || listKind == 'ordered') {
        if (openListKind != listKind) {
          closeList();
          openListKind = listKind as String;
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
        }
        content.write('<text:list-item>$element</text:list-item>');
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
        flushParagraph();
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) {
          throw const FormatException('Image exceeds 15 MB.');
        }
        final sourceExtension = _safeImageExtension(source.path);
        if (sourceExtension.isEmpty) {
          throw FormatException('Unsupported ODT image format: ${source.path}');
        }
        final normalized = await _normalizeOfficeImage(data, sourceExtension);
        if (normalized.bytes.length > maxImageBytes) {
          throw const FormatException('Converted image exceeds 15 MB.');
        }
        final ext = normalized.extension;
        final name = 'Pictures/image_${++imageIndex}.$ext';
        imageFiles.add(ArchiveFile(name, normalized.bytes.length, normalized.bytes));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(ext)}"/>');
        final altText = imageAltTexts[source.path]?.trim() ?? '';
        content.write('<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char"${altText.isEmpty ? '' : ' draw:desc="${_xmlEscape(altText)}"'}><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>');
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph();
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph();
        final rawTable = insert['offynexbd-writer-table'] as String;
        final rows = _decodeTable(rawTable);
        Map<String, dynamic> tableData;
        try {
          final decoded = jsonDecode(rawTable);
          tableData = decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{};
        } catch (_) {
          tableData = <String, dynamic>{};
        }
        if (rows.isNotEmpty) {
          final columns = rows.fold<int>(1,
            (max, row) => row.length > max ? row.length : max);
          for (final row in rows) {
            while (row.length < columns) { row.add(''); }
          }
          final merges = WriterTableBlockEmbed.normalizedMerges(
            tableData, rowCount: rows.length, columnCount: columns);
          final anchors = <String, Map<String, int>>{
            for (final merge in merges) '${merge['row']}:${merge['column']}': merge,
          };
          final covered = <String>{};
          for (final merge in merges) {
            for (var r = merge['row']!; r < merge['row']! + merge['rowSpan']!; r++) {
              for (var c = merge['column']!; c < merge['column']! + merge['columnSpan']!; c++) {
                if (r != merge['row'] || c != merge['column']) covered.add('$r:$c');
              }
            }
          }
          content.write('<table:table table:name="WriterTable${imageIndex++}">');
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            content.write('<table:table-row>');
            for (var columnIndex = 0; columnIndex < columns; columnIndex++) {
              final key = '$rowIndex:$columnIndex';
              if (covered.contains(key)) {
                content.write('<table:covered-table-cell/>');
                continue;
              }
              final merge = anchors[key];
              final spans = merge == null ? '' :
                ' table:number-columns-spanned="${merge['columnSpan']}" table:number-rows-spanned="${merge['rowSpan']}"';
              content.write('<table:table-cell$spans office:value-type="string"><text:p>${_xmlEscape(rows[rowIndex][columnIndex])}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
          }
          content.write('</table:table>');
        }
      } else if (insert is Map && insert.containsKey(WriterShapeEmbed.embedType)) {
        flushParagraph();
        closeList();
        final shape = WriterShapeEmbed.decode(
          insert[WriterShapeEmbed.embedType]?.toString() ?? '{}',
        );
        final index = ++shapeIndex;
        final styleName = 'G_WriterShape$index';
        final fill = (shape['fillColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final stroke = (shape['strokeColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final strokeWidth = (shape['strokeWidth'] as num).toDouble() * 0.0264583333;
        graphicStyles.add(
          '<style:style style:name="$styleName" style:family="graphic">'
          '<style:graphic-properties draw:fill="solid" draw:fill-color="#$fill" '
          'draw:stroke="solid" svg:stroke-color="#$stroke" '
          'svg:stroke-width="${strokeWidth.toStringAsFixed(3)}cm"/>'
          '</style:style>',
        );
        final width = ((shape['width'] as num).toDouble() * 0.0264583333)
            .clamp(0.5, 23.0).toStringAsFixed(3);
        final height = ((shape['height'] as num).toDouble() * 0.0264583333)
            .clamp(0.3, 15.0).toStringAsFixed(3);
        final rotation = (shape['rotation'] as num).toDouble() *
            3.141592653589793 / 180;
        final transform = rotation.abs() < 0.000001
            ? ''
            : ' draw:transform="rotate(${rotation.toStringAsFixed(5)})"';
        final shapeName = switch (shape['type']) {
          'ellipse' => 'ellipse',
          'line' || 'arrow' => 'line',
          _ => 'rect',
        };
        final text = _xmlEscape(shape['text'] as String);
        final paragraphText = text.isEmpty
            ? (shape['type'] == 'arrow' ? '→' : '')
            : text;
        final textParagraph = paragraphText.isEmpty
            ? ''
            : '<text:p>$paragraphText</text:p>';
        if (shapeName == 'line') {
          final centerY = (double.parse(height) / 2).toStringAsFixed(3);
          content.write(
            '<text:p><draw:line draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:x1="0cm" svg:y1="${centerY}cm" '
            'svg:x2="${width}cm" svg:y2="${centerY}cm"$transform/>'
            '</text:p>',
          );
        } else {
          content.write(
            '<text:p><draw:$shapeName draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:width="${width}cm" '
            'svg:height="${height}cm"$transform>$textParagraph</draw:$shapeName></text:p>',
          );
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
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2">
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles>${paragraphIndentStyles.join('\n')}${paragraphFormatStyles.join('\n')}${graphicStyles.join('\n')}<style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header><text:p>${_odtTextWithPageFields(headerText)}</text:p></style:header><style:footer><text:p>${_odtTextWithPageFields(footerText)}</text:p></style:footer></style:master-page></office:master-styles>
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

  static String _docxFieldAwareText(XmlElement paragraph) {
    final buffer = StringBuffer();
    final fields = <Map<String, dynamic>>[];

    void writeVisibleText(String value) {
      if (fields.isNotEmpty && fields.last['separated'] == true) {
        final result = fields.last['result'] as StringBuffer;
        result.write(value);
      } else {
        buffer.write(value);
      }
    }

    void finishField() {
      if (fields.isEmpty) return;
      final field = fields.removeLast();
      final instruction = (field['instruction'] as StringBuffer)
          .toString()
          .toUpperCase();
      if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
        writeVisibleText('{page}');
      } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
        writeVisibleText('{pages}');
      } else {
        writeVisibleText((field['result'] as StringBuffer).toString());
      }
    }

    void visit(XmlNode node) {
      if (node is XmlText) {
        // Word XML is commonly pretty-printed. Text between XML elements is
        // indentation, not document content; visible run text lives in w:t.
        final parent = node.parent;
        if (parent is XmlElement &&
            (parent.name.local == 't' || parent.name.local == 'delText')) {
          writeVisibleText(node.value);
        }
        return;
      }
      if (node is! XmlElement) return;

      if (node.name.local == 'fldSimple') {
        final instruction = (_attribute(node, 'instr') ?? '').toUpperCase();
        if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
          writeVisibleText('{page}');
        } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
          writeVisibleText('{pages}');
        } else {
          for (final child in node.children) {
            visit(child);
          }
        }
        return;
      }

      if (node.name.local == 'fldChar') {
        switch (_attribute(node, 'fldCharType')) {
          case 'begin':
            fields.add({
              'instruction': StringBuffer(),
              'result': StringBuffer(),
              'separated': false,
            });
            break;
          case 'separate':
            if (fields.isNotEmpty) fields.last['separated'] = true;
            break;
          case 'end':
            finishField();
            break;
        }
        return;
      }

      if (node.name.local == 'instrText') {
        if (fields.isNotEmpty && fields.last['separated'] != true) {
          (fields.last['instruction'] as StringBuffer).write(_plainText(node));
        }
        return;
      }

      for (final child in node.children) {
        visit(child);
      }
    }

    visit(paragraph);
    while (fields.isNotEmpty) {
      finishField();
    }
    return buffer.toString();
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

  static Future<({Uint8List bytes, String extension})> _normalizeOfficeImage(
    Uint8List bytes, [
    String fallbackExtension = 'png',
  ]) async {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return (bytes: bytes, extension: 'png');
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    if (isJpeg) return (bytes: bytes, extension: 'jpg');
    final safeFallback = switch (fallbackExtension.toLowerCase()) {
      'jpg' || 'jpeg' => 'jpg',
      'png' || 'gif' || 'webp' || 'bmp' => fallbackExtension.toLowerCase(),
      _ => 'png',
    };
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      try {
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          return (bytes: bytes, extension: safeFallback);
        }
        return (bytes: pngData.buffer.asUint8List(), extension: 'png');
      } finally {
        frame.image.dispose();
      }
    } catch (_) {
      // Keep legacy/corrupt image bytes and their original safe extension;
      // dropping the embed would also discard its alternative text/anchor.
      return (bytes: bytes, extension: safeFallback);
    } finally {
      codec?.dispose();
    }
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : '';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['rows'] is! List) return [];
      // Writer-owned tables may be larger than the conservative import limits.
      // Export every stored row and cell; silently truncating at 20×10 loses
      // user content when saving an existing document as ODT.
      return (value['rows'] as List).map<List<String>>((row) {
        if (row is List) {
          return row.map((cell) => cell?.toString() ?? '').toList();
        }
        return <String>[row?.toString() ?? ''];
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : uri.toString();
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty || uri.path.contains(RegExp(r'[\\r\\n]')) ? null : uri.toString();
    }
    return null;
  }

  static String _odtTextWithPageFields(String value) {
    final buffer = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      buffer.write(_xmlEscape(value.substring(cursor, match.start)));
      buffer.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    buffer.write(_xmlEscape(value.substring(cursor)));
    return buffer.toString();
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
)
              .firstMatch(value.trim());
          if (match == null) return null;
          final amount = double.tryParse(match.group(1)!);
          if (amount == null || !amount.isFinite || amount < 0) return null;
          return switch (match.group(2)) {
            'pt' => amount.clamp(0.0, 240.0).toDouble(),
            'px' => (amount * 0.75).clamp(0.0, 240.0).toDouble(),
            'in' => (amount * 72).clamp(0.0, 240.0).toDouble(),
            'cm' => (amount * 72 / 2.54).clamp(0.0, 240.0).toDouble(),
            'mm' => (amount * 72 / 25.4).clamp(0.0, 240.0).toDouble(),
            _ => null,
          };
        }
        final spaceBefore = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-top'));
        final spaceAfter = paragraphProps == null
            ? null
            : odtPoints(_attribute(paragraphProps, 'margin-bottom'));
        final rawLineHeight = paragraphProps == null
            ? null
            : _attribute(paragraphProps, 'line-height');
        final parsedLineHeight = rawLineHeight == null
            ? null
            : double.tryParse(rawLineHeight.replaceAll('%', ''));
        final lineHeightFactor = parsedLineHeight == null ||
                !parsedLineHeight.isFinite
            ? null
            : rawLineHeight!.endsWith('%')
                ? parsedLineHeight / 100
                : parsedLineHeight;
        final indent = marginLeft == null
            ? null
            : (marginLeft / 0.1875).round().clamp(0, 8).toInt();
        localStyles[name] = {
          if (props != null) ..._odtTextAttributes(props),
          if (spaceBefore != null && spaceBefore > 0) 'spaceBefore': spaceBefore,
          if (spaceAfter != null && spaceAfter > 0) 'spaceAfter': spaceAfter,
          if (lineHeightFactor != null && lineHeightFactor > 0)
            'lineHeight': lineHeightFactor.clamp(0.75, 3.0),
          if (graphicProps != null) ...{
            '_writerFillColor': _attribute(graphicProps, 'fill-color'),
            '_writerStrokeColor': _attribute(graphicProps, 'stroke-color'),
            '_writerStrokeWidth': _attribute(graphicProps, 'stroke-width'),
          },
          if (indent != null && indent > 0) '_writerParagraphIndent': indent,
        };
        final parentName = _attribute(style, 'parent-style-name');
        if (parentName != null && parentName.isNotEmpty) {
          parentNames[name] = parentName;
        }
      }

      final resolved = <String, Map<String, dynamic>>{};
      final resolving = <String>{};
      Map<String, dynamic> resolve(String name) {
        final cached = resolved[name];
        if (cached != null) return cached;
        final own = localStyles[name];
        if (own == null) return styles[name] ?? const <String, dynamic>{};
        if (!resolving.add(name)) return Map<String, dynamic>.from(own);
        final parentName = parentNames[name];
        final parent = parentName == null
            ? const <String, dynamic>{}
            : localStyles.containsKey(parentName)
                ? resolve(parentName)
                : styles[parentName] ?? const <String, dynamic>{};
        final merged = <String, dynamic>{...parent, ...own};
        resolving.remove(name);
        resolved[name] = merged;
        return merged;
      }

      for (final name in localStyles.keys) {
        styles[name] = Map<String, dynamic>.from(resolve(name));
      }
    }
    if (stylesFile != null) {
      final doc = XmlDocument.parse(utf8.decode(_fileBytes(stylesFile)));
      readStyles(doc);
    }
    // LibreOffice and Writer commonly place paragraph styles in
    // content.xml's office:automatic-styles rather than styles.xml.
    readStyles(content);

    await imageDirectory.create(recursive: true);
    final delta = <Map<String, dynamic>>[];
    final imageAltTexts = <String, String>{};
    var imageIndex = 0;
    for (final child in _elementChildren(body)) {
      if (child.name.local == 'p' || child.name.local == 'h') {
        if (_attribute(child, 'style-name') == 'OFFYNEXPageBreak') {
          delta.add({'insert': {WriterPageBreakEmbed.embedType: 'page'}});
          delta.add({'insert': '\n'});
          continue;
        }
        final block = <String, dynamic>{};
        if (child.name.local == 'h') {
          final level = int.tryParse(_attribute(child, 'outline-level') ?? '1') ?? 1;
          block['header'] = level.clamp(1, 6).toInt();
        }
        final paragraphStyle = styles[_attribute(child, 'style-name') ?? ''];
        final paragraphIndent = paragraphStyle?['_writerParagraphIndent'];
        if (paragraphIndent is int && paragraphIndent > 0) {
          block['indent'] = paragraphIndent;
        }
        if (paragraphStyle != null) {
          for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
            final value = paragraphStyle[key];
            if (value is num && value.isFinite) block[key] = value;
          }
        }
        await _appendOdtParagraph(child, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
        delta.add({'insert': '\n', if (block.isNotEmpty) 'attributes': block});
      } else if (child.name.local == 'list') {
        final listKind = _odtListKind(stylesFile, _attribute(child, 'style-name'));
        for (final item in _elementChildren(child).where((e) => e.name.local == 'list-item')) {
          for (final p in _elementChildren(item).where((e) => e.name.local == 'p' || e.name.local == 'h')) {
            final block = <String, dynamic>{'list': listKind};
            final paragraphStyle = styles[_attribute(p, 'style-name') ?? ''];
            final indent = paragraphStyle?['_writerParagraphIndent'];
            if (indent is int && indent > 0) block['indent'] = indent;
            if (paragraphStyle != null) {
              for (final key in ['spaceBefore', 'spaceAfter', 'lineHeight']) {
                final value = paragraphStyle[key];
                if (value is num && value.isFinite) block[key] = value;
              }
            }
            await _appendOdtParagraph(p, styles, delta, archive, imageDirectory, () => imageIndex++, imageAltTexts);
            delta.add({'insert': '\n', 'attributes': block});
          }
        }
      } else if (child.name.local == 'table') {
        final tableData = _odtTable(child);
        final rows = tableData['rows'] as List<List<String>>;
        if (rows.isNotEmpty) {
          delta.add({'insert': {'offynexbd-writer-table': jsonEncode({
            ...tableData, 'headerRow': false, 'version': 1,
          })}});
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
      imageAltTexts: imageAltTexts,
    );
  }

  static Future<void> _appendOdtParagraph(
    XmlElement paragraph,
    Map<String, Map<String, dynamic>> styles,
    List<Map<String, dynamic>> delta,
    Archive archive,
    Directory imageDirectory,
    int Function() nextImage,
    Map<String, String> imageAltTexts,
  ) async {
    Future<void> walk(XmlNode node, Map<String, dynamic> attrs) async {
      if (node is XmlText) { _addText(delta, node.value, attrs); return; }
      if (node is! XmlElement) return;
      final name = node.name.local;
      if (name == 'frame') {
        final description = _attribute(node, 'desc');
        final imageAttrs = <String, dynamic>{...attrs, if (description != null && description.trim().isNotEmpty) '_writerImageAltText': description};
        for (final child in node.children) { await walk(child, imageAttrs); }
        return;
      }
      if (name == 'rect' || name == 'ellipse' || name == 'line') {
        final styleName = _attribute(node, 'style-name');
        final graphicStyle = styleName == null
            ? const <String, dynamic>{}
            : styles[styleName] ?? const <String, dynamic>{};
        double dimension(String? raw, double fallback) {
          if (raw == null) return fallback;
          final number = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
          if (number == null || !number.isFinite) return fallback;
          final factor = raw.endsWith('cm')
              ? 37.7952755906
              : raw.endsWith('mm')
                  ? 3.7795275591
                  : raw.endsWith('in')
                      ? 96.0
                      : raw.endsWith('pt')
                          ? 1.3333333333
                          : 1.0;
          return (number * factor).clamp(1.0, 900.0).toDouble();
        }
        int colorValue(dynamic raw, int fallback) {
          if (raw is! String || !raw.startsWith('#') || raw.length != 7) {
            return fallback;
          }
          final parsed = int.tryParse(raw.substring(1), radix: 16);
          return parsed == null ? fallback : 0xFF000000 | parsed;
        }
        final width = name == 'line'
            ? dimension(_attribute(node, 'x2'), 240)
            : dimension(_attribute(node, 'width'), 240);
        final height = name == 'line'
            ? dimension(_attribute(node, 'y2'), 60) * 2
            : dimension(_attribute(node, 'height'), 120);
        final transform = _attribute(node, 'transform') ?? '';
        var rotation = 0.0;
        final rotateStart = transform.indexOf('rotate(');
        if (rotateStart >= 0) {
          final valueStart = rotateStart + 7;
          final valueEnd = transform.indexOf(')', valueStart);
          if (valueEnd > valueStart) {
            rotation = double.tryParse(
                  transform.substring(valueStart, valueEnd).split(',').first,
                ) ??
                0.0;
          }
        }
        final shapeName = _attribute(node, 'name') ?? '';
        final declaredType = RegExp(
          r'^WriterShape\d+_(rectangle|roundedRectangle|ellipse|line|arrow)$',
        ).firstMatch(shapeName)?.group(1);
        final shape = WriterShapeEmbed.fromData({
          'type': declaredType ??
              (name == 'ellipse'
                  ? 'ellipse'
                  : name == 'line'
                      ? 'line'
                      : 'rectangle'),
          'width': width,
          'height': height,
          'fillColor': colorValue(
            graphicStyle['_writerFillColor'],
            0xFFEAF2FF,
          ),
          'strokeColor': colorValue(
            graphicStyle['_writerStrokeColor'],
            0xFF2457A6,
          ),
          'strokeWidth': (() {
            final raw = graphicStyle['_writerStrokeWidth']?.toString().trim();
            if (raw == null) return 2.0;
            final amount = double.tryParse(raw.replaceAll(RegExp('[^0-9.]'), ''));
            if (amount == null || !amount.isFinite) return 2.0;
            final factor = raw.endsWith('cm')
                ? 37.7952755906
                : raw.endsWith('mm')
                    ? 3.7795275591
                    : raw.endsWith('in')
                        ? 96.0
                        : raw.endsWith('pt')
                            ? 1.3333333333
                            : 1.0;
            return (amount * factor).clamp(0.0, 20.0).toDouble();
          })(),
          'rotation': rotation * 180 / 3.141592653589793,
          'text': declaredType == 'arrow' && _plainText(node).trim() == '→'
              ? ''
              : _plainText(node).trim(),
        });
        delta.add({'insert': {WriterShapeEmbed.embedType: shape.data}});
        return;
      }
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
        if (href != null && !href.startsWith('/') && !href.contains('..')) {
          final image = archive.findFile(href);
          if (image != null) {
            final data = _fileBytes(image);
            if (data.isNotEmpty && data.length <= maxImageBytes) {
              final ext = _safeImageExtension(href);
              if (ext.isNotEmpty) {
                final normalized = await _normalizeOfficeImage(Uint8List.fromList(data), ext);
                if (normalized.bytes.length <= maxImageBytes) {
                  final path = '${imageDirectory.path}/odt_${DateTime.now().microsecondsSinceEpoch}_${nextImage()}.${normalized.extension}';
                  await File(path).writeAsBytes(normalized.bytes, flush: true);
                  delta.add({'insert': {'image': path}});
                  final description = attrs['_writerImageAltText']?.toString().trim();
                  if (description != null && description.isNotEmpty) imageAltTexts[path] = description;
                }
              }
            }
          }
        }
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
    final size = _attribute(props, 'font-size');
    if (size != null) {
      final match = RegExp(r'^([0-9]+(?:\.[0-9]+)?)(pt|px)$').firstMatch(size.trim());
      if (match != null) {
        final amount = double.tryParse(match.group(1)!);
        if (amount != null && amount >= 5 && amount <= 144) {
          result['size'] = (match.group(2) == 'px' ? amount * 0.75 : amount).toStringAsFixed(2);
        }
      }
    }
    final family = _attribute(props, 'font-family');
    if (family != null) result['font'] = _fontFamilyCategory(family);
    return result;
  }

  static Map<String, dynamic> _odtTable(XmlElement table) {
    final rows = <List<String>>[];
    final merges = <Map<String, int>>[];
    for (final row in _descendants(table, 'table-row')) {
      if (rows.length >= maxImportedTableRows) {
        throw const FormatException('ODT table exceeds the 100-row Writer import limit.');
      }
      final cells = <String>[];
      final rowMerges = <Map<String, int>>[];
      for (final cell in _elementChildren(row).where((e) =>
          e.name.local == 'table-cell' || e.name.local == 'covered-table-cell')) {
        if (cells.length >= maxImportedTableColumns) {
          throw const FormatException('ODT table exceeds the 50-column Writer import limit.');
        }
        final covered = cell.name.local == 'covered-table-cell';
        final value = covered ? '' : _descendants(cell, 'p').map(_plainText).join('\n');
        final repeated = (int.tryParse(_attribute(cell, 'number-columns-repeated') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final columnSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-columns-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableColumns - cells.length).toInt();
        final rowSpan = covered ? 1 :
          (int.tryParse(_attribute(cell, 'number-rows-spanned') ?? '1') ?? 1)
            .clamp(1, maxImportedTableRows - rows.length).toInt();
        for (var repeat = 0; repeat < repeated; repeat++) {
          final column = cells.length;
          cells.add(value);
          // ODF emits explicit covered-table-cell nodes for every covered grid slot.
          // Do not expand columnSpan here or those slots would be counted twice.
          if (!covered && (columnSpan > 1 || rowSpan > 1)) {
            rowMerges.add(<String, int>{
              'row': rows.length, 'column': column,
              'rowSpan': rowSpan, 'columnSpan': columnSpan,
            });
          }
        }
      }
      if (cells.isEmpty) continue;
      final repeatedRows = (int.tryParse(_attribute(row, 'number-rows-repeated') ?? '1') ?? 1)
          .clamp(1, maxImportedTableRows - rows.length).toInt();
      for (var repeat = 0; repeat < repeatedRows; repeat++) {
        final rowIndex = rows.length;
        rows.add(List<String>.from(cells));
        if (repeat == 0) {
          merges.addAll(rowMerges);
        } else {
          merges.addAll(rowMerges.map((merge) => <String, int>{
            ...merge, 'row': rowIndex + (merge['row']! - (rowIndex - repeat)),
          }));
        }
      }
    }
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    return <String, dynamic>{
      'rows': rows,
      'merges': WriterTableBlockEmbed.normalizedMerges(
        <String, dynamic>{'merges': merges},
        rowCount: rows.length,
        columnCount: columnCount,
      ),
    };
  }

  static Future<Uint8List> exportOdt({
    required String title,
    required List<Map<String, dynamic>> delta,
    required Directory imageDirectory,
    required Map<String, dynamic> pageLayout,
    String headerText = '',
    String footerText = '',
    Map<String, String> imageAltTexts = const <String, String>{},
  }) async {
    final archive = Archive();
    final imageFiles = <ArchiveFile>[];
    final manifestImages = <String>[];
    final content = StringBuffer(
      '<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2"><office:body><office:text>',
    );
    final paragraph = StringBuffer();
    final inlineTextStyles = <String, String>{};
    final graphicStyles = <String>[];
    final paragraphIndentStyles = <String>[];
    final paragraphFormatStyles = <String>[];
    final paragraphStyleNames = <String, String>{};
    String paragraphStyleName(Map<String, dynamic> block) {
      final properties = <String>[];
      double? metric(String key) {
        final raw = block[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(block, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }
      final indent = block['indent'];
      final indentLevel = (indent is num
          ? indent.toInt()
          : int.tryParse(indent?.toString() ?? '') ?? 0).clamp(0, 8);
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (indentLevel > 0 && block['list'] != 'bullet' && block['list'] != 'ordered') {
        properties.add('fo:margin-left="${(indentLevel * 0.47625).toStringAsFixed(5)}cm"');
      }
      if (before != null && before > 0) {
        properties.add('fo:margin-top="${(before / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (after != null && after > 0) {
        properties.add('fo:margin-bottom="${(after / 72 * 2.54).toStringAsFixed(4)}cm"');
      }
      if (lineHeight != null) {
        properties.add('fo:line-height="${(lineHeight.clamp(0.75, 3.0) * 100).toStringAsFixed(0)}%"');
      }
      final align = block['align']?.toString();
      if (const {'left', 'right', 'center', 'justify'}.contains(align)) {
        properties.add('fo:text-align="$align"');
      }
      if (properties.isEmpty) return '';
      if (indentLevel > 0 &&
          block['list'] != 'bullet' &&
          block['list'] != 'ordered' &&
          properties.length == 1) {
        return 'P_Indent_$indentLevel';
      }
      final key = properties.join(' ');
      return paragraphStyleNames.putIfAbsent(key, () {
        final name = 'P_Format${paragraphStyleNames.length + 1}';
        paragraphFormatStyles.add(
          '<style:style style:name="$name" style:family="paragraph">'
          '<style:paragraph-properties $key/></style:style>',
        );
        return name;
      });
    }
    for (var level = 1; level <= 8; level++) {
      final marginCm = (0.47625 * level).toStringAsFixed(5);
      paragraphIndentStyles.add(
        '<style:style style:name="P_Indent_$level" style:family="paragraph">'
        '<style:paragraph-properties fo:margin-left="${marginCm}cm"/>'
        '</style:style>',
      );
    }
    var shapeIndex = 0;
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
      if (rawSize != null && rawSize.isFinite && rawSize >= 5 && rawSize <= 144) properties.add('fo:font-size="${rawSize.toStringAsFixed(2)}pt"');
      final font = attrs['font']?.toString().trim();
      if (font == 'serif') {
        properties.add('fo:font-family="Noto Serif Bengali"');
      } else if (font == 'sans-serif') {
        properties.add('fo:font-family="Noto Sans Bengali"');
      } else if (font != null) {
        final safeFont = font.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
        if (safeFont.isNotEmpty) properties.add('fo:font-family="${_xmlEscape(safeFont)}"');
      }
      if (properties.isEmpty) return '';
      final key = properties.join(' ');
      return inlineTextStyles.putIfAbsent(key, () => 'T_Inline${inlineTextStyles.length + 1}');
    }
    var imageIndex = 0;
    String? openListKind;
    void closeList() {
      if (openListKind == null) return;
      content.write('</text:list>');
      openListKind = null;
    }

    void flushParagraph([Map<String, dynamic> block = const {}]) {
      final value = paragraph.toString();
      paragraph.clear();
      final heading = block['header'];
      final tag = heading is int && heading >= 1 && heading <= 6 ? 'text:h' : 'text:p';
      final level = heading is int ? ' text:outline-level="$heading"' : '';
      final styleName = paragraphStyleName(block);
      final paragraphStyle = styleName.isEmpty
          ? ''
          : ' text:style-name="$styleName"';
      final listKind = block['list'];
      final element = '<$tag$level$paragraphStyle>$value</$tag>';
      if (listKind == 'bullet' || listKind == 'ordered') {
        if (openListKind != listKind) {
          closeList();
          openListKind = listKind as String;
          final styleName = listKind == 'ordered' ? 'L_Numbered' : 'L_Bullet';
          content.write('<text:list text:style-name="$styleName">');
        }
        content.write('<text:list-item>$element</text:list-item>');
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
        flushParagraph();
        final source = File(insert['image'] as String);
        if (!await source.exists()) throw StateError('Writer image is missing: ${source.path}');
        final data = await source.readAsBytes();
        if (data.isEmpty || data.length > maxImageBytes) {
          throw const FormatException('Image exceeds 15 MB.');
        }
        final sourceExtension = _safeImageExtension(source.path);
        if (sourceExtension.isEmpty) {
          throw FormatException('Unsupported ODT image format: ${source.path}');
        }
        final normalized = await _normalizeOfficeImage(data, sourceExtension);
        if (normalized.bytes.length > maxImageBytes) {
          throw const FormatException('Converted image exceeds 15 MB.');
        }
        final ext = normalized.extension;
        final name = 'Pictures/image_${++imageIndex}.$ext';
        imageFiles.add(ArchiveFile(name, normalized.bytes.length, normalized.bytes));
        manifestImages.add('<manifest:file-entry manifest:full-path="$name" manifest:media-type="${_imageMime(ext)}"/>');
        final altText = imageAltTexts[source.path]?.trim() ?? '';
        content.write('<text:p><draw:frame draw:name="Image$imageIndex" text:anchor-type="as-char"${altText.isEmpty ? '' : ' draw:desc="${_xmlEscape(altText)}"'}><draw:image xlink:href="$name" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame></text:p>');
      } else if (insert is Map && insert.containsKey(WriterPageBreakEmbed.embedType)) {
        flushParagraph();
        closeList();
        content.write('<text:p text:style-name="OFFYNEXPageBreak"/>');
      } else if (insert is Map && insert['offynexbd-writer-table'] is String) {
        flushParagraph();
        final rawTable = insert['offynexbd-writer-table'] as String;
        final rows = _decodeTable(rawTable);
        Map<String, dynamic> tableData;
        try {
          final decoded = jsonDecode(rawTable);
          tableData = decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{};
        } catch (_) {
          tableData = <String, dynamic>{};
        }
        if (rows.isNotEmpty) {
          final columns = rows.fold<int>(1,
            (max, row) => row.length > max ? row.length : max);
          for (final row in rows) {
            while (row.length < columns) { row.add(''); }
          }
          final merges = WriterTableBlockEmbed.normalizedMerges(
            tableData, rowCount: rows.length, columnCount: columns);
          final anchors = <String, Map<String, int>>{
            for (final merge in merges) '${merge['row']}:${merge['column']}': merge,
          };
          final covered = <String>{};
          for (final merge in merges) {
            for (var r = merge['row']!; r < merge['row']! + merge['rowSpan']!; r++) {
              for (var c = merge['column']!; c < merge['column']! + merge['columnSpan']!; c++) {
                if (r != merge['row'] || c != merge['column']) covered.add('$r:$c');
              }
            }
          }
          content.write('<table:table table:name="WriterTable${imageIndex++}">');
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            content.write('<table:table-row>');
            for (var columnIndex = 0; columnIndex < columns; columnIndex++) {
              final key = '$rowIndex:$columnIndex';
              if (covered.contains(key)) {
                content.write('<table:covered-table-cell/>');
                continue;
              }
              final merge = anchors[key];
              final spans = merge == null ? '' :
                ' table:number-columns-spanned="${merge['columnSpan']}" table:number-rows-spanned="${merge['rowSpan']}"';
              content.write('<table:table-cell$spans office:value-type="string"><text:p>${_xmlEscape(rows[rowIndex][columnIndex])}</text:p></table:table-cell>');
            }
            content.write('</table:table-row>');
          }
          content.write('</table:table>');
        }
      } else if (insert is Map && insert.containsKey(WriterShapeEmbed.embedType)) {
        flushParagraph();
        closeList();
        final shape = WriterShapeEmbed.decode(
          insert[WriterShapeEmbed.embedType]?.toString() ?? '{}',
        );
        final index = ++shapeIndex;
        final styleName = 'G_WriterShape$index';
        final fill = (shape['fillColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final stroke = (shape['strokeColor'] as int).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();
        final strokeWidth = (shape['strokeWidth'] as num).toDouble() * 0.0264583333;
        graphicStyles.add(
          '<style:style style:name="$styleName" style:family="graphic">'
          '<style:graphic-properties draw:fill="solid" draw:fill-color="#$fill" '
          'draw:stroke="solid" svg:stroke-color="#$stroke" '
          'svg:stroke-width="${strokeWidth.toStringAsFixed(3)}cm"/>'
          '</style:style>',
        );
        final width = ((shape['width'] as num).toDouble() * 0.0264583333)
            .clamp(0.5, 23.0).toStringAsFixed(3);
        final height = ((shape['height'] as num).toDouble() * 0.0264583333)
            .clamp(0.3, 15.0).toStringAsFixed(3);
        final rotation = (shape['rotation'] as num).toDouble() *
            3.141592653589793 / 180;
        final transform = rotation.abs() < 0.000001
            ? ''
            : ' draw:transform="rotate(${rotation.toStringAsFixed(5)})"';
        final shapeName = switch (shape['type']) {
          'ellipse' => 'ellipse',
          'line' || 'arrow' => 'line',
          _ => 'rect',
        };
        final text = _xmlEscape(shape['text'] as String);
        final paragraphText = text.isEmpty
            ? (shape['type'] == 'arrow' ? '→' : '')
            : text;
        final textParagraph = paragraphText.isEmpty
            ? ''
            : '<text:p>$paragraphText</text:p>';
        if (shapeName == 'line') {
          final centerY = (double.parse(height) / 2).toStringAsFixed(3);
          content.write(
            '<text:p><draw:line draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:x1="0cm" svg:y1="${centerY}cm" '
            'svg:x2="${width}cm" svg:y2="${centerY}cm"$transform/>'
            '</text:p>',
          );
        } else {
          content.write(
            '<text:p><draw:$shapeName draw:name="WriterShape${index}_${shape['type']}" '
            'draw:style-name="$styleName" svg:width="${width}cm" '
            'svg:height="${height}cm"$transform>$textParagraph</draw:$shapeName></text:p>',
          );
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
    final styles = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" office:version="1.2">
<office:styles>
<text:list-style style:name="L_Bullet"><text:list-level-style-bullet text:level="1" text:bullet-char="•"/></text:list-style>
<text:list-style style:name="L_Numbered"><text:list-level-style-number text:level="1" style:num-format="1"/></text:list-style>
<style:style style:name="T_Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="T_Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
<style:style style:name="T_Underline" style:family="text"><style:text-properties style:text-underline-style="solid"/></style:style>
${inlineTextStyles.entries.map((entry) => '<style:style style:name="${entry.value}" style:family="text"><style:text-properties ${entry.key}/></style:style>').join('\n')}
</office:styles>
<office:automatic-styles>${paragraphIndentStyles.join('\n')}${paragraphFormatStyles.join('\n')}${graphicStyles.join('\n')}<style:style style:name="OFFYNEXPageBreak" style:family="paragraph"><style:paragraph-properties fo:break-before="page"/></style:style><style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="${page[0].toStringAsFixed(2)}cm" fo:page-height="${page[1].toStringAsFixed(2)}cm" style:print-orientation="${pageLayout['orientation'] == 'Landscape' ? 'landscape' : 'portrait'}" fo:margin-top="${margin('top')}" fo:margin-bottom="${margin('bottom')}" fo:margin-left="${margin('left')}" fo:margin-right="${margin('right')}"/></style:page-layout></office:automatic-styles>
<office:master-styles><style:master-page style:name="Default" style:page-layout-name="pm1"><style:header><text:p>${_odtTextWithPageFields(headerText)}</text:p></style:header><style:footer><text:p>${_odtTextWithPageFields(footerText)}</text:p></style:footer></style:master-page></office:master-styles>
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

  static String _docxFieldAwareText(XmlElement paragraph) {
    final buffer = StringBuffer();
    final fields = <Map<String, dynamic>>[];

    void writeVisibleText(String value) {
      if (fields.isNotEmpty && fields.last['separated'] == true) {
        final result = fields.last['result'] as StringBuffer;
        result.write(value);
      } else {
        buffer.write(value);
      }
    }

    void finishField() {
      if (fields.isEmpty) return;
      final field = fields.removeLast();
      final instruction = (field['instruction'] as StringBuffer)
          .toString()
          .toUpperCase();
      if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
        writeVisibleText('{page}');
      } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
        writeVisibleText('{pages}');
      } else {
        writeVisibleText((field['result'] as StringBuffer).toString());
      }
    }

    void visit(XmlNode node) {
      if (node is XmlText) {
        // Word XML is commonly pretty-printed. Text between XML elements is
        // indentation, not document content; visible run text lives in w:t.
        final parent = node.parent;
        if (parent is XmlElement &&
            (parent.name.local == 't' || parent.name.local == 'delText')) {
          writeVisibleText(node.value);
        }
        return;
      }
      if (node is! XmlElement) return;

      if (node.name.local == 'fldSimple') {
        final instruction = (_attribute(node, 'instr') ?? '').toUpperCase();
        if (RegExp(r'\bPAGE\b').hasMatch(instruction)) {
          writeVisibleText('{page}');
        } else if (RegExp(r'\bNUMPAGES\b').hasMatch(instruction)) {
          writeVisibleText('{pages}');
        } else {
          for (final child in node.children) {
            visit(child);
          }
        }
        return;
      }

      if (node.name.local == 'fldChar') {
        switch (_attribute(node, 'fldCharType')) {
          case 'begin':
            fields.add({
              'instruction': StringBuffer(),
              'result': StringBuffer(),
              'separated': false,
            });
            break;
          case 'separate':
            if (fields.isNotEmpty) fields.last['separated'] = true;
            break;
          case 'end':
            finishField();
            break;
        }
        return;
      }

      if (node.name.local == 'instrText') {
        if (fields.isNotEmpty && fields.last['separated'] != true) {
          (fields.last['instruction'] as StringBuffer).write(_plainText(node));
        }
        return;
      }

      for (final child in node.children) {
        visit(child);
      }
    }

    visit(paragraph);
    while (fields.isNotEmpty) {
      finishField();
    }
    return buffer.toString();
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

  static Future<({Uint8List bytes, String extension})> _normalizeOfficeImage(
    Uint8List bytes, [
    String fallbackExtension = 'png',
  ]) async {
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return (bytes: bytes, extension: 'png');
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    if (isJpeg) return (bytes: bytes, extension: 'jpg');
    final safeFallback = switch (fallbackExtension.toLowerCase()) {
      'jpg' || 'jpeg' => 'jpg',
      'png' || 'gif' || 'webp' || 'bmp' => fallbackExtension.toLowerCase(),
      _ => 'png',
    };
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      try {
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          return (bytes: bytes, extension: safeFallback);
        }
        return (bytes: pngData.buffer.asUint8List(), extension: 'png');
      } finally {
        frame.image.dispose();
      }
    } catch (_) {
      // Keep legacy/corrupt image bytes and their original safe extension;
      // dropping the embed would also discard its alternative text/anchor.
      return (bytes: bytes, extension: safeFallback);
    } finally {
      codec?.dispose();
    }
  }

  static String _safeImageExtension(String path) {
    final ext = path.split('.').last.toLowerCase().split('?').first;
    return const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(ext) ? ext : '';
  }

  static String _imageMime(String ext) => switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg', 'gif' => 'image/gif', 'webp' => 'image/webp', 'bmp' => 'image/bmp', _ => 'image/png',
  };

  static List<List<String>> _decodeTable(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['rows'] is! List) return [];
      // Writer-owned tables may be larger than the conservative import limits.
      // Export every stored row and cell; silently truncating at 20×10 loses
      // user content when saving an existing document as ODT.
      return (value['rows'] as List).map<List<String>>((row) {
        if (row is List) {
          return row.map((cell) => cell?.toString() ?? '').toList();
        }
        return <String>[row?.toString() ?? ''];
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static String? _safeLink(String? raw) {
    if (raw == null || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return uri.host.isEmpty ? null : uri.toString();
    }
    if (uri.scheme == 'mailto') {
      return uri.path.isEmpty || uri.path.contains(RegExp(r'[\\r\\n]')) ? null : uri.toString();
    }
    return null;
  }

  static String _odtTextWithPageFields(String value) {
    final buffer = StringBuffer();
    final fields = RegExp(r'\{(page|pages)\}');
    var cursor = 0;
    for (final match in fields.allMatches(value)) {
      buffer.write(_xmlEscape(value.substring(cursor, match.start)));
      buffer.write(match.group(1) == 'page'
          ? '<text:page-number/>'
          : '<text:page-count/>');
      cursor = match.end;
    }
    buffer.write(_xmlEscape(value.substring(cursor)));
    return buffer.toString();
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
