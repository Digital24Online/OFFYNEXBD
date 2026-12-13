import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'scan_document_service.dart';

/// Detects a high-contrast document boundary in a desktop webcam frame and
/// rectifies the quadrilateral into a flat, page-oriented image.
///
/// Detection is deliberately conservative: if the frame does not contain a
/// sufficiently large, well-formed quadrilateral, the original bytes are
/// returned so the existing manual crop workflow remains available.
class ScanWebcamDocumentProcessor {
  ScanWebcamDocumentProcessor._();

  static const int maxInputBytes = 30 * 1024 * 1024;
  static const int maxPixels = 20 * 1000 * 1000;
  static const int detectionWidth = 640;
  static const int detectionHeight = 480;

  static ScanWebcamCorrectionResult process(Uint8List sourceBytes) {
    if (sourceBytes.isEmpty ||
        sourceBytes.length > maxInputBytes ||
        !ScanDocumentService.isWithinScanImageDimensions(sourceBytes)) {
      throw const FormatException('Webcam image is empty or exceeds 30 MB.');
    }

    final source = img.decodeImage(sourceBytes);
    if (source == null ||
        source.width < 64 ||
        source.height < 64 ||
        source.width > 20000 ||
        source.height > 20000 ||
        source.width * source.height > maxPixels) {
      throw const FormatException('Webcam image is invalid or exceeds 20 megapixels.');
    }

    final scale = math.min(
      1.0,
      math.min(detectionWidth / source.width, detectionHeight / source.height),
    );
    final probe = scale < 1
        ? img.copyResize(
            source,
            width: math.max(1, (source.width * scale).round()).toInt(),
            height: math.max(1, (source.height * scale).round()).toInt(),
          )
        : source;
    final corners = _detectCorners(probe);
    if (corners == null) {
      return ScanWebcamCorrectionResult(
        bytes: sourceBytes,
        detected: false,
        confidence: 0,
        width: source.width,
        height: source.height,
      );
    }

    final sourceCorners = corners
        .map((point) => _Point(point.x / scale, point.y / scale))
        .toList(growable: false);
    final rectified = _rectify(source, sourceCorners);
    final png = Uint8List.fromList(img.encodePng(rectified));
    if (png.isNotEmpty && png.length <= maxInputBytes) {
      return ScanWebcamCorrectionResult(
        bytes: png,
        detected: true,
        confidence: _confidence(corners, probe.width, probe.height),
        width: rectified.width,
        height: rectified.height,
        extension: 'png',
      );
    }
    final jpeg = Uint8List.fromList(img.encodeJpg(rectified, quality: 92));
    if (jpeg.isEmpty || jpeg.length > maxInputBytes) {
      throw const FormatException('Corrected webcam page exceeds the 30 MB limit.');
    }
    return ScanWebcamCorrectionResult(
      bytes: jpeg,
      detected: true,
      confidence: _confidence(corners, probe.width, probe.height),
      width: rectified.width,
      height: rectified.height,
      extension: 'jpg',
    );
  }

  static List<_Point>? _detectCorners(img.Image image) {
    final width = image.width;
    final height = image.height;
    final gray = List<int>.filled(width * height, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = image.getPixel(x, y);
        gray[y * width + x] =
            (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b).round();
      }
    }

    final points = <_Point>[];
    final marginX = math.max(3, (width * 0.025).round()).toInt();
    final marginY = math.max(3, (height * 0.025).round()).toInt();
    for (var y = 1; y < height - 1; y += 1) {
      for (var x = 1; x < width - 1; x += 1) {
        final i = y * width + x;
        final gx = -gray[i - width - 1] + gray[i - width + 1] -
            2 * gray[i - 1] + 2 * gray[i + 1] -
            gray[i + width - 1] + gray[i + width + 1];
        final gy = -gray[i - width - 1] - 2 * gray[i - width] -
            gray[i - width + 1] + gray[i + width - 1] +
            2 * gray[i + width] + gray[i + width + 1];
        final magnitude = math.sqrt(gx * gx + gy * gy).round();
        if (magnitude >= 24 &&
            x >= marginX &&
            x < width - marginX &&
            y >= marginY &&
            y < height - marginY) {
          if (magnitude >= 48) points.add(_Point(x.toDouble(), y.toDouble()));
        }
      }
    }
    if (points.length < 20) return null;

