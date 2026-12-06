import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';

void main() {
  group('Writer paragraph spacing metadata', () {
    test('normalizes unsupported Delta keys into Quill style metadata', () {
      final attributes = normalizeWriterParagraphAttributes({
        'align': 'center',
        'spaceBefore': 12.0,
        'spaceAfter': 18.0,
      });

      expect(attributes.containsKey('spaceBefore'), isFalse);
      expect(attributes.containsKey('spaceAfter'), isFalse);
      expect(attributes['align'], 'center');
      expect(attributes['style'], startsWith('offynexbd-paragraph-metrics:'));
      expect(writerParagraphMetric(attributes, 'spaceBefore'), 12.0);
      expect(writerParagraphMetric(attributes, 'spaceAfter'), 18.0);
    });

    test('merges updates without losing other paragraph metrics', () {
      final initial = normalizeWriterParagraphAttributes({
        'spaceBefore': 8.0,
        'spaceAfter': 16.0,
      });
      final updatedStyle = encodeWriterParagraphMetrics(
        initial,
        {'spaceAfter': 24.0},
      );
      final updated = normalizeWriterParagraphAttributes({
        'style': updatedStyle,
      });

      expect(writerParagraphMetric(updated, 'spaceBefore'), 8.0);
      expect(writerParagraphMetric(updated, 'spaceAfter'), 24.0);
    });

    test('reads legacy direct values during round-trip migration', () {
      expect(
        writerParagraphMetric({'spaceBefore': '9.5'}, 'spaceBefore'),
        9.5,
      );
      expect(writerParagraphMetric(const {}, 'spaceBefore'), isNull);
    });

    test('preserves an unrelated existing style value', () {
      final attributes = normalizeWriterParagraphAttributes({
        'style': 'color: #333333',
        'spaceAfter': 10.0,
      });
      expect(writerParagraphMetric(attributes, 'spaceAfter'), 10.0);
      expect(
        attributes['style'],
        contains('color: #333333'),
      );
    });
  });
}
