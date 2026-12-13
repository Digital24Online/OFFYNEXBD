import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:dart_quill_delta/dart_quill_delta.dart';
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

    test('registered style attribute applies paragraph spacing to a line terminator', () {
      final document = Document.fromJson([
        {'insert': 'Paragraph\n'},
      ]);
      final encodedStyle = encodeWriterParagraphMetrics(
        const <String, dynamic>{},
        const <String, dynamic>{'spaceBefore': 18.0},
      );
      final attribute = StyleAttribute(encodedStyle);
      expect(attribute, isNotNull);
      document.compose(
        Delta()
          ..retain('Paragraph'.length)
          ..retain(1, <String, dynamic>{'style': encodedStyle}),
        ChangeSource.local,
      );
      final operations = document.toDelta().toJson();
      final paragraph = operations.firstWhere((operation) {
        final insert = operation['insert'];
        final attributes = operation['attributes'];
        return insert is String &&
            insert.contains('\n') &&
            attributes is Map &&
            attributes.containsKey('style');
      });
      final attributes = paragraph['attributes'] as Map<String, dynamic>;
      expect(writerParagraphMetric(attributes, 'spaceBefore'), 18.0);
    });
    test('metadata survives a real Quill Document JSON round-trip', () {
      final attributes = normalizeWriterParagraphAttributes({
        'spaceBefore': 14.0,
        'spaceAfter': 20.0,
      });
      final document = Document.fromJson([
        {'insert': 'Preserved paragraph\n', 'attributes': attributes},
      ]);
      final operations = document.toDelta().toJson();
      final paragraph = operations.firstWhere(
        (operation) =>
            operation['insert'] is String &&
            (operation['insert'] as String).contains('Preserved paragraph'),
      );
      final roundTrippedAttributes =
          paragraph['attributes'] as Map<String, dynamic>;

      expect(
        writerParagraphMetric(roundTrippedAttributes, 'spaceBefore'),
        14.0,
      );
      expect(
        writerParagraphMetric(roundTrippedAttributes, 'spaceAfter'),
        20.0,
      );
    });

    test('migrates legacy line-height and paragraph spacing keys', () {
      final migrated = normalizeWriterDelta([
        {
          'insert': 'Legacy paragraph\n',
          'attributes': {
            'lineHeight': 1.5,
            'spaceBefore': 12.0,
            'spaceAfter': 18.0,
          },
        },
      ]);
      final attributes =
          migrated.single['attributes'] as Map<String, dynamic>;

      expect(attributes.containsKey('lineHeight'), isFalse);
      expect(attributes['line-height'], 1.5);
      expect(writerParagraphMetric(attributes, 'spaceBefore'), 12.0);
      expect(writerParagraphMetric(attributes, 'spaceAfter'), 18.0);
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
