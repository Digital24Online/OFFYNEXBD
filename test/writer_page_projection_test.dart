import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_projection.dart';
import 'package:offynexbd/lib/modules/writer/writer_automatic_page_layout.dart';

void main() {
  group('WriterPageProjection', () {
    test('keeps the canonical operation sequence and source offsets intact', () {
      final delta = <Map<String, dynamic>>[
        {'insert': 'বাংলা'},
        {'insert': ' text\n', 'attributes': {'bold': true}},
        {'insert': {'image': 'local-image.png'}},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Next page'},
      ];

      final projection = WriterPageProjection.fromDelta(delta);

      expect(projection.pageCount, 2);
      expect(projection.documentLength, 'বাংলা text\n'.length + 1 + 1 + 'Next page'.length);
      expect(
        projection.pages.expand((page) => page.operations)
            .map((item) => item.sourceOperationIndex).toList(),
        [0, 1, 2, 3, 4],
      );
      expect(
        projection.pages.expand((page) => page.operations)
            .map((item) => item.documentOffset).toList(),
        [0, 'বাংলা'.length, 'বাংলা text\n'.length,
          'বাংলা text\n'.length + 1, 'বাংলা text\n'.length + 2],
      );
      expect(projection.pages.first.endsWithExplicitBreak, isTrue);
      expect(projection.pages.last.operations.last.operation['insert'], 'Next page');
    });

    test('applies a page-local edit to the canonical Delta without changing other pages', () {
      final delta = <Map<String, dynamic>>[
        {'insert': 'First page\n', 'attributes': {'bold': true}},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second page\n', 'attributes': {'italic': true}},
      ];
      final projection = WriterPageProjection.fromDelta(delta);

      final updated = projection.replacePageRange(
        pageIndex: 1,
        startPageOffset: 0,
        endPageOffset: 'Second page\n'.length,
        replacement: [
          {'insert': 'Updated page\n', 'attributes': {'underline': true}},
        ],
        canonicalDelta: delta,
      );

      expect(updated, [
        {'insert': 'First page\n', 'attributes': {'bold': true}},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Updated page\n', 'attributes': {'underline': true}},
      ]);
      expect(delta.last['insert'], 'Second page\n');
    });

    test('rejects page edits against a stale canonical Delta snapshot', () {
      final original = <Map<String, dynamic>>[
        {'insert': 'First\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second\n'},
      ];
      final projection = WriterPageProjection.fromDelta(original);
      final changed = <Map<String, dynamic>>[
        {'insert': 'Other\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second\n'},
      ];

      expect(
        () => projection.replacePageRange(
          pageIndex: 1,
          startPageOffset: 0,
          endPageOffset: 0,
          replacement: const [],
          canonicalDelta: changed,
        ),
        throwsArgumentError,
      );
    });

    test('rejects page-local edits that cross a page boundary', () {
      final delta = <Map<String, dynamic>>[
        {'insert': 'First'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second'},
      ];
      final projection = WriterPageProjection.fromDelta(delta);

      expect(
        () => projection.replacePageRange(
          pageIndex: 0,
          startPageOffset: 0,
          endPageOffset: 6,
          replacement: const [],
          canonicalDelta: delta,
        ),
        throwsRangeError,
      );
    });

    test('recognizes Quill custom page-break envelopes', () {
      final delta = [
        {'insert': 'First page\n'},
        {'insert': {'custom': jsonEncode({'offynexbd-writer-page-break': 'page'})}},
        {'insert': 'Second page\n'},
      ];
      final projection = WriterPageProjection.fromDelta(delta);
      expect(projection.pageCount, 2);
      expect(projection.pages.first.endsWithExplicitBreak, isTrue);
      expect(projection.pages.first.operations.last.isPageBreak, isTrue);
    });

    test('projects measured automatic pages into source-mapped editable Delta fragments', () {
      const sourceText = 'First line wraps onto the next visual page with stable offsets.\n';
      final delta = <Map<String, dynamic>>[
        {'insert': sourceText, 'attributes': {'bold': true}},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: delta,
        maxWidth: 72,
        pageContentHeight: 30,
      );

      expect(layout.pageCount, greaterThan(1));
      final projection = WriterPageProjection.fromMeasuredLayout(
        delta: delta,
        layout: layout,
      );

      expect(projection.pageCount, layout.pageCount);
      expect(projection.documentLength, sourceText.length);
      final projected = projection.pages
          .expand((page) => page.operations)
          .toList()
        ..sort((a, b) => a.documentOffset.compareTo(b.documentOffset));
      expect(projected.map((operation) => operation.documentOffset),
          orderedEquals(projected.map((operation) => operation.documentOffset).toList()..sort()));
      for (var index = 1; index < projected.length; index++) {
        expect(
          projected[index].documentOffset,
          projected[index - 1].documentOffset + projected[index - 1].length,
          reason: 'Measured page fragments must not overlap or leave gaps.',
        );
      }
      expect(projected.map((operation) => operation.operation['insert']).join(),
          sourceText);
      expect(projected.every((operation) =>
          operation.operation['attributes']['bold'] == true), isTrue);
      expect(projection.pageIndexForOffset(projection.pages[1].startOffset), 1);
    });

    test('maps automatic page offsets to their source fragments and local offsets', () {
      const text = 'A short first line.\nA second line that wraps over several visual pages.';
      final delta = <Map<String, dynamic>>[
        {'insert': text, 'attributes': {'italic': true}},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: delta,
        maxWidth: 64,
        pageContentHeight: 24,
      );
      final projection = WriterPageProjection.fromMeasuredLayout(
        delta: delta,
        layout: layout,
      );
      expect(projection.pageCount, greaterThan(1));
      for (var pageIndex = 0; pageIndex < projection.pages.length; pageIndex++) {
        final page = projection.pages[pageIndex];
        if (page.operations.isEmpty) continue;
        final location = projection.locationForOffset(page.startOffset);
        expect(location.pageIndex, pageIndex);
        expect(location.pageOffset, 0);
        expect(location.sourceOperationIndex, page.operations.first.sourceOperationIndex);
        expect(location.operationOffset,
            page.startOffset - page.operations.first.documentOffset);
      }
      final end = projection.locationForOffset(projection.documentLength);
      expect(end.pageIndex, projection.pageCount - 1);
      expect(end.operationIndex, projection.pages.last.operations.length - 1);
    });

    test('replaces a measured visual page without inserting a false paragraph break', () {
      const sourceText =
          'A long continuous paragraph that wraps across several visual pages '
          'without creating real paragraph boundaries until its final newline.\\n';
      final delta = <Map<String, dynamic>>[
        {'insert': sourceText, 'attributes': {'bold': true}},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: delta,
        maxWidth: 58,
        pageContentHeight: 22,
      );
      final projection = WriterPageProjection.fromMeasuredLayout(
        delta: delta,
        layout: layout,
      );
      expect(projection.pageCount, greaterThan(1));
      final firstPage = projection.pages.first;
      final firstPageText = firstPage.operations
          .map((operation) => operation.operation['insert'])
          .whereType<String>()
          .join();
      expect(firstPageText.endsWith('\\n'), isFalse);

      final updated = projection.replacePageRange(
        pageIndex: 0,
        startPageOffset: 0,
        endPageOffset: firstPage.endOffset - firstPage.startOffset,
        replacement: const [
          {'insert': 'Revised first visual fragment'},
        ],
        canonicalDelta: delta,
      );
      final updatedText = updated
          .map((operation) => operation['insert'])
          .whereType<String>()
          .join();
      expect(
        updatedText,
        'Revised first visual fragment${sourceText.substring(firstPage.endOffset)}',
      );
      expect(updatedText, isNot(contains('Revised first visual fragment\\n')));
    });

    test('rejects a measured layout created from a different Delta length', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': 'original\n'}],
        maxWidth: 200,
        pageContentHeight: 200,
      );
      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: [{'insert': 'different\n'}],
          layout: layout,
        ),
        throwsArgumentError,
      );
    });

    test('creates an empty trailing page after an explicit final break', () {
      final projection = WriterPageProjection.fromDelta([
        {'insert': 'Page one'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
      ]);

      expect(projection.pageCount, 2);
      expect(projection.pages.last.operations, isEmpty);
      expect(projection.pages.last.startOffset, projection.documentLength);
    });

    test('preserves empty pages created by consecutive explicit breaks', () {
      final projection = WriterPageProjection.fromDelta([
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
      ]);

      expect(projection.pageCount, 3);
      expect(projection.pages[0].endsWithExplicitBreak, isTrue);
      expect(projection.pages[1].endsWithExplicitBreak, isTrue);
      expect(projection.pages[2].operations, isEmpty);
    });

    test('maps offsets to canonical pages with boundary semantics', () {
      final projection = WriterPageProjection.fromDelta([
        {'insert': 'abc'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'def'},
      ]);

      expect(projection.pageIndexForOffset(0), 0);
      expect(projection.pageIndexForOffset(2), 0);
      expect(projection.pageIndexForOffset(3), 0);
      expect(projection.pageIndexForOffset(4), 1);
      expect(projection.pageIndexForOffset(999), 1);
      expect(projection.pageIndexForOffset(-1), 0);
    });

    test('represents an empty document as one editable page', () {
      final projection = WriterPageProjection.fromDelta([]);

      expect(projection.pageCount, 1);
      expect(projection.documentLength, 0);
      expect(projection.pages.single.operations, isEmpty);
    });


    test('deeply snapshots nested attributes and embed data', () {
      final attributes = <String, dynamic>{'bold': true, 'custom': <String>['one']};
      final embed = <String, dynamic>{'payload': <String, dynamic>{'alt': 'original'}};
      final operation = <String, dynamic>{
        'insert': embed,
        'attributes': attributes,
      };
      final projection = WriterPageProjection.fromDelta([operation]);
      final projected = projection.pages.single.operations.single.operation;

      attributes['bold'] = false;
      (attributes['custom'] as List<String>).add('two');
      (embed['payload'] as Map<String, dynamic>)['alt'] = 'changed';

      expect(projected['attributes']['bold'], isTrue);
      expect(projected['attributes']['custom'], ['one']);
      expect(projected['insert']['payload']['alt'], 'original');
      expect(
        () => (projected['attributes'] as Map<String, dynamic>)['bold'] = false,
        throwsUnsupportedError,
      );
      expect(
        () => (projected['insert']['payload'] as Map<String, dynamic>)['alt'] = 'changed',
        throwsUnsupportedError,
      );
    });

    test('uses UTF-16 code-unit offsets for supplementary Unicode characters', () {
      const firstLine = 'বাংলা 😀 লেখা';
      final projection = WriterPageProjection.fromDelta([
        {'insert': firstLine},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'পরের পৃষ্ঠা'},
      ]);

      // Quill selections and Dart String.length both use UTF-16 code units.
      expect(projection.documentLength, firstLine.length + 1 + 'পরের পৃষ্ঠা'.length);
      expect(projection.pages.first.operations.first.length, firstLine.length);
      expect(projection.pages[1].startOffset, firstLine.length + 1);
      expect(projection.pageIndexForOffset(firstLine.length + 1), 1);
    });

    test('rejects same-length Delta with changed operation boundaries', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'original text\n'},
        ],
        maxWidth: 300,
        pageContentHeight: 300,
      );

      // Equal total length is insufficient: every fragment must still map
      // to the same source operation and UTF-16 offset as the measured Delta.
      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: [
            {'insert': 'original'},
            {'insert': ' text\n'},
          ],
          layout: layout,
        ),
        throwsArgumentError,
      );
    });

    test('rejects an embed replaced by a different embed at the same offset', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': {'offynexbd-writer-page-break': 'page'}},
          {'insert': 'Next page'},
        ],
        maxWidth: 300,
        pageContentHeight: 300,
      );

      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: [
            {'insert': {'offynexbd-writer-shape': '{"type":"rectangle"}'}},
            {'insert': 'Next page'},
          ],
          layout: layout,
        ),
        throwsArgumentError,
      );
    });

    test('does not mutate source Delta operations', () {
      final operation = <String, dynamic>{'insert': 'keep me'};
      final delta = [operation];

      WriterPageProjection.fromDelta(delta);

      expect(operation, {'insert': 'keep me'});
      expect(delta, [operation]);
    });
    test('requires each measured page to be completely covered by ordered fragments', () {
      final delta = <Map<String, dynamic>>[
        {'insert': 'বাংলা text that wraps across multiple visual lines.\n'},
        {'insert': {'image': 'sample.png'}},
        {'insert': 'Final paragraph.\n'},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: delta,
        maxWidth: 72,
        pageContentHeight: 42,
      );
      final projection = WriterPageProjection.fromMeasuredLayout(
        delta: delta,
        layout: layout,
      );

      expect(projection.pageCount, layout.pageCount);
      for (final page in projection.pages) {
        var expectedOffset = page.startOffset;
        for (final fragment in page.operations) {
          expect(fragment.documentOffset, expectedOffset);
          expect(fragment.length, greaterThan(0));
          expectedOffset += fragment.length;
        }
        expect(expectedOffset, page.endOffset);
      }
    });

    test('rejects unsupported and multi-key Delta inserts before projection', () {
      expect(
        () => WriterPageProjection.fromDelta([
          {'insert': 42},
        ]),
        throwsFormatException,
      );
      expect(
        () => WriterPageProjection.fromDelta([
          {'insert': {'image': 'a.png', 'offynexbd-writer-shape': '{}'}},
        ]),
        throwsFormatException,
      );
    });

    test('measured projection rejects multi-key embed payloads', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': {'image': 'a.png'}}],
        maxWidth: 200,
        pageContentHeight: 200,
      );
      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: [
            {'insert': {'image': 'a.png', 'offynexbd-writer-shape': '{}'}},
          ],
          layout: layout,
        ),
        throwsFormatException,
      );
    });

    test('maps page-local selection offsets back to canonical document offsets', () {
      final delta = <Map<String, dynamic>>[
        {'insert': 'A paragraph long enough to wrap across visual pages.\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: delta,
        maxWidth: 72,
        pageContentHeight: 30,
      );
      final projection = WriterPageProjection.fromMeasuredLayout(
        delta: delta,
        layout: layout,
      );

      for (var pageIndex = 0; pageIndex < projection.pageCount; pageIndex++) {
        final page = projection.pages[pageIndex];
        expect(
          projection.documentOffsetForPageOffset(pageIndex, 0),
          page.startOffset,
        );
        final location = projection.locationForPageOffset(pageIndex, 0);
        expect(location.pageIndex, pageIndex);
        expect(location.pageOffset, 0);
      }
      expect(
        () => projection.documentOffsetForPageOffset(
          projection.pageCount,
          0,
        ),
        throwsRangeError,
      );
    });

    test('rejects stale layouts when same-length source text changes', () {
      final measuredDelta = <Map<String, dynamic>>[
        {'insert': 'MMMM glyph widths change page wrapping.\n'},
      ];
      final editedDelta = <Map<String, dynamic>>[
        {'insert': 'iiii glyph widths change page wrapping.\n'},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: measuredDelta,
        maxWidth: 90,
        pageContentHeight: 48,
      );

      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: editedDelta,
          layout: layout,
        ),
        throwsArgumentError,
      );
    });

    test('rejects stale layouts when only text formatting changes', () {
      final measuredDelta = <Map<String, dynamic>>[
        {'insert': 'Same source text', 'attributes': {'size': '16'}},
        {'insert': '\n'},
      ];
      final editedDelta = <Map<String, dynamic>>[
        {'insert': 'Same source text', 'attributes': {'size': '24'}},
        {'insert': '\n'},
      ];
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: measuredDelta,
        maxWidth: 120,
        pageContentHeight: 80,
      );
      expect(
        () => WriterPageProjection.fromMeasuredLayout(
          delta: editedDelta,
          layout: layout,
        ),
        throwsArgumentError,
      );
    });

  });
}
