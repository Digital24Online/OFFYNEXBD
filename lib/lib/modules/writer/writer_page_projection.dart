import 'dart:convert';
import 'dart:math' as math;
import 'writer_automatic_page_layout.dart';
import 'writer_custom_embed.dart';
import 'writer_page_delta_editor.dart';

// Deep-copy helpers keep the page projection isolated from mutable source Delta data.

Object? _freezeProjectionValue(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key.toString(): _freezeProjectionValue(entry.value),
    });
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_freezeProjectionValue));
  }
  return value;
}

Map<String, dynamic> _freezeProjectionOperation(Map<String, dynamic> source) {
  return _freezeProjectionValue(source) as Map<String, dynamic>;
}
///
/// This deliberately does not rewrite, split, or mutate the saved Delta. Each
/// projected operation retains its original source-operation index and UTF-16
/// document offset so a future paged editor can map selections back to the
/// single canonical Quill document.
class WriterPageProjectionOperation {
  const WriterPageProjectionOperation({
    required this.sourceOperationIndex,
    required this.documentOffset,
    required this.length,
    required this.operation,
    required this.isPageBreak,
  });

  final int sourceOperationIndex;
  final int documentOffset;
  final int length;
  final Map<String, dynamic> operation;
  final bool isPageBreak;

  int get endOffset => documentOffset + length;
}

class WriterProjectedPage {
  const WriterProjectedPage({
    required this.pageIndex,
    required this.startOffset,
    required this.endOffset,
    required this.operations,
    required this.endsWithExplicitBreak,
  });

  final int pageIndex;
  final int startOffset;
  final int endOffset;
  final List<WriterPageProjectionOperation> operations;
  final bool endsWithExplicitBreak;
}

class WriterPageProjectionLocation {
  const WriterPageProjectionLocation({
    required this.pageIndex,
    required this.pageOffset,
    required this.operationIndex,
    required this.sourceOperationIndex,
    required this.operationOffset,
  });

  final int pageIndex;
  final int pageOffset;
  final int? operationIndex;
  final int? sourceOperationIndex;
  final int? operationOffset;
}

class WriterPageProjection {
  const WriterPageProjection._(
    this.pages,
    this.documentLength,
    this.sourceFingerprint,
  );

  final List<WriterProjectedPage> pages;
  final int documentLength;
  final String sourceFingerprint;

  int get pageCount => pages.length;

  static String _fingerprintDelta(List<Map<String, dynamic>> delta) {
    final encoded = jsonEncode(delta);
    var first = 0x811c9dc5;
    var second = 0x9e3779b9;
    for (final unit in encoded.codeUnits) {
      first = ((first ^ unit) * 0x01000193) & 0xffffffff;
      second = ((second + unit) * 0x1b873593) & 0xffffffff;
    }
    return '$first:$second:${delta.length}';
  }

  /// Applies a page-local UTF-16 edit to the canonical document Delta.
  ///
  /// The range must stay within one projected page. This is the synchronization
  /// boundary required by independent page editors: page-local selections are
  /// translated to canonical offsets and only the edited range is replaced.
  /// Untouched text formatting, embeds and page-break nodes remain intact.
  List<Map<String, dynamic>> replacePageRange({
    required int pageIndex,
    required int startPageOffset,
    required int endPageOffset,
    required List<Map<String, dynamic>> replacement,
    required List<Map<String, dynamic>> canonicalDelta,
  }) {
    if (pageIndex < 0 || pageIndex >= pages.length) {
      throw RangeError.index(pageIndex, pages, 'pageIndex');
    }
    if (_fingerprintDelta(canonicalDelta) != sourceFingerprint) {
      throw ArgumentError(
        'Cannot apply a page edit to a changed canonical Delta snapshot.',
      );
    }
    final page = pages[pageIndex];
    final pageLength = page.endOffset - page.startOffset;
    // An explicit page-break embed belongs to the preceding page's source
    // range but is a layout boundary, not editable page content.
    final hasTrailingPageBreak =
        page.operations.isNotEmpty && page.operations.last.isPageBreak;
    final editablePageLength = pageLength - (hasTrailingPageBreak ? 1 : 0);
    if (startPageOffset < 0 ||
        endPageOffset < startPageOffset ||
        endPageOffset > editablePageLength) {
      throw RangeError('Writer page edit cannot cross its page boundary.');
    }
    return WriterPageDeltaEditor.replaceRange(
      source: canonicalDelta,
      startOffset: page.startOffset + startPageOffset,
      endOffset: page.startOffset + endPageOffset,
      replacement: replacement,
    );
  }

