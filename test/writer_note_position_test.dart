import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_note_position.dart';

void main() {
  test('footnote follows the paragraph containing its reference', () {
    expect(
      writerFootnoteInsertionOffset(
        plainText: 'First paragraph\nSecond paragraph\n',
        selectionOffset: 5,
        markerLength: 3,
      ),
      19,
    );
  });

  test('footnote stays in the final paragraph before document terminator', () {
    expect(
      writerFootnoteInsertionOffset(
        plainText: 'Final paragraph\n',
        selectionOffset: 4,
        markerLength: 3,
      ),
      20,
    );
  });

  test('footnote offset clamps an out-of-range selection', () {
    expect(
      writerFootnoteInsertionOffset(
        plainText: 'Text\n',
        selectionOffset: 999,
        markerLength: 2,
      ),
      5,
    );
  });
}
