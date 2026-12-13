import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/workspace/scan_webcam_stability_analyzer.dart';

void main() {
  group('ScanWebcamStabilityAnalyzer', () {
    Uint8List frame({
      int width = 24,
      int height = 18,
      int bytesPerRow = 24 * 4,
      int value = 100,
    }) {
      final bytes = Uint8List(bytesPerRow * height);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final offset = y * bytesPerRow + x * 4;
          bytes[offset] = value;
          bytes[offset + 1] = value;
          bytes[offset + 2] = value;
          bytes[offset + 3] = 255;
        }
      }
      return bytes;
    }

    test('arms only after the required consecutive stable frames', () {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 3,
        minimumStableDuration: Duration.zero,
      );
      final still = frame();
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isTrue);
      expect(analyzer.stableFrames, 3);
    });


    test('requires both stable frames and the minimum stable duration', () async {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 2,
        minimumStableDuration: const Duration(milliseconds: 20),
      );
      final still = frame();
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isTrue);
    });

    test('resets the stability counter when the scene moves', () {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 2,
        minimumStableDuration: Duration.zero,
      );
      final still = frame();
      analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      );
      analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      );
      expect(analyzer.stableFrames, 1);
      expect(analyzer.addBgraFrame(
        bytes: frame(value: 180),
        width: 24,
        height: 18,
        bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.stableFrames, 0);
    });

    test('supports padded BGRA row stride', () {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 2,
        minimumStableDuration: Duration.zero,
      );
      final padded = frame(bytesPerRow: 24 * 4 + 16);
      expect(analyzer.addBgraFrame(
        bytes: padded,
        width: 24,
        height: 18,
        bytesPerRow: 112,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: padded,
        width: 24,
        height: 18,
        bytesPerRow: 112,
      ), isFalse);
      expect(analyzer.addBgraFrame(
        bytes: padded,
        width: 24,
        height: 18,
        bytesPerRow: 112,
      ), isTrue);
    });

    test('rejects truncated frames and resets previous stability', () {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 2,
        minimumStableDuration: Duration.zero,
      );
      final still = frame();
      analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      );
      expect(analyzer.addBgraFrame(
        bytes: Uint8List(10),
        width: 24,
        height: 18,
        bytesPerRow: 96,
      ), isFalse);
      expect(analyzer.stableFrames, 0);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
    });

    test('reset clears the previous frame and stable count', () {
      final analyzer = ScanWebcamStabilityAnalyzer(
        requiredStableFrames: 2,
        minimumStableDuration: Duration.zero,
      );
      final still = frame();
      analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      );
      analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      );
      expect(analyzer.stableFrames, 1);
      analyzer.reset();
      expect(analyzer.stableFrames, 0);
      expect(analyzer.addBgraFrame(
        bytes: still, width: 24, height: 18, bytesPerRow: 96,
      ), isFalse);
    });
  });
}
