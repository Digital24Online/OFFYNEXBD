import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'workspace_backup_codec.dart';
import '../pdf/pdf_to_document_service.dart';
import 'zip_archive_guard.dart';

/// Portable app backup that packages SharedPreferences plus local Writer
/// images and scanned PDFs. Online sync is intentionally a separate feature.
class PortableWorkspaceBackupService {
  static const int maxArchiveBytes = 25 * 1024 * 1024;
  static const int maxExpandedBytes = 100 * 1024 * 1024;
  static const int maxFiles = 2000;
  static const int maxWriterImageBytes = 15 * 1024 * 1024;
  static const int maxScanPdfBytes = 50 * 1024 * 1024;
  static const String _assetPrefix = 'offynex-asset://';

  static Future<void> _validateAssetBytes(
    Uint8List bytes,
    String extension, {
    required bool image,
  }) async {
    if (!image) {
      PdfToDocumentService.validatePdfBytes(bytes);
      return;
    }
    final normalized = extension.toLowerCase();
    final validSignature = normalized == 'gif'
        ? bytes.length >= 6 &&
            (String.fromCharCodes(bytes.sublist(0, 6)) == 'GIF87a' ||
                String.fromCharCodes(bytes.sublist(0, 6)) == 'GIF89a')
        : PdfToDocumentService.hasValidImageSignature(
            bytes,
            'asset.$normalized',
          );
    if (!validSignature) {
      throw const FormatException('Portable backup asset bytes do not match the declared image type.');
    }
    try {
      await PdfToDocumentService.validateImageBytes(
        bytes,
        sourceName: 'asset.$normalized',
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Portable backup contains invalid image data.');
    }
  }

  static Future<void> _writeAtomically(File target, List<int> bytes) async {
    final pending = File('${target.path}.pending');
    try {
      await pending.writeAsBytes(bytes, flush: true);
      if (await pending.length() != bytes.length) {
        throw const FileSystemException('Portable backup asset was not fully written.');
      }
      await pending.rename(target.path);
    } catch (_) {
      try {
        if (await pending.exists()) await pending.delete();
      } catch (_) {}
      try {
        if (await target.exists()) await target.delete();
      } catch (_) {}
      rethrow;
    }
  }

  static void _validateArchiveEntries(Archive archive) {
    final names = <String>{};
    var manifestCount = 0;
    const imageExtensions = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'};
    for (final file in archive.files) {
      final name = file.name;
      if (!names.add(name)) {
        throw const FormatException('Portable backup contains duplicate archive paths.');
      }
      if (name == 'manifest.json') {
        manifestCount++;
        continue;
      }
      final isImage = name.startsWith('writer-images/asset_');
      final isPdf = name.startsWith('scan-pdfs/asset_');
      if (!isImage && !isPdf) {
        throw const FormatException('Portable backup contains an unsafe archive entry.');
      }
      if (name.contains(String.fromCharCode(92)) || name.contains('..')) {
        throw const FormatException('Portable backup contains an unsafe archive entry.');
      }
      final filename = name.substring(name.indexOf('/') + 1);
      final dot = filename.lastIndexOf('.');
      if (!filename.startsWith('asset_') || dot < 7) {
        throw const FormatException('Portable backup contains an invalid asset name.');
      }
      final number = filename.substring(6, dot);
      final extension = filename.substring(dot + 1).toLowerCase();
      if (int.tryParse(number) == null) {
        throw const FormatException('Portable backup contains an invalid asset name.');
      }
      if (isImage && !imageExtensions.contains(extension)) {
        throw const FormatException('Portable backup image extension is invalid.');
      }
      if (isPdf && extension != 'pdf') {
        throw const FormatException('Portable backup scan extension is invalid.');
      }
      if (file.size <= 0) {
        throw const FormatException('Portable backup contains an empty asset.');
      }
      if (isImage && file.size > maxWriterImageBytes) {
        throw const FormatException('Portable backup image exceeds 15 MB.');
      }
      if (isPdf && file.size > maxScanPdfBytes) {
        throw const FormatException('Portable backup scan PDF exceeds 50 MB.');
      }
    }
    if (manifestCount != 1) {
      throw const FormatException('Portable backup must contain exactly one manifest.');
    }
  }

  static Future<Uint8List> exportArchive(
    Map<String, Object?> source, {
    required Directory writerImageDirectory,
    required Directory scanDirectory,
  }) async {
    await writerImageDirectory.create(recursive: true);
    await scanDirectory.create(recursive: true);
    final writerRoot = await writerImageDirectory.resolveSymbolicLinks();
    final scanRoot = await scanDirectory.resolveSymbolicLinks();
    final data = Map<String, Object?>.from(source);
    final archive = Archive();
    final packaged = <String, String>{};
    var expandedBytes = 0;
    var assetNumber = 0;

    Future<String> packageAsset(String rawPath, String kind) async {
      if (rawPath.startsWith('http://') || rawPath.startsWith('https://') ||
          rawPath.startsWith('data:') || rawPath.startsWith(_assetPrefix)) {
        return rawPath;
      }
      final file = File(rawPath);
      final canonical = await file.resolveSymbolicLinks();
      final root = kind == 'writer-images' ? writerRoot : scanRoot;
      if (!canonical.startsWith('$root${Platform.pathSeparator}')) {
        throw StateError('A local OFFYNEXBD asset is outside its managed folder.');
      }
      if (packaged.containsKey(canonical)) return packaged[canonical]!;
      final canonicalFile = File(canonical);
      final assetLength = await canonicalFile.length();
      final maximumAssetBytes = kind == 'writer-images'
          ? maxWriterImageBytes
          : maxScanPdfBytes;
      if (assetLength <= 0 || assetLength > maximumAssetBytes) {
        throw FormatException('An OFFYNEXBD $kind asset is empty or exceeds its size limit.');
      }
      expandedBytes += assetLength;
      if (expandedBytes > maxExpandedBytes) {
        throw const FormatException('Portable backup expands beyond 100 MB.');
      }
      final bytes = await canonicalFile.readAsBytes();
      if (bytes.length != assetLength) {
        throw FileSystemException('An OFFYNEXBD asset changed while being read: $rawPath');
      }
      final extension = canonical.split('.').last.toLowerCase();
      final allowed = kind == 'writer-images'
          ? const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}
          : const {'pdf'};
      if (!allowed.contains(extension)) {
        throw FormatException('Unsupported $kind asset type: $extension');
      }
      await _validateAssetBytes(
        Uint8List.fromList(bytes),
        extension,
        image: kind == 'writer-images',
      );
      final archivePath = '$kind/asset_${++assetNumber}.$extension';
      archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
      final token = '$_assetPrefix$archivePath';
      packaged[canonical] = token;
      return token;
    }

    final writerRaw = data['offynex_writer_documents'];
    if (writerRaw is String) {
      final decoded = jsonDecode(writerRaw);
      if (decoded is! List) throw const FormatException('Writer library backup is invalid.');
      for (var documentIndex = 0; documentIndex < decoded.length; documentIndex++) {
        final rawDocument = decoded[documentIndex];
        if (rawDocument is! Map) continue;
        final document = Map<String, dynamic>.from(rawDocument);
        final content = document['content'];
        if (content is List) {
          for (var index = 0; index < content.length; index++) {
            final operation = content[index];
            if (operation is! Map) continue;
            final insert = operation['insert'];
            if (insert is Map && insert['image'] is String) {
              final image = insert['image'] as String;
              final rewritten = await packageAsset(image, 'writer-images');
              if (rewritten != image) {
                final updatedOperation = Map<String, dynamic>.from(operation);
                updatedOperation['insert'] = {...Map<String, dynamic>.from(insert), 'image': rewritten};
                content[index] = updatedOperation;
              }
            }
          }
        }
        final scanPath = document['scanPdfPath'];
        if (scanPath is String) document['scanPdfPath'] = await packageAsset(scanPath, 'scan-pdfs');
        decoded[documentIndex] = document;
      }
      data['offynex_writer_documents'] = jsonEncode(decoded);
    }

    final scanRaw = data['offynex_workspace_scan_v1'];
    if (scanRaw is String) {
      final decoded = jsonDecode(scanRaw);
      if (decoded is! List) throw const FormatException('Scan library backup is invalid.');
      for (var recordIndex = 0; recordIndex < decoded.length; recordIndex++) {
        final rawRecord = decoded[recordIndex];
        if (rawRecord is! Map) continue;
        final record = Map<String, dynamic>.from(rawRecord);
        final scanPath = record['scanPdfPath'];
        if (scanPath is String) record['scanPdfPath'] = await packageAsset(scanPath, 'scan-pdfs');
        decoded[recordIndex] = record;
      }
      data['offynex_workspace_scan_v1'] = jsonEncode(decoded);
    }

    final manifest = utf8.encode(WorkspaceBackupCodec.encode(data));
    if (expandedBytes + manifest.length > maxExpandedBytes) {
      throw const FormatException('Portable backup expands beyond 100 MB.');
    }
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    if (archive.files.length > maxFiles) {
      throw const FormatException('Portable backup contains too many files.');
    }
    final output = ZipEncoder().encodeBytes(archive);
    if (output.length > maxArchiveBytes) {
      throw const FormatException('Portable backup exceeds the 25 MB file limit.');
    }
    return Uint8List.fromList(output);
  }

