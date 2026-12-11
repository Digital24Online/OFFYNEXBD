import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:printing/printing.dart';
import 'package:pdf_document/pdf_document.dart';

import 'pdf_to_document_service.dart';
import 'pdf_editor_screen.dart';
import '../../theme/offynex_theme.dart';

/// Read-only PDF preview with native print/share actions.
/// Editing and page-structure operations are deliberately not advertised here.
class PdfReaderScreen extends StatelessWidget {
  const PdfReaderScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.isBangla,
  });

  final Uint8List bytes;
  final String fileName;
  final bool isBangla;

  Future<void> _compareWith(BuildContext context) async {
    try {
      final selected = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (selected == null || !context.mounted) return;
      final length = selected.lengthSync() ?? await selected.length();
      if (length == null || length < 8 ||
          length > PdfToDocumentService.maxPdfBytes) {
        throw const FormatException('Comparison PDF is invalid or exceeds 50 MB.');
      }
      final other = await selected.readAsBytes();
      PdfToDocumentService.validatePdfBytes(other);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _PdfComparisonScreen(
            before: bytes,
            after: other,
            beforeName: fileName,
            afterName: selected.name,
            isBangla: isBangla,
          ),
        ),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (isBangla ? 'PDF তুলনা করা যায়নি: ' : 'PDF comparison failed: ') +
                  error.toString(),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openWithPassword(BuildContext context) async {
    final passwordController = TextEditingController();
    try {
      final password = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(isBangla ? 'PDF পাসওয়ার্ড' : 'PDF password'),
          content: TextField(
            controller: passwordController,
            autofocus: true,
            obscureText: true,
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
            decoration: InputDecoration(
              labelText: isBangla ? 'পাসওয়ার্ড লিখুন' : 'Enter password',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                passwordController.text,
              ),
              child: Text(isBangla ? 'খুলুন' : 'Open'),
            ),
          ],
        ),
      );
      if (password == null || !context.mounted) return;
      try {
        PdfDocument.open(bytes, password: password);
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                (isBangla ? 'পাসওয়ার্ড সঠিক নয় বা PDF সমর্থিত নয়: ' : 'Incorrect password or unsupported PDF: ') +
                    error.toString(),
              ),
            ),
          );
        }
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PdfEditorScreen(
            bytes: bytes,
            fileName: fileName,
            isBangla: isBangla,
            password: password,
          ),
        ),
      );
    } finally {
      passwordController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    PdfToDocumentService.validatePdfBytes(bytes);
    final safeName = fileName.trim().isEmpty ? 'OFFYNEXBD.pdf' : fileName;
    return Scaffold(
      backgroundColor: OFFYNEXTheme.canvas,
      appBar: AppBar(
        title: const Text('PDF Reader'),
        backgroundColor: OFFYNEXTheme.canvas,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: isBangla ? 'দুটি PDF তুলনা করুন' : 'Compare PDFs',
            icon: const Icon(Icons.compare_arrows),
            onPressed: () => _compareWith(context),
          ),
          IconButton(
            tooltip: isBangla ? 'PDF সম্পাদনা করুন' : 'Edit PDF',
            icon: const Icon(Icons.edit_document),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PdfEditorScreen(
                  bytes: bytes,
                  fileName: safeName,
                  isBangla: isBangla,
                ),
              ),
            ),
          ),
        ],
      ),
      body: PdfPreview(
        build: (_) async => bytes,
        pdfFileName: safeName,
        initialPageFormat: PdfPageFormat.a4,
        canChangePageFormat: false,
        canChangeOrientation: false,
        allowPrinting: true,
        allowSharing: true,
        useActions: true,
        loadingWidget: Center(
          child: Text(isBangla ? 'PDF প্রস্তুত হচ্ছে…' : 'Preparing PDF…'),
        ),
        onError: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (isBangla ? 'PDF খোলা যায়নি: ' : 'Could not open PDF: ') + error.toString(),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _openWithPassword(context),
                  icon: const Icon(Icons.lock_open),
                  label: Text(
                    isBangla ? 'পাসওয়ার্ড দিয়ে খুলুন' : 'Open with password',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class _PdfComparisonScreen extends StatelessWidget {
  const _PdfComparisonScreen({
    required this.before,
    required this.after,
    required this.beforeName,
    required this.afterName,
    required this.isBangla,
  });

  final Uint8List before;
  final Uint8List after;
  final String beforeName;
  final String afterName;
  final bool isBangla;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: OFFYNEXTheme.canvas,
        appBar: AppBar(
          title: Text(
            isBangla
                ? 'তুলনা: $beforeName / $afterName'
                : 'Compare: $beforeName / $afterName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: OFFYNEXTheme.canvas,
          surfaceTintColor: Colors.transparent,
        ),
        body: PdfComparisonView(
          before: before,
          after: after,
          initialMode: PdfComparisonMode.sideBySide,
          showNavigator: true,
        ),
      );
}
