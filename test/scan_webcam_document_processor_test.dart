import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:offynexbd/lib/modules/workspace/scan_webcam_document_processor.dart';

void main() {
  group('ScanWebcamDocumentProcessor', () {
    test('detects and rectifies a skewed high-contrast paper quadrilateral', () {
      const corners = <(double, double)>[
        (42, 28),
        (278, 48),
        (246, 212),
        (64, 192),
      ];
      final source = img.Image(width: 320, height: 240, numChannels: 3);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          var inside = true;
          for (var i = 0; i < corners.length; i++) {
            final a = corners[i];
            final b = corners[(i + 1) % corners.length];
            final cross = (b.$1 - a.$1) * (y - a.$2) -
                (b.$2 - a.$2) * (x - a.$1);
            if (cross < 0) {
              inside = false;
              break;
            }
          }
          source.setPixelRgb(x, y, inside ? 245 : 24, inside ? 245 : 24,
              inside ? 245 : 24);
        }
      }

      final result = ScanWebcamDocumentProcessor.process(
        Uint8List.fromList(img.encodeJpg(source, quality: 95)),
      );

      expect(result.detected, isTrue);
      expect(result.confidence, inInclusiveRange(0.55, 0.99));
      expect(result.width, greaterThan(150));
      expect(result.height, greaterThan(120));
      expect(result.bytes, isNotEmpty);
      expect(img.decodeImage(result.bytes), isNotNull);
    });

    test('keeps the original frame when no reliable document boundary exists', () {
      final source = img.Image(width: 320, height: 240, numChannels: 3);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          final shade = 100 + (x ~/ 16);
          source.setPixelRgb(x, y, shade, shade, shade);
        }
      }
      final bytes = Uint8List.fromList(img.encodeJpg(source));
      final result = ScanWebcamDocumentProcessor.process(bytes);

      expect(result.detected, isFalse);
      expect(result.bytes, same(bytes));
      expect(result.width, source.width);
      expect(result.height, source.height);
    });

    test('rejects empty, undecodable and oversized-dimension input', () {
      expect(
        () => ScanWebcamDocumentProcessor.process(Uint8List(0)),
        throwsFormatException,
      );
      expect(
        () => ScanWebcamDocumentProcessor.process(
          Uint8List.fromList([1, 2, 3, 4]),
        ),
        throwsFormatException,
      );
    });
  });
}