  static Future<Map<String, Object?>> importArchive(
    Uint8List bytes, {
    required Directory writerImageDirectory,
    required Directory scanDirectory,
  }) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Portable backup must be between 1 byte and 25 MB.');
    }
    ZipArchiveGuard.validate(
      bytes,
      maxEntries: maxFiles,
      maxExpandedBytes: maxExpandedBytes,
      maxEntryBytes: maxScanPdfBytes,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    _validateArchiveEntries(archive);
    if (archive.files.length > maxFiles) {
      throw const FormatException('Portable backup contains too many files.');
    }
    final expanded = archive.files.fold<int>(0, (total, file) => total + file.size);
    if (expanded > maxExpandedBytes) {
      throw const FormatException('Portable backup expands beyond 100 MB.');
    }
    final manifest = archive.findFile('manifest.json');
    final manifestBytes = manifest?.readBytes();
    if (manifestBytes == null || manifestBytes.length > WorkspaceBackupCodec.maxBackupBytes) {
      throw const FormatException('Portable backup manifest is missing or invalid.');
    }
    final data = WorkspaceBackupCodec.decode(utf8.decode(manifestBytes, allowMalformed: false));
    // Validate every packaged asset, including unreferenced entries, before
    // creating destination directories or writing any restored files.
    for (final entry in archive.files) {
      if (!entry.isFile || entry.name == 'manifest.json') continue;
      final isImage = entry.name.startsWith('writer-images/');
      final extension = entry.name.substring(entry.name.lastIndexOf('.') + 1).toLowerCase();
      final content = entry.readBytes();
      if (content == null || content.length != entry.size) {
        throw const FormatException('Portable backup contains a truncated asset.');
      }
      await _validateAssetBytes(
        Uint8List.fromList(content),
        extension,
        image: isImage,
      );
    }
    await writerImageDirectory.create(recursive: true);
    await scanDirectory.create(recursive: true);
    final restored = <String, String>{};
    final createdFiles = <File>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;

    Future<String> restoreAsset(String token) async {
      if (!token.startsWith(_assetPrefix)) return token;
      final archivePath = token.substring(_assetPrefix.length);
      final isImage = archivePath.startsWith('writer-images/');
      final isPdf = archivePath.startsWith('scan-pdfs/');
      if (!isImage && !isPdf) throw const FormatException('Portable backup has an unknown asset path.');
      final name = archivePath.split('/').last;
      final dot = name.lastIndexOf('.');
      final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
      const imageExtensions = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'};
      final validName = name.startsWith('asset_') &&
          dot > 6 &&
          int.tryParse(name.substring(6, dot)) != null;
      if (!validName) throw const FormatException('Portable backup has an unsafe asset path.');
      if (isImage && !imageExtensions.contains(extension)) {
        throw const FormatException('Portable backup image path has an invalid extension.');
      }
      if (isPdf && extension != 'pdf') {
        throw const FormatException('Portable backup PDF path has an invalid extension.');
      }
      if (archivePath.contains('..') ||
          archivePath.startsWith('/') ||
          archivePath.contains(String.fromCharCode(92))) {
        throw const FormatException('Portable backup has an unsafe asset path.');
      }
      if (restored.containsKey(archivePath)) return restored[archivePath]!;
      final entry = archive.findFile(archivePath);
      final maximumAssetBytes = isImage ? maxWriterImageBytes : maxScanPdfBytes;
      if (entry == null || entry.size <= 0 || entry.size > maximumAssetBytes) {
        throw const FormatException('A backup asset is missing, empty or exceeds its size limit.');
      }
      final content = entry.readBytes();
      if (content == null || content.length != entry.size) {
        throw const FormatException('A backup asset is missing, empty or exceeds its size limit.');
      }
      await _validateAssetBytes(
        Uint8List.fromList(content),
        extension,
        image: isImage,
      );
      final directory = isImage ? writerImageDirectory : scanDirectory;
      final target = File('${directory.path}/offynex_restore_${stamp}_${restored.length}.$extension');
      // Track before writing so rollback also removes partially written files.
      createdFiles.add(target);
      await _writeAtomically(target, content);
      restored[archivePath] = target.path;
      return target.path;
    }

    Future<void> rewriteWriter() async {
      final raw = data['offynex_writer_documents'];
      if (raw is! String) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) throw const FormatException('Writer library in backup is invalid.');
      for (var documentIndex = 0; documentIndex < decoded.length; documentIndex++) {
        final rawDocument = decoded[documentIndex];
        if (rawDocument is! Map) continue;
        final document = Map<String, dynamic>.from(rawDocument);
        final content = document['content'];
        if (content is List) {
          for (var index = 0; index < content.length; index++) {
            final operation = content[index];
            if (operation is! Map) continue;
            final insert = operation['insert'];
            if (insert is Map && insert['image'] is String) {
              final image = await restoreAsset(insert['image'] as String);
              final updated = Map<String, dynamic>.from(operation);
              updated['insert'] = {...Map<String, dynamic>.from(insert), 'image': image};
              content[index] = updated;
            }
          }
        }
        final scanPath = document['scanPdfPath'];
        if (scanPath is String) document['scanPdfPath'] = await restoreAsset(scanPath);
        decoded[documentIndex] = document;
      }
      data['offynex_writer_documents'] = jsonEncode(decoded);
    }

    try {
      await rewriteWriter();
      final scanRaw = data['offynex_workspace_scan_v1'];
      if (scanRaw is String) {
        final decoded = jsonDecode(scanRaw);
        if (decoded is! List) throw const FormatException('Scan library in backup is invalid.');
        for (var recordIndex = 0; recordIndex < decoded.length; recordIndex++) {
          final rawRecord = decoded[recordIndex];
          if (rawRecord is! Map) continue;
          final record = Map<String, dynamic>.from(rawRecord);
          final path = record['scanPdfPath'];
          if (path is String) record['scanPdfPath'] = await restoreAsset(path);
          decoded[recordIndex] = record;
        }
        data['offynex_workspace_scan_v1'] = jsonEncode(decoded);
      }
      return data;
    } catch (_) {
      for (final file in createdFiles) {
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
  }
}
