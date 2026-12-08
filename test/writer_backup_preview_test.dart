import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/lib/modules/writer/writer_document_backup_service.dart';

void main() {
  group('Writer backup preview', () {
    test('validates an image backup without extracting assets', () async {
      final root = await Directory.systemTemp.createTemp('writer-backup-preview-');
      addTearDown(() => root.delete(recursive: true));

      final sourceImages = Directory('${root.path}/source-images');
      await sourceImages.create(recursive: true);
      final sourceImage = File('${sourceImages.path}/sample.png');
      await sourceImage.writeAsBytes(<int>[1, 2, 3, 4]);

      final documents = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'preview-image-document',
          'title': 'Image document',
          'content': <Map<String, dynamic>>[
            <String, dynamic>{'insert': <String, dynamic>{'image': sourceImage.path}},
            <String, dynamic>{'insert': '\\n'},
          ],
        },
      ];
      final archive = await WriterDocumentBackupService.exportArchive(
        documents,
        imageDirectory: sourceImages,
      );
      final restoredImages = Directory('${root.path}/restored-images');

      final preview = await WriterDocumentBackupService.previewArchive(archive);

      expect(preview, hasLength(1));
      expect(preview.single['id'], 'preview-image-document');
      expect(await restoredImages.exists(), isFalse);

      final imported = await WriterDocumentBackupService.importArchive(
        archive,
        imageDirectory: restoredImages,
      );
      expect(imported, hasLength(1));
      expect(await restoredImages.exists(), isTrue);
      final restoredPath = ((imported.single['content'] as List).first as Map)
          .cast<String, dynamic>()['insert']['image'] as String;
      expect(await File(restoredPath).exists(), isTrue);
    });
  });
}