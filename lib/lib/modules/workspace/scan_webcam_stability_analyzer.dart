import 'dart:typed_data';

/// Detects a stationary desktop-webcam view using a bounded BGRA sample grid.
/// The caller must still validate the captured still image for a document
/// boundary before accepting it as a Scan page.
class ScanWebcamStabilityAnalyzer {
  ScanWebcamStabilityAnalyzer({
    this.requiredStableFrames = 24,
    this.minimumStableDuration = const Duration(milliseconds: 900),
    this.maximumMeanDifference = 4.5,
    this.sampleColumns = 12,
    this.sampleRows = 9,
  }) {
    if (requiredStableFrames < 2 ||
        minimumStableDuration < Duration.zero ||
        !maximumMeanDifference.isFinite ||
        maximumMeanDifference <= 0 ||
        sampleColumns < 2 ||
        sampleRows < 2) {
      throw ArgumentError('Invalid webcam stability thresholds.');
    }
  }

  final int requiredStableFrames;
  final Duration minimumStableDuration;
  final double maximumMeanDifference;
  final int sampleColumns;
  final int sampleRows;

  List<int>? _previous;
  Stopwatch? _stableStopwatch;
  int _stableFrames = 0;

  int get stableFrames => _stableFrames;

  void reset() {
    _previous = null;
    _stableStopwatch?.stop();
    _stableStopwatch = null;
    _stableFrames = 0;
  }

  /// Returns true once enough consecutive frames have changed very little.
  /// [bytes] must be BGRA with four bytes per pixel.
  bool addBgraFrame({
    required Uint8List bytes,
    required int width,
    required int height,
    required int bytesPerRow,
    int bytesPerPixel = 4,
  }) {
    if (width < 2 ||
        height < 2 ||
        bytesPerPixel < 4 ||
        bytesPerRow < width * bytesPerPixel ||
        bytes.length < bytesPerRow * height) {
      reset();
      return false;
    }

    final samples = <int>[];
    for (var row = 0; row < sampleRows; row++) {
      final y = ((row + 0.5) * height / sampleRows).floor().clamp(0, height - 1).toInt();
      for (var column = 0; column < sampleColumns; column++) {
        final x = ((column + 0.5) * width / sampleColumns).floor().clamp(0, width - 1).toInt();
        final offset = y * bytesPerRow + x * bytesPerPixel;
        final blue = bytes[offset].toDouble();
        final green = bytes[offset + 1].toDouble();
        final red = bytes[offset + 2].toDouble();
        samples.add((0.114 * blue + 0.587 * green + 0.299 * red).round());
      }
    }

    final previous = _previous;
    _previous = samples;
    if (previous == null || previous.length != samples.length) {
      _stableFrames = 0;
      return false;
    }

    var difference = 0.0;
    for (var index = 0; index < samples.length; index++) {
      difference += (samples[index] - previous[index]).abs();
    }
    final meanDifference = difference / samples.length;
    if (meanDifference <= maximumMeanDifference) {
      _stableStopwatch ??= Stopwatch()..start();
      _stableFrames++;
    } else {
      _stableStopwatch?.stop();
      _stableStopwatch = null;
      _stableFrames = 0;
    }
    return _stableFrames >= requiredStableFrames &&
        (_stableStopwatch?.elapsed ?? Duration.zero) >= minimumStableDuration;
  }
}
