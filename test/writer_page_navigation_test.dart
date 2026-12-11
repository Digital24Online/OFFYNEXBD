import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_automatic_page_layout.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_navigation.dart';

void main() {
  test('resolves current page from canonical selection offsets', () {
    final layout = WriterAutomaticPageLayout.fromDelta(
      delta: [{'insert': 'একটি দীর্ঘ বাংলা লেখা যা অনেক লাইনে ভাগ হয়ে যাবে।\\n'}],
      maxWidth: 55,
      pageContentHeight: 36,
    );
    expect(layout.pageCount, greaterThan(1));
    expect(WriterPageNavigation.currentPage(
      layout: layout,
      selectionOffset: layout.pages[1].startOffset,
    ), 1);
    expect(WriterPageNavigation.currentPage(
      layout: layout,
      selectionOffset: layout.documentLength,
    ), layout.pageCount - 1);
  });

  test('clamps page navigation caret before Quill terminal newline', () {
    final layout = WriterAutomaticPageLayout.fromDelta(
      delta: [{'insert': 'প্রথম পৃষ্ঠা\\n'}, {'insert': {'offynexbd-writer-page-break': 'page'}}],
      maxWidth: 300,
      pageContentHeight: 500,
    );
    expect(WriterPageNavigation.caretOffset(
      layout: layout,
      pageIndex: 0,
      documentLength: layout.documentLength,
    ), 0);
    expect(WriterPageNavigation.caretOffset(
      layout: layout,
      pageIndex: 1,
      documentLength: layout.documentLength,
    ), layout.documentLength - 1);
    expect(() => WriterPageNavigation.caretOffset(
      layout: layout,
      pageIndex: 2,
      documentLength: layout.documentLength,
    ), throwsRangeError);
  });
}
