import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'writer_document_codec.dart';
import 'writer_document_format_service.dart';

/// Portable Writer backup: document records plus every referenced local image.
class WriterDocumentBackupService {
  static const int maxArchiveBytes = 25 * 1024 * 1024;
  static const int maxImageBytes = 15 * 1024 * 1024;
  static const int maxExpandedBytes = 60 * 1024 * 1024;
  static const String _assetPrefix = 'offynexbd-asset://';

  static Iterable<List<dynamic>> _documentDeltas(
    Map<String, dynamic> document,
  ) sync* {
    final content = document['content'];
    if (content is List) yield content;
    final metadata = document['writerMeta'];
    final revisions = metadata is Map ? metadata['revisions'] : null;
    if (revisions is List) {
      for (final revision in revisions) {
        if (revision is Map && revision['delta'] is List) {
          yield revision['delta'] as List<dynamic>;
        }
      }
    }
  }

  static Future<Uint8List> exportArchive(
    List<Map<String, dynamic>> documents, {
    required Directory imageDirectory,
  }) async {
    final portable = jsonDecode(jsonEncode(documents)) as List;
    final archive = Archive();
    final seen = <String, String>{};
    var assetIndex = 0;
    var expandedBytes = 0;
    String? allowedRoot;

    for (final rawDocument in portable) {
      final document = Map<String, dynamic>.from(rawDocument as Map);
      for (final delta in _documentDeltas(document)) {
        for (var operationIndex = 0;
            operationIndex < delta.length;
            operationIndex++) {
          final rawOperation = delta[operationIndex];
          if (rawOperation is! Map) continue;
          final operation = Map<String, dynamic>.from(rawOperation);
          final insert = operation['insert'];
          if (insert is! Map || insert['image'] is! String) continue;
          final path = insert['image'] as String;
          if (!seen.containsKey(path)) {
            await imageDirectory.create(recursive: true);
            allowedRoot ??= await imageDirectory.resolveSymbolicLinks();
            final image = File(path);
            if (!await image.exists()) {
              throw StateError('Writer image is missing; backup was not created: $path');
            }
            final resolvedImage = await image.resolveSymbolicLinks();
            final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
            if (!resolvedImage.startsWith(allowedPrefix)) {
              throw StateError('Writer image resolves outside the app image folder; backup was blocked.');
            }
            final bytes = await image.readAsBytes();
            if (bytes.isEmpty || bytes.length > maxImageBytes) {
              throw const FormatException('Writer image is empty or exceeds the 15 MB limit.');
            }
            expandedBytes += bytes.length;
            if (expandedBytes > maxExpandedBytes) {
              throw const FormatException('Writer backup expands beyond the 60 MB safety limit.');
            }
            final extension =
                WriterDocumentFormatService.detectImageExtension(bytes);
            if (extension == null) {
              throw StateError('Writer image format is unsupported or corrupt; backup was not created.');
            }
            if (assetIndex >= 1999) {
              throw const FormatException('Writer backup contains too many image assets.');
            }
            final archivePath = 'images/image_${++assetIndex}.$extension';
            archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
            seen[path] = archivePath;
          }
          operation['insert'] = {'image': '$_assetPrefix${seen[path]}'};
          delta[operationIndex] = operation;
        }
      }
      final metadata = document['writerMeta'];
      final revisions = metadata is Map ? metadata['revisions'] : null;
      if (revisions is List) {
        for (final revision in revisions) {
          if (revision is Map && revision['delta'] is List) {
            revision['deltaJson'] = jsonEncode(revision['delta']);
          }
        }
      }
      portable[portable.indexOf(rawDocument)] = document;
    }

    final normalized = portable
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final manifest = utf8.encode(WriterDocumentCodec.encode(normalized));
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final output = ZipEncoder().encodeBytes(archive);
    if (output.length > maxArchiveBytes) {
      throw const FormatException('Writer backup exceeds the 25 MB limit.');
    }
    return Uint8List.fromList(output);
  }



