import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:docx_creator/docx_creator.dart';
import 'writer_page_break.dart';
import 'writer_custom_embed.dart';
import 'writer_table.dart';
import 'writer_shapes.dart';
import 'writer_paragraph_metrics.dart';

/// Converts supported OFFYNEX Writer Quill content into a real DOCX file.
/// Images are embedded as bytes; device-local file paths are never exported.
class WriterDocxExportService {
  static const int _maxImagePixels = 40 * 1000 * 1000;

  static void validateImageDimensions(int width, int height) {
    if (width <= 0 || height <= 0 || width > _maxImagePixels ~/ height) {
      throw const FormatException(
        'Writer images must not exceed 40 megapixels for DOCX export.',
      );
    }
  }
  static String? _imageExtensionFromBytes(List<int> bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 6) {
      final gifSignature = String.fromCharCodes(bytes.take(6));
      if (gifSignature == 'GIF87a' || gifSignature == 'GIF89a') {
        return 'gif';
      }
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return 'bmp';
    }
    return null;
  }

  static Future<Uint8List> _convertImageToPng(List<int> bytes) async {
    final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
    try {
      final frame = await codec.getNextFrame();
      try {
        final pngData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (pngData == null) {
          throw const FormatException('Image could not be converted for DOCX export.');
        }
        final pngBytes = pngData.buffer.asUint8List();
        if (pngBytes.length > 15 * 1024 * 1024) {
          throw const FormatException('Converted DOCX image exceeds 15 MB.');
        }
        return pngBytes;
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  /// Makes Word-compatible editors refresh live PAGE/NUMPAGES fields.
  /// Handles both self-closing and paired XML elements without leaving an
  /// orphan closing tag when an existing setting uses the paired form.
  static String ensureFieldUpdatesEnabled(String settingsXml) {
    final updateFieldsElement = RegExp(
      r'<w:updateFields\b(?:[^>]*/>|[^>]*>[\s\S]*?</w:updateFields>)',
    );
    if (updateFieldsElement.hasMatch(settingsXml)) {
      return settingsXml.replaceFirst(
        updateFieldsElement,
        '<w:updateFields w:val="true"/>',
      );
    }
    if (!settingsXml.contains('</w:settings>')) {
      throw const FormatException('DOCX settings XML has no closing w:settings element.');
    }
    return settingsXml.replaceFirst(
      '</w:settings>',
      '<w:updateFields w:val="true"/></w:settings>',
    );
  }

  static Future<List<int>> build({
    required String title,
    required List<Map<String, dynamic>> delta,
    Map<String, dynamic>? pageLayout,
    String headerText = '',
    String footerText = '',
    Map<String, String> imageAltTexts = const <String, String>{},
  }) async {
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
        final payload = decodeWriterCustomEmbed(insert) ?? insert;
        if (payload.containsKey(WriterPageBreakEmbed.embedType) ||
            payload.containsKey('offynexbd-writer-table') ||
            payload.containsKey('image')) {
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
    final embeddedImages = <_WriterEmbeddedImage>[];
    final paragraphSegments = <_WriterParagraphSegment>[];
    var paragraphSegmentIndex = 0;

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

    String paragraphCss(Map<String, dynamic> attributes) {
      double? metric(String key) {
        final raw = attributes[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(attributes, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }

      final styles = <String>[];
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (before != null && before > 0) styles.add('margin-top:${before.toStringAsFixed(2)}px');
      if (after != null && after > 0) styles.add('margin-bottom:${after.toStringAsFixed(2)}px');
      if (lineHeight != null) {
        styles.add('line-height:${lineHeight.clamp(0.75, 3.0).toStringAsFixed(2)}');
      }
      final align = attributes['align']?.toString();
      if (const {'left', 'right', 'center', 'justify'}.contains(align)) {
        styles.add('text-align:$align');
      }
      return styles.isEmpty ? '' : ' style="${styles.join(';')}"';
    }

    void flushLine(Map<String, dynamic> attributes) {
      final content = line.toString();
      line.clear();
      final paragraphMarker = 'OFFYNEXBD_WRITER_PARAGRAPH_${paragraphSegmentIndex++}';
      paragraphSegments.add(_WriterParagraphSegment(
        marker: paragraphMarker,
        attributes: Map<String, dynamic>.from(attributes),
      ));
      final markedContent = '$content$paragraphMarker';
      final heading = attributes['header'];
      final list = attributes['list'];
      final rawParagraphIndent = attributes['indent'];
      final paragraphIndent = (rawParagraphIndent is num
              ? rawParagraphIndent.toInt()
              : int.tryParse(rawParagraphIndent?.toString() ?? '') ?? 0)
          .clamp(0, 8)
          .toInt();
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
        html.write('<li${paragraphCss(attributes)}>$markedContent');
        listItemOpen[listItemOpen.length - 1] = true;
      } else {
        closeAllLists();
        final tag = heading is num && heading >= 1 && heading <= 6 ? 'h${heading.toInt()}' : 'p';
        final paragraphStyles = <String>[];
        if (paragraphIndent > 0) {
          paragraphStyles.add('margin-left:${paragraphIndent * 18}px');
        }
        final paragraphCssStyle = paragraphCss(attributes);
        final paragraphStyle = paragraphCssStyle.isEmpty
            ? (paragraphStyles.isEmpty ? '' : ' style="${paragraphStyles.join(';')}"')
            : paragraphCssStyle.replaceFirst(
                ' style="',
                ' style="${paragraphStyles.isEmpty ? '' : '${paragraphStyles.join(';')};'}',
              );
        html.write('<$tag$paragraphStyle>$markedContent</$tag>');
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
        final payload = decodeWriterCustomEmbed(insert) ?? insert;
        if (payload.containsKey('image')) {
          final path = payload['image']?.toString() ?? '';
          final file = File(path);
          if (!await file.exists()) throw StateError('Writer image file is missing: $path');
          final imageLength = await file.length();
          if (imageLength <= 0) throw StateError('Writer image is empty: $path');
          if (imageLength > 15 * 1024 * 1024) {
            throw const FormatException('Writer image exceeds 15 MB.');
          }
          var bytes = await file.readAsBytes();
          if (bytes.length != imageLength) {
            throw const FileSystemException('Writer image changed while being exported.');
          }
          // Backups and older documents can contain images that did not
          // pass through the current Writer insertion guard. Re-check decoded
          // dimensions before DOCX embeds their compressed bytes.
          final dimensionCodec = await ui.instantiateImageCodec(
            Uint8List.fromList(bytes),
          );
          try {
            final dimensionFrame = await dimensionCodec.getNextFrame();
            try {
              validateImageDimensions(
                dimensionFrame.image.width,
                dimensionFrame.image.height,
              );
            } finally {
              dimensionFrame.image.dispose();
            }
          } finally {
            dimensionCodec.dispose();
          }
          var extension = _imageExtensionFromBytes(bytes) ?? '';
          if (extension.isEmpty) {
            bytes = await _convertImageToPng(bytes);
            extension = 'png';
          }
          if (bytes.length > 15 * 1024 * 1024) {
            throw const FormatException('Converted DOCX image exceeds 15 MB.');
          }
          final imageIndex = embeddedImages.length;
          embeddedImages.add(_WriterEmbeddedImage(
            bytes: bytes,
            extension: extension,
            altText: imageAltTexts[path]?.trim() ?? '',
          ));
          html.write('<p>${line.toString()}OFFYNEXBD_WRITER_IMAGE_$imageIndex</p>');
          line.clear();
        } else if (payload.containsKey(WriterPageBreakEmbed.embedType)) {
          closeAllLists();
          if (line.isNotEmpty) flushLine(const <String, dynamic>{});
          html.write('<p>OFFYNEXBD_WRITER_PAGE_BREAK_${pageBreakCount++}</p>');
        } else if (payload.containsKey('offynexbd-writer-table')) {
          html.write(line.toString());
          line.clear();
          html.write(_tableHtml(payload['offynexbd-writer-table']?.toString() ?? '{}'));
        } else if (payload.containsKey(WriterShapeEmbed.embedType)) {
          html.write(line.toString());
          line.clear();
          html.write(_shapeHtml(payload[WriterShapeEmbed.embedType]?.toString() ?? '{}'));
        }
      }
    }
    if (line.length > 0) flushLine(<String, dynamic>{});
    closeAllLists();

    final nodes = await DocxParser.fromHtml(html.toString());
    final document = DocxBuiltDocument(elements: nodes);
    final originalBytes = await DocxExporter().exportToBytes(document);
    final paragraphFormattedBytes = _applyParagraphFormatting(
      originalBytes,
      paragraphSegments,
    );
    final fontSegments = <_WriterFontSegment>[];
    for (final operation in delta) {
      final insert = operation['insert'];
      final attributes = operation['attributes'];
      if (insert is! String || attributes is! Map) continue;
      final rawFont = attributes['font']?.toString().trim() ?? '';
      final font = rawFont.isEmpty
          ? null
          : rawFont == 'serif'
              ? 'Noto Serif Bengali'
              : rawFont == 'sans-serif'
                  ? 'Noto Sans Bengali'
                  : _safeFontFamily(rawFont);
      final rawSize = double.tryParse(attributes['size']?.toString() ?? '');
      final size = rawSize != null && rawSize.isFinite &&
              rawSize >= 8 && rawSize <= 96
          ? rawSize.toStringAsFixed(2)
          : null;
      if ((font == null || font.isEmpty) && size == null) continue;
      for (final part in insert.split('\n').where((part) => part.isNotEmpty)) {
        fontSegments.add(_WriterFontSegment(
          text: part,
          font: font,
          size: size,
        ));
      }
    }
    final noWrapTableIndexes = <int>[];
    var exportedTableIndex = 0;
    for (final operation in delta) {
      final insert = operation['insert'];
      if (insert is! Map) continue;
      final payload = decodeWriterCustomEmbed(insert) ?? insert;
      if (!payload.containsKey('offynexbd-writer-table')) continue;
      final rawTable = payload['offynexbd-writer-table']?.toString() ?? '{}';
      if (!_isValidWriterTable(rawTable)) continue;
      if (_tableWrappingDisabled(rawTable)) {
        noWrapTableIndexes.add(exportedTableIndex);
      }
      exportedTableIndex++;
    }
    final pageFormattedBytes = _applyPageAndHeaderFooter(
      paragraphFormattedBytes,
      pageLayout: pageLayout ?? const {},
      headerText: headerText,
      footerText: footerText,
      pageBreakCount: pageBreakCount,
      fontSegments: fontSegments,
      noWrapTableIndexes: noWrapTableIndexes,
    );
    final bytes = _applyEmbeddedImages(pageFormattedBytes, embeddedImages);
    if (bytes.isEmpty || bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw StateError('DOCX export did not produce a valid ZIP-based document.');
    }
    return bytes;
  }



  /// Applies paragraph-level properties directly to WordprocessingML after
  /// HTML conversion. This avoids relying on the HTML parser to preserve CSS
  /// margins and line-height values.
  static List<int> _applyParagraphFormatting(
    List<int> source,
    List<_WriterParagraphSegment> segments,
  ) {
    if (segments.isEmpty) return source;
    final archive = ZipDecoder().decodeBytes(source);
    final files = <String, List<int>>{
      for (final file in archive.files.where((entry) => entry.isFile))
        file.name: file.readBytes() ?? <int>[],
    };
    const documentPath = 'word/document.xml';
    var documentXml = utf8.decode(files[documentPath] ?? <int>[]);
    if (documentXml.isEmpty) {
      throw const FormatException('DOCX document.xml is missing during paragraph formatting.');
    }

    for (final segment in segments) {
      final attributes = segment.attributes;
      double? metric(String key) {
        final raw = attributes[key];
        final value = key == 'spaceBefore' || key == 'spaceAfter'
            ? writerParagraphMetric(attributes, key)
            : raw is num
                ? raw.toDouble()
                : double.tryParse(raw?.toString() ?? '');
        if (value == null || !value.isFinite) return null;
        return value.clamp(0.0, 240.0).toDouble();
      }

      final spacing = <String>[];
      final before = metric('spaceBefore');
      final after = metric('spaceAfter');
      final lineHeight = metric('line-height') ?? metric('lineHeight');
      if (before != null && before > 0) spacing.add('w:before="${(before * 20).round()}"');
      if (after != null && after > 0) spacing.add('w:after="${(after * 20).round()}"');
      if (lineHeight != null) {
        spacing
          ..add('w:line="${(lineHeight.clamp(0.75, 3.0) * 240).round()}"')
          ..add('w:lineRule="auto"');
      }
      final align = switch (attributes['align']?.toString()) {
        'left' => 'left',
        'center' => 'center',
        'right' => 'right',
        'justify' => 'both',
        _ => null,
      };
      final properties = StringBuffer();
      if (spacing.isNotEmpty) {
        properties.write('<w:spacing ${spacing.join(' ')}/>');
      }
      if (align != null) properties.write('<w:jc w:val="$align"/>');
      final marker = segment.marker;
      var found = false;
      documentXml = documentXml.replaceAllMapped(
        RegExp(r'<w:p\b[^>]*>[\s\S]*?</w:p>'),
        (match) {
          final paragraph = match.group(0)!;
          if (!paragraph.contains(marker)) return paragraph;
          found = true;
          var updated = paragraph.replaceAll(marker, '');
          if (properties.isEmpty) return updated;
          final selfClosing = RegExp(r'<w:pPr\b[^>]*/>');
          if (selfClosing.hasMatch(updated)) {
            return updated.replaceFirstMapped(
              selfClosing,
              (_) => '<w:pPr>${properties.toString()}</w:pPr>',
            );
          }
          final pairedProperties = RegExp(r'<w:pPr\b[^>]*>');
          final existing = pairedProperties.firstMatch(updated);
          if (existing != null) {
            return updated.replaceRange(
              existing.end,
              existing.end,
              properties.toString(),
            );
          }
          final paragraphStart = RegExp(r'<w:p\b[^>]*>').firstMatch(updated);
          if (paragraphStart == null) return updated;
          return updated.replaceRange(
            paragraphStart.end,
            paragraphStart.end,
            '<w:pPr>${properties.toString()}</w:pPr>',
          );
        },
      );
      if (!found) {
        throw StateError('DOCX paragraph marker ${segment.marker} was not found.');
      }
    }

    files[documentPath] = utf8.encode(documentXml);
    final output = Archive();
    for (final entry in files.entries) {
      output.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encodeBytes(output);
  }

  /// Inserts image parts after HTML conversion. The HTML parser used by the
  /// DOCX builder drops data-URI images, so placeholders preserve document
  /// order while this pass writes native DrawingML and package relationships.
  static List<int> _applyEmbeddedImages(
    List<int> source,
    List<_WriterEmbeddedImage> images,
  ) {
    if (images.isEmpty) return source;
    final archive = ZipDecoder().decodeBytes(source);
    final files = <String, List<int>>{
      for (final file in archive.files.where((entry) => entry.isFile))
        file.name: file.readBytes() ?? <int>[],
    };
    const documentPath = 'word/document.xml';
    const relationshipsPath = 'word/_rels/document.xml.rels';
    const contentTypesPath = '[Content_Types].xml';
    var documentXml = utf8.decode(files[documentPath] ?? <int>[]);
    if (documentXml.isEmpty) {
      throw const FormatException('DOCX document.xml is missing during image insertion.');
    }
    var relationships = utf8.decode(files[relationshipsPath] ?? <int>[]);
    if (relationships.isEmpty || !relationships.contains('</Relationships>')) {
      throw const FormatException('DOCX image relationships part is invalid.');
    }
    var contentTypes = utf8.decode(files[contentTypesPath] ?? <int>[]);
    if (contentTypes.isEmpty || !contentTypes.contains('</Types>')) {
      throw const FormatException('DOCX content types part is invalid.');
    }

    var nextRelationshipId = 1;
    for (final match in RegExp(r'Id="rId(\d+)"').allMatches(relationships)) {
      final value = int.tryParse(match.group(1) ?? '');
      if (value != null && value >= nextRelationshipId) {
        nextRelationshipId = value + 1;
      }
    }
    var nextDrawingId = 1;
    for (final match in RegExp(r'<wp:docPr\b[^>]*\bid="(\d+)"').allMatches(documentXml)) {
      final value = int.tryParse(match.group(1) ?? '');
      if (value != null && value >= nextDrawingId) nextDrawingId = value + 1;
    }

    for (var index = 0; index < images.length; index++) {
      final image = images[index];
      final marker = 'OFFYNEXBD_WRITER_IMAGE_$index';
      if (!documentXml.contains(marker)) {
        throw StateError('DOCX image placeholder $index was not found.');
      }
      final extension = image.extension == 'jpeg' ? 'jpg' : image.extension;
      final contentType = switch (extension) {
        'jpg' => 'image/jpeg',
        'gif' => 'image/gif',
        'bmp' => 'image/bmp',
        _ => 'image/png',
      };
      final mediaName = 'offynexbd-image-${index + 1}.$extension';
      final mediaPath = 'word/media/$mediaName';
      final relationshipId = 'rId${nextRelationshipId++}';
      final drawingId = nextDrawingId++;
      final dimensions = _imagePixelDimensions(image.bytes, extension);
      const maxWidthEmu = 4572000; // 5 inches.
      const maxHeightEmu = 2743200; // 3 inches.
      final fit = math.min(
        maxWidthEmu / dimensions.$1,
        maxHeightEmu / dimensions.$2,
      );
      final widthEmu = (dimensions.$1 * fit).round();
      final heightEmu = (dimensions.$2 * fit).round();
      final alt = _escape(image.altText.isEmpty ? 'Image ${index + 1}' : image.altText);
      final drawing = '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
          '<wp:extent cx="$widthEmu" cy="$heightEmu"/>'
          '<wp:docPr id="$drawingId" name="OFFYNEXBD image ${index + 1}" descr="$alt"/>'
          '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
          '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:pic><pic:nvPicPr><pic:cNvPr id="$drawingId" name="$mediaName" descr="$alt"/>'
          '<pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="$relationshipId"/>'
          '<a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr>'
          '<a:xfrm><a:off x="0" y="0"/><a:ext cx="$widthEmu" cy="$heightEmu"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
          '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
      final runPattern = RegExp(r'<w:r\b[^>]*>[\s\S]*?</w:r>');
      var replaced = false;
      documentXml = documentXml.replaceAllMapped(runPattern, (match) {
        final run = match.group(0)!;
        if (!replaced && run.contains(marker)) {
          replaced = true;
          return drawing;
        }
        return run;
      });
      if (!replaced) {
        throw StateError('DOCX image placeholder $index was not inside a text run.');
      }
      relationships = relationships.replaceFirst(
        '</Relationships>',
        '<Relationship Id="$relationshipId" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
        'Target="media/$mediaName"/></Relationships>',
      );
      final extensionPattern = RegExp(
        'Extension="$extension"',
        caseSensitive: false,
      );
      if (!extensionPattern.hasMatch(contentTypes)) {
        contentTypes = contentTypes.replaceFirst(
          '</Types>',
          '<Default Extension="$extension" ContentType="$contentType"/></Types>',
        );
      }
      files[mediaPath] = image.bytes;
    }

    files[documentPath] = utf8.encode(documentXml);
    files[relationshipsPath] = utf8.encode(relationships);
    files[contentTypesPath] = utf8.encode(contentTypes);
    final output = Archive();
    for (final entry in files.entries) {
      output.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encodeBytes(output);
  }

  /// Reads intrinsic dimensions from supported raster formats so DOCX
  /// export fits images into a 5×3 inch area without distorting their ratio.
  static (int, int) _imagePixelDimensions(List<int> bytes, String extension) {
    int u16be(int offset) => (bytes[offset] << 8) | bytes[offset + 1];
    int u16le(int offset) => bytes[offset] | (bytes[offset + 1] << 8);
    int u32be(int offset) =>
        (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    int u32le(int offset) =>
        bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);

    bool has(int offset, int count) => offset >= 0 && offset + count <= bytes.length;
    int width = 0;
    int height = 0;
    switch (extension) {
      case 'png':
        if (has(0, 24) &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4E &&
            bytes[3] == 0x47) {
          width = u32be(16);
          height = u32be(20);
        }
        break;
      case 'gif':
        if (has(0, 10)) {
          width = u16le(6);
          height = u16le(8);
        }
        break;
      case 'bmp':
        if (has(0, 26) && bytes[0] == 0x42 && bytes[1] == 0x4D) {
          width = u32le(18);
          height = u32le(22).abs();
        }
        break;
      case 'jpg':
      case 'jpeg':
        if (has(0, 4) && bytes[0] == 0xFF && bytes[1] == 0xD8) {
          var offset = 2;
          while (has(offset, 4)) {
            if (bytes[offset] != 0xFF) break;
            final marker = bytes[offset + 1];
            offset += 2;
            if (marker == 0xD8 || marker == 0xD9 ||
                (marker >= 0xD0 && marker <= 0xD7)) {
              continue;
            }
            final segmentLength = u16be(offset);
            if (segmentLength < 2 || !has(offset, segmentLength)) break;
            final isFrame = const {
              0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
              0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF,
            }.contains(marker);
            if (isFrame && segmentLength >= 7) {
              height = u16be(offset + 3);
              width = u16be(offset + 5);
              break;
            }
            offset += segmentLength;
          }
        }
    }
    if (width <= 0 || height <= 0) {
      throw FormatException('Could not read $extension image dimensions for DOCX export.');
    }
    return (width, height);
  }

  static List<int> _applyPageAndHeaderFooter(
    List<int> source, {
    required Map<String, dynamic> pageLayout,
    required String headerText,
    required String footerText,
    int pageBreakCount = 0,
    List<_WriterFontSegment> fontSegments = const [],
    List<int> noWrapTableIndexes = const [],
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
        '<w:$element xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:p>${_headerFooterRuns(text)}</w:p>'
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
    final section = '<w:sectPr>${sectionReferences.toString()}'
        '<w:pgSz w:w="$width" w:h="$height"${landscape ? ' w:orient="landscape"' : ''}/>'
        '<w:pgMar w:top="${margin('top')}" w:bottom="${margin('bottom')}" '
        'w:left="${margin('left')}" w:right="${margin('right')}" w:header="720" w:footer="720" w:gutter="0"/>'
        '</w:sectPr>';
    var documentXml = utf8.decode(files['word/document.xml'] ?? <int>[]);
    documentXml = _applyCustomRunFonts(documentXml, fontSegments);
    documentXml = _applyNoWrapTableCells(documentXml, noWrapTableIndexes);
    for (var index = 0; index < pageBreakCount; index++) {
      final marker = 'OFFYNEXBD_WRITER_PAGE_BREAK_$index';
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
    // Ask Word-compatible editors to refresh PAGE and NUMPAGES fields when
    // the document opens. Without this setting, the cached field result can
    // remain "1" even when the exported document spans multiple pages.
    var settingsXml = files.containsKey('word/settings.xml')
        ? utf8.decode(files['word/settings.xml']!)
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"></w:settings>';
    settingsXml = ensureFieldUpdatesEnabled(settingsXml);
    files['word/settings.xml'] = utf8.encode(settingsXml);

    const settingsRelationshipType =
        'http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings';
    if (!relationships.contains(settingsRelationshipType)) {
      relationships = relationships.replaceFirst(
        '</Relationships>',
        '<Relationship Id="rId${nextId++}" Type="$settingsRelationshipType" Target="settings.xml"/></Relationships>',
      );
    }
    if (!contentTypes.contains('PartName="/word/settings.xml"')) {
      contentTypes = contentTypes.replaceFirst(
        '</Types>',
        '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/></Types>',
      );
    }

    files['word/document.xml'] = utf8.encode(documentXml);
    files[relationshipsPath] = utf8.encode(relationships);
    if (contentTypes.isNotEmpty) files[contentTypesPath] = utf8.encode(contentTypes);

    final output = Archive();
    for (final entry in files.entries) {
      output.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encodeBytes(output);
  }


  /// Converts Writer's {page}/{pages} placeholders into live Word fields.
  /// Ordinary text remains XML-escaped and editable in the header/footer.
  static bool _isValidWriterTable(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded['rows'] is List &&
          (decoded['rows'] as List).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static bool _tableWrappingDisabled(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded['wrapText'] == false;
    } catch (_) {
      return false;
    }
  }

  /// Writes Word's native noWrap cell property after HTML conversion.
  /// HTML white-space styles are not consistently retained by DOCX parsers.
  static String _applyNoWrapTableCells(String documentXml, List<int> indexes) {
    if (indexes.isEmpty) return documentXml;
    var tableIndex = 0;
    return documentXml.replaceAllMapped(
      RegExp(r'<w:tbl\b[\s\S]*?</w:tbl>'),
      (tableMatch) {
        final currentIndex = tableIndex++;
        if (!indexes.contains(currentIndex)) return tableMatch.group(0)!;
        final table = tableMatch.group(0)!;
        return table.replaceAllMapped(
          RegExp(r'<w:tc\b[^>]*>[\s\S]*?</w:tc>'),
          (cellMatch) {
            var cell = cellMatch.group(0)!;
            final properties = RegExp(r'<w:tcPr\b[^>]*>[\s\S]*?</w:tcPr>');
            if (properties.hasMatch(cell)) {
              cell = cell.replaceFirstMapped(properties, (match) {
                final value = match.group(0)!;
                return value.contains('<w:noWrap')
                    ? value
                    : value.replaceFirst('</w:tcPr>', '<w:noWrap/></w:tcPr>');
              });
            } else {
              final emptyProperties = RegExp(r'<w:tcPr\s*/>');
              if (emptyProperties.hasMatch(cell)) {
                cell = cell.replaceFirst(
                  emptyProperties,
                  '<w:tcPr><w:noWrap/></w:tcPr>',
                );
              } else {
                final openingTag = RegExp(r'^<w:tc\b[^>]*>').firstMatch(cell)?.group(0) ?? '<w:tc>';
                cell = cell.replaceFirst(
                  openingTag,
                  '$openingTag<w:tcPr><w:noWrap/></w:tcPr>',
                );
              }
            }
            return cell;
          },
        );
      },
    );
  }

  static String _headerFooterRuns(String value) {
    final output = StringBuffer();
    final fields = RegExp(
      r'\{\s*(page|pages|numpages)\s*\}',
      caseSensitive: false,
    );
    var cursor = 0;
    var wroteAny = false;
    for (final match in fields.allMatches(value)) {
      if (match.start > cursor) {
        output.write('<w:r><w:t xml:space="preserve">${_escape(value.substring(cursor, match.start))}</w:t></w:r>');
        wroteAny = true;
      }
      final field = match.group(1)!.toLowerCase();
      final instruction = field == 'page' ? ' PAGE ' : ' NUMPAGES ';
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
    if (attributes['script'] == 'super') text = '<sup>$text</sup>';
    if (attributes['script'] == 'sub') text = '<sub>$text</sub>';
    final styles = <String>[];
    final color = _safeColor(attributes['color']);
    final background = _safeColor(attributes['background']);
    final size = double.tryParse(attributes['size']?.toString() ?? '');
    if (color != null) styles.add('color:$color');
    if (background != null) styles.add('background-color:$background');
    if (size != null && size.isFinite && size >= 8 && size <= 96) {
      styles.add('font-size:${size.toStringAsFixed(2)}px');
    }
    final font = attributes['font']?.toString().trim();
    if (font == 'serif') {
      styles.add('font-family:Noto Serif Bengali,serif');
    } else if (font == 'sans-serif') {
      styles.add('font-family:Noto Sans Bengali,sans-serif');
    } else if (font != null) {
      final safeFont = _safeFontFamily(font);
      if (safeFont != null) styles.add('font-family:"${_escape(safeFont)}"');
    }
    final link = attributes['link']?.toString();
    if (link != null) {
      final uri = Uri.tryParse(link);
      if (uri != null && ['http', 'https'].contains(uri.scheme) && uri.host.isNotEmpty) {
        text = '<a href="${_escape(link)}">$text</a>';
      }
    }
    return styles.isEmpty ? text : '<span style="${styles.join(';')}">$text</span>';
  }

  static String? _safeColor(dynamic raw) {
    if (raw is! String) return null;
    final value = raw.trim();
    return RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value) ? value : null;
  }

  static String _shapeHtml(String raw) {
    final data = WriterShapeEmbed.decode(raw);
    String hex(dynamic value) =>
        (value is int ? value : 0xFF2457A6).toRadixString(16).padLeft(8, '0').substring(2);
    final width = (data['width'] as num).toStringAsFixed(0);
    final height = (data['height'] as num).toStringAsFixed(0);
    final type = data['type'];
    final fill = '#${hex(data['fillColor'])}';
    final stroke = '#${hex(data['strokeColor'])}';
    final strokeWidth = (data['strokeWidth'] as num).toStringAsFixed(1);
    final radius = type == 'ellipse' ? '50%' : type == 'roundedRectangle' ? '16px' : '0';
    final lineStyle = type == 'line' || type == 'arrow';
    final alignment = data['alignment'] == 'center'
        ? 'margin-left:auto;margin-right:auto;'
        : data['alignment'] == 'right'
            ? 'margin-left:auto;margin-right:0;'
            : 'margin-left:0;margin-right:auto;';
    final style = lineStyle
        ? 'display:block;$alignment width:${width}px;height:${height}px;border-top:${strokeWidth}px solid $stroke;transform:rotate(${data['rotation']}deg);transform-origin:center center;'
        : 'display:flex;$alignment align-items:center;justify-content:flex-start;'
          'text-align:${data['textAlignment']};box-sizing:border-box;width:${width}px;height:${height}px;'
          'background-color:$fill;border:${strokeWidth}px solid $stroke;border-radius:$radius;'
          'transform:rotate(${data['rotation']}deg);';
    final label = _escape(data['text']?.toString() ?? '');
    final arrow = type == 'arrow' ? ' ➜' : '';
    final shapeText = [arrow, label].where((part) => part.isNotEmpty).join(' ');
    return '<div style="$style">$shapeText</div>';
  }

  static String _tableHtml(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['rows'] is! List) return '';
      final rawRows = decoded['rows'] as List;
      if (rawRows.isEmpty) return '';
      final rows = rawRows.map<List<String>>((row) =>
        row is List ? row.map((cell) => cell?.toString() ?? '').toList()
                    : <String>[row?.toString() ?? '']
      ).toList();
      final columns = rows.fold<int>(1,
        (max, row) => row.length > max ? row.length : max);
      for (final row in rows) {
        while (row.length < columns) { row.add(''); }
      }
      final merges = WriterTableBlockEmbed.normalizedMerges(
        Map<String, dynamic>.from(decoded),
        rowCount: rows.length,
        columnCount: columns,
      );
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
      final wrapText = decoded['wrapText'] != false;
      final html = StringBuffer('<table border="1">');
      for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        html.write('<tr>');
        for (var columnIndex = 0; columnIndex < columns; columnIndex++) {
          final key = '$rowIndex:$columnIndex';
          if (covered.contains(key)) continue;
          final merge = anchors[key];
          final tag = rowIndex == 0 && decoded['headerRow'] == true ? 'th' : 'td';
          final spans = merge == null ? '' :
            ' rowspan="${merge['rowSpan']}" colspan="${merge['columnSpan']}"';
          final cellText = _escape(rows[rowIndex][columnIndex])
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .replaceAll('\n', '<br/>');
          final wrapStyle = wrapText ? ' style="white-space:normal"' : ' style="white-space:nowrap"';
          html.write('<$tag$spans$wrapStyle>$cellText</$tag>');
        }
        html.write('</tr>');
      }
      html.write('</table>');
      return html.toString();
    } catch (_) {
      return '<p>[Table data unavailable]</p>';
    }
  }

  /// Keeps Unicode typeface names (especially Bengali fonts) intact while
  /// rejecting characters that could escape the generated CSS/Word XML.
  static String? _safeFontFamily(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.length > 128) return null;
    const forbidden = <String>{';', '"', "'", '<', '>', '{', '}', ':', '(', ')'};
    for (final unit in value.codeUnits) {
      if (unit < 0x20 || unit == 0x7f || unit == 0x5c ||
          forbidden.contains(String.fromCharCode(unit))) {
        return null;
      }
    }
    return value;
  }

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
  /// Applies Quill font-family attributes directly to WordprocessingML runs.
  /// The HTML parser can drop custom CSS font families, so the final DOCX
  /// runs are repaired while preserving their text and other formatting.
  static String _applyCustomRunFonts(
    String documentXml,
    List<_WriterFontSegment> fontSegments,
  ) {
    if (fontSegments.isEmpty) return documentXml;
    final pending = List<bool>.filled(fontSegments.length, true);
    final paragraphPattern = RegExp(r'<w:p\b[^>]*>[\s\S]*?</w:p>');
    final runPattern = RegExp(r'<w:r\b[^>]*>[\s\S]*?</w:r>');
    final textPattern = RegExp(r'<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>');
    return documentXml.replaceAllMapped(paragraphPattern, (paragraphMatch) {
      final paragraph = paragraphMatch.group(0)!;
      final runs = runPattern.allMatches(paragraph).toList();
      final runTexts = <String>[];
      final runStarts = <int>[];
      final plain = StringBuffer();
      for (final run in runs) {
        runStarts.add(plain.length);
        final runText = StringBuffer();
        for (final textMatch in textPattern.allMatches(run.group(0)!)) {
          runText.write(_decodeXmlText(textMatch.group(1)!));
        }
        final value = runText.toString();
        runTexts.add(value);
        plain.write(value);
      }
      final paragraphText = plain.toString();
      final replacements = <int, String>{};
      for (var fontIndex = 0; fontIndex < fontSegments.length; fontIndex++) {
        if (!pending[fontIndex]) continue;
        final segment = fontSegments[fontIndex];
        if (segment.text.isEmpty) continue;
        final start = paragraphText.indexOf(segment.text);
        if (start < 0) continue;
        final end = start + segment.text.length;
        for (var runIndex = 0; runIndex < runs.length; runIndex++) {
          final runStart = runStarts[runIndex];
          final runEnd = runStart + runTexts[runIndex].length;
          if (runTexts[runIndex].isEmpty || runEnd <= start || runStart >= end) continue;
          var runXml = replacements[runIndex] ?? runs[runIndex].group(0)!;
          if (segment.font != null) {
            runXml = _setRunFont(runXml, segment.font!);
          }
          if (segment.size != null) {
            runXml = _setRunSize(runXml, segment.size!);
          }
          replacements[runIndex] = runXml;
        }
        pending[fontIndex] = false;
      }
      if (replacements.isEmpty) return paragraph;
      final output = StringBuffer();
      var cursor = 0;
      for (var runIndex = 0; runIndex < runs.length; runIndex++) {
        final match = runs[runIndex];
        output.write(paragraph.substring(cursor, match.start));
        output.write(replacements[runIndex] ?? match.group(0)!);
        cursor = match.end;
      }
      output.write(paragraph.substring(cursor));
      return output.toString();
    });
  }

  static String _setRunFont(String runXml, String font) {
    final escaped = _escape(font);
    final fontProperties = '<w:rFonts w:ascii="$escaped" w:hAnsi="$escaped" '
        'w:eastAsia="$escaped" w:cs="$escaped"/>';
    final runProperties = RegExp(r'<w:rPr\b[^>]*>');
    final existingProperties = runProperties.firstMatch(runXml);
    if (existingProperties == null) {
      final runStart = RegExp(r'<w:r\b[^>]*>').firstMatch(runXml);
      if (runStart == null) return runXml;
      return runXml.replaceRange(runStart.end, runStart.end, '<w:rPr>$fontProperties</w:rPr>');
    }
    final propertiesEnd = runXml.indexOf('</w:rPr>', existingProperties.end);
    if (propertiesEnd < 0) return runXml;
    var properties = runXml.substring(existingProperties.end, propertiesEnd);
    properties = properties.replaceAll(
      RegExp(r'<w:rFonts\b[^>]*/>|<w:rFonts\b[^>]*>[\s\S]*?</w:rFonts>'),
      '',
    );
    properties = '$fontProperties$properties';
    return runXml.replaceRange(existingProperties.end, propertiesEnd, properties);
  }

  /// Writes the Quill CSS-pixel font size as Word half-points for both
  /// Latin and complex-script runs, keeping Bengali sizes identical.
  static String _setRunSize(String runXml, String size) {
    final cssPixels = double.tryParse(size);
    if (cssPixels == null || !cssPixels.isFinite ||
        cssPixels < 8 || cssPixels > 96) {
      return runXml;
    }
    final halfPoints = (cssPixels * 1.5).round().clamp(1, 3276);
    final sizeProperties =
        '<w:sz w:val="$halfPoints"/><w:szCs w:val="$halfPoints"/>';
    final selfClosing = RegExp(r'<w:rPr\b[^>]*/>');
    final selfClosingMatch = selfClosing.firstMatch(runXml);
    if (selfClosingMatch != null) {
      return runXml.replaceRange(
        selfClosingMatch.start,
        selfClosingMatch.end,
        '<w:rPr>$sizeProperties</w:rPr>',
      );
    }
    final runProperties = RegExp(r'<w:rPr\b[^>]*>');
    final existingProperties = runProperties.firstMatch(runXml);
    if (existingProperties == null) {
      final runStart = RegExp(r'<w:r\b[^>]*>').firstMatch(runXml);
      if (runStart == null) return runXml;
      return runXml.replaceRange(
        runStart.end,
        runStart.end,
        '<w:rPr>$sizeProperties</w:rPr>',
      );
    }
    final propertiesEnd = runXml.indexOf('</w:rPr>', existingProperties.end);
    if (propertiesEnd < 0) return runXml;
    var properties = runXml.substring(existingProperties.end, propertiesEnd);
    properties = properties.replaceAll(
      RegExp(r'<w:sz(?:Cs)?\b[^>]*/>|<w:sz(?:Cs)?\\b[^>]*>[^<]*</w:sz(?:Cs)?>'),
      '',
    );
    properties = '$sizeProperties$properties';
    return runXml.replaceRange(existingProperties.end, propertiesEnd, properties);
  }

  static String _decodeXmlText(String value) => value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');


}


class _WriterEmbeddedImage {
  const _WriterEmbeddedImage({
    required this.bytes,
    required this.extension,
    required this.altText,
  });

  final List<int> bytes;
  final String extension;
  final String altText;
}

class _WriterFontSegment {
  const _WriterFontSegment({
    required this.text,
    this.font,
    this.size,
  });
  final String text;
  final String? font;
  final String? size;
}

class _WriterParagraphSegment {
  const _WriterParagraphSegment({
    required this.marker,
    required this.attributes,
  });
  final String marker;
  final Map<String, dynamic> attributes;
}
