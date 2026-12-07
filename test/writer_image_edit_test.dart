import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_image_edit_dialog.dart';

void main() {
  group('Writer image edit input limits', () {
    test('accepts dimensions at the 40-megapixel limit', () {
      expect(
        () => WriterImageEditDialog.validateSourceDimensions(8000, 5000),
        returnsNormally,
      );
    });

    test('rejects zero, negative and over-limit image dimensions', () {
      for (final dimensions in [
        (0, 1),
        (1, 0),
        (-1, 10),
        (8001, 5000),
      ]) {
        expect(
          () => WriterImageEditDialog.validateSourceDimensions(
            dimensions.$1,
            dimensions.$2,
          ),
          throwsA(isA<FormatException>()),
        );
      }
    });

    late Directory temporaryDirectory;

    setUp(() async {
      temporaryDirectory = await Directory.systemTemp.createTemp(
        'offynexbd_writer_image_edit_',
      );
    });

    tearDown(() async {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    });

    test('rejects an empty source image before decoding', () async {
      final file = File(
        '${temporaryDirectory.path}${Platform.pathSeparator}empty.png',
      );
      await file.writeAsBytes(const <int>[]);

      await expectLater(
        WriterImageEditDialog.processImage(
          imagePath: file.path,
          cropFraction: 0,
          scale: 1,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a source image larger than 15 MB before reading it', () async {
      final file = File(
        '${temporaryDirectory.path}${Platform.pathSeparator}oversized.png',
      );
      await file.writeAsBytes(
        List<int>.filled(15 * 1024 * 1024 + 1, 0),
        flush: true,
      );

      await expectLater(
        WriterImageEditDialog.processImage(
          imagePath: file.path,
          cropFraction: 0,
          scale: 1,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