  static List<Map<String, dynamic>> inspectArchive(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup is empty or exceeds the 25 MB limit.');
    }
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    if (archive.files.isEmpty || archive.files.length > 2000) {
      throw const FormatException('Writer backup contains an invalid number of files.');
    }
    final expandedBytes = archive.files.fold<int>(
      0,
      (total, file) => total + file.size,
    );
    if (expandedBytes > maxExpandedBytes) {
      throw const FormatException('Writer backup expands beyond the 60 MB limit.');
    }
    final manifestFile = archive.findFile('manifest.json');
    if (manifestFile == null) {
      throw const FormatException('Writer backup manifest is missing.');
    }
    final manifestBytes = manifestFile.readBytes();
    if (manifestBytes == null ||
        manifestBytes.isEmpty ||
        manifestBytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup manifest is invalid.');
    }
    final documents = WriterDocumentCodec.decode(
      utf8.decode(manifestBytes, allowMalformed: false),
    );
    for (final document in documents) {
      for (final delta in _documentDeltas(document)) {
        for (final operation in delta) {
          if (operation is! Map) continue;
          final insert = operation['insert'];
          if (insert is! Map || insert['image'] is! String) continue;
          final source = insert['image'] as String;
          if (!source.startsWith(_assetPrefix)) {
            throw const FormatException('Writer backup contains an image reference outside its asset manifest.');
          }
          final archivePath = source.substring(_assetPrefix.length);
          if (archivePath.startsWith('/') ||
              archivePath.contains('..') ||
              !archivePath.startsWith('images/')) {
            throw const FormatException('Writer backup contains an unsafe image path.');
          }
          final file = archive.findFile(archivePath);
          if (file == null || file.size <= 0 || file.size > maxImageBytes) {
            throw const FormatException('Writer backup image is missing or invalid.');
          }
          final extension = archivePath.split('.').last.toLowerCase();
          if (!const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}
              .contains(extension)) {
            throw const FormatException('Writer backup contains an unsupported image format.');
          }
          final imageBytes = file.readBytes();
          final detectedExtension = imageBytes == null
              ? null
              : WriterDocumentFormatService.detectImageExtension(imageBytes);
          if (imageBytes == null ||
              imageBytes.length != file.size ||
              detectedExtension == null ||
              detectedExtension != (extension == 'jpeg' ? 'jpg' : extension)) {
            throw const FormatException('Writer backup image bytes do not match their file format.');
          }
        }
      }
    }
    return documents;
  }



  static Future<void> cleanupImportedAssets(
    List<Map<String, dynamic>> imported, {
    required Directory imageDirectory,
    List<Map<String, dynamic>> preserveDocuments = const [],
  }) async {
    if (!await imageDirectory.exists()) return;
    final allowedRoot = await imageDirectory.resolveSymbolicLinks();
    final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
    final preservedPaths = <String>{};
    for (final document in preserveDocuments) {
      for (final delta in _documentDeltas(document)) {
        for (final operation in delta) {
          if (operation is! Map) continue;
          final insert = operation['insert'];
          if (insert is Map && insert['image'] is String) {
            preservedPaths.add(insert['image'] as String);
          }
        }
      }
    }
    final paths = <String>{};
    for (final document in imported) {
      for (final delta in _documentDeltas(document)) {
        for (final operation in delta) {
          if (operation is! Map) continue;
          final insert = operation['insert'];
          if (insert is! Map || insert['image'] is! String) continue;
          final path = insert['image'] as String;
          if (preservedPaths.contains(path)) continue;
          final file = File(path);
          if (!file.path.split(Platform.pathSeparator).last.startsWith('backup_')) continue;
          if (!await file.exists()) continue;
          final resolved = await file.resolveSymbolicLinks();
          if (resolved.startsWith(allowedPrefix)) paths.add(file.path);
        }
      }
    }
    for (final path in paths) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Best-effort cleanup; preserve the original import/store error.
      }
    }
  }



  static Future<List<Map<String, dynamic>>> importArchive(
    Uint8List bytes, {
    required Directory imageDirectory,
  }) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup is empty or exceeds the 25 MB limit.');
    }
    final documents = inspectArchive(bytes);
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    await imageDirectory.create(recursive: true);
    final allowedRoot = await imageDirectory.resolveSymbolicLinks();
    final extracted = <String, String>{};
    final createdFiles = <File>[];
    try {
      for (final document in documents) {
        for (final delta in _documentDeltas(document)) {
          for (final operation in delta) {
            if (operation is! Map) continue;
            final insert = operation['insert'];
            if (insert is! Map || insert['image'] is! String) continue;
            final source = insert['image'] as String;
            if (!source.startsWith(_assetPrefix)) {
              throw const FormatException('Writer backup contains an image reference outside its asset manifest.');
            }
            final archivePath = source.substring(_assetPrefix.length);
            if (archivePath.startsWith('/') ||
                archivePath.contains('..') ||
                !archivePath.startsWith('images/')) {
              throw const FormatException('Writer backup contains an unsafe image path.');
            }
            if (!extracted.containsKey(archivePath)) {
              final file = archive.findFile(archivePath);
              final data = file?.readBytes();
              if (data == null || data.isEmpty || data.length > maxImageBytes) {
                throw const FormatException('Writer backup image is missing or invalid.');
              }
              final extension = _safeExtension(archivePath);
              final targetPath =
                  '$allowedRoot${Platform.pathSeparator}backup_${DateTime.now().microsecondsSinceEpoch}_${extracted.length}.$extension';
              final target = File(targetPath);
              final resolvedParent = await target.parent.resolveSymbolicLinks();
              if (resolvedParent != allowedRoot) {
                throw const FormatException(
                  'Writer backup image destination is outside the app image folder.',
                );
              }
              await target.writeAsBytes(data, flush: true);
              createdFiles.add(target);
              extracted[archivePath] = target.path;
            }
            insert['image'] = extracted[archivePath]!;
          }
        }
        final metadata = document['writerMeta'];
        final revisions = metadata is Map ? metadata['revisions'] : null;
        if (revisions is List) {
          for (final revision in revisions) {
            if (revision is Map && revision['delta'] is List) {
              revision['deltaJson'] = jsonEncode(revision['delta']);
            }
          }
        }
      }
      return documents;
    } catch (_) {
      for (final file in createdFiles.reversed) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // Preserve the original import error; cleanup is best-effort.
        }
      }
      rethrow;
    }
  }



  static String _safeExtension(String path) {
    final raw = path.split('.').last.toLowerCase();
    return const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}.contains(raw) ? raw : 'png';
  }
}

// Archive assets are constrained to the app-owned Writer image directory.
