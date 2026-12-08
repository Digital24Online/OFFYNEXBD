import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_document_backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('portable Writer backup embeds images and restores them to a new folder', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-target-');
    try {
      final image = File('${source.path}/sample.png');
      await image.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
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
      final restored = await WriterDocumentBackupService.importArchive(
        bytes,
        imageDirectory: target,
      );
      final restoredPath = ((restored.single['content'] as List)[1] as Map)['insert']['image'] as String;
      expect(restoredPath, isNot(image.path));
      expect(await File(restoredPath).exists(), isTrue);
      expect(await File(restoredPath).readAsBytes(), base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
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

  test('Writer backup rejects unexpected and unsafe archive entries', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-unsafe-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-unsafe-target-');
    try {
      final image = File('${source.path}/sample.png');
      await image.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
      final valid = await WriterDocumentBackupService.exportArchive([
        {
          'id': 'unsafe-check',
          'title': 'Unsafe entry check',
          'content': [{'insert': {'image': image.path}}],
        },
      ], imageDirectory: source);
      final archive = ZipDecoder().decodeBytes(valid);
      archive.addFile(ArchiveFile('unexpected/payload.bin', 3, [1, 2, 3]));
      final damaged = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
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

  test('failed Writer backup import removes images extracted before the failure', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-rollback-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-rollback-target-');
    try {
      final first = File('${source.path}/first.png');
      final second = File('${source.path}/second.png');
      await first.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
      await second.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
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
        if (file.name != 'images/image_2.png') {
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

  test('portable Writer backup preserves image alt text after image relocation', () async {
    final source = await Directory.systemTemp.createTemp('writer-backup-alt-source-');
    final target = await Directory.systemTemp.createTemp('writer-backup-alt-target-');
    try {
      final image = File('${source.path}/described.png');
      await image.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
      final documents = <Map<String, dynamic>>[
        {
          'id': 'portable-alt-1',
          'title': 'Accessible document',
          'content': [
            {'insert': {'image': image.path}},
            {'insert': '\n'},
          ],
          'writerMeta': {
            'imageAltTexts': {image.path: 'Bangla chart showing monthly sales'},
          },
        },
      ];
      final bytes = await WriterDocumentBackupService.exportArchive(
        documents,
        imageDirectory: source,
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      final manifest = archive.findFile('manifest.json')!.readBytes()!;
      final portableDocuments =
          (jsonDecode(utf8.decode(manifest)) as Map)['documents'] as List;
      final portableAltTexts =
          (portableDocuments.single['writerMeta'] as Map)['imageAltTexts'] as Map;
      expect(portableAltTexts.keys.single, startsWith('offynexbd-asset://images/'));

      final restored = await WriterDocumentBackupService.importArchive(
        bytes,
        imageDirectory: target,
      );
      final restoredContent = restored.single['content'] as List;
      final restoredPath =
          ((restoredContent.first as Map)['insert'] as Map)['image'] as String;
      final restoredAltTexts =
          (restored.single['writerMeta'] as Map)['imageAltTexts'] as Map;
      expect(restoredAltTexts[restoredPath], 'Bangla chart showing monthly sales');
      expect(
        restoredAltTexts.keys.any((key) => key.toString().startsWith('offynexbd-asset://')),
        isFalse,
      );
    } finally {
      await source.delete(recursive: true);
      await target.delete(recursive: true);
    }
  });

}
