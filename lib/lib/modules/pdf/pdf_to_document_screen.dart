import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../writer/writer_screen.dart';
import 'pdf_to_document_service.dart';
import 'pdf_reader_screen.dart';
import '../../theme/offynex_theme.dart';

class PdfToDocumentScreen extends StatefulWidget {
  const PdfToDocumentScreen({super.key, required this.isBangla});
  final bool isBangla;

  @override
  State<PdfToDocumentScreen> createState() => _PdfToDocumentScreenState();
}

class _PdfToDocumentScreenState extends State<PdfToDocumentScreen> {
  PdfConversionResult? result;
  String? sourceName;
  Map<String, dynamic>? savedDocument;
  Uint8List? sourcePdfBytes;
  String? error;
  bool busy = false;
  PdfOcrCancellationToken? _ocrCancelToken;
  ({int completed, int total})? _ocrProgress;

  Future<String?> _askPdfPassword() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(widget.isBangla ? 'PDF পাসওয়ার্ড' : 'PDF password'),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
            decoration: InputDecoration(
              labelText: widget.isBangla ? 'পাসওয়ার্ড লিখুন' : 'Enter password',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: Text(widget.isBangla ? 'খুলুন' : 'Open'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<String?> _askOcrPageSelection(int pageCount) async {
    final controller = TextEditingController();
    final selection = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(widget.isBangla ? 'OCR পৃষ্ঠা নির্বাচন' : 'Select OCR pages'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.isBangla
                ? 'ফাঁকা রাখলে সব স্ক্যান পৃষ্ঠা OCR হবে। উদাহরণ: 1-3,5'
                : 'Leave blank to OCR all scanned pages. Example: 1-3,5'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: widget.isBangla ? 'পৃষ্ঠা নম্বর/রেঞ্জ' : 'Page numbers/ranges',
                hintText: '1-3,5',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.isBangla
                  ? 'মোট $pageCount পৃষ্ঠা • একবারে সর্বোচ্চ ${PdfToDocumentService.maxScanPdfOcrPages} পৃষ্ঠা'
                  : '$pageCount pages • up to ${PdfToDocumentService.maxScanPdfOcrPages} pages per run',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(widget.isBangla ? 'চালিয়ে যান' : 'Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return selection;
  }

  Future<void> _convert() async {
    if (busy) return;
    final cancelToken = PdfOcrCancellationToken();
    setState(() {
      busy = true;
      error = null;
      result = null;
      _ocrCancelToken = cancelToken;
      _ocrProgress = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (!mounted) return;
      if (file == null) {
        setState(() {
          busy = false;
          _ocrCancelToken = null;
          _ocrProgress = null;
        });
        return;
      }
      final length = file.lengthSync() ?? await file.length();
      if (length == null || length == 0) {
        throw const FormatException('PDF ফাইলটি খালি।');
      }
      if (length > PdfToDocumentService.maxPdfBytes) {
        throw const FormatException('PDF-এর সর্বোচ্চ সাইজ ৫০ MB।');
      }
      final Uint8List bytes = await file.readAsBytes();
      var password = '';
      late int pageCount;
      try {
        pageCount = await PdfToDocumentService.readPageCount(bytes);
      } catch (_) {
        if (!mounted) return;
        final entered = await _askPdfPassword();
        if (entered == null || !mounted) {
          setState(() {
            busy = false;
            _ocrCancelToken = null;
            _ocrProgress = null;
          });
          return;
        }
        password = entered;
        pageCount = await PdfToDocumentService.readPageCount(
          bytes,
          password: password,
        );
      }
      if (!mounted) return;
      final pageInput = await _askOcrPageSelection(pageCount);
      if (!mounted) return;
      if (pageInput == null) {
        setState(() {
          busy = false;
          _ocrCancelToken = null;
          _ocrProgress = null;
        });
        return;
      }
      final selectedOcrPages =
          PdfToDocumentService.parseOcrPageSelection(pageInput, pageCount);
      final converted = await PdfToDocumentService.convert(
        bytes,
        sourceName: file.name,
        ocrCancelToken: cancelToken,
        ocrPageIndices: selectedOcrPages,
        password: password,
        onOcrProgress: (completed, total) {
          if (!mounted) return;
          setState(() => _ocrProgress = (
            completed: completed,
            total: total,
          ));
        },
      );
      final record = <String, dynamic>{
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'title': converted.title,
        'content': converted.writerDelta,
        'updated': DateTime.now().toIso8601String(),
        'source': 'pdf_import',
        'sourcePdfName': file.name,
        'conversion': {
          'pageCount': converted.pageCount,
          'imageCount': converted.imageCount,
          'ocrUsed': converted.ocrUsed,
          'ocrWarning': converted.ocrWarning,
          'ocrPageConfidence': converted.ocrPageConfidence.map(
            (index, score) => MapEntry(index.toString(), score),
          ),
        },
      };
      final documents = await loadDocuments();
      documents.add(record);
      await storeDocuments(documents);
      if (!mounted) return;
      setState(() {
        sourceName = file.name;
        sourcePdfBytes = bytes;
        savedDocument = record;
        result = converted;
        busy = false;
        _ocrCancelToken = null;
        _ocrProgress = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e is PdfOcrCancelledException
            ? (widget.isBangla ? 'OCR বাতিল করা হয়েছে।' : 'OCR cancelled.')
            : e.toString().replaceFirst('Exception: ', '');
        busy = false;
        _ocrCancelToken = null;
        _ocrProgress = null;
      });
    }
  }

  Future<void> _openPdfFile() async {
    if (busy) return;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (file == null || !mounted) return;
      final length = file.lengthSync() ?? await file.length();
      if (length == null || length == 0 || length > PdfToDocumentService.maxPdfBytes) {
        throw const FormatException('PDF must be between 1 byte and 50 MB.');
      }
      final bytes = await file.readAsBytes();
      PdfToDocumentService.validatePdfBytes(bytes);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PdfReaderScreen(
            bytes: bytes,
            fileName: file.name,
            isBangla: widget.isBangla,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _convertImage() async {
    if (busy) return;
    setState(() { busy = true; error = null; result = null; });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'tif', 'tiff'],
      );
      if (!mounted) return;
      if (file == null) { setState(() => busy = false); return; }
      final length = file.lengthSync() ?? await file.length();
      if (length == null || length == 0) throw const FormatException('ছবির ফাইলটি খালি।');
      if (length > 30 * 1024 * 1024) throw const FormatException('ছবির সর্বোচ্চ সাইজ ৩০ MB।');
      final Uint8List bytes = await file.readAsBytes();
      final converted = await PdfToDocumentService.convertImage(bytes, sourceName: file.name);
      final record = <String, dynamic>{
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'title': converted.title,
        'content': converted.writerDelta,
        'updated': DateTime.now().toIso8601String(),
        'source': 'image_import',
        'sourceImageName': file.name,
        'conversion': {
          'pageCount': converted.pageCount,
          'imageCount': 1,
          'ocrUsed': true,
          'ocrPageConfidence': converted.ocrPageConfidence.map(
            (index, score) => MapEntry(index.toString(), score),
          ),
          'ocrWarning': converted.ocrWarning,
        },
      };
      final documents = await loadDocuments();
      documents.add(record);
      await storeDocuments(documents);
      if (!mounted) return;
      setState(() {
        sourceName = file.name;
        sourcePdfBytes = null;
        savedDocument = record;
        result = converted;
        busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString().replaceFirst('Exception: ', ''); busy = false; });
    }
  }

  Future<void> _correctOcrText() async {
    final current = result;
    if (current == null || current.ocrPages.isEmpty || busy) return;
    final controllers = <int, TextEditingController>{
      for (final entry in current.ocrPages.entries)
        entry.key: TextEditingController(text: entry.value.text),
    };
    try {
      final corrected = await showDialog<Map<int, String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(widget.isBangla ? 'OCR লেখা সংশোধন' : 'Correct OCR text'),
          content: SizedBox(
            width: 560,
            height: 440,
            child: ListView(
              children: current.ocrPages.entries.map((entry) {
                final label = entry.key < 0
                    ? (widget.isBangla ? 'PDF-এর এমবেডেড ছবি' : 'Embedded PDF images')
                    : (widget.isBangla
                        ? 'পৃষ্ঠা ${entry.key + 1}'
                        : 'Page ${entry.key + 1}');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: controllers[entry.key],
                        minLines: 3,
                        maxLines: 8,
                        keyboardType: TextInputType.multiline,
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          hintText: widget.isBangla
                              ? 'OCR লেখা এখানে সংশোধন করুন'
                              : 'Edit recognized text here',
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                controllers.map((key, controller) => MapEntry(key, controller.text)),
              ),
              child: Text(widget.isBangla ? 'সংশোধন সংরক্ষণ' : 'Apply corrections'),
            ),
          ],
        ),
      );
      if (!mounted || corrected == null) return;
      setState(() => busy = true);
      final updated = await PdfToDocumentService.applyOcrCorrections(
        current,
        corrected,
      );
      final updatedRecord = savedDocument == null
          ? null
          : Map<String, dynamic>.from(savedDocument!);
      if (updatedRecord != null) {
        updatedRecord['content'] = updated.writerDelta;
        updatedRecord['updated'] = DateTime.now().toIso8601String();
        final conversion = updatedRecord['conversion'];
        updatedRecord['conversion'] = <String, dynamic>{
          if (conversion is Map) ...Map<String, dynamic>.from(conversion),
          'ocrWarning': updated.ocrWarning,
          'ocrUsed': updated.ocrUsed,
          'ocrPageConfidence': updated.ocrPageConfidence.map(
            (index, score) => MapEntry(index.toString(), score),
          ),
        };
        final documents = await loadDocuments();
        final index = documents.indexWhere(
          (item) => item['id'] == updatedRecord['id'],
        );
        if (index >= 0) {
          documents[index] = updatedRecord;
          await storeDocuments(documents);
        }
      }
      if (!mounted) return;
      setState(() {
        result = updated;
        if (updatedRecord != null) savedDocument = updatedRecord;
        busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.isBangla
              ? 'সংশোধিত OCR লেখা Writer ও DOCX-এ প্রয়োগ হয়েছে।'
              : 'Corrected OCR text applied to Writer and DOCX.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('OCR correction failed: $error')),
        );
      }
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<void> _saveDocx() async {
    final value = result;
    if (value == null || busy) return;
    setState(() => busy = true);
    try {
      final name = value.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final saved = await FilePicker.saveFile(
        dialogTitle: widget.isBangla ? 'Word ডকুমেন্ট সংরক্ষণ করুন' : 'Save Word document',
        fileName: '${name.isEmpty ? 'Converted Document' : name}.docx',
        bytes: value.docxBytes,
        mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved == null
            ? (widget.isBangla ? 'সংরক্ষণ বাতিল হয়েছে।' : 'Save cancelled.')
            : (widget.isBangla ? 'DOCX সংরক্ষণ হয়েছে।' : 'DOCX saved.')),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('DOCX save failed: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openPdfPreview() async {
    final bytes = sourcePdfBytes;
    if (bytes == null || sourceName == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfReaderScreen(
          bytes: bytes,
          fileName: sourceName!,
          isBangla: widget.isBangla,
        ),
      ),
    );
  }

  Future<void> _openWriter() async {
    final value = result;
    if (value == null) return;
    // Open the exact record created by this conversion. Matching by filename
    // could accidentally open an older document with the same filename.
    final doc = savedDocument ??
        <String, dynamic>{
          'id': DateTime.now().microsecondsSinceEpoch.toString(),
          'title': value.title,
          'content': value.writerDelta,
        };
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => WriterEditorScreen(document: doc, isBangla: widget.isBangla)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bn = widget.isBangla;
    return Scaffold(
      backgroundColor: OFFYNEXTheme.canvas,
      appBar: AppBar(
        backgroundColor: OFFYNEXTheme.canvas,
        surfaceTintColor: Colors.transparent,
        title: Text(bn ? 'PDF থেকে Document' : 'PDF to Document', style: const TextStyle(color: OFFYNEXTheme.ink, fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: OFFYNEXTheme.border)), child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.picture_as_pdf, size: 42, color: Color(0xFFE34B50)),
              const SizedBox(height: 12),
              Text(
                bn ? 'PDF-এর লেখা, ছবি ও শনাক্তযোগ্য টেবিল থেকে সম্পাদনাযোগ্য ডকুমেন্ট তৈরি করুন।'
                   : 'Create an editable document from PDF text, images and detected tables.',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(bn
                  ? 'স্ক্যান করা PDF হলে বাংলা ও ইংরেজি OCR চেষ্টা করা হবে।'
                  : 'Bengali and English OCR is attempted for scanned PDFs.'),
              const SizedBox(height: 16),
              Wrap(spacing: 10, runSpacing: 10, children: [
                FilledButton.icon(
                  onPressed: busy ? null : _convert,
                  icon: const Icon(Icons.text_snippet_outlined),
                  label: Text(bn ? 'রূপান্তর করুন' : 'Convert PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : _openPdfFile,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(bn ? 'PDF খুলুন' : 'Open PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : _convertImage,
                  icon: const Icon(Icons.image_search),
                  label: Text(bn ? 'ছবি থেকে Document' : 'Image to Document'),
                ),
              ]),
            ]),
          )),
          if (busy) Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 10),
              Text(_ocrProgress == null
                  ? (bn ? 'PDF বিশ্লেষণ ও রূপান্তর হচ্ছে…' : 'Analyzing and converting PDF…')
                  : (bn
                      ? 'OCR পৃষ্ঠা ${_ocrProgress!.completed}/${_ocrProgress!.total}'
                      : 'OCR page ${_ocrProgress!.completed}/${_ocrProgress!.total}')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _ocrCancelToken == null
                    ? null
                    : () => _ocrCancelToken!.cancel(),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(bn ? 'OCR বাতিল' : 'Cancel OCR'),
              ),
            ]),
          ),
          if (error != null) Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(padding: const EdgeInsets.all(14), child: Text(error!)),
          ),
          if (result != null) Card(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: OFFYNEXTheme.border)), child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.check_circle, color: Colors.green),
                const SizedBox(width: 8),
                Text(bn ? 'রূপান্তর সম্পন্ন' : 'Conversion complete',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ]),
              const SizedBox(height: 8),
              Text(sourceName ?? ''),
              Text('${bn ? 'পৃষ্ঠা' : 'Pages'}: ${result!.pageCount}  •  ${bn ? 'ছবি' : 'Images'}: ${result!.imageCount}'),
              Text(result!.ocrUsed
                  ? (bn ? 'বাংলা/ইংরেজি OCR ব্যবহার হয়েছে' : 'Bengali/English OCR used')
                  : (bn ? 'PDF-এর বিদ্যমান লেখা ব্যবহার হয়েছে' : 'Embedded PDF text used')),
              if (result!.ocrPageConfidence.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: result!.ocrPageConfidence.entries.map((entry) {
                      final confidence = entry.value;
                      final pageLabel = entry.key < 0
                          ? (bn ? 'এমবেডেড ছবি' : 'Embedded image')
                          : (bn ? 'পৃষ্ঠা ${entry.key + 1}' : 'Page ${entry.key + 1}');
                      final label = confidence == null
                          ? '$pageLabel: N/A'
                          : '$pageLabel: ${confidence.toStringAsFixed(0)}%';
                      return Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(label),
                      );
                    }).toList(growable: false),
                  ),
                ),
              if (result!.ocrWarning != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(result!.ocrWarning!, style: const TextStyle(color: Colors.deepOrange)),
              ),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, children: [
                if (sourcePdfBytes != null)
                  OutlinedButton.icon(
                    onPressed: busy ? null : _openPdfPreview,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(bn ? 'PDF দেখুন' : 'View PDF'),
                  ),
                FilledButton.icon(
                  onPressed: busy ? null : _openWriter,
                  icon: const Icon(Icons.edit_document),
                  label: Text(bn ? 'Writer-এ খুলুন' : 'Open in Writer'),
                ),
                if (result!.ocrPages.isNotEmpty)
                  OutlinedButton.icon(
                    key: const ValueKey('pdf-correct-ocr-text'),
                    onPressed: busy ? null : _correctOcrText,
                    icon: const Icon(Icons.spellcheck),
                    label: Text(bn ? 'OCR লেখা সংশোধন' : 'Correct OCR text'),
                  ),
                OutlinedButton.icon(
                  onPressed: busy ? null : _saveDocx,
                  icon: const Icon(Icons.download),
                  label: const Text('Save DOCX'),
                ),
              ]),
              const SizedBox(height: 10),
              Text(
                bn ? 'মূল PDF অপরিবর্তিত থাকবে। জটিল কলাম বা টেবিলের বিন্যাস Writer-এ যাচাই করুন।'
                   : 'The original PDF remains unchanged. Review complex columns and tables in Writer.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
          )),
        ],
      ),
    );
  }
}