    // Keep the strongest edge points so text and paper texture do not create
    // unbounded hull work on large camera frames.
    if (points.length > 12000) {
      final stride = (points.length / 12000).ceil();
      final sampled = <_Point>[
        for (var index = 0; index < points.length; index += stride)
          points[index],
      ];
      points
        ..clear()
        ..addAll(sampled);
    }
    final hull = _convexHull(points);
    if (hull.length < 4) return null;

    final sums = hull.map((p) => p.x + p.y).toList();
    final differences = hull.map((p) => p.x - p.y).toList();
    final tl = hull[sums.indexOf(sums.reduce((a, b) => math.min(a, b).toDouble()))];
    final br = hull[sums.indexOf(sums.reduce((a, b) => math.max(a, b).toDouble()))];
    final tr = hull[differences.indexOf(differences.reduce((a, b) => math.max(a, b).toDouble()))];
    final bl = hull[differences.indexOf(differences.reduce((a, b) => math.min(a, b).toDouble()))];
    final ordered = <_Point>[tl, tr, br, bl];
    if (ordered.toSet().length != 4) return null;

    final area = _polygonArea(ordered).abs();
    final frameArea = width * height;
    if (area < frameArea * 0.12 || area > frameArea * 0.94) return null;
    if (ordered.any((p) =>
        p.x < marginX || p.x > width - marginX ||
        p.y < marginY || p.y > height - marginY)) {
      return null;
    }
    if (!_isConvex(ordered)) return null;

