import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_document_backup_service.dart';

const _validBackupJpeg = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD9U6KKKAP/2Q==';

void main() {
  test('portable Writer backup embeds images and restores them to a new folder', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-target-');
    try {
      final image = File('${source.path}/sample.jpg');
      await image.writeAsBytes(base64Decode(_validBackupJpeg));
      final documents = <Map<String, dynamic>>[
        {
          'id': 'portable-1',
          'title': 'Portable document',
          'content': [
            {'insert': 'Before'},
            {'insert': {'image': image.path}},
            {'insert': '\n'},
          ],
        },
      ];
      final bytes = await WriterDocumentBackupService.exportArchive(
        documents,
        imageDirectory: source,
      );
      expect(bytes.length, greaterThan(100));
      final preview = WriterDocumentBackupService.inspectArchive(bytes);
      expect(preview.length, 1);
      expect(await target.list().toList(), isEmpty);
      final restored = await WriterDocumentBackupService.importArchive(
        bytes,
        imageDirectory: target,
      );
      final restoredPath = ((restored.single['content'] as List)[1] as Map)['insert']['image'] as String;
      expect(restoredPath, isNot(image.path));
      expect(await File(restoredPath).exists(), isTrue);
      expect(await File(restoredPath).readAsBytes(), base64Decode(_validBackupJpeg));
    } finally {
      await source.delete(recursive: true);
      await target.delete(recursive: true);
    }
  });

  test('portable Writer backup refuses image paths outside the app image directory', () async {
    final allowed = await Directory.systemTemp.createTemp('writer-backup-allowed-');
    final outside = await Directory.systemTemp.createTemp('writer-backup-outside-');
    try {
      final image = File('${outside.path}/private.png');
      await image.writeAsBytes([1, 2, 3]);
      await expectLater(
        WriterDocumentBackupService.exportArchive([
          {'id': 'outside', 'title': 'Outside', 'content': [{'insert': {'image': image.path}}]},
        ], imageDirectory: allowed),
        throwsA(isA<StateError>()),
      );
    } finally {
      await allowed.delete(recursive: true);
      await outside.delete(recursive: true);
    }
  });

  test('portable Writer backup rejects a symlink that escapes the image directory', () async {
    final allowed = await Directory.systemTemp.createTemp('writer-backup-link-root-');
    final outside = await Directory.systemTemp.createTemp('writer-backup-link-outside-');
    try {
      final image = File('${outside.path}/secret.png');
      await image.writeAsBytes([1, 2, 3]);
      final link = Link('${allowed.path}/linked.png');
      await link.create(image.path);
      await expectLater(
        WriterDocumentBackupService.exportArchive([
          {'id': 'symlink', 'title': 'Symlink', 'content': [{'insert': {'image': link.path}}]},
        ], imageDirectory: allowed),
        throwsA(isA<StateError>()),
      );
    } finally {
      await allowed.delete(recursive: true);
      await outside.delete(recursive: true);
    }
  });

  test('failed Writer backup import removes images extracted before the failure', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-rollback-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-rollback-target-');
    try {
      final first = File('${source.path}/first.jpg');
      final second = File('${source.path}/second.jpg');
      await first.writeAsBytes(base64Decode(_validBackupJpeg));
      await second.writeAsBytes(base64Decode(_validBackupJpeg));
      final bytes = await WriterDocumentBackupService.exportArchive([
        {
          'id': 'rollback',
          'title': 'Rollback',
          'content': [
            {'insert': {'image': first.path}},
            {'insert': {'image': second.path}},
          ],
        },
      ], imageDirectory: source);
      final archive = ZipDecoder().decodeBytes(bytes);
      final damagedArchive = Archive();
      for (final file in archive.files) {
        if (file.name != 'images/image_2.jpg') {
          damagedArchive.addFile(file);
        }
      }
      final damaged = Uint8List.fromList(ZipEncoder().encodeBytes(damagedArchive));
      await expectLater(
        WriterDocumentBackupService.importArchive(damaged, imageDirectory: target),
        throwsA(isA<FormatException>()),
      );
      expect(await target.list().toList(), isEmpty);
    } finally {
      await source.delete(recursive: true);
      await target.delete(recursive: true);
    }
  });

  test('duplicate-only backup images are cleaned while shared new-document assets remain', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-duplicates-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-duplicates-target-');
    try {
      final first = File('${source.path}/first.png');
      final second = File('${source.path}/second.png');
      await first.writeAsBytes([1, 2, 3]);
      await second.writeAsBytes([4, 5, 6]);
      final bytes = await WriterDocumentBackupService.exportArchive([
        {'id': 'new-document', 'title': 'New', 'content': [{'insert': {'image': first.path}}]},
        {'id': 'duplicate-document', 'title': 'Duplicate', 'content': [{'insert': {'image': second.path}}]},
      ], imageDirectory: source);
      final imported = await WriterDocumentBackupService.importArchive(
        bytes,
        imageDirectory: target,
      );
      final retainedPath = ((imported[0]['content'] as List).first as Map)['insert']['image'] as String;
      final duplicatePath = ((imported[1]['content'] as List).first as Map)['insert']['image'] as String;
      await WriterDocumentBackupService.cleanupImportedAssets(
        imported,
        imageDirectory: target,
        preserveDocuments: [imported.first],
      );
      expect(await File(retainedPath).exists(), isTrue);
      expect(await File(duplicatePath).exists(), isFalse);
    } finally {
      await source.delete(recursive: true);
      await target.delete(recursive: true);
    }
  });

}
