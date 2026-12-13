import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docx_creator/docx_creator.dart' as dc;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../writer/writer_table.dart';

class PdfConversionResult {
  const PdfConversionResult({
    required this.title,
    required this.pageCount,
    required this.imageCount,
    required this.writerDelta,
    required this.docxBytes,
    required this.ocrUsed,
    this.ocrWarning,
  });
  final String title;
  final int pageCount;
  final int imageCount;
  final List<Map<String, dynamic>> writerDelta;
  final Uint8List docxBytes;
  final bool ocrUsed;
  final String? ocrWarning;
}

class PdfToDocumentService {
  static const int maxPdfBytes = 50 * 1024 * 1024;
  static const int maxPdfPages = 1000;

  static List<Map<String, dynamic>> plainTextToDelta(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final value = normalized.isEmpty || normalized.endsWith('\n')
        ? normalized.isEmpty ? '\n' : normalized
        : '$normalized\n';
    return <Map<String, dynamic>>[<String, dynamic>{'insert': value}];
  }

  static Future<PdfConversionResult> convert(
    Uint8List bytes, {
    required String sourceName,
    bool runOcr = true,
    String ocrLanguage = 'ben+eng',
    bool allowEmptyText = false,
  }) async {
    if (bytes.length > maxPdfBytes) {
      throw const FormatException('PDF exceeds the 50 MB conversion limit.');
    }
    if (bytes.length < 8 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw const FormatException('নির্বাচিত ফাইলটি সঠিক PDF নয়।');
    }
    final dynamic pdf = await dc.PdfReader.loadFromBytes(bytes);
    final text = (pdf.text as String? ?? '').trim();
    final pageCount = (pdf.pageCount as int?) ?? 0;
    if (pageCount > maxPdfPages) {
      throw const FormatException('PDF exceeds the 1000-page conversion limit.');
    }
    final images = ((pdf.images as Iterable?) ?? const []).toList();
    final dynamic docx = pdf.toDocx();
    final dynamic exported = await dc.DocxExporter().exportToBytes(docx);
    var docxBytes = exported is Uint8List
        ? exported
        : Uint8List.fromList(List<int>.from(exported as List));

    var delta = await _toWriterDelta(pdf.elements);
    var ocrUsed = false;
    String? warning;
    if (text.isEmpty && runOcr) {
      if (images.isEmpty) {
        warning = 'স্ক্যান পৃষ্ঠা-ছবি পাওয়া যায়নি; OCR করা সম্ভব হয়নি।';
      } else {
        try {
          final recognized = await _ocrImages(images, language: ocrLanguage);
          if (recognized.trim().isNotEmpty) {
            delta = plainTextToDelta(recognized.trim());
            // The PDF parser's initial DOCX contains no selectable text for
            // image-only PDFs. Rebuild the DOCX from OCR output as well as the
            // Writer Delta, so both exported formats contain the same text.
            docxBytes = await buildDocxFromPlainText(recognized.trim());
            ocrUsed = true;
          } else {
            warning = 'OCR কোনো লেখা শনাক্ত করতে পারেনি।';
          }
        } catch (error) {
          warning = 'OCR সম্পন্ন হয়নি: $error';
        }
      }
    }
    if (_isEmpty(delta) && text.isNotEmpty) delta = plainTextToDelta(text);
    if (_isEmpty(delta) && !allowEmptyText) {
      throw const FormatException('PDF থেকে সম্পাদনাযোগ্য লেখা পাওয়া যায়নি।');
    }
    if (_isEmpty(delta) && allowEmptyText) {
      delta = plainTextToDelta('');
    }
    final title = sourceName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false), '',
    );
    return PdfConversionResult(
      title: title.isEmpty ? 'Converted PDF' : title,
      pageCount: pageCount,
      imageCount: images.length,
      writerDelta: delta,
      docxBytes: docxBytes,
      ocrUsed: ocrUsed,
      ocrWarning: warning,
    );
  }

  static Future<int> readPageCount(Uint8List bytes) async {
    if (bytes.length < 8 ||
        bytes.length > maxPdfBytes ||
        String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw const FormatException('নির্বাচিত ফাইলটি সঠিক PDF নয় বা ৫০ MB-এর বেশি।');
    }
    final dynamic pdf = await dc.PdfReader.loadFromBytes(bytes);
    final pageCount = (pdf.pageCount as int?) ?? 0;
    if (pageCount < 1 || pageCount > maxPdfPages) {
      throw const FormatException('PDF page count is invalid or exceeds the supported limit.');
    }
    return pageCount;
  }

  /// Builds an editable DOCX from OCR text, retaining paragraph breaks.
  /// This is used when the source PDF contains only page images.
  static Future<Uint8List> buildDocxFromPlainText(String text) async {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = normalized.split('\n');
    final html = paragraphs
        .map((paragraph) => '<p>${_escapeHtml(paragraph)}</p>')
        .join();
    final nodes = await dc.DocxParser.fromHtml(html);
    final document = dc.DocxBuiltDocument(elements: nodes);
    final Uint8List bytes =
        await dc.DocxExporter().exportToBytes(document);
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw StateError('OCR DOCX export did not produce a valid DOCX file.');
    }
    return bytes;
  }

  static String _escapeHtml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static bool isSupportedImageName(String name) =>
      RegExp(r'\.(png|jpe?g|webp|bmp|tif?f)$', caseSensitive: false)
          .hasMatch(name);

  static Future<PdfConversionResult> convertImage(
    Uint8List imageBytes, {
    required String sourceName,
  }) async {
    if (imageBytes.isEmpty || !isSupportedImageName(sourceName)) {
      throw const FormatException(
        'সমর্থিত ছবি নির্বাচন করুন: JPG, JPEG, PNG, WEBP, BMP বা TIFF।',
      );
    }
    final recognized = await recognizeImageBytes(
      imageBytes,
      sourceName: sourceName,
    );
    final fontData = await rootBundle.load('assets/fonts/NotoSansBengali.ttf');
    final font = pw.Font.ttf(fontData);
    final intermediatePdf = pw.Document();
    intermediatePdf.addPage(
      pw.MultiPage(
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => [
          pw.Text(recognized.trim(), style: pw.TextStyle(font: font, fontSize: 11)),
        ],
      ),
    );
    final pdfBytes = Uint8List.fromList(await intermediatePdf.save());
    final title = sourceName.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final converted = await convert(
      pdfBytes,
      sourceName: '${title.isEmpty ? 'Image Document' : title}.pdf',
      runOcr: false,
    );
    return PdfConversionResult(
      title: title.isEmpty ? 'Image Document' : title,
      pageCount: converted.pageCount,
      imageCount: 1,
      writerDelta: plainTextToDelta(recognized.trim()),
      docxBytes: converted.docxBytes,
      ocrUsed: true,
    );
  }

  static Future<String> recognizeImageBytes(
    Uint8List imageBytes, {
    required String sourceName,
    String language = 'ben+eng',
  }) async {
    if (!const {'ben+eng', 'ben', 'eng'}.contains(language)) {
      throw const FormatException('OCR language must be ben+eng, ben or eng.');
    }
    if (imageBytes.isEmpty || !isSupportedImageName(sourceName)) {
      throw const FormatException('সমর্থিত ও বৈধ ছবি নির্বাচন করুন।');
    }
    if (imageBytes.length > 30 * 1024 * 1024) {
      throw const FormatException('ছবির সর্বোচ্চ সাইজ ৩০ MB।');
    }
    if (Platform.isWindows || Platform.isMacOS) {
      return _recognizeWithLocalTesseractCli(
        imageBytes,
        sourceName: sourceName,
        language: language,
      );
    }
    final temp = await getTemporaryDirectory();
    final extension = sourceName.split('.').last.toLowerCase();
    final imageFile = File(
      '${temp.path}/offynex_image_ocr_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    await imageFile.writeAsBytes(imageBytes, flush: true);
    try {
      final recognized = await TesseractOcr.extractText(
        imageFile.path,
        config: OCRConfig(
          language: language,
          engine: OCREngine.tesseract,
          options: const {'preserve_interword_spaces': '1'},
        ),
      );
      if (recognized.trim().isEmpty) {
        throw const FormatException(
          'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
        );
      }
      return recognized.trim();
    } finally {
      if (await imageFile.exists()) await imageFile.delete();
    }
  }

  /// Uses an installed Windows Tesseract CLI with the Bengali/English
  /// language data bundled in OFFYNEXBD. The executable itself is not bundled.
  /// Uses a locally installed Tesseract executable with bundled Bengali/English
  /// language data. Windows and macOS never upload scan images to a remote OCR service.
  static Future<String> _recognizeWithLocalTesseractCli(
    Uint8List imageBytes, {
    required String sourceName,
    required String language,
  }) async {
    final temp = await getTemporaryDirectory();
    final work = Directory(
      '\${temp.path}/offynex_local_ocr_\${DateTime.now().microsecondsSinceEpoch}',
    );
    final tessdata = Directory('\${work.path}/tessdata');
    const supportedExtensions = {'jpg', 'jpeg', 'png', 'bmp', 'tif', 'tiff', 'webp'};
    final suppliedExtension = sourceName.split('.').last.toLowerCase();
    final extension = supportedExtensions.contains(suppliedExtension)
        ? suppliedExtension
        : 'png';
    final imageFile = File('\${work.path}/scan.$extension');
    try {
      await tessdata.create(recursive: true);
      await imageFile.writeAsBytes(imageBytes, flush: true);
      for (final trainedLanguage in const ['ben', 'eng']) {
        final data = await rootBundle.load('assets/tessdata/$trainedLanguage.traineddata');
        await File('\${tessdata.path}/$trainedLanguage.traineddata').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }

      final executables = Platform.isMacOS
          ? const [
              '/opt/homebrew/bin/tesseract',
              '/usr/local/bin/tesseract',
              '/usr/bin/tesseract',
              'tesseract',
            ]
          : const ['tesseract.exe', 'tesseract'];
      ProcessResult? result;
      ProcessException? lastProcessError;
      for (final executable in executables) {
        try {
          result = await Process.run(
            executable,
            [
              imageFile.path,
              'stdout',
              '-l',
              language,
              '--tessdata-dir',
              tessdata.path,
              '--psm',
              '3',
              '-c',
              'preserve_interword_spaces=1',
            ],
            runInShell: false,
            stdoutEncoding: utf8,
            stderrEncoding: utf8,
          );
          break;
        } on ProcessException catch (error) {
          lastProcessError = error;
        }
      }
      if (result == null) {
        throw UnsupportedError(
          'Local OCR requires Tesseract to be installed. Add it to PATH or install it in a supported standard location. '
          '\${lastProcessError?.message ?? ''}',
        );
      }
      if (result.exitCode != 0) {
        final details = result.stderr.toString().trim();
        throw StateError(
          details.isEmpty
              ? 'Tesseract exited with code \${result.exitCode}.'
              : 'Tesseract OCR failed: $details',
        );
      }
      final recognized = result.stdout.toString().trim();
      if (recognized.isEmpty) {
        throw const FormatException(
          'ছবি থেকে কোনো লেখা শনাক্ত হয়নি। পরিষ্কার ও সোজা ছবি ব্যবহার করুন।',
        );
      }
      return recognized;
    } finally {
      try {
        if (await work.exists()) await work.delete(recursive: true);
      } catch (_) {
        // Temporary OCR cleanup must not mask the recognition result/error.
      }
    }
  }

  static bool _isEmpty(List<Map<String, dynamic>> delta) =>
      delta.every((op) =>
          op['insert'] is String && (op['insert'] as String).trim().isEmpty);

  static Future<String> _ocrImages(
    List<dynamic> images, {
    String language = 'ben+eng',
  }) async {
    final temp = await getTemporaryDirectory();
    final results = <String>[];
    for (var i = 0; i < images.length; i++) {
      final bytes = Uint8List.fromList(List<int>.from(images[i].bytes as List));
      if (bytes.isEmpty) continue;
      if (bytes.length > 30 * 1024 * 1024) {
        throw const FormatException('OCR page image exceeds the 30 MB limit.');
      }
      if (Platform.isWindows) {
        final text = await recognizeImageBytes(
          bytes,
          sourceName: 'scan_page_$i.png',
          language: language,
        );
        if (text.trim().isNotEmpty) results.add(text.trim());
        continue;
      }
      final file = File(
        '${temp.path}/offynex_ocr_${DateTime.now().microsecondsSinceEpoch}_$i.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      try {
        final text = await TesseractOcr.extractText(
          file.path,
          config: OCRConfig(
            language: language,
            engine: OCREngine.tesseract,
            options: const {'preserve_interword_spaces': '1'},
          ),
        );
        if (text.trim().isNotEmpty) results.add(text.trim());
      } finally {
        if (await file.exists()) await file.delete();
      }
    }
    return results.join('\n\n');
  }

  static Future<List<Map<String, dynamic>>> _toWriterDelta(
    dynamic elements,
  ) async {
    final delta = <Map<String, dynamic>>[];
    void addText(String value, [Map<String, dynamic>? attrs]) {
      if (value.isEmpty) return;
      delta.add(<String, dynamic>{
        'insert': value,
        if (attrs != null && attrs.isNotEmpty) 'attributes': attrs,
      });
    }
    String paragraph(dynamic paragraph) {
      final buffer = StringBuffer();
      for (final dynamic child in (paragraph.children as Iterable?) ?? const []) {
        if (!child.runtimeType.toString().contains('DocxText')) continue;
        final value = child.content?.toString() ?? '';
        final attrs = <String, dynamic>{};
        try {
          if (child.fontWeight?.toString().toLowerCase().contains('bold') == true) attrs['bold'] = true;
          if (child.fontStyle?.toString().toLowerCase().contains('italic') == true) attrs['italic'] = true;
          if (child.decoration?.toString().toLowerCase().contains('underline') == true) attrs['underline'] = true;
          if (child.fontSize is num && child.fontSize > 0) attrs['size'] = child.fontSize.toString();
          final color = child.color?.hex?.toString();
          if (color != null && color.isNotEmpty) attrs['color'] = color.startsWith('#') ? color : '#$color';
        } catch (_) {}
        addText(value, attrs);
        buffer.write(value);
      }
      return buffer.toString();
    }
    for (final dynamic element in (elements as Iterable?) ?? const []) {
      final type = element.runtimeType.toString();
      if (type.contains('DocxParagraph')) {
        paragraph(element);
        addText('\n');
      } else if (type.contains('DocxImage')) {
        final imageBytes = Uint8List.fromList(List<int>.from(element.bytes as List));
        if (imageBytes.isNotEmpty) {
          final support = await getApplicationSupportDirectory();
          final imageDir = Directory('${support.path}/offynexbd_images');
          await imageDir.create(recursive: true);
          final path = '${imageDir.path}/offynex_pdf_${DateTime.now().microsecondsSinceEpoch}.png';
          await File(path).writeAsBytes(imageBytes, flush: true);
          delta.add(<String, dynamic>{'insert': <String, dynamic>{'image': path}});
          addText('\n');
        }
      } else if (type.contains('DocxTable')) {
        final rows = <List<String>>[];
        for (final dynamic row in (element.rows as Iterable?) ?? const []) {
          final cells = <String>[];
          for (final dynamic cell in (row.cells as Iterable?) ?? const []) {
            final cellBuffer = StringBuffer();
            for (final dynamic node in (cell.children as Iterable?) ?? const []) {
              if (node.runtimeType.toString().contains('DocxParagraph')) {
                cellBuffer.write(paragraph(node));
              } else if (node.runtimeType.toString().contains('DocxText')) {
                cellBuffer.write(node.content?.toString() ?? '');
              }
            }
            cells.add(cellBuffer.toString().trim());
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) {
          final data = <String, dynamic>{
            'rows': rows, 'headerRow': true, 'version': 1,
            'borderColor': 0xFF333333, 'backgroundColor': 0xFFFFFFFF,
          };
          delta.add(<String, dynamic>{
            'insert': <String, dynamic>{WriterTableBlockEmbed.embedType: jsonEncode(data)},
          });
          addText('\n');
        }
      }
    }
    if (delta.isNotEmpty &&
        (delta.last['insert'] is! String ||
            !(delta.last['insert'] as String).endsWith('\n'))) {
      addText('\n');
    }
    return delta;
  }
}