    final top = _distance(tl, tr);
    final bottom = _distance(bl, br);
    final left = _distance(tl, bl);
    final right = _distance(tr, br);
    final pageWidth = math.max(top, bottom);
    final pageHeight = math.max(left, right);
    if (pageWidth < 80 || pageHeight < 80) return null;
    final ratio = pageWidth / pageHeight;
    if (ratio < 0.28 || ratio > 3.6) return null;
    return ordered;
  }

  static List<_Point> _convexHull(List<_Point> input) {
    final points = input.toSet().toList()
      ..sort((a, b) => a.x == b.x
          ? a.y.compareTo(b.y)
          : a.x.compareTo(b.x));
    if (points.length < 3) return points;
    final lower = <_Point>[];
    for (final point in points) {
      while (lower.length >= 2 &&
          _cross(lower[lower.length - 2], lower.last, point) <= 0) {
        lower.removeLast();
      }
      lower.add(point);
    }
    final upper = <_Point>[];
    for (final point in points.reversed) {
      while (upper.length >= 2 &&
          _cross(upper[upper.length - 2], upper.last, point) <= 0) {
        upper.removeLast();
      }
      upper.add(point);
    }
    lower.removeLast();
    upper.removeLast();
    return [...lower, ...upper];
  }

  static img.Image _rectify(img.Image source, List<_Point> corners) {
    final tl = corners[0], tr = corners[1], br = corners[2], bl = corners[3];
    final width = math.max(_distance(tl, tr), _distance(bl, br)).round();
    final height = math.max(_distance(tl, bl), _distance(tr, br)).round();
    if (width < 2 || height < 2 || width * height > maxPixels) {
      throw const FormatException('Detected document dimensions are invalid.');
    }

    final homography = _solveHomography([
      (0.0, 0.0, tl.x, tl.y),
      (width - 1.0, 0.0, tr.x, tr.y),
      (width - 1.0, height - 1.0, br.x, br.y),
      (0.0, height - 1.0, bl.x, bl.y),
    ]);
    final output = img.Image(width: width, height: height, numChannels: 3);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final denominator = homography[6] * x +
            homography[7] * y + 1;
        if (denominator.abs() < 1e-9) continue;
        final sx = (homography[0] * x +
                homography[1] * y + homography[2]) /
            denominator;
        final sy = (homography[3] * x +
                homography[4] * y + homography[5]) /
            denominator;
        if (sx < 0 || sy < 0 ||
            sx >= source.width - 1 || sy >= source.height - 1) {
          continue;
        }
        final x0 = sx.floor(), y0 = sy.floor();
        final fx = sx - x0, fy = sy - y0;
        final p00 = source.getPixel(x0, y0);
        final p10 = source.getPixel(x0 + 1, y0);
        final p01 = source.getPixel(x0, y0 + 1);
        final p11 = source.getPixel(x0 + 1, y0 + 1);
        final red = _bilinear(p00.r, p10.r, p01.r, p11.r, fx, fy);
        final green = _bilinear(p00.g, p10.g, p01.g, p11.g, fx, fy);
        final blue = _bilinear(p00.b, p10.b, p01.b, p11.b, fx, fy);
        output.setPixelRgb(x, y, red, green, blue);
      }
    }
    return output;
  }

  static List<double> _solveHomography(
    List<(double, double, double, double)> pairs,
  ) {
    final matrix = <List<double>>[];
    for (final (x, y, u, v) in pairs) {
      matrix.add([x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
      matrix.add([0, 0, 0, x, y, 1, -v * x, -v * y, v]);
    }
    for (var column = 0; column < 8; column++) {
      var pivot = column;
      for (var row = column + 1; row < 8; row++) {
        if (matrix[row][column].abs() > matrix[pivot][column].abs()) {
          pivot = row;
        }
      }
      if (matrix[pivot][column].abs() < 1e-10) {
        throw const FormatException('Document perspective transform is singular.');
      }
      final swap = matrix[column];
      matrix[column] = matrix[pivot];
      matrix[pivot] = swap;
      final divisor = matrix[column][column];
      for (var j = column; j <= 8; j++) {
        matrix[column][j] /= divisor;
      }
      for (var row = 0; row < 8; row++) {
        if (row == column) continue;
        final factor = matrix[row][column];
        for (var j = column; j <= 8; j++) {
          matrix[row][j] -= factor * matrix[column][j];
        }
      }
    }
    return List.generate(8, (index) => matrix[index][8]);
  }

  static int _bilinear(
    num a, num b, num c, num d, double x, double y,
  ) {
    final top = a * (1 - x) + b * x;
    final bottom = c * (1 - x) + d * x;
    return (top * (1 - y) + bottom * y).round().clamp(0, 255).toInt();
  }

  static bool _isConvex(List<_Point> points) {
    var sign = 0;
    for (var i = 0; i < points.length; i++) {
      final cross = _cross(
        points[i],
        points[(i + 1) % points.length],
        points[(i + 2) % points.length],
      );
      if (cross.abs() < 1) return false;
      final current = cross.sign.toInt();
      if (sign != 0 && current != sign) return false;
      sign = current;
    }
    return true;
  }

  static double _polygonArea(List<_Point> points) {
    var area = 0.0;
    for (var i = 0; i < points.length; i++) {
      final next = points[(i + 1) % points.length];
      area += points[i].x * next.y - next.x * points[i].y;
    }
    return area / 2;
  }

  static double _cross(_Point a, _Point b, _Point c) =>
      (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);

  static double _distance(_Point a, _Point b) =>
      math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

  static double _confidence(List<_Point> points, int width, int height) {
    final areaRatio = _polygonArea(points).abs() / (width * height);
    final margin = points.map((p) => math.min(
      math.min(p.x, width - p.x),
      math.min(p.y, height - p.y),
    )).reduce((a, b) => math.min(a, b)) / math.min(width, height);
    return (0.55 + areaRatio * 0.25 + margin.clamp(0, 0.2)).clamp(0, 0.99).toDouble();
  }
}

class ScanWebcamCorrectionResult {
  const ScanWebcamCorrectionResult({
    required this.bytes,
    required this.detected,
    required this.confidence,
    required this.width,
    required this.height,
    this.extension = 'jpg',
  });

  final Uint8List bytes;
  final bool detected;
  final double confidence;
  final int width;
  final int height;
  final String extension;
}

class _Point {
  const _Point(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      other is _Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}
