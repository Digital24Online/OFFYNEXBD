import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_secure_storage/dart_pdf_editor_secure_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart'
    show PdfCompressor, PdfCompressionPreset, PdfDocument, PdfFormField , PdfOutlineItem, PdfRect, PdfSignatureAppearance, PdfSigningIdentity, validatePdfA;

import '../../theme/offynex_theme.dart';
import 'pdf_batch_processing_service.dart';
import 'pdf_to_document_service.dart';

/// Full PDF editing workspace. Edits remain in an in-memory revision until
/// the user chooses Save; the imported source file is never overwritten.
class PdfEditorScreen extends StatefulWidget {
  const PdfEditorScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.isBangla,
    this.password = '',
  });

  final Uint8List bytes;
  final String fileName;
  final bool isBangla;
  final String password;

  @override
  State<PdfEditorScreen> createState() => _PdfEditorScreenState();
}

class _PdfEditorScreenState extends State<PdfEditorScreen> {
  bool _saving = false;
  late final SecureIdentityStore _identities = SecureIdentityStore(
    keyPrefix: 'com.offynexbd.pdf.signing_identity.',
  );
  late final SecureFormSecretStore _formSecrets = SecureFormSecretStore(
    keyPrefix: 'com.offynexbd.pdf.form_secret.',
  );
  late final PdfEditingController _editing = PdfEditingController(
    widget.bytes,
    password: widget.password,
    formSecretStore: _formSecrets,
  );

  @override
  void dispose() {
    _editing.dispose();
    super.dispose();
  }

  Future<PdfSigningIdentity?> _signingIdentity(
    BuildContext dialogContext,
  ) async {
    for (final id in await _identities.ids()) {
      final identity = await _identities.load(id);
      if (identity != null) return identity;
    }
    if (!mounted || !dialogContext.mounted) return null;
    return showCreateSigningIdentityDialog(
      dialogContext,
      store: _identities,
    );
  }

