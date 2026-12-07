import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/lib/modules/writer/writer_text_anchor.dart';

void main() {
  group('WriterTextAnchor', () {
    test('relocates repeated selected text using its surrounding context', () {
      const original = 'first target end | second target end';
      final second = WriterTextAnchor.capture(
        original,
        start: 24,
        end: 30,
      );
      const edited = 'new prefix | first target end | second target end';
      final resolved = WriterTextAnchor.resolve(
        edited,
        storedOffset: (second['startOffset'] as int) + 12,
        selectedText: second['selectedText'] as String,
        prefix: second['anchorPrefix'] as String,
        suffix: second['anchorSuffix'] as String,
      );
      expect(resolved, edited.lastIndexOf('target'));
    });

    test('tracks a selection after text is inserted before its anchor', () {
      const original = 'before important phrase after';
      final anchor = WriterTextAnchor.capture(
        original,
        start: 7,
        end: 24,
      );
      const edited = 'new material before important phrase after';
      final resolved = WriterTextAnchor.resolve(
        edited,
        storedOffset: anchor['startOffset'] as int,
        selectedText: anchor['selectedText'] as String,
        prefix: anchor['anchorPrefix'] as String,
        suffix: anchor['anchorSuffix'] as String,
      );
      expect(
        edited.substring(resolved, resolved + 17),
        'important phrase',
      );
    });

    test('uses the closest surviving context for a collapsed bookmark', () {
      const original = 'chapter one | unique bookmark | chapter two';
      final anchor = WriterTextAnchor.capture(
        original,
        start: 15,
        end: 15,
        contextLength: 12,
      );
      const edited = 'added preface | chapter one | unique bookmark | chapter two';
      final resolved = WriterTextAnchor.resolve(
        edited,
        storedOffset: anchor['startOffset'] as int,
        prefix: anchor['anchorPrefix'] as String,
        suffix: anchor['anchorSuffix'] as String,
      );
      expect(resolved, edited.indexOf('unique bookmark'));
    });

    test('does not split a UTF-16 surrogate pair when capturing context', () {
      const text = 'A😀B';
      final anchor = WriterTextAnchor.capture(
        text,
        start: 2,
        end: 2,
        contextLength: 1,
      );
      expect(anchor['startOffset'], 1);
      expect(anchor['endOffset'], 3);
      expect(anchor['selectedText'], '😀');
    });

    test('falls back to the saved offset when selected text no longer exists', () {
      expect(
        WriterTextAnchor.resolve(
          'all different text',
          storedOffset: 5,
          selectedText: 'removed phrase',
          prefix: 'old before',
          suffix: 'old after',
        ),
        5,
      );
    });
  });
}
