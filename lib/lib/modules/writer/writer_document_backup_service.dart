import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../workspace/zip_archive_guard.dart';
import 'writer_document_codec.dart';

/// Portable Writer backup: document records plus every referenced local image.
class WriterDocumentBackupService {
  static const int maxArchiveBytes = 25 * 1024 * 1024;
  static const int maxImageBytes = 15 * 1024 * 1024;
  static const int maxExpandedBytes = 60 * 1024 * 1024;
  static const String _assetPrefix = 'offynexbd-asset://';

  static Future<void> _writeImageAtomically(File target, List<int> bytes) async {
    final pending = File('${target.path}.pending');
    try {
      await pending.writeAsBytes(bytes, flush: true);
      if (await pending.length() != bytes.length) {
        throw const FileSystemException('Writer backup image was not fully written.');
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
    final imageName = RegExp(r'^image_[0-9]+\.(png|jpg|jpeg|webp|gif|bmp)');
    for (final file in archive.files) {
      final name = file.name;
      if (!names.add(name)) {
        throw const FormatException('Writer backup contains duplicate archive paths.');
      }
      if (name == 'manifest.json') {
        manifestCount++;
        continue;
      }
      if (!name.startsWith('images/')) {
        throw const FormatException('Writer backup contains an unsafe archive entry.');
      }
      final filename = name.substring('images/'.length);
      if (filename.contains('/') ||
          filename.contains(String.fromCharCode(92)) ||
          filename.contains('..') ||
          imageName.firstMatch(filename)?.group(0) != filename ||
          file.size <= 0 ||
          file.size > maxImageBytes) {
        throw const FormatException('Writer backup contains an invalid image entry.');
      }
    }
    if (manifestCount != 1) {
      throw const FormatException('Writer backup must contain exactly one manifest.');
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
    for (final rawDocument in portable) {
      final document = Map<String, dynamic>.from(rawDocument as Map);
      final content = document['content'];
      if (content is List) {
        for (final rawOperation in content) {
          if (rawOperation is! Map) continue;
          final operation = Map<String, dynamic>.from(rawOperation);
          final insert = operation['insert'];
          if (insert is Map && insert['image'] is String) {
            final path = insert['image'] as String;
            if (!seen.containsKey(path)) {
              final image = File(path);
              await imageDirectory.create(recursive: true);
              final allowedRoot = await imageDirectory.resolveSymbolicLinks();
              if (!await image.exists()) {
                throw StateError('Writer image is missing; backup was not created: $path');
              }
              final resolvedImage = await image.resolveSymbolicLinks();
              final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
              if (!resolvedImage.startsWith(allowedPrefix)) {
                throw StateError('Writer image resolves outside the app image folder; backup was blocked.');
              }
              final imageLength = await image.length();
              if (imageLength <= 0 || imageLength > maxImageBytes) {
                throw const FormatException('Writer image is empty or exceeds the 15 MB limit.');
              }
              expandedBytes += imageLength;
              if (expandedBytes > maxExpandedBytes) {
                throw const FormatException('Writer backup expands beyond the 60 MB safety limit.');
              }
              final bytes = await image.readAsBytes();
              if (bytes.length != imageLength) {
                throw FileSystemException('Writer image changed while being backed up: $path');
              }
              final extension = _safeExtension(path);
              final archivePath = 'images/image_${++assetIndex}.$extension';
              archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
              seen[path] = archivePath;
            }
            operation['insert'] = {'image': '$_assetPrefix${seen[path]}'};
            content[content.indexOf(rawOperation)] = operation;
          }
        }
      }
      final writerMetaRaw = document['writerMeta'];
      if (writerMetaRaw is Map) {
        final writerMeta = Map<String, dynamic>.from(writerMetaRaw);
        final rawAltTexts = writerMeta['imageAltTexts'];
        if (rawAltTexts is Map) {
          final portableAltTexts = <String, dynamic>{};
          for (final entry in rawAltTexts.entries) {
            final sourcePath = entry.key.toString();
            final archivePath = seen[sourcePath];
            portableAltTexts[archivePath == null
                ? sourcePath
                : '$_assetPrefix$archivePath'] = entry.value;
          }
          writerMeta['imageAltTexts'] = portableAltTexts;
        }
        document['writerMeta'] = writerMeta;
      }
      final index = portable.indexOf(rawDocument);
      portable[index] = document;
    }
    final normalized = portable.map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final manifest = utf8.encode(WriterDocumentCodec.encode(normalized));
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final output = ZipEncoder().encodeBytes(archive);
    if (output.length > maxArchiveBytes) {
      throw const FormatException('Writer backup exceeds the 25 MB limit.');
    }
    return Uint8List.fromList(output);
  }

  static Future<List<Map<String, dynamic>>> importArchive(
    Uint8List bytes, {
    required Directory imageDirectory,
  }) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup is empty or exceeds the 25 MB limit.');
    }
    ZipArchiveGuard.validate(
      bytes,
      maxEntries: 2000,
      maxExpandedBytes: maxExpandedBytes,
      maxEntryBytes: maxArchiveBytes,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    _validateArchiveEntries(archive);
    if (archive.files.length > 2000) {
      throw const FormatException('Writer backup contains too many files.');
    }
    final expandedBytes = archive.files.fold<int>(0, (total, file) => total + file.size);
    if (expandedBytes > maxExpandedBytes) {
      throw const FormatException('Writer backup expands beyond the 60 MB safety limit.');
    }
    final manifestFile = archive.findFile('manifest.json');
    if (manifestFile == null) {
      throw const FormatException('Writer backup manifest is missing.');
    }
    final manifestBytes = manifestFile.readBytes();
    if (manifestBytes == null || manifestBytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup manifest is invalid.');
    }
    final documents = WriterDocumentCodec.decode(utf8.decode(manifestBytes, allowMalformed: false));
    await imageDirectory.create(recursive: true);
    final extracted = <String, String>{};
    final createdFiles = <File>[];
    try {
      for (final document in documents) {
        final content = document['content'];
        if (content is List) {
          for (final rawOperation in content) {
            if (rawOperation is! Map) continue;
            final insert = rawOperation['insert'];
            if (insert is! Map || insert['image'] is! String) continue;
            final source = insert['image'] as String;
            if (!source.startsWith(_assetPrefix)) continue;
            final archivePath = source.substring(_assetPrefix.length);
            if (archivePath.startsWith('/') ||
                archivePath.contains('..') ||
                archivePath.contains(String.fromCharCode(92)) ||
                !archivePath.startsWith('images/')) {
              throw const FormatException(
                'Writer backup contains an unsafe image path.',
              );
            }
            if (!extracted.containsKey(archivePath)) {
              final file = archive.findFile(archivePath);
              if (file == null || file.size <= 0 || file.size > maxImageBytes) {
                throw const FormatException(
                  'Writer backup image is missing or invalid.',
                );
              }
              final data = file.readBytes();
              if (data == null || data.length != file.size) {
                throw const FormatException(
                  'Writer backup image is missing or invalid.',
                );
              }
              final extension = _safeExtension(archivePath);
              final target = File(
                '${imageDirectory.path}/backup_${DateTime.now().microsecondsSinceEpoch}_${extracted.length}.$extension',
              );
              // Register before writing so a partial file from a failed
              // write is included in the import rollback cleanup.
              createdFiles.add(target);
              await _writeImageAtomically(target, data);
              extracted[archivePath] = target.path;
            }
            insert['image'] = extracted[archivePath]!;
          }
        }

        final writerMetaRaw = document['writerMeta'];
        if (writerMetaRaw is Map) {
          final writerMeta = Map<String, dynamic>.from(writerMetaRaw);
          final rawAltTexts = writerMeta['imageAltTexts'];
          if (rawAltTexts is Map) {
            final restoredAltTexts = <String, dynamic>{};
            for (final entry in rawAltTexts.entries) {
              final key = entry.key.toString();
              if (key.startsWith(_assetPrefix)) {
                final archivePath = key.substring(_assetPrefix.length);
                restoredAltTexts[extracted[archivePath] ?? key] = entry.value;
              } else {
                restoredAltTexts[key] = entry.value;
              }
            }
            writerMeta['imageAltTexts'] = restoredAltTexts;
          }
          document['writerMeta'] = writerMeta;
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
);
    for (final file in archive.files) {
      final name = file.name;
      if (!names.add(name)) {
        throw const FormatException('Writer backup contains duplicate archive paths.');
      }
      if (name == 'manifest.json') {
        manifestCount++;
        continue;
      }
      if (!name.startsWith('images/')) {
        throw const FormatException('Writer backup contains an unsafe archive entry.');
      }
      final filename = name.substring('images/'.length);
      if (filename.contains('/') ||
          filename.contains(String.fromCharCode(92)) ||
          filename.contains('..') ||
          !imageName.hasMatch(filename) ||
          file.size <= 0 ||
          file.size > maxImageBytes) {
        throw const FormatException('Writer backup contains an invalid image entry.');
      }
    }
    if (manifestCount != 1) {
      throw const FormatException('Writer backup must contain exactly one manifest.');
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
    for (final rawDocument in portable) {
      final document = Map<String, dynamic>.from(rawDocument as Map);
      final content = document['content'];
      if (content is List) {
        for (final rawOperation in content) {
          if (rawOperation is! Map) continue;
          final operation = Map<String, dynamic>.from(rawOperation);
          final insert = operation['insert'];
          if (insert is Map && insert['image'] is String) {
            final path = insert['image'] as String;
            if (!seen.containsKey(path)) {
              final image = File(path);
              await imageDirectory.create(recursive: true);
              final allowedRoot = await imageDirectory.resolveSymbolicLinks();
              if (!await image.exists()) {
                throw StateError('Writer image is missing; backup was not created: $path');
              }
              final resolvedImage = await image.resolveSymbolicLinks();
              final allowedPrefix = '$allowedRoot${Platform.pathSeparator}';
              if (!resolvedImage.startsWith(allowedPrefix)) {
                throw StateError('Writer image resolves outside the app image folder; backup was blocked.');
              }
              final imageLength = await image.length();
              if (imageLength <= 0 || imageLength > maxImageBytes) {
                throw const FormatException('Writer image is empty or exceeds the 15 MB limit.');
              }
              expandedBytes += imageLength;
              if (expandedBytes > maxExpandedBytes) {
                throw const FormatException('Writer backup expands beyond the 60 MB safety limit.');
              }
              final bytes = await image.readAsBytes();
              if (bytes.length != imageLength) {
                throw FileSystemException('Writer image changed while being backed up: $path');
              }
              final extension = _safeExtension(path);
              final archivePath = 'images/image_${++assetIndex}.$extension';
              archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
              seen[path] = archivePath;
            }
            operation['insert'] = {'image': '$_assetPrefix${seen[path]}'};
            content[content.indexOf(rawOperation)] = operation;
          }
        }
      }
      final writerMetaRaw = document['writerMeta'];
      if (writerMetaRaw is Map) {
        final writerMeta = Map<String, dynamic>.from(writerMetaRaw);
        final rawAltTexts = writerMeta['imageAltTexts'];
        if (rawAltTexts is Map) {
          final portableAltTexts = <String, dynamic>{};
          for (final entry in rawAltTexts.entries) {
            final sourcePath = entry.key.toString();
            final archivePath = seen[sourcePath];
            portableAltTexts[archivePath == null
                ? sourcePath
                : '$_assetPrefix$archivePath'] = entry.value;
          }
          writerMeta['imageAltTexts'] = portableAltTexts;
        }
        document['writerMeta'] = writerMeta;
      }
      final index = portable.indexOf(rawDocument);
      portable[index] = document;
    }
    final normalized = portable.map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final manifest = utf8.encode(WriterDocumentCodec.encode(normalized));
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final output = ZipEncoder().encodeBytes(archive);
    if (output.length > maxArchiveBytes) {
      throw const FormatException('Writer backup exceeds the 25 MB limit.');
    }
    return Uint8List.fromList(output);
  }

  static Future<List<Map<String, dynamic>>> importArchive(
    Uint8List bytes, {
    required Directory imageDirectory,
  }) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup is empty or exceeds the 25 MB limit.');
    }
    ZipArchiveGuard.validate(
      bytes,
      maxEntries: 2000,
      maxExpandedBytes: maxExpandedBytes,
      maxEntryBytes: maxArchiveBytes,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    if (archive.files.length > 2000) {
      throw const FormatException('Writer backup contains too many files.');
    }
    final expandedBytes = archive.files.fold<int>(0, (total, file) => total + file.size);
    if (expandedBytes > maxExpandedBytes) {
      throw const FormatException('Writer backup expands beyond the 60 MB safety limit.');
    }
    final manifestFile = archive.findFile('manifest.json');
    if (manifestFile == null) {
      throw const FormatException('Writer backup manifest is missing.');
    }
    final manifestBytes = manifestFile.readBytes();
    if (manifestBytes == null || manifestBytes.length > maxArchiveBytes) {
      throw const FormatException('Writer backup manifest is invalid.');
    }
    final documents = WriterDocumentCodec.decode(utf8.decode(manifestBytes, allowMalformed: false));
    await imageDirectory.create(recursive: true);
    final extracted = <String, String>{};
    final createdFiles = <File>[];
    try {
      for (final document in documents) {
        final content = document['content'];
        if (content is List) {
          for (final rawOperation in content) {
            if (rawOperation is! Map) continue;
            final insert = rawOperation['insert'];
            if (insert is! Map || insert['image'] is! String) continue;
            final source = insert['image'] as String;
            if (!source.startsWith(_assetPrefix)) continue;
            final archivePath = source.substring(_assetPrefix.length);
            if (archivePath.startsWith('/') ||
                archivePath.contains('..') ||
                archivePath.contains(String.fromCharCode(92)) ||
                !archivePath.startsWith('images/')) {
              throw const FormatException(
                'Writer backup contains an unsafe image path.',
              );
            }
            if (!extracted.containsKey(archivePath)) {
              final file = archive.findFile(archivePath);
              if (file == null || file.size <= 0 || file.size > maxImageBytes) {
                throw const FormatException(
                  'Writer backup image is missing or invalid.',
                );
              }
              final data = file.readBytes();
              if (data == null || data.length != file.size) {
                throw const FormatException(
                  'Writer backup image is missing or invalid.',
                );
              }
              final extension = _safeExtension(archivePath);
              final target = File(
                '${imageDirectory.path}/backup_${DateTime.now().microsecondsSinceEpoch}_${extracted.length}.$extension',
              );
              // Register before writing so a partial file from a failed
              // write is included in the import rollback cleanup.
              createdFiles.add(target);
              await _writeImageAtomically(target, data);
              extracted[archivePath] = target.path;
            }
            insert['image'] = extracted[archivePath]!;
          }
        }

        final writerMetaRaw = document['writerMeta'];
        if (writerMetaRaw is Map) {
          final writerMeta = Map<String, dynamic>.from(writerMetaRaw);
          final rawAltTexts = writerMeta['imageAltTexts'];
          if (rawAltTexts is Map) {
            final restoredAltTexts = <String, dynamic>{};
            for (final entry in rawAltTexts.entries) {
              final key = entry.key.toString();
              if (key.startsWith(_assetPrefix)) {
                final archivePath = key.substring(_assetPrefix.length);
                restoredAltTexts[extracted[archivePath] ?? key] = entry.value;
              } else {
                restoredAltTexts[key] = entry.value;
              }
            }
            writerMeta['imageAltTexts'] = restoredAltTexts;
          }
          document['writerMeta'] = writerMeta;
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