  List<_PdfBookmarkEntry> _bookmarkEntries() {
    final entries = <_PdfBookmarkEntry>[];
    void walk(List<PdfOutlineItem> items, List<int> parentPath, int level) {
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        final path = <int>[...parentPath, index];
        entries.add(_PdfBookmarkEntry(
          title: item.title,
          path: path,
          level: level,
        ));
        walk(item.children, path, level + 1);
      }
    }
    walk(_editing.outline.items, const [], 0);
    return entries;
  }

  Future<({String title, int page})?> _bookmarkPrompt(
    BuildContext context, {
    String title = '',
    int? page = 1,
  }) async {
    final titleController = TextEditingController(text: title);
    final pageController = TextEditingController(text: page?.toString() ?? '');
    try {
      return await showDialog<({String title, int page})>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(widget.isBangla ? 'বুকমার্ক সম্পাদনা' : 'Bookmark'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: widget.isBangla ? 'বুকমার্কের নাম' : 'Bookmark title',
                  ),
                ),
                TextField(
                  controller: pageController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: widget.isBangla ? 'পৃষ্ঠা নম্বর' : 'Page number',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final nextTitle = titleController.text.trim();
                final pageText = pageController.text.trim();
                final nextPage = pageText.isEmpty ? null : int.tryParse(pageText);
                if (nextTitle.isEmpty ||
                    (pageText.isNotEmpty &&
                        (nextPage == null ||
                            nextPage < 1 ||
                            nextPage > _editing.document.pageCount))) {
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  (title: nextTitle, page: nextPage ?? 0),
                );
              },
              child: Text(widget.isBangla ? 'সংরক্ষণ' : 'Save'),
            ),
          ],
        ),
      );
    } finally {
      titleController.dispose();
      pageController.dispose();
    }
  }

  Future<void> _manageBookmarks(BuildContext dialogContext) async {
    await showDialog<void>(
      context: dialogContext,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final entries = _bookmarkEntries();
          return AlertDialog(
            title: Text(widget.isBangla ? 'PDF বুকমার্ক' : 'PDF bookmarks'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(
                children: [
                  Expanded(
                    child: entries.isEmpty
                        ? Center(
                            child: Text(widget.isBangla
                                ? 'এখনো কোনো বুকমার্ক নেই।'
                                : 'No bookmarks yet.'),
                          )
                        : ListView.builder(
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              return Padding(
                                padding: EdgeInsets.only(left: entry.level * 14.0),
                                child: ListTile(
                                  dense: true,
                                  leading: const Icon(Icons.bookmark_outline),
                                  title: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  trailing: Wrap(
                                    spacing: 0,
                                    children: [
                                      IconButton(
                                        tooltip: widget.isBangla ? 'সম্পাদনা' : 'Edit',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () async {
                                          final updated = await _bookmarkPrompt(
                                            context,
                                            title: entry.title,
                                            page: null,
                                          );
                                          if (updated == null) return;
                                          final changed = _editing.editBookmark(
                                            entry.path,
                                            title: updated.title,
                                            pageIndex: updated.page > 0 ? updated.page - 1 : null,
                                          );
                                          if (changed) setDialogState(() {});
                                        },
                                      ),
                                      IconButton(
                                        tooltip: widget.isBangla ? 'মুছুন' : 'Delete',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () async {
                                          final confirmed = await showDialog<bool>(
                                            context: context,
                                            builder: (confirmContext) => AlertDialog(
                                              title: Text(widget.isBangla ? 'বুকমার্ক মুছবেন?' : 'Delete bookmark?'),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(confirmContext, false),
                                                  child: Text(widget.isBangla ? 'না' : 'Cancel'),
                                                ),
                                                FilledButton(
                                                  onPressed: () => Navigator.pop(confirmContext, true),
                                                  child: Text(widget.isBangla ? 'মুছুন' : 'Delete'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirmed == true &&
                                              _editing.deleteBookmark(entry.path)) {
                                            setDialogState(() {});
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final created = await _bookmarkPrompt(context);
                        if (created == null) return;
                        if (_editing.addBookmark(
                          created.title,
                          pageIndex: created.page - 1,
                        )) {
                          setDialogState(() {});
                        }
                      },
                      icon: const Icon(Icons.add),
                      label: Text(widget.isBangla ? 'বুকমার্ক যোগ' : 'Add bookmark'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(widget.isBangla ? 'বন্ধ' : 'Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _compressCopy(BuildContext dialogContext) async {
    if (_saving || !mounted) return;
    final preset = await showDialog<PdfCompressionPreset>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: Text(widget.isBangla ? 'PDF সাইজ কমান' : 'Reduce PDF size'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(widget.isBangla ? 'Lossless — গুণমান অপরিবর্তিত' : 'Lossless — preserve quality'),
              onTap: () => Navigator.pop(context, PdfCompressionPreset.lossless),
            ),
            ListTile(
              leading: const Icon(Icons.phone_android),
              title: Text(widget.isBangla ? 'Screen — ছোট ফাইল' : 'Screen — smallest file'),
              onTap: () => Navigator.pop(context, PdfCompressionPreset.screen),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(widget.isBangla ? 'eBook — মাঝারি মান' : 'eBook — balanced'),
              onTap: () => Navigator.pop(context, PdfCompressionPreset.ebook),
            ),
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: Text(widget.isBangla ? 'Print — উচ্চ মান' : 'Print — high quality'),
              onTap: () => Navigator.pop(context, PdfCompressionPreset.printer),
            ),
          ],
        ),
      ),
    );
    if (preset == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final originalBytes = _editing.bytes;
      final optimized = PdfCompressor.optimize(
        PdfDocument.open(originalBytes),
        options: preset.options,
      );
      final reducedBytes = optimized.bytes;
      if (reducedBytes.length >= originalBytes.length) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(widget.isBangla
                  ? 'এই PDF আর ছোট করা যায়নি।'
                  : 'This PDF is already optimised.'),
            ),
          );
        }
        return;
      }
      final savedBytes = optimized.bytesSaved;
      final percent = (optimized.savingsFraction * 100).toStringAsFixed(1);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(widget.isBangla
              ? 'কমপ্রেশন ফলাফল'
              : 'Compression comparison'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.isBangla
                  ? 'মূল ফাইল: ${(originalBytes.length / 1024).toStringAsFixed(1)} KB'
                  : 'Original: ${(originalBytes.length / 1024).toStringAsFixed(1)} KB'),
              Text(widget.isBangla
                  ? 'নতুন ফাইল: ${(reducedBytes.length / 1024).toStringAsFixed(1)} KB'
                  : 'Compressed: ${(reducedBytes.length / 1024).toStringAsFixed(1)} KB'),
              Text(widget.isBangla
                  ? 'সাশ্রয়: ${(savedBytes / 1024).toStringAsFixed(1)} KB ($percent%)'
                  : 'Saved: ${(savedBytes / 1024).toStringAsFixed(1)} KB ($percent%)'),
              const SizedBox(height: 10),
              Text(widget.isBangla
                  ? 'নির্বাচিত প্রিসেট: ${preset.name}. কমপ্রেশনের ধরন অনুযায়ী ছবি/রেজোলিউশনের মান পরিবর্তিত হতে পারে।'
                  : 'Preset: ${preset.name}. Image resolution or quality may change according to the selected preset.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(widget.isBangla ? 'কপি সংরক্ষণ' : 'Save compressed copy'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _saving = false);
      await _saveBytes(
        reducedBytes,
        suggestedName: '$_baseName-compressed.pdf',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.isBangla
                ? '${(savedBytes / 1024).toStringAsFixed(1)} KB কমেছে ($percent%)'
                : '${(savedBytes / 1024).toStringAsFixed(1)} KB saved ($percent%)'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (widget.isBangla ? 'PDF কমপ্রেস ব্যর্থ: ' : 'PDF compression failed: ') +
                  error.toString(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editMetadata(BuildContext dialogContext) async {
    final current = _editing.document.info;
    final title = TextEditingController(text: current['Title'] ?? '');
    final author = TextEditingController(text: current['Author'] ?? '');
    final subject = TextEditingController(text: current['Subject'] ?? '');
    final keywords = TextEditingController(text: current['Keywords'] ?? '');
    final creator = TextEditingController(text: current['Creator'] ?? '');
    final producer = TextEditingController(text: current['Producer'] ?? '');
    try {
      final updated = await showDialog<Map<String, String>>(
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(widget.isBangla ? 'PDF তথ্য সম্পাদনা' : 'Edit PDF metadata'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: title, decoration: InputDecoration(labelText: widget.isBangla ? 'শিরোনাম' : 'Title')),
                  TextField(controller: author, decoration: InputDecoration(labelText: widget.isBangla ? 'লেখক' : 'Author')),
                  TextField(controller: subject, decoration: InputDecoration(labelText: widget.isBangla ? 'বিষয়' : 'Subject')),
                  TextField(controller: keywords, decoration: InputDecoration(labelText: widget.isBangla ? 'কীওয়ার্ড' : 'Keywords')),
                  TextField(controller: creator, decoration: InputDecoration(labelText: widget.isBangla ? 'তৈরিকারী' : 'Creator')),
                  TextField(controller: producer, decoration: InputDecoration(labelText: widget.isBangla ? 'প্রস্তুতকারক' : 'Producer')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                <String, String>{
                  'title': title.text.trim(),
                  'author': author.text.trim(),
                  'subject': subject.text.trim(),
                  'keywords': keywords.text.trim(),
                  'creator': creator.text.trim(),
                  'producer': producer.text.trim(),
                },
              ),
              child: Text(widget.isBangla ? 'সংরক্ষণ' : 'Apply'),
            ),
          ],
        ),
      );
      if (updated == null || !mounted) return;
      final changed = _editing.apply((editor) => editor.setInfo(
        title: updated['title'],
        author: updated['author'],
        subject: updated['subject'],
        keywords: updated['keywords'],
        creator: updated['creator'],
        producer: updated['producer'],
      ));
      if (changed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.isBangla ? 'PDF তথ্য হালনাগাদ হয়েছে।' : 'PDF metadata updated.')),
        );
      }
    } finally {
      title.dispose();
      author.dispose();
      subject.dispose();
      keywords.dispose();
      creator.dispose();
      producer.dispose();
    }
  }

  Future<PdfDigitalSignatureIdentity?> _pickExternalSigningIdentity() async {
    final keyFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pem', 'der', 'key'],
    );
    if (keyFile == null || !mounted) return null;
    final keyLength = keyFile.lengthSync() ?? await keyFile.length();
    if (keyLength == null || keyLength == 0 || keyLength > 2 * 1024 * 1024) {
      throw const FormatException('Private key file must be between 1 byte and 2 MB.');
    }
    final certificateFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pem', 'der', 'crt', 'cer'],
    );
    if (certificateFile == null || !mounted) return null;
    final certificateLength =
        certificateFile.lengthSync() ?? await certificateFile.length();
    if (certificateLength == null ||
        certificateLength == 0 ||
        certificateLength > 4 * 1024 * 1024) {
      throw const FormatException('Certificate file must be between 1 byte and 4 MB.');
    }
    final privateKey = await keyFile.readAsBytes();
    final certificate = await certificateFile.readAsBytes();
    if (privateKey.isEmpty || certificate.isEmpty) {
      throw const FormatException('Private key or certificate file is empty.');
    }
    // Keys are read into memory only; this flow never persists private-key bytes.
    return PdfDigitalSignatureIdentity.fromFiles(
      privateKey: privateKey,
      certificates: [certificate],
    );
  }

  Future<void> _placeDigitalSignature(
    BuildContext dialogContext, {
    required int pageIndex,
    required PdfRect pageRect,
  }) async {
    try {
      final method = await showDialog<String>(
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(widget.isBangla ? 'ডিজিটাল স্বাক্ষর' : 'Digital signature'),
          content: Text(widget.isBangla
              ? 'নিজস্ব স্বাক্ষর অথবা PEM/DER সার্টিফিকেট দিয়ে স্বাক্ষর করুন।'
              : 'Sign with a self-signed identity or an imported PEM/DER certificate.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'self'),
              child: Text(widget.isBangla ? 'নিজস্ব স্বাক্ষর' : 'Self-signed'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'external'),
              child: Text(widget.isBangla ? 'সার্টিফিকেট আমদানি' : 'Import certificate'),
            ),
          ],
        ),
      );
      if (method == null || !mounted || !dialogContext.mounted) return;
      final appearance = PdfSignatureAppearance(
        page: pageIndex,
        rect: pageRect,
      );
      final bool signed;
      if (method == 'external') {
        final identity = await _pickExternalSigningIdentity();
        if (identity == null || !mounted) return;
        signed = await _editing.addDigitalSignature(
          identity,
          appearance: appearance,
          reason: 'Signed with imported certificate',
        );
      } else {
        final identity = await _signingIdentity(dialogContext);
        if (identity == null || !mounted) return;
        signed = await _editing.addSelfSignedSignature(
          identity,
          appearance: appearance,
        );
      }
      if (signed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.isBangla
                ? 'ডিজিটাল স্বাক্ষর যোগ হয়েছে।'
                : 'Digital signature added.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (widget.isBangla
                      ? 'ডিজিটাল স্বাক্ষর ব্যর্থ: '
                      : 'Digital signature failed: ') +
                  error.toString(),
            ),
          ),
        );
      }
    }
  }

  String get _baseName {
    final name = widget.fileName.trim().isEmpty
        ? 'OFFYNEXBD'
        : widget.fileName.trim();
    return name.toLowerCase().endsWith('.pdf')
        ? name.substring(0, name.length - 4)
        : name;
  }

  String _safePdfName(String value) {
    var cleaned = value.trim();
    for (final code in const [47, 92, 58, 42, 63, 34, 60, 62, 124]) {
      cleaned = cleaned.replaceAll(String.fromCharCode(code), '_');
    }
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
      throw const FormatException(
        'Inserted PDF must be between 8 bytes and 50 MB.',
      );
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
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(widget.isBangla ? 'ফন্ট নির্বাচন' : 'Choose font'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.font_download_outlined),
              title: const Text('Noto Sans Bengali'),
              onTap: () => Navigator.pop(dialogContext, 'bengali-sans'),
            ),
            ListTile(
              leading: const Icon(Icons.font_download_outlined),
              title: const Text('Noto Serif Bengali'),
              onTap: () => Navigator.pop(dialogContext, 'bengali-serif'),
            ),
            ListTile(
              leading: const Icon(Icons.font_download_outlined),
              title: const Text('Noto Sans'),
              onTap: () => Navigator.pop(dialogContext, 'latin'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: Text(widget.isBangla ? 'নিজস্ব TTF/OTF ফন্ট' : 'Browse TTF/OTF font'),
              onTap: () => Navigator.pop(dialogContext, 'file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return null;
    if (choice != 'file') {
      final asset = switch (choice) {
        'bengali-serif' => 'assets/fonts/NotoSerifBengali.ttf',
        'latin' => 'assets/fonts/NotoSans.ttf',
        _ => 'assets/fonts/NotoSansBengali.ttf',
      };
      final data = await rootBundle.load(asset);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length == null || length < 12 || length > 20 * 1024 * 1024) {
      throw const FormatException(
        'Font file must be between 12 bytes and 20 MB.',
      );
    }
    final bytes = await file.readAsBytes();
    final signature = String.fromCharCodes(bytes.take(4));
    final isSfnt = bytes.length >= 4 &&
        ((bytes[0] == 0x00 &&
                bytes[1] == 0x01 &&
                bytes[2] == 0x00 &&
                bytes[3] == 0x00) ||
            signature == 'OTTO' ||
            signature == 'true' ||
            signature == 'typ1');
    if (!isSfnt) {
      throw const FormatException(
        'Selected file is not a valid OpenType/TrueType font.',
      );
    }
    return bytes;
  }

  Future<void> _saveExport(Uint8List bytes, String suffix) =>
      _saveBytes(bytes, suggestedName: '$_baseName-$suffix.pdf');

  Future<void> _validatePdfA(BuildContext dialogContext) async {
    try {
      final report = validatePdfA(_editing.document, part: 2, level: 'B');
      if (!mounted || !dialogContext.mounted) return;
      await showDialog<void>(
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(widget.isBangla
              ? 'PDF/A-2b কাঠামোগত যাচাই'
              : 'PDF/A-2b structural check'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: SelectableText(
                '${report.summary()}\\n'
                '${widget.isBangla
                    ? 'এটি স্বয়ংক্রিয় কাঠামোগত প্রাক-যাচাই; আনুষ্ঠানিক PDF/A সার্টিফিকেশন নয়।'
                    : 'This is an automated structural preflight, not formal PDF/A certification.'}',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.isBangla ? 'বন্ধ করুন' : 'Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(
          (widget.isBangla ? 'PDF/A যাচাই ব্যর্থ: ' : 'PDF/A check failed: ') +
              error.toString(),
        )),
      );
    }
  }

  Future<void> _batchMerge(BuildContext dialogContext) async {
    try {
      final selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        allowMultiple: true,
      );
      if (!mounted || !dialogContext.mounted || selection.isEmpty) return;
      if (selection.length < 2) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.isBangla
              ? 'একসাথে মার্জ করতে অন্তত ২টি PDF নির্বাচন করুন।'
              : 'Select at least two PDFs to batch merge.')),
        );
        return;
      }
      if (selection.length > PdfBatchProcessingService.maxFiles) {
        throw FormatException(
          'Select no more than ${PdfBatchProcessingService.maxFiles} PDFs per batch.',
        );
      }
      setState(() => _saving = true);
      final documents = <Uint8List>[];
      var totalBytes = 0;
      for (final file in selection) {
        final fileLength = file.lengthSync() ?? await file.length();
        if (fileLength == null ||
            fileLength < 8 ||
            fileLength > PdfToDocumentService.maxPdfBytes) {
          throw FormatException('Invalid or oversized PDF: ${file.name}');
        }
        totalBytes += fileLength;
        if (totalBytes > PdfBatchProcessingService.maxTotalBytes) {
          throw const FormatException('Combined PDFs exceed the 200 MB batch limit.');
        }
        final bytes = await file.readAsBytes();
        if (bytes.length != fileLength) {
          throw FormatException('Could not read the complete PDF: ${file.name}');
        }
        PdfToDocumentService.validatePdfBytes(bytes);
        documents.add(bytes);
      }
      final merged = PdfBatchProcessingService.merge(documents);
      if (!mounted) return;
      // _saveBytes owns the saving flag; release the batch-work lock first.
      setState(() => _saving = false);
      await _saveBytes(
        merged,
        suggestedName: '$_baseName-batch-merged.pdf',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            (widget.isBangla ? 'Batch PDF merge ব্যর্থ: ' : 'Batch PDF merge failed: ') +
                error.toString(),
          )),
        );
      }
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  Future<void> _batchCompress(BuildContext dialogContext) async {
    if (_saving) return;
    final preset = await showDialog<PdfCompressionPreset>(
      context: dialogContext,
      builder: (context) => AlertDialog(
        title: Text(widget.isBangla ? 'Batch কমপ্রেশন প্রিসেট' : 'Batch compression preset'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: const Text('Lossless'), onTap: () => Navigator.pop(context, PdfCompressionPreset.lossless)),
            ListTile(title: const Text('Screen'), onTap: () => Navigator.pop(context, PdfCompressionPreset.screen)),
            ListTile(title: const Text('eBook'), onTap: () => Navigator.pop(context, PdfCompressionPreset.ebook)),
            ListTile(title: const Text('Print'), onTap: () => Navigator.pop(context, PdfCompressionPreset.printer)),
          ],
        ),
      ),
    );
    if (preset == null || !mounted || !dialogContext.mounted) return;
    try {
      final selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        allowMultiple: true,
      );
      if (!mounted || !dialogContext.mounted || selection.isEmpty) return;
      if (selection.length > PdfBatchProcessingService.maxFiles) {
        throw FormatException('Select no more than ${PdfBatchProcessingService.maxFiles} PDFs per batch.');
      }
      setState(() => _saving = true);
      final documents = <Uint8List>[];
      final names = <String>[];
      var totalBytes = 0;
      for (final file in selection) {
        final length = file.lengthSync() ?? await file.length();
        if (length == null || length < 8 || length > PdfToDocumentService.maxPdfBytes) {
          throw FormatException('Invalid or oversized PDF: ${file.name}');
        }
        totalBytes += length;
        if (totalBytes > PdfBatchProcessingService.maxTotalBytes) {
          throw const FormatException('Combined PDFs exceed the 200 MB batch limit.');
        }
        final bytes = await file.readAsBytes();
        if (bytes.length != length) throw FormatException('Could not read complete PDF: ${file.name}');
        PdfToDocumentService.validatePdfBytes(bytes);
        documents.add(bytes);
        names.add(file.name.replaceFirst(RegExp(r'\.pdf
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
        toolbarTrailing: [
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF সাইজ কমান' : 'Compress PDF',
            icon: const Icon(Icons.compress),
            onPressed: () => _compressCopy(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'বুকমার্ক পরিচালনা' : 'Manage bookmarks',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => _manageBookmarks(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF তথ্য' : 'Document metadata',
            icon: const Icon(Icons.description_outlined),
            onPressed: () => _editMetadata(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF/A যাচাই' : 'Validate PDF/A-2b',
            icon: const Icon(Icons.verified_outlined),
            onPressed: () => _validatePdfA(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'একাধিক PDF কমপ্রেস' : 'Batch compress PDFs',
            icon: const Icon(Icons.compress_outlined),
            onPressed: () => _batchCompress(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'একাধিক PDF ভাগ' : 'Batch split PDFs',
            icon: const Icon(Icons.call_split),
            onPressed: () => _batchSplit(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'একাধিক PDF মার্জ' : 'Batch merge PDFs',
            icon: const Icon(Icons.library_add),
            onPressed: () => _batchMerge(context),
          ),
        ],
        controller: _editing,
        documentId: widget.fileName,
        onSave: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-edited.pdf',
        ),
        onSaveAs: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-copy.pdf',
        ),
        alwaysAllowSave: true,
        onPlaceSignature: _placeDigitalSignature,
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


class _PdfBookmarkEntry {
  const _PdfBookmarkEntry({
    required this.title,
    required this.path,
    required this.level,
  });

  final String title;
  final List<int> path;
  final int level;
}
, caseSensitive: false), ''));
      }
      final results = PdfBatchProcessingService.compress(documents, preset: preset);
      if (!mounted) return;
      setState(() => _saving = false);
      var savedCount = 0;
      var unchangedCount = 0;
      for (var index = 0; index < results.length; index++) {
        if (!mounted) return;
        final result = results[index];
        if (!result.reduced) {
          unchangedCount++;
          continue;
        }
        await _saveBytes(result.compressedBytes, suggestedName: '${names[index]}-compressed.pdf');
        savedCount++;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(widget.isBangla
              ? 'Batch সম্পন্ন: $savedCountটি কমেছে, $unchangedCountটি অপরিবর্তিত।'
              : 'Batch complete: $savedCount compressed, $unchangedCount unchanged.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text((widget.isBangla ? 'Batch কমপ্রেশন ব্যর্থ: ' : 'Batch compression failed: ') + error.toString()),
        ));
      }
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }
  Future<void> _batchSplit(BuildContext dialogContext) async {
    if (_saving) return;
    final rangeController = TextEditingController();
    String? ranges;
    try {
      ranges = await showDialog<String>(
        context: dialogContext,
        builder: (context) => AlertDialog(
          title: Text(widget.isBangla ? 'একাধিক PDF পৃষ্ঠা ভাগ' : 'Batch split PDFs'),
          content: TextField(
            controller: rangeController,
            autofocus: true,
            decoration: InputDecoration(
              labelText: widget.isBangla ? 'পৃষ্ঠা নির্বাচন' : 'Page ranges',
              hintText: '1-3,5,7-9',
              helperText: widget.isBangla ? 'সব নির্বাচিত PDF-এ একই রেঞ্জ প্রয়োগ হবে' : 'The same ranges apply to every selected PDF.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.isBangla ? 'বাতিল' : 'Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, rangeController.text.trim()), child: Text(widget.isBangla ? 'চালু করুন' : 'Split')),
          ],
        ),
      );
      if (ranges == null || ranges!.isEmpty || !mounted || !dialogContext.mounted) return;
      final selection = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: true);
      if (!mounted || !dialogContext.mounted || selection.isEmpty) return;
      if (selection.length > PdfBatchProcessingService.maxFiles) {
        throw FormatException('Select no more than ${PdfBatchProcessingService.maxFiles} PDFs per batch.');
      }
      setState(() => _saving = true);
      final documents = <Uint8List>[];
      final names = <String>[];
      var totalBytes = 0;
      for (final file in selection) {
        final length = file.lengthSync() ?? await file.length();
        if (length == null || length < 8 || length > PdfToDocumentService.maxPdfBytes) {
          throw FormatException('Invalid or oversized PDF: ${file.name}');
        }
        totalBytes += length;
        if (totalBytes > PdfBatchProcessingService.maxTotalBytes) {
          throw const FormatException('Combined PDFs exceed the 200 MB batch limit.');
        }
        final bytes = await file.readAsBytes();
        if (bytes.length != length) throw FormatException('Could not read complete PDF: ${file.name}');
        PdfToDocumentService.validatePdfBytes(bytes);
        documents.add(bytes);
        names.add(file.name.replaceFirst(RegExp(r'\.pdf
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
        toolbarTrailing: [
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF সাইজ কমান' : 'Compress PDF',
            icon: const Icon(Icons.compress),
            onPressed: () => _compressCopy(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'বুকমার্ক পরিচালনা' : 'Manage bookmarks',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => _manageBookmarks(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF তথ্য' : 'Document metadata',
            icon: const Icon(Icons.description_outlined),
            onPressed: () => _editMetadata(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF/A যাচাই' : 'Validate PDF/A-2b',
            icon: const Icon(Icons.verified_outlined),
            onPressed: () => _validatePdfA(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'একাধিক PDF মার্জ' : 'Batch merge PDFs',
            icon: const Icon(Icons.library_add),
            onPressed: () => _batchMerge(context),
          ),
        ],
        controller: _editing,
        documentId: widget.fileName,
        onSave: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-edited.pdf',
        ),
        onSaveAs: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-copy.pdf',
        ),
        alwaysAllowSave: true,
        onPlaceSignature: _placeDigitalSignature,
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


class _PdfBookmarkEntry {
  const _PdfBookmarkEntry({
    required this.title,
    required this.path,
    required this.level,
  });

  final String title;
  final List<int> path;
  final int level;
}
, caseSensitive: false), ''));
      }
      final results = PdfBatchProcessingService.splitBatch(documents, pageRanges: ranges!);
      if (!mounted) return;
      setState(() => _saving = false);
      var outputIndex = 0;
      for (final source in results) {
        for (var partIndex = 0; partIndex < source.parts.length; partIndex++) {
          if (!mounted) return;
          outputIndex++;
          await _saveBytes(
            source.parts[partIndex],
            suggestedName: '${names[source.sourceIndex]}-part-${partIndex + 1}.pdf',
          );
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(widget.isBangla ? 'Batch split সম্পন্ন: $outputIndexটি PDF অংশ তৈরি হয়েছে।' : 'Batch split complete: $outputIndex PDF parts created.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text((widget.isBangla ? 'Batch split ব্যর্থ: ' : 'Batch split failed: ') + error.toString()),
        ));
      }
    } finally {
      rangeController.dispose();
      if (mounted && _saving) setState(() => _saving = false);
    }
  }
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
        toolbarTrailing: [
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF সাইজ কমান' : 'Compress PDF',
            icon: const Icon(Icons.compress),
            onPressed: () => _compressCopy(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'বুকমার্ক পরিচালনা' : 'Manage bookmarks',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => _manageBookmarks(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF তথ্য' : 'Document metadata',
            icon: const Icon(Icons.description_outlined),
            onPressed: () => _editMetadata(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'PDF/A যাচাই' : 'Validate PDF/A-2b',
            icon: const Icon(Icons.verified_outlined),
            onPressed: () => _validatePdfA(context),
          ),
          (context, editing, viewer) => IconButton(
            tooltip: widget.isBangla ? 'একাধিক PDF মার্জ' : 'Batch merge PDFs',
            icon: const Icon(Icons.library_add),
            onPressed: () => _batchMerge(context),
          ),
        ],
        controller: _editing,
        documentId: widget.fileName,
        onSave: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-edited.pdf',
        ),
        onSaveAs: (bytes) => _saveBytes(
          bytes,
          suggestedName: '$_baseName-copy.pdf',
        ),
        alwaysAllowSave: true,
        onPlaceSignature: _placeDigitalSignature,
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


class _PdfBookmarkEntry {
  const _PdfBookmarkEntry({
    required this.title,
    required this.path,
    required this.level,
  });

  final String title;
  final List<int> path;
  final int level;
}