  /// Projects explicit page-break embeds only. Automatic visual page
  /// boundaries must be supplied by measured render layout, not guessed from
  /// estimated text heights here.
  factory WriterPageProjection.fromDelta(
    List<Map<String, dynamic>> delta,
  ) {
    final pages = <WriterProjectedPage>[];
    var pageOperations = <WriterPageProjectionOperation>[];
    var offset = 0;
    var pageStart = 0;

    void finishPage({required bool explicitBreak}) {
      pages.add(WriterProjectedPage(
        pageIndex: pages.length,
        startOffset: pageStart,
        endOffset: offset,
        operations: List.unmodifiable(pageOperations),
        endsWithExplicitBreak: explicitBreak,
      ));
      pageOperations = <WriterPageProjectionOperation>[];
      pageStart = offset;
    }

    for (var index = 0; index < delta.length; index++) {
      final source = delta[index];
      final rawInsert = source['insert'];
      if (rawInsert is! String && rawInsert is! Map) {
        throw const FormatException('Writer Delta contains an unsupported insert.');
      }
      if (rawInsert is Map && rawInsert.length != 1) {
        throw const FormatException('Writer Delta embeds must contain exactly one type key.');
      }
      final payload = rawInsert is Map ? decodeWriterCustomEmbed(rawInsert) : null;
      final isBreak = payload?.containsKey('offynexbd-writer-page-break') == true;
      final length = rawInsert is String ? rawInsert.length : 1;
      if (length <= 0) continue;

      pageOperations.add(WriterPageProjectionOperation(
        sourceOperationIndex: index,
        documentOffset: offset,
        length: length,
        operation: _freezeProjectionOperation(source),
        isPageBreak: isBreak,
      ));
      offset += length;

      if (isBreak) finishPage(explicitBreak: true);
    }

    // Always expose one page for an empty document and preserve the empty
    // page after a trailing or consecutive explicit break.
    if (pageOperations.isNotEmpty || pages.isEmpty || pageStart == offset) {
      finishPage(explicitBreak: false);
    }

    return WriterPageProjection._(
      List.unmodifiable(pages),
      offset,
      _fingerprintDelta(delta),
    );
  }

