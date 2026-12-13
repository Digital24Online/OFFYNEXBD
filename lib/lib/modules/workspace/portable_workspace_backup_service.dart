import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'workspace_backup_codec.dart';
import 'zip_archive_guard.dart';
import '../pdf/pdf_to_document_service.dart';

/// Portable app backup that packages SharedPreferences, Writer images, Scan
/// PDFs and editable Scan page-image copies. Online sync is a separate feature.
class PortableWorkspaceBackupService {
  static const int maxArchiveBytes = 100 * 1024 * 1024;
  static const int maxExpandedBytes = 100 * 1024 * 1024;
  static const int maxFiles = 2000;
  static const String _assetPrefix = 'offynex-asset://';

  static bool _samePath(String first, String second) => Platform.isWindows
      ? first.toLowerCase() == second.toLowerCase()
      : first == second;

  static Future<String> _resolveDirectDirectoryRoot(Directory directory) async {
    final root = await directory.resolveSymbolicLinks();
    final expectedParent = await directory.parent.resolveSymbolicLinks();
    final actualParent = await Directory(root).parent.resolveSymbolicLinks();
    if (!_samePath(expectedParent, actualParent)) {
      throw StateError('A portable backup directory resolves outside its configured parent.');
    }
    return root;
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
      final isScanPageImage = name.startsWith('scan-page-images/asset_');
      if (!isImage && !isPdf && !isScanPageImage) {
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
      if (isScanPageImage && extension != 'png') {
        throw const FormatException('Portable backup Scan page image must be PNG.');
      }
      final perAssetLimit = isPdf
          ? 50 * 1024 * 1024
          : 30 * 1024 * 1024;
      if (file.size <= 0 || file.size > perAssetLimit) {
        throw const FormatException('Portable backup asset is empty or exceeds its per-file size limit.');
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
    final writerRoot = await _resolveDirectDirectoryRoot(writerImageDirectory);
    final appRoot = await _resolveDirectDirectoryRoot(scanDirectory.parent);
    final scanRoot = await _resolveDirectDirectoryRoot(scanDirectory);
    final scanParent = await Directory(scanRoot).parent.resolveSymbolicLinks();
    if (!_samePath(scanParent, appRoot)) {
      throw StateError('The managed Scans directory resolves outside the OFFYNEXBD app folder.');
    }
    final data = Map<String, Object?>.from(source);
    final archive = Archive();
    final packaged = <String, String>{};
    var expandedBytes = 0;
    var assetNumber = 0;

    Future<String> packageAsset(String rawPath, String kind) async {
      final parsedUri = Uri.tryParse(rawPath);
      final uriScheme = parsedUri?.scheme.toLowerCase();
      if (kind == 'writer-images' &&
          (uriScheme == 'http' || uriScheme == 'https' || uriScheme == 'data')) {
        return rawPath;
      }
      if (rawPath.startsWith(_assetPrefix)) {
        throw const FormatException('A portable backup token cannot be re-exported without its source asset.');
      }
      var localPath = rawPath;
      if (uriScheme == 'file') {
        try {
          localPath = parsedUri!.toFilePath();
        } catch (_) {
          throw const FormatException('A portable backup asset has an invalid file URI.');
        }
      }
      final file = File(localPath);
      final canonical = await file.resolveSymbolicLinks();
      String? pageImageRoot;
      final pageDirectory = Directory(
        '${scanRoot}${Platform.pathSeparator}PageImages',
      );
      if ((kind == 'writer-images' || kind == 'scan-page-images') &&
          await pageDirectory.exists()) {
        pageImageRoot = await pageDirectory.resolveSymbolicLinks();
        final scanPrefix = scanRoot.endsWith(Platform.pathSeparator)
            ? scanRoot
            : '$scanRoot${Platform.pathSeparator}';
        final pageRootInsideScan = Platform.isWindows
            ? pageImageRoot.toLowerCase().startsWith(scanPrefix.toLowerCase())
            : pageImageRoot.startsWith(scanPrefix);
        final pageParent = await Directory(pageImageRoot).parent.resolveSymbolicLinks();
        if (!pageRootInsideScan || !_samePath(pageParent, scanRoot)) {
          throw StateError('The managed Scan PageImages folder resolves outside the Scan folder.');
        }
      }
      var assetKind = kind;
      if (kind == 'writer-images' && pageImageRoot != null) {
        final sourceParent = await File(canonical).parent.resolveSymbolicLinks();
        final sourceExtension = canonical.split('.').last.toLowerCase();
        if (_samePath(sourceParent, pageImageRoot) && sourceExtension == 'png') {
          // Writer may embed a Scan page image. Package it once as a Scan
          // page asset so both records restore to the same managed copy.
          assetKind = 'scan-page-images';
        }
      }
      final String root;
      if (assetKind == 'writer-images') {
        root = writerRoot;
      } else if (assetKind == 'scan-page-images') {
        root = pageImageRoot ??
            (throw StateError('The managed Scan PageImages folder is missing.'));
      } else {
        root = scanRoot;
      }
      final rootPrefix = root.endsWith(Platform.pathSeparator)
          ? root
          : '$root${Platform.pathSeparator}';
      final isInside = Platform.isWindows
          ? canonical.toLowerCase().startsWith(rootPrefix.toLowerCase())
          : canonical.startsWith(rootPrefix);
      if (!isInside) {
        throw StateError('A local OFFYNEXBD asset is outside its managed folder.');
      }
      if (assetKind != 'writer-images') {
        final parent = await File(canonical).parent.resolveSymbolicLinks();
        if (!_samePath(parent, root)) {
          throw StateError('A Scan PDF or page image must be stored directly in its managed folder.');
        }
      }
      final assetKey = '$assetKind|$canonical';
      if (packaged.containsKey(assetKey)) return packaged[assetKey]!;
      final extension = canonical.split('.').last.toLowerCase();
      final allowed = assetKind == 'writer-images'
          ? const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}
          : assetKind == 'scan-page-images'
              ? const {'png'}
              : const {'pdf'};
      if (!allowed.contains(extension)) {
        throw FormatException('Unsupported $assetKind asset type: $extension');
      }
      // Check size before readAsBytes so a single huge local file cannot force
      // an unbounded allocation during backup creation.
      final fileLength = await file.length();
      final perAssetLimit = assetKind == 'scan-pdfs'
          ? 50 * 1024 * 1024
          : 30 * 1024 * 1024;
      if (fileLength <= 0 ||
          fileLength > perAssetLimit ||
          fileLength > maxExpandedBytes - expandedBytes) {
        throw const FormatException('Portable backup asset exceeds its per-file or 100 MB expanded-size limit.');
      }
      final bytes = await File(canonical).readAsBytes();
      if (bytes.isEmpty || bytes.length != fileLength) {
        throw StateError('An OFFYNEXBD asset changed or became unreadable during backup: $rawPath');
      }
      final validContent = assetKind == 'scan-pdfs'
          ? bytes.length >= 5 &&
              String.fromCharCodes(bytes.sublist(0, 5)) == '%PDF-'
          : PdfToDocumentService.hasValidImageSignature(bytes, extension);
      if (!validContent) {
        throw FormatException('The $assetKind asset content does not match its .$extension extension.');
      }
      expandedBytes += bytes.length;
      final archivePath = '$assetKind/asset_${++assetNumber}.$extension';
      archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
      final token = '$_assetPrefix$archivePath';
      packaged[assetKey] = token;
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
        for (final pathKey in ['scanPdfPath', 'sourceScanPdfPath']) {
          final scanPath = document[pathKey];
          if (scanPath is String && scanPath.trim().isNotEmpty) {
            document[pathKey] = await packageAsset(scanPath, 'scan-pdfs');
          }
        }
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
        for (final pathKey in ['scanPdfPath', 'sourceScanPdfPath']) {
          final scanPath = record[pathKey];
          if (scanPath is String && scanPath.trim().isNotEmpty) {
            record[pathKey] = await packageAsset(scanPath, 'scan-pdfs');
          }
        }
        final pagePaths = record['pageImagePaths'];
        if (pagePaths is List) {
          for (var pageIndex = 0; pageIndex < pagePaths.length; pageIndex++) {
            final pagePath = pagePaths[pageIndex];
            if (pagePath is String && pagePath.trim().isNotEmpty) {
              pagePaths[pageIndex] = await packageAsset(pagePath, 'scan-page-images');
            }
          }
        }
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
      throw const FormatException('Portable backup exceeds the 100 MB file limit.');
    }
    return Uint8List.fromList(output);
  }

  static Future<Map<String, Object?>> importArchive(
    Uint8List bytes, {
    required Directory writerImageDirectory,
    required Directory scanDirectory,
  }) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Portable backup must be between 1 byte and 100 MB.');
    }
    // Inspect central-directory limits before ZipDecoder allocates expanded
    // entries; compressed size alone is not a safe memory bound.
    ZipArchiveGuard.validate(
      bytes,
      maxEntries: maxFiles,
      maxExpandedBytes: maxExpandedBytes,
      maxEntryBytes: 50 * 1024 * 1024,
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
    if (manifest == null || manifest.size <= 0 ||
        manifest.size > WorkspaceBackupCodec.maxBackupBytes) {
      throw const FormatException('Portable backup manifest is missing or invalid.');
    }
    final manifestBytes = manifest.readBytes();
    if (manifestBytes.length > WorkspaceBackupCodec.maxBackupBytes) {
      throw const FormatException('Portable backup manifest is missing or invalid.');
    }
    final data = WorkspaceBackupCodec.decode(utf8.decode(manifestBytes, allowMalformed: false));
    await writerImageDirectory.create(recursive: true);
    await scanDirectory.create(recursive: true);
    final writerRoot = await _resolveDirectDirectoryRoot(writerImageDirectory);
    final appRoot = await _resolveDirectDirectoryRoot(scanDirectory.parent);
    final scanRoot = await _resolveDirectDirectoryRoot(scanDirectory);
    final scanParent = await Directory(scanRoot).parent.resolveSymbolicLinks();
    if (!_samePath(scanParent, appRoot)) {
      throw StateError('The managed Scans directory resolves outside the OFFYNEXBD app folder.');
    }
    final restored = <String, String>{};
    final createdFiles = <File>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;

    Future<String> restoreWriterImageAsset(String token) async {
      if (token.trim().isEmpty) return token;
      if (token.startsWith('${_assetPrefix}writer-images/') ||
          token.startsWith('${_assetPrefix}scan-page-images/')) {
        return restoreAsset(token);
      }
      final scheme = Uri.tryParse(token)?.scheme.toLowerCase();
      if (scheme == 'http' || scheme == 'https' || scheme == 'data') {
        return token;
      }
      throw const FormatException('Portable Writer image path is unmanaged or has the wrong asset type.');
    }

    Future<String> restoreManagedScanPdfAsset(String token) async {
      if (!token.startsWith('${_assetPrefix}scan-pdfs/')) {
        throw const FormatException('Portable backup Scan PDF path does not reference a PDF asset.');
      }
      return restoreAsset(token);
    }

    Future<String> restoreManagedScanPageImage(String token) async {
      if (!token.startsWith('${_assetPrefix}scan-page-images/')) {
        throw const FormatException('Portable backup Scan page path does not reference a page-image asset.');
      }
      return restoreAsset(token);
    }

    Future<String> restoreAsset(String token) async {
      if (!token.startsWith(_assetPrefix)) return token;
      final archivePath = token.substring(_assetPrefix.length);
      final isImage = archivePath.startsWith('writer-images/');
      final isPdf = archivePath.startsWith('scan-pdfs/');
      final isScanPageImage = archivePath.startsWith('scan-page-images/');
      if (!isImage && !isPdf && !isScanPageImage) throw const FormatException('Portable backup has an unknown asset path.');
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
      if (isScanPageImage && extension != 'png') {
        throw const FormatException('Portable backup Scan page image path must be PNG.');
      }
      if (archivePath.contains('..') ||
          archivePath.startsWith('/') ||
          archivePath.contains(String.fromCharCode(92))) {
        throw const FormatException('Portable backup has an unsafe asset path.');
      }
      if (restored.containsKey(archivePath)) return restored[archivePath]!;
      final entry = archive.findFile(archivePath);
      final perAssetLimit = isPdf
          ? 50 * 1024 * 1024
          : 30 * 1024 * 1024;
      if (entry == null || entry.size <= 0 || entry.size > perAssetLimit) {
        throw const FormatException('A backup asset is missing or exceeds its supported file-size limit.');
      }
      final content = entry.readBytes();
      if (content.isEmpty || content.length > perAssetLimit) {
        throw const FormatException('A backup asset exceeds its supported file-size limit.');
      }
      final validContent = isPdf
          ? content.length >= 5 &&
              String.fromCharCodes(content.sublist(0, 5)) == '%PDF-'
          : PdfToDocumentService.hasValidImageSignature(content, extension);
      if (!validContent) {
        throw const FormatException('A backup asset does not match its declared file type.');
      }
      final directory = isImage
          ? writerImageDirectory
          : isScanPageImage
              ? Directory('${scanDirectory.path}/PageImages')
              : scanDirectory;
      await directory.create(recursive: true);
      final canonicalDirectory = await directory.resolveSymbolicLinks();
      if (isImage && !_samePath(canonicalDirectory, writerRoot)) {
        throw const FormatException('Portable Writer image restore folder is not the managed image directory.');
      }
      if (!isImage) {
        if (isPdf && !_samePath(canonicalDirectory, scanRoot)) {
          throw const FormatException('Portable Scan PDF restore folder is not the managed Scans directory.');
        }
        if (isScanPageImage) {
          final pageParent = await Directory(canonicalDirectory)
              .parent
              .resolveSymbolicLinks();
          if (!_samePath(pageParent, scanRoot)) {
            throw const FormatException('Portable Scan page-image restore folder escapes the managed Scans directory.');
          }
        }
      }
      final target = File(
        '$canonicalDirectory${Platform.pathSeparator}offynex_restore_${stamp}_${restored.length}.$extension',
      );
      // Register the target before writing so a partial disk write is also
      // removed by the rollback path if the filesystem runs out of space.
      createdFiles.add(target);
      await target.writeAsBytes(content, flush: true);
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
              final image = await restoreWriterImageAsset(insert['image'] as String);
              final updated = Map<String, dynamic>.from(operation);
              updated['insert'] = {...Map<String, dynamic>.from(insert), 'image': image};
              content[index] = updated;
            }
          }
        }
        for (final pathKey in ['scanPdfPath', 'sourceScanPdfPath']) {
          final scanPath = document[pathKey];
          if (scanPath is String && scanPath.trim().isNotEmpty) {
            document[pathKey] = await restoreManagedScanPdfAsset(scanPath);
          }
        }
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
          for (final pathKey in ['scanPdfPath', 'sourceScanPdfPath']) {
            final path = record[pathKey];
            if (path is String && path.trim().isNotEmpty) {
              record[pathKey] = await restoreManagedScanPdfAsset(path);
            }
          }
          final pagePaths = record['pageImagePaths'];
          if (pagePaths is List) {
            for (var pageIndex = 0; pageIndex < pagePaths.length; pageIndex++) {
              final pagePath = pagePaths[pageIndex];
              if (pagePath is String && pagePath.trim().isNotEmpty) {
                pagePaths[pageIndex] = await restoreManagedScanPageImage(pagePath);
              }
            }
          }
          decoded[recordIndex] = record;
        }
        data['offynex_workspace_scan_v1'] = jsonEncode(decoded);
      }
      return data;
    } catch (_) {
      for (final file in createdFiles) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Continue rollback for remaining assets; preserve the original error.
        }
      }
      rethrow;
    }
  }
}
