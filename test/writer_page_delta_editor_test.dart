import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_delta_editor.dart';

void main() {
  group('WriterPageDeltaEditor.replaceRange', () {
    test('replaces a page range while preserving formatting outside it', () {
      final source = <Map<String, dynamic>>[
        {'insert': 'Before ', 'attributes': {'bold': true}},
        {'insert': 'old page'},
        {'insert': '\nAfter\n'},
      ];

      final result = WriterPageDeltaEditor.replaceRange(
        source: source,
        startOffset: 7,
        endOffset: 15,
        replacement: [
          {'insert': 'new page', 'attributes': {'italic': true}},
        ],
      );

      expect(result, [
        {'insert': 'Before ', 'attributes': {'bold': true}},
        {'insert': 'new page', 'attributes': {'italic': true}},
        {'insert': '\nAfter\n'},
      ]);
      expect(source[1]['insert'], 'old page');
    });

    test('preserves untouched embeds and their attributes', () {
      final embed = {'custom': '{"offynexbd-writer-shape":"{}"}'};
      final source = <Map<String, dynamic>>[
        {'insert': 'A'},
        {'insert': embed, 'attributes': {'align': 'center'}},
        {'insert': 'B\n'},
      ];

      final result = WriterPageDeltaEditor.replaceRange(
        source: source,
        startOffset: 0,
        endOffset: 1,
        replacement: [
          {'insert': 'X'},
        ],
      );

      expect(result[1]['insert'], embed);
      expect(result[1]['attributes'], {'align': 'center'});
      expect(result.map((operation) => operation['insert']).toList(),
          ['X', embed, 'B\n']);
    });

    test('retains an embed only when its one-unit range is not deleted', () {
      final embed = {'image': '/local/image.png'};
      final source = <Map<String, dynamic>>[
        {'insert': 'A'},
        {'insert': embed},
        {'insert': 'B'},
      ];

      final result = WriterPageDeltaEditor.replaceRange(
        source: source,
        startOffset: 1,
        endOffset: 2,
        replacement: [
          {'insert': 'replacement'},
        ],
      );

      // Adjacent plain-text inserts are deliberately coalesced; the deleted
      // one-unit embed must not survive the replacement range.
      expect(result.map((operation) => operation['insert']).toList(),
          ['AreplacementB']);
    });

    test('coalesces adjacent text with identical attributes only', () {
      final result = WriterPageDeltaEditor.replaceRange(
        source: [
          {'insert': 'ab', 'attributes': {'bold': true}},
          {'insert': 'cd', 'attributes': {'bold': true}},
          {'insert': '\n'},
        ],
        startOffset: 2,
        endOffset: 2,
        replacement: [
          {'insert': 'X', 'attributes': {'bold': true}},
        ],
      );

      expect(result, [
        {'insert': 'abXcd', 'attributes': {'bold': true}},
        {'insert': '\n'},
      ]);
    });

    test('uses UTF-16 offsets without splitting adjacent supplementary characters', () {
      const original = 'বাংলা 😀 লেখা';
      final emojiOffset = 'বাংলা '.length;
      final result = WriterPageDeltaEditor.replaceRange(
        source: [{'insert': original}],
        startOffset: emojiOffset,
        endOffset: emojiOffset + '😀'.length,
        replacement: [{'insert': '🌍'}],
      );

      expect(result, [{'insert': 'বাংলা 🌍 লেখা'}]);
    });

    test('rejects malformed source operations before applying an edit', () {
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [{'insert': {'image': 'a', 'shape': 'b'}}],
          startOffset: 0,
          endOffset: 0,
          replacement: const [],
        ),
        throwsFormatException,
      );
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [{'insert': 'abc', 'attributes': 'bold'}],
          startOffset: 0,
          endOffset: 0,
          replacement: const [],
        ),
        throwsFormatException,
      );
    });

    test('rejects an edit boundary inside a Bengali grapheme across Delta runs', () {
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [
            {'insert': 'ক'},
            {'insert': 'ি', 'attributes': {'italic': true}},
            {'insert': 'তা'},
          ],
          startOffset: 1,
          endOffset: 2,
          replacement: [{'insert': 'া'}],
        ),
        throwsRangeError,
      );
    });

    test('allows replacing a complete Bengali grapheme cluster', () {
      final result = WriterPageDeltaEditor.replaceRange(
        source: [{'insert': 'কিতাব'}],
        startOffset: 0,
        endOffset: 'কি'.length,
        replacement: [{'insert': 'বা'}],
      );
      expect(result, [{'insert': 'বাতাব'}]);
    });

    test('rejects an edit boundary inside a multi-code-unit emoji', () {
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [{'insert': 'A👩‍💻B'}],
          startOffset: 2,
          endOffset: 3,
          replacement: [{'insert': 'X'}],
        ),
        throwsRangeError,
      );
    });

    test('rejects out-of-range offsets and malformed operations', () {
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [{'insert': 'abc'}],
          startOffset: 0,
          endOffset: 4,
          replacement: const [],
        ),
        throwsRangeError,
      );
      expect(
        () => WriterPageDeltaEditor.replaceRange(
          source: [{'insert': 'abc'}],
          startOffset: 0,
          endOffset: 1,
          replacement: [{'insert': {'image': 'a', 'shape': 'b'}}],
        ),
        throwsFormatException,
      );
    });
  });
}