  /// Builds editable page fragments from measured automatic pagination.
  ///
  /// Text fragments are sliced from their original Delta operation using
  /// UTF-16 offsets; attributes and embeds are retained. The source Delta is
  /// never mutated, so callers can create per-page editing documents while
  /// keeping the original document as the canonical save format.
  factory WriterPageProjection.fromMeasuredLayout({
    required List<Map<String, dynamic>> delta,
    required WriterAutomaticPageLayout layout,
  }) {
    var sourceLength = 0;
    final sourceOperationOffsets = <int>[];
    for (final operation in delta) {
      sourceOperationOffsets.add(sourceLength);
      final insert = operation['insert'];
      if (insert is String) {
        sourceLength += insert.length;
      } else if (insert is Map && insert.length == 1) {
        sourceLength++;
      } else if (insert is Map) {
        throw const FormatException('Writer Delta embeds must contain exactly one type key.');
      } else {
        throw const FormatException('Writer Delta contains an unsupported insert.');
      }
    }
    if (sourceLength != layout.documentLength) {
      throw ArgumentError('Measured page layout does not match the source Delta.');
    }
    if (!layout.matchesDelta(delta)) {
      throw ArgumentError('Measured page layout was created from a different Delta snapshot.');
    }
    if (layout.pages.isEmpty) {
      throw StateError('Writer measured layout must contain at least one page.');
    }

    final projectedPages = <WriterProjectedPage>[];
    var previousPageEnd = 0;
    for (var pageIndex = 0; pageIndex < layout.pages.length; pageIndex++) {
      final page = layout.pages[pageIndex];
      if (page.pageIndex != pageIndex ||
          page.startOffset != previousPageEnd ||
          page.endOffset < page.startOffset ||
          page.endOffset > layout.documentLength) {
        throw StateError('Writer measured page ranges are not contiguous and ordered.');
      }
      var previousFragmentEnd = page.startOffset;
      final operations = <WriterPageProjectionOperation>[];
      for (final fragment in page.fragments) {
        final fragmentEnd = fragment.documentOffset + fragment.documentLength;
        if (fragment.documentOffset != previousFragmentEnd ||
            fragmentEnd > page.endOffset) {
          throw StateError('Writer page fragments contain a gap, overlap, or escape their page range.');
        }
        previousFragmentEnd = fragmentEnd;
        if (fragment.sourceOperationIndex < 0 ||
            fragment.sourceOperationIndex >= delta.length) {
          throw StateError('Writer page fragment references a missing Delta operation.');
        }
        if (fragment.pageIndex != page.pageIndex) {
          throw StateError('Writer page fragment belongs to a different page.');
        }
        final source = delta[fragment.sourceOperationIndex];
        final insert = source['insert'];
        final sourceOperationOffset =
            sourceOperationOffsets[fragment.sourceOperationIndex];
        Map<String, dynamic> projected;
        if (fragment.kind == 'text') {
          if (insert is! String ||
              fragment.sourceTextStart < 0 ||
              fragment.sourceTextEnd > insert.length ||
              fragment.sourceTextEnd <= fragment.sourceTextStart ||
              fragment.documentLength !=
                  fragment.sourceTextEnd - fragment.sourceTextStart ||
              fragment.documentOffset !=
                  sourceOperationOffset + fragment.sourceTextStart) {
            throw StateError('Writer text fragment has an invalid source range.');
          }
          projected = <String, dynamic>{
            'insert': insert.substring(
              fragment.sourceTextStart,
              fragment.sourceTextEnd,
            ),
            if (source['attributes'] is Map)
              'attributes': Map<String, dynamic>.from(
                source['attributes'] as Map,
              ),
          };
        } else {
          if (insert is! Map ||
              fragment.documentLength != 1 ||
              fragment.documentOffset != sourceOperationOffset ||
              fragment.sourceTextStart != 0 ||
              fragment.sourceTextEnd != 1) {
            throw StateError('Writer embed fragment has an invalid source operation.');
          }
          final payload = decodeWriterCustomEmbed(insert) ?? insert;
          final expectedKind = payload.containsKey('offynexbd-writer-page-break')
              ? 'pageBreak'
              : payload.containsKey('image')
                  ? 'image'
                  : payload.containsKey('offynexbd-writer-table')
                      ? 'table'
                      : payload.containsKey('offynexbd-writer-shape')
                          ? 'shape'
                          : 'embed';
          if (fragment.kind != expectedKind) {
            throw StateError('Writer embed fragment kind does not match its source operation.');
          }
          projected = Map<String, dynamic>.from(source);
        }
        operations.add(WriterPageProjectionOperation(
          sourceOperationIndex: fragment.sourceOperationIndex,
          documentOffset: fragment.documentOffset,
          length: fragment.documentLength,
          operation: _freezeProjectionOperation(projected),
          isPageBreak: fragment.kind == 'pageBreak',
        ));
      }
      projectedPages.add(WriterProjectedPage(
        pageIndex: page.pageIndex,
        startOffset: page.startOffset,
        endOffset: page.endOffset,
        operations: List.unmodifiable(operations),
        endsWithExplicitBreak: page.fragments.isNotEmpty &&
            page.fragments.last.kind == 'pageBreak',
      ));
      if (previousFragmentEnd != page.endOffset) {
        throw StateError('Writer page fragments do not cover the complete page range.');
      }
      previousPageEnd = page.endOffset;
    }
    if (previousPageEnd != layout.documentLength) {
      throw StateError('Writer measured pages do not cover the complete document.');
    }

    return WriterPageProjection._(
      List.unmodifiable(projectedPages),
      layout.documentLength,
      layout.sourceFingerprint,
    );
  }

