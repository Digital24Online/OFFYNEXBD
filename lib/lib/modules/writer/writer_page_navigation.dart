import 'writer_automatic_page_layout.dart';

/// Pure page/caret mapping used by Writer's page navigator and page-local
/// editing entry points. All offsets remain canonical Quill UTF-16 offsets.
class WriterPageNavigation {
  const WriterPageNavigation._();

  static int currentPage({
    required WriterAutomaticPageLayout layout,
    required int selectionOffset,
  }) {
    if (layout.pageCount == 0) return 0;
    return layout.pageIndexForOffset(selectionOffset)
        .clamp(0, layout.pageCount - 1)
        .toInt();
  }

  static int caretOffset({
    required WriterAutomaticPageLayout layout,
    required int pageIndex,
    required int documentLength,
  }) {
    if (layout.pages.isEmpty || documentLength <= 0) return 0;
    if (pageIndex < 0 || pageIndex >= layout.pageCount) {
      throw RangeError.index(pageIndex, layout.pages, 'pageIndex');
    }
    // Quill reserves the final document newline; never place the caret after it.
    return layout.pages[pageIndex].startOffset
        .clamp(0, documentLength - 1)
        .toInt();
  }
}
