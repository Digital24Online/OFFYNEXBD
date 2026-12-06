import 'dart:convert';

const String _writerParagraphMetricsPrefix =
    'offynexbd-paragraph-metrics:';

/// Moves paragraph spacing out of unsupported custom Delta keys and into
/// Quill's registered, ignored `style` attribute so it survives reloads.
Map<String, dynamic> normalizeWriterParagraphAttributes(
  Map<dynamic, dynamic> rawAttributes,
) {
  final attributes = Map<String, dynamic>.from(rawAttributes);
  final spaceBefore = _asFiniteDouble(attributes.remove('spaceBefore'));
  final spaceAfter = _asFiniteDouble(attributes.remove('spaceAfter'));
  if (spaceBefore != null || spaceAfter != null) {
    attributes['style'] = encodeWriterParagraphMetrics(
      attributes,
      <String, dynamic>{
        if (spaceBefore != null) 'spaceBefore': spaceBefore,
        if (spaceAfter != null) 'spaceAfter': spaceAfter,
      },
    );
  }
  return attributes;
}

/// Migrates legacy Writer paragraph attributes before Quill parses a Delta.
List<Map<String, dynamic>> normalizeWriterDelta(List rawDelta) {
  return rawDelta.map((rawOperation) {
    final operation = Map<String, dynamic>.from(rawOperation as Map);
    final rawAttributes = operation['attributes'];
    if (rawAttributes is Map) {
      final attributes = Map<String, dynamic>.from(rawAttributes);
      final legacyLineHeight = attributes.remove('lineHeight');
      if (!attributes.containsKey('line-height') &&
          legacyLineHeight != null) {
        attributes['line-height'] = legacyLineHeight;
      }
      operation['attributes'] =
          normalizeWriterParagraphAttributes(attributes);
    }
    return operation;
  }).toList(growable: false);
}

/// Reads a paragraph spacing value from either a legacy Delta key or the
/// durable metadata stored inside Quill's registered `style` attribute.
double? writerParagraphMetric(
  Map<dynamic, dynamic> attributes,
  String key,
) {
  final direct = _asFiniteDouble(attributes[key]);
  if (direct != null) return direct;

  final style = attributes['style']?.toString();
  if (style == null || !style.startsWith(_writerParagraphMetricsPrefix)) {
    return null;
  }
  try {
    final payload = jsonDecode(
      style.substring(_writerParagraphMetricsPrefix.length),
    );
    if (payload is! Map) return null;
    final metrics = payload['metrics'];
    if (metrics is! Map) return null;
    return _asFiniteDouble(metrics[key]);
  } catch (_) {
    return null;
  }
}

/// Merges paragraph metrics while preserving any unrelated existing style.
String encodeWriterParagraphMetrics(
  Map<dynamic, dynamic> attributes,
  Map<String, dynamic> updates,
) {
  final style = attributes['style']?.toString();
  Map<String, dynamic> metrics = <String, dynamic>{};
  String? originalStyle;

  if (style != null && style.startsWith(_writerParagraphMetricsPrefix)) {
    try {
      final payload = jsonDecode(
        style.substring(_writerParagraphMetricsPrefix.length),
      );
      if (payload is Map) {
        final rawMetrics = payload['metrics'];
        if (rawMetrics is Map) {
          metrics = Map<String, dynamic>.from(rawMetrics);
        }
        originalStyle = payload['originalStyle']?.toString();
      }
    } catch (_) {
      // Preserve a malformed prefixed value as the original style below.
      originalStyle = style;
    }
  } else if (style != null && style.isNotEmpty) {
    originalStyle = style;
  }

  for (final entry in updates.entries) {
    final value = _asFiniteDouble(entry.value);
    if (value != null) metrics[entry.key] = value;
  }
  return _writerParagraphMetricsPrefix +
      jsonEncode(<String, dynamic>{
        'metrics': metrics,
        if (originalStyle != null) 'originalStyle': originalStyle,
      });
}

double? _asFiniteDouble(dynamic value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '');
  return parsed != null && parsed.isFinite ? parsed : null;
}
