import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/workspace/zip_archive_guard.dart';

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

void main() {
  test('accepts a bounded Office-style ZIP archive', () {
    final bytes = _zip({
      'word/document.xml': utf8.encode('<document/>'),
      'word/styles.xml': utf8.encode('<styles/>'),
    });
    expect(
      () => ZipArchiveGuard.validate(
        bytes,
        maxEntries: 10,
        maxExpandedBytes: 1024,
      ),
      returnsNormally,
    );
  });

  test('rejects non-ZIP input and ZIP path traversal', () {
    expect(
      () => ZipArchiveGuard.validate(
        Uint8List.fromList([1, 2, 3]),
        maxEntries: 10,
        maxExpandedBytes: 1024,
      ),
      throwsA(isA<FormatException>()),
    );
    final bytes = _zip({'../escape.txt': utf8.encode('unsafe')});
    expect(
      () => ZipArchiveGuard.validate(
        bytes,
        maxEntries: 10,
        maxExpandedBytes: 1024,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects a single ZIP entry above its own expanded-size ceiling', () {
    final bytes = _zip({'large.txt': List<int>.filled(80, 65)});
    expect(
      () => ZipArchiveGuard.validate(
        bytes,
        maxEntries: 10,
        maxExpandedBytes: 1024,
        maxEntryBytes: 64,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects excessive expanded bytes and entry counts before decode', () {
    final bytes = _zip({
      'one.txt': List<int>.filled(80, 65),
      'two.txt': List<int>.filled(80, 66),
    });
    expect(
      () => ZipArchiveGuard.validate(
        bytes,
        maxEntries: 10,
        maxExpandedBytes: 100,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => ZipArchiveGuard.validate(
        bytes,
        maxEntries: 1,
        maxExpandedBytes: 1024,
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