  /// Resolves a canonical Quill offset to its visual page and source Delta
  /// operation. At a split-operation boundary, the following fragment wins;
  /// the final document-end offset stays attached to the final fragment.
  WriterPageProjectionLocation locationForOffset(
    int documentOffset, {
    int? preferredPageIndex,
  }) {
    final safeOffset = documentOffset.clamp(0, documentLength).toInt();
    final preferredPageIsValid = preferredPageIndex != null &&
        preferredPageIndex >= 0 && preferredPageIndex < pages.length &&
        safeOffset >= pages[preferredPageIndex].startOffset &&
        safeOffset <= pages[preferredPageIndex].endOffset;
    final pageIndex = preferredPageIsValid
        ? preferredPageIndex
        : pageIndexForOffset(safeOffset);
    final page = pages[pageIndex];
    final pageOffset = (safeOffset - page.startOffset)
        .clamp(0, math.max(0, page.endOffset - page.startOffset))
        .toInt();
    for (var index = 0; index < page.operations.length; index++) {
      final operation = page.operations[index];
      if (safeOffset < operation.endOffset ||
          safeOffset == operation.documentOffset) {
        return WriterPageProjectionLocation(
          pageIndex: pageIndex,
          pageOffset: pageOffset,
          operationIndex: index,
          sourceOperationIndex: operation.sourceOperationIndex,
          operationOffset: (safeOffset - operation.documentOffset)
              .clamp(0, operation.length)
              .toInt(),
        );
      }
      if (safeOffset == operation.endOffset) {
        final hasFollowingFragment = index + 1 < page.operations.length &&
            page.operations[index + 1].documentOffset == safeOffset;
        if (hasFollowingFragment) continue;
        return WriterPageProjectionLocation(
          pageIndex: pageIndex,
          pageOffset: pageOffset,
          operationIndex: index,
          sourceOperationIndex: operation.sourceOperationIndex,
          operationOffset: operation.length,
        );
      }
    }
    return WriterPageProjectionLocation(
      pageIndex: pageIndex,
      pageOffset: pageOffset,
      operationIndex: null,
      sourceOperationIndex: null,
      operationOffset: null,
    );
  }

  /// Converts a page-local UTF-16 selection offset back to the canonical
  /// document offset. This is the reverse mapping needed by independent
  /// page editors while the saved Quill Delta remains canonical.
  int documentOffsetForPageOffset(int pageIndex, int pageOffset) {
    if (pageIndex < 0 || pageIndex >= pages.length) {
      throw RangeError.index(pageIndex, pages, 'pageIndex');
    }
    final page = pages[pageIndex];
    final pageLength = page.endOffset - page.startOffset;
    final safePageOffset = pageOffset.clamp(0, pageLength).toInt();
    return page.startOffset + safePageOffset;
  }

  /// Resolves a page-local selection while retaining the requested page at
  /// shared boundaries and on empty explicit-break pages.
  WriterPageProjectionLocation locationForPageOffset(
    int pageIndex,
    int pageOffset,
  ) {
    final documentOffset = documentOffsetForPageOffset(pageIndex, pageOffset);
    return locationForOffset(
      documentOffset,
      preferredPageIndex: pageIndex,
    );
  }

  /// Finds the projected page containing a canonical document offset.
  /// A boundary offset belongs to the following page, except at document end.
  int pageIndexForOffset(int documentOffset) {
    final safeOffset = documentOffset.clamp(0, documentLength);
    // Prefer the page whose first projected fragment starts at this exact
    // canonical offset. This handles repeated/empty page ranges and ensures
    // a page-start caret is resolved against that page's own source fragment.
    for (var index = pages.length - 1; index > 0; index--) {
      final page = pages[index];
      if (page.startOffset == safeOffset && page.operations.isNotEmpty) {
        return index;
      }
    }
    // The document-end caret belongs to the final page, including an empty
    // trailing page after the last visual fragment.
    if (safeOffset == documentLength) return pages.length - 1;
    for (var index = 0; index < pages.length; index++) {
      final page = pages[index];
      if (safeOffset < page.endOffset) return index;
      if (safeOffset == page.endOffset) {
        if (index == pages.length - 1) return index;
        if (pages[index + 1].startOffset == safeOffset) return index + 1;
        return index;
      }
    }
    return pages.length - 1;
  }
}
