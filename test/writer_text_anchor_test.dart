import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_text_anchor.dart';

void main() {
  group('WriterTextAnchor', () {
    test('relocates repeated selected text using its surrounding context', () {
      const original = 'first target end | second target end';
      final second = WriterTextAnchor.capture(
        original,
        start: 26,
        end: 32,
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
        end: 23,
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
        edited.substring(resolved, resolved + 16),
        'important phrase',
      );
    });

    test('uses right context when a selected range originally starts the document', () {
      const original = 'target follows the first line';
      final anchor = WriterTextAnchor.capture(
        original,
        start: 0,
        end: 6,
      );
      const edited = 'new preface target follows the first line';
      final resolved = WriterTextAnchor.resolve(
        edited,
        storedOffset: 0,
        selectedText: anchor['selectedText'] as String,
        selectedLength: anchor['selectedLength'] as int,
        suffix: anchor['anchorSuffix'] as String,
      );
      expect(resolved, edited.indexOf('target'));
    });

    test('bounds stored excerpts while retaining the full selected range', () {
      const original = 'before important phrase after';
      final anchor = WriterTextAnchor.capture(
        original,
        start: 7,
        end: 23,
        maxSelectedLength: 6,
      );
      expect(anchor['selectedText'], 'import');
      expect(anchor['selectedLength'], 16);
      const edited = 'new text before important phrase after';
      final resolved = WriterTextAnchor.resolve(
        edited,
        storedOffset: 7,
        selectedText: anchor['selectedText'] as String,
        selectedLength: anchor['selectedLength'] as int,
        prefix: anchor['anchorPrefix'] as String,
        suffix: anchor['anchorSuffix'] as String,
      );
      expect(edited.substring(resolved, resolved + 16), 'important phrase');
    });

    test('uses the closest surviving context for a collapsed bookmark', () {
      const original = 'chapter one | unique bookmark | chapter two';
      final anchor = WriterTextAnchor.capture(
        original,
        start: 14,
        end: 14,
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
