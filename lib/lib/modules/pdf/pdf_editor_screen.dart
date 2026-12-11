import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:material_ui/material_ui.dart';

import 'pdf_to_document_service.dart';
import '../../theme/offynex_theme.dart';

/// Full PDF editing workspace. The editor works on an in-memory revision;
/// every Save/Export action writes a separate user-selected copy, so the
/// imported source file is never silently overwritten.
class PdfEditorScreen extends StatefulWidget {
  const PdfEditorScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.isBangla,
  });

  final Uint8List bytes;
  final String fileName;
  final bool isBangla;

  @override
  State<PdfEditorScreen> createState() => _PdfEditorScreenState();
}

class _PdfEditorScreenState extends State<PdfEditorScreen> {
  bool _saving = false;

  String get _baseName {
    final name = widget.fileName.trim().isEmpty
        ? 'OFFYNEXBD'
        : widget.fileName.trim();
    return name.replaceFirst(RegExp(r'\.pdf, '');
  }

  String _safePdfName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final name = cleaned.isEmpty ? 'OFFYNEXBD' : cleaned;
    return name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf';
  }

  Future<void> _saveBytes(
    Uint8List bytes, {
    required String suggestedName,
  }) async {
    if (_saving || !mounted) return;
    PdfToDocumentService.validatePdfBytes(bytes);
    setState(() => _saving = true);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: widget.isBangla ? 'PDF সংরক্ষণ করুন' : 'Save PDF copy',
        fileName: _safePdfName(suggestedName),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(saved == null
              ? (widget.isBangla ? 'সংরক্ষণ বাতিল হয়েছে।' : 'Save cancelled.')
              : (widget.isBangla ? 'PDF কপি সংরক্ষণ হয়েছে।' : 'PDF copy saved.')),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (widget.isBangla ? 'PDF সংরক্ষণ ব্যর্থ: ' : 'PDF save failed: ') +
                  error.toString(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<Uint8List?> _pickPdfToInsert() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null ||
        length < 8 ||
        length > PdfToDocumentService.maxPdfBytes) {
      throw const FormatException('Inserted PDF must be between 8 bytes and 50 MB.');
    }
    final bytes = await file.readAsBytes();
    PdfToDocumentService.validatePdfBytes(bytes);
    return bytes;
  }

  Future<Uint8List?> _pickImage(BuildContext context) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null ||
        length < 1 ||
        length > PdfToDocumentService.maxWriterImageBytes) {
      throw const FormatException('Image must be between 1 byte and 15 MB.');
    }
    final bytes = await file.readAsBytes();
    if (!PdfToDocumentService.hasValidImageSignature(bytes, file.name)) {
      throw const FormatException('Image content does not match its file type.');
    }
    return bytes;
  }

  Future<Uint8List?> _pickFormImage(
    BuildContext context,
    PdfFormField field,
  ) =>
      _pickImage(context);

  Future<Uint8List?> _pickFont(BuildContext context) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null || length < 12 || length > 20 * 1024 * 1024) {
      throw const FormatException('Font file must be between 12 bytes and 20 MB.');
    }
    final bytes = await file.readAsBytes();
    final isSfnt = bytes.length >= 4 &&
        ((bytes[0] == 0x00 && bytes[1] == 0x01 &&
                bytes[2] == 0x00 && bytes[3] == 0x00) ||
            String.fromCharCodes(bytes.sublist(0, 4)) == 'OTTO' ||
            String.fromCharCodes(bytes.sublist(0, 4)) == 'true');
    if (!isSfnt) {
      throw const FormatException('Selected file is not a valid OpenType/TrueType font.');
    }
    return bytes;
  }

  Future<void> _saveExport(Uint8List bytes, String suffix) =>
      _saveBytes(bytes, suggestedName: '$_baseName-$suffix.pdf');

  Future<void> _saveSplitParts(List<Uint8List> parts) async {
    for (var index = 0; index < parts.length; index++) {
      if (!mounted) return;
      await _saveExport(parts[index], 'part-${index + 1}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OFFYNEXTheme.canvas,
      appBar: AppBar(
        title: Text(widget.isBangla ? 'PDF সম্পাদনা' : 'PDF Editor'),
        backgroundColor: OFFYNEXTheme.canvas,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: PdfEditorView(
        bytes: widget.bytes,
        onSave: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-edited.pdf',
        ),
        onPickPdfToInsert: _pickPdfToInsert,
        onExportPages: (bytes) => _saveExport(bytes, 'pages'),
        onSplitPages: _saveSplitParts,
        imagePicker: _pickImage,
        formImagePicker: _pickFormImage,
        fontPicker: _pickFont,
        theme: const PdfEditorThemeData(
          compactWidth: 640,
          primary: Color(0xFF164A91),
        ),
      ),
    );
  }
}
, caseSensitive: false), '');
  }

  String _safePdfName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\\\/:*?"<>|]'), '_')
        .trim();
    final name = cleaned.isEmpty ? 'OFFYNEXBD' : cleaned;
    return name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf';
  }

  Future<void> _saveBytes(
    Uint8List bytes, {
    required String suggestedName,
  }) async {
    if (_saving || !mounted) return;
    PdfToDocumentService.validatePdfBytes(bytes);
    setState(() => _saving = true);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: widget.isBangla ? 'PDF সংরক্ষণ করুন' : 'Save PDF copy',
        fileName: _safePdfName(suggestedName),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(saved == null
              ? (widget.isBangla ? 'সংরক্ষণ বাতিল হয়েছে।' : 'Save cancelled.')
              : (widget.isBangla ? 'PDF কপি সংরক্ষণ হয়েছে।' : 'PDF copy saved.')),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (widget.isBangla ? 'PDF সংরক্ষণ ব্যর্থ: ' : 'PDF save failed: ') +
                  error.toString(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<Uint8List?> _pickPdfToInsert() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null ||
        length < 8 ||
        length > PdfToDocumentService.maxPdfBytes) {
      throw const FormatException('Inserted PDF must be between 8 bytes and 50 MB.');
    }
    final bytes = await file.readAsBytes();
    PdfToDocumentService.validatePdfBytes(bytes);
    return bytes;
  }

  Future<Uint8List?> _pickImage(BuildContext context) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null ||
        length < 1 ||
        length > PdfToDocumentService.maxWriterImageBytes) {
      throw const FormatException('Image must be between 1 byte and 15 MB.');
    }
    final bytes = await file.readAsBytes();
    if (!PdfToDocumentService.hasValidImageSignature(bytes, file.name)) {
      throw const FormatException('Image content does not match its file type.');
    }
    return bytes;
  }

  Future<Uint8List?> _pickFont(BuildContext context) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null || length < 12 || length > 20 * 1024 * 1024) {
      throw const FormatException('Font file must be between 12 bytes and 20 MB.');
    }
    final bytes = await file.readAsBytes();
    final isSfnt = bytes.length >= 4 &&
        ((bytes[0] == 0x00 && bytes[1] == 0x01 &&
                bytes[2] == 0x00 && bytes[3] == 0x00) ||
            String.fromCharCodes(bytes.sublist(0, 4)) == 'OTTO' ||
            String.fromCharCodes(bytes.sublist(0, 4)) == 'true');
    if (!isSfnt) {
      throw const FormatException('Selected file is not a valid OpenType/TrueType font.');
    }
    return bytes;
  }

  Future<void> _saveExport(Uint8List bytes, String suffix) =>
      _saveBytes(bytes, suggestedName: '$_baseName-$suffix.pdf');

  Future<void> _saveSplitParts(List<Uint8List> parts) async {
    for (var index = 0; index < parts.length; index++) {
      if (!mounted) return;
      await _saveExport(parts[index], 'part-${index + 1}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OFFYNEXTheme.canvas,
      appBar: AppBar(
        title: Text(widget.isBangla ? 'PDF সম্পাদনা' : 'PDF Editor'),
        backgroundColor: OFFYNEXTheme.canvas,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: PdfEditorView(
        bytes: widget.bytes,
        onSave: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-edited.pdf',
        ),
        onPickPdfToInsert: _pickPdfToInsert,
        onExportPages: (bytes) => _saveExport(bytes, 'pages'),
        onSplitPages: _saveSplitParts,
        imagePicker: _pickImage,
        fontPicker: _pickFont,
        theme: const PdfEditorThemeData(
          compactWidth: 640,
          primary: Color(0xFF164A91),
        ),
      ),
    );
  }
}
