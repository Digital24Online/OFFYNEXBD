import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_desktop_scanner/flutter_desktop_scanner.dart';
import 'package:image/image.dart' as img;

/// Desktop physical-scanner bridge for Windows WIA and macOS ImageCaptureCore.
///
/// Streams are subscribed before starting native operations because the
/// platform plugin delivers device lists and page images through EventChannels.
class ScanDesktopCaptureService {
  ScanDesktopCaptureService._();

  static final FlutterDesktopScanner _scanner = FlutterDesktopScanner();

  static Future<List<Scanner>> discoverPhysicalScanners({
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }
    final result = Completer<List<Scanner>>();
    final subscription = _scanner.getDevicesStream().listen(
      (devices) {
        if (!result.isCompleted) {
          result.complete(List<Scanner>.unmodifiable(devices));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!result.isCompleted) result.completeError(error, stackTrace);
      },
      onDone: () {
        if (!result.isCompleted) {
          result.completeError(
            StateError('The desktop scanner device stream closed without a result.'),
          );
        }
      },
    );

    try {
      final started = await _scanner.initGetDevices().timeout(timeout);
      if (!started && !result.isCompleted) {
        throw StateError('The desktop scanner device search could not start.');
      }
      return await result.future.timeout(timeout);
    } finally {
      await subscription.cancel();
    }
  }

  /// Captures one page from a selected Windows WIA or macOS ImageCaptureCore
  /// device and normalizes it to PNG before handing it to the shared pipeline.
  static Future<Uint8List> capturePhysicalScannerPage(
    Scanner device, {
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }
    final result = Completer<Uint8List>();
    final subscription = _scanner.imageReprStream().listen(
      (image) {
        if (image == null || result.isCompleted) return;
        try {
          if (image.width < 1 ||
              image.height < 1 ||
              image.width > 20000 ||
              image.height > 20000 ||
              image.width * image.height > 100000000) {
            throw const FormatException(
              'The physical scanner returned invalid or oversized image dimensions.',
            );
          }
          final encoded = Uint8List.fromList(img.encodePng(image));
          if (encoded.isEmpty || encoded.length > 30 * 1024 * 1024) {
            throw const FormatException(
              'The physical scanner page exceeds the 30 MB image limit.',
            );
          }
          result.complete(encoded);
        } catch (error, stackTrace) {
          result.completeError(error, stackTrace);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!result.isCompleted) result.completeError(error, stackTrace);
      },
      onDone: () {
        if (!result.isCompleted) {
          result.completeError(
            StateError('The physical scanner stream closed without a page.'),
          );
        }
      },
    );

    try {
      final started = await _scanner.initScan(device).timeout(timeout);
      if (!started && !result.isCompleted) {
        throw StateError('The selected physical scanner could not start scanning.');
      }
      final bytes = await result.future.timeout(timeout);
      if (bytes.isEmpty) {
        throw const FormatException('The physical scanner returned an empty page.');
      }
      return bytes;
    } finally {
      await subscription.cancel();
    }
  }
}
