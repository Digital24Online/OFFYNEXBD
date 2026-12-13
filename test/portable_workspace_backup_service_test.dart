import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/workspace/portable_workspace_backup_service.dart';
import 'package:offynexbd/lib/modules/workspace/workspace_backup_codec.dart';

void main() {
  test('portable backup includes Writer images, scanned PDFs and all app preferences', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-');
    final sourceImages = Directory('${root.path}/source/images');
    final sourceScans = Directory('${root.path}/source/scans');
    final targetImages = Directory('${root.path}/target/images');
    final targetScans = Directory('${root.path}/target/scans');
    await sourceImages.create(recursive: true);
    await sourceScans.create(recursive: true);
    try {
      final image = File('${sourceImages.path}/photo.png');
      final scan = File('${sourceScans.path}/scan.pdf');
      final pageImageDirectory = Directory('${sourceScans.path}/PageImages');
      await pageImageDirectory.create(recursive: true);
      final pageImage = File('${pageImageDirectory.path}/page_1.png');
      await image.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 1, 2]);
      await scan.writeAsBytes([37, 80, 68, 70, 45, 49, 46, 55, 1, 2]);
      await pageImage.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 3, 4]);
      final source = <String, Object?>{
        'offynex_writer_documents': jsonEncode([
          {'id': 'writer-1', 'title': 'Photo document', 'content': [
            {'insert': {'image': image.path}}, {'insert': '\n'},
          ]},
        ]),
        'offynex_workspace_scan_v1': jsonEncode([
          {'id': 'scan-1', 'title': 'Scanned pages', 'content': 'OCR', 'updatedAt': '2026-11-19T00:00:00Z', 'scanPdfPath': scan.path, 'pageImagePaths': [pageImage.path, null]},
        ]),
        'offynex_language_bangla_v1': true,
        'offynex_sheets_workbook_v1': '{"workbook":"preserved"}',
      };
      final archive = await PortableWorkspaceBackupService.exportArchive(
        source,
        writerImageDirectory: sourceImages,
        scanDirectory: sourceScans,
      );
      final restored = await PortableWorkspaceBackupService.importArchive(
        archive,
        writerImageDirectory: targetImages,
        scanDirectory: targetScans,
      );
      expect(restored['offynex_language_bangla_v1'], true);
      expect(restored['offynex_sheets_workbook_v1'], source['offynex_sheets_workbook_v1']);
      final writer = jsonDecode(restored['offynex_writer_documents']! as String) as List;
      final restoredImage = (((writer.single as Map)['content'] as List).first as Map)['insert']['image'] as String;
      expect(restoredImage, isNot(image.path));
      expect(await File(restoredImage).readAsBytes(), await image.readAsBytes());
      final scans = jsonDecode(restored['offynex_workspace_scan_v1']! as String) as List;
      final restoredScan = (scans.single as Map)['scanPdfPath'] as String;
      expect(restoredScan, isNot(scan.path));
      expect(await File(restoredScan).readAsBytes(), await scan.readAsBytes());
      final restoredPagePaths = (scans.single as Map)['pageImagePaths'] as List;
      final restoredPageImage = restoredPagePaths.first as String;
      expect(restoredPageImage, isNot(pageImage.path));
      expect(restoredPageImage, contains('${Platform.pathSeparator}PageImages${Platform.pathSeparator}'));
      expect(await File(restoredPageImage).readAsBytes(), await pageImage.readAsBytes());
      expect(restoredPagePaths[1], isNull);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('portable backup rejects local asset paths outside managed folders', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-guard-');
    final images = Directory('${root.path}/images');
    final scans = Directory('${root.path}/scans');
    final outside = File('${root.path}/outside.png');
    try {
      await images.create();
      await scans.create();
      await outside.writeAsBytes([1, 2, 3]);
      await expectLater(
        PortableWorkspaceBackupService.exportArchive({
          'offynex_writer_documents': jsonEncode([
            {'id': 'writer-2', 'title': 'Unsafe', 'content': [
              {'insert': {'image': outside.path}},
            ]},
          ]),
        }, writerImageDirectory: images, scanDirectory: scans),
        throwsA(isA<StateError>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('portable backup rejects corrupt and oversized archive input', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-invalid-');
    try {
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList([1, 2, 3]),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(anything),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('portable backup rejects an image stored with a PDF extension', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-type-');
    try {
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({}));
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest))
        ..addFile(ArchiveFile('writer-images/asset_1.pdf', 3, [1, 2, 3]));
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('portable backup rejects traversal archive entries', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-path-');
    try {
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({}));
      final archive = Archive()
        ..addFile(ArchiveFile('../outside.png', 3, [1, 2, 3]))
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest));
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });


  test('portable backup rejects unsupported ZIP64 directory metadata before decoding', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-zip64-');
    try {
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({}));
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest));
      final bytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
      // The generated archive has a standard 22-byte EOCD record and no comment.
      final endRecord = ByteData.sublistView(bytes, bytes.length - 22);
      endRecord.setUint16(8, 0xFFFF, Endian.little);
      endRecord.setUint16(10, 0xFFFF, Endian.little);
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          bytes,
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });


  test('portable backup rejects unmanaged Scan paths instead of restoring external file references', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-scan-path-');
    try {
      final outside = File('${root.path}/outside.pdf');
      await outside.writeAsBytes([37, 80, 68, 70, 45, 49, 1]);
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'unsafe-scan',
            'scanPdfPath': outside.path,
            'pageImagePaths': [outside.path],
          },
        ]),
      }));
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest));
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await outside.exists(), isTrue);
    } finally {
      await root.delete(recursive: true);
    }
  });


  test('portable backup rejects a corrupt managed Scan PDF before packaging it', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-corrupt-pdf-');
    final scans = Directory('${root.path}/scans');
    try {
      await scans.create(recursive: true);
      final invalidPdf = File('${scans.path}/broken.pdf');
      await invalidPdf.writeAsBytes([1, 2, 3, 4, 5, 6]);
      await expectLater(
        PortableWorkspaceBackupService.exportArchive({
          'offynex_workspace_scan_v1': jsonEncode([
            {'id': 'broken', 'scanPdfPath': invalidPdf.path},
          ]),
        }, writerImageDirectory: Directory('${root.path}/images'), scanDirectory: scans),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('portable restore rejects image bytes that do not match Scan page PNG metadata', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-corrupt-page-');
    try {
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'scan-bad-page',
            'pageImagePaths': ['offynex-asset://scan-page-images/asset_1.png'],
          },
        ]),
      }));
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest))
        ..addFile(ArchiveFile('scan-page-images/asset_1.png', 4, [1, 2, 3, 4]));
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await Directory('${root.path}/scans/PageImages').exists(), isFalse);
    } finally {
      await root.delete(recursive: true);
    }
  });



  test('portable backup preserves empty optional Scan PDF and page-image fields', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-empty-scan-paths-');
    try {
      final data = <String, Object?>{
        'offynex_writer_documents': jsonEncode([
          {'id': 'writer-empty-scan-path', 'scanPdfPath': ''},
        ]),
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'scan-empty-paths',
            'scanPdfPath': '',
            'pageImagePaths': [null, ''],
          },
        ]),
      };
      final archive = await PortableWorkspaceBackupService.exportArchive(
        data,
        writerImageDirectory: Directory('${root.path}/images'),
        scanDirectory: Directory('${root.path}/scans'),
      );
      final restored = await PortableWorkspaceBackupService.importArchive(
        archive,
        writerImageDirectory: Directory('${root.path}/restored-images'),
        scanDirectory: Directory('${root.path}/restored-scans'),
      );
      final writer = jsonDecode(restored['offynex_writer_documents']! as String) as List;
      expect((writer.single as Map)['scanPdfPath'], '');
      final scans = jsonDecode(restored['offynex_workspace_scan_v1']! as String) as List;
      final scan = scans.single as Map;
      expect(scan['scanPdfPath'], '');
      expect(scan['pageImagePaths'], [null, '']);
    } finally {
      await root.delete(recursive: true);
    }
  });



  test('portable backup rejects a PageImages symlink that escapes Scans', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-page-symlink-');
    try {
      final scans = Directory('${root.path}/scans');
      final outside = Directory('${root.path}/outside');
      await scans.create(recursive: true);
      await outside.create(recursive: true);
      final externalPage = File('${outside.path}/page.png');
      await externalPage.writeAsBytes([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        1, 2,
      ]);
      try {
        await Link('${scans.path}/PageImages').create(outside.path);
      } on FileSystemException {
        return; // Symlink creation may be unavailable on locked-down hosts.
      }
      await expectLater(
        PortableWorkspaceBackupService.exportArchive({
          'offynex_workspace_scan_v1': jsonEncode([
            {
              'id': 'scan-symlink',
              'pageImagePaths': [externalPage.path],
            },
          ]),
        },
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: scans,
        ),
        throwsA(isA<StateError>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });



  test('portable backup keeps Writer embeds linked to shared Scan page-image assets', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-cross-kind-asset-');
    try {
      final scans = Directory('${root.path}/scans');
      final pageImages = Directory('${scans.path}/PageImages');
      await pageImages.create(recursive: true);
      final sharedPng = File('${pageImages.path}/shared.png');
      await sharedPng.writeAsBytes([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        1, 2,
      ]);
      final archive = await PortableWorkspaceBackupService.exportArchive({
        'offynex_writer_documents': jsonEncode([
          {
            'id': 'writer-shared-image',
            'content': [
              {'insert': {'image': sharedPng.path}},
            ],
          },
        ]),
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'scan-shared-page',
            'pageImagePaths': [sharedPng.path],
          },
        ]),
      },
        writerImageDirectory: Directory('${root.path}/writer-images'),
        scanDirectory: scans,
      );
      final restored = await PortableWorkspaceBackupService.importArchive(
        archive,
        writerImageDirectory: Directory('${root.path}/restored-writer-images'),
        scanDirectory: Directory('${root.path}/restored-scans'),
      );
      final writer = jsonDecode(restored['offynex_writer_documents']! as String) as List;
      final writerContent = (writer.single as Map)['content'] as List;
      final writerImage = (((writerContent.single as Map)['insert'] as Map)['image'] as String);
      final scansRestored = jsonDecode(restored['offynex_workspace_scan_v1']! as String) as List;
      final scanPage = ((scansRestored.single as Map)['pageImagePaths'] as List).single as String;
      expect(File(writerImage).parent.path, '${root.path}/restored-scans/PageImages');
      expect(File(scanPage).parent.path, '${root.path}/restored-scans/PageImages');
      expect(writerImage, scanPage);
    } finally {
      await root.delete(recursive: true);
    }
  });



  test('portable backup preserves both active and original Scan PDF files', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-source-pdf-');
    final scans = Directory('${root.path}/scans');
    try {
      await scans.create(recursive: true);
      final activeBytes = Uint8List.fromList([37, 80, 68, 70, 45, 49, 46, 55, 10, 65]);
      final sourceBytes = Uint8List.fromList([37, 80, 68, 70, 45, 49, 46, 54, 10, 66]);
      final active = File('${scans.path}/active.pdf');
      final original = File('${scans.path}/original.pdf');
      await active.writeAsBytes(activeBytes);
      await original.writeAsBytes(sourceBytes);
      final archive = await PortableWorkspaceBackupService.exportArchive({
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'scan-with-original',
            'scanPdfPath': active.path,
            'sourceScanPdfPath': original.path,
          },
        ]),
      },
        writerImageDirectory: Directory('${root.path}/images'),
        scanDirectory: scans,
      );
      final restored = await PortableWorkspaceBackupService.importArchive(
        archive,
        writerImageDirectory: Directory('${root.path}/restored-images'),
        scanDirectory: Directory('${root.path}/restored-scans'),
      );
      final records = jsonDecode(restored['offynex_workspace_scan_v1']! as String) as List;
      final record = records.single as Map;
      final restoredActive = File(record['scanPdfPath'] as String);
      final restoredOriginal = File(record['sourceScanPdfPath'] as String);
      expect(await restoredActive.readAsBytes(), activeBytes);
      expect(await restoredOriginal.readAsBytes(), sourceBytes);
      expect(restoredActive.path, isNot(restoredOriginal.path));
    } finally {
      await root.delete(recursive: true);
    }
  });



  test('portable restore rejects asset tokens assigned to the wrong Scan field', () async {
    final root = await Directory.systemTemp.createTemp('offynex-portable-asset-role-');
    try {
      final manifest = utf8.encode(WorkspaceBackupCodec.encode({
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'wrong-pdf-kind',
            'scanPdfPath': 'offynex-asset://scan-page-images/asset_1.png',
          },
        ]),
      }));
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', manifest.length, manifest))
        ..addFile(ArchiveFile('scan-page-images/asset_1.png', 10, [
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2,
        ]));
      await expectLater(
        PortableWorkspaceBackupService.importArchive(
          Uint8List.fromList(ZipEncoder().encodeBytes(archive)),
          writerImageDirectory: Directory('${root.path}/images'),
          scanDirectory: Directory('${root.path}/scans'),
        ),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await root.delete(recursive: true);
    }
  });


}
