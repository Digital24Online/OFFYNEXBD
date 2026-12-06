import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_automatic_page_layout.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WriterAutomaticPageLayout', () {
    test('wraps text into measured visual lines and additional pages', () {
      const text =
          'বাংলা লেখার একটি দীর্ঘ অনুচ্ছেদ যা ছোট পৃষ্ঠার প্রস্থে অনেকগুলো লাইনে '
          'ভেঙে যাবে এবং পৃষ্ঠার উচ্চতা কম থাকলে পরের পাতায় যাবে।\n';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': text}],
        maxWidth: 72,
        pageContentHeight: 42,
      );

      expect(layout.pageCount, greaterThan(1));
      expect(layout.documentLength, text.length);
      expect(
        layout.pages.skip(1).every(
          (page) => page.startOffset > 0 && page.startOffset < text.length,
        ),
        isTrue,
        reason: 'page starts: ${layout.pages.map((page) => page.startOffset).toList()}, '
            'page ends: ${layout.pages.map((page) => page.endOffset).toList()}, '
            'text length: ${text.length}',
      );
      expect(
        layout.pages.expand((page) => page.fragments)
            .where((fragment) => fragment.kind == 'text'),
        isNotEmpty,
      );
    });

    test('maps caret offsets to the following page at automatic boundaries', () {
      const text =
          'একটি দীর্ঘ বাংলা অনুচ্ছেদ যা ছোট পৃষ্ঠায় একাধিক লাইনে বিভক্ত হয়ে '
          'পরবর্তী পৃষ্ঠায় প্রবাহিত হবে।\n';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': text}],
        maxWidth: 68,
        pageContentHeight: 38,
      );

      expect(layout.pageCount, greaterThan(1));
      final boundary = layout.pages[1].startOffset;
      expect(layout.pages.first.endOffset, boundary);
      expect(layout.pageIndexForOffset(boundary), 1);
      expect(layout.pageIndexForOffset(0), 0);
      expect(layout.pageIndexForOffset(layout.documentLength), layout.pageCount - 1);
    });

    test('maps document-end caret to the final page after consecutive page breaks', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'প্রথম পৃষ্ঠা\n'},
          {'insert': {'offynexbd-writer-page-break': 'page'}},
          {'insert': {'offynexbd-writer-page-break': 'page'}},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(layout.pageCount, 3);
      expect(layout.documentLength, 'প্রথম পৃষ্ঠা\n'.length + 2);
      expect(layout.pages[0].endOffset, layout.pages[1].startOffset);
      expect(layout.pages[1].endOffset, layout.pages[2].startOffset);
      expect(layout.pageIndexForOffset(layout.documentLength), 2);
      expect(
        layout.pageIndexForOffset(layout.documentLength),
        layout.pageCount - 1,
      );
    });

    test('maps formatted text runs back to their source Delta offsets', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'বাংলা ', 'attributes': {'bold': true}},
          {'insert': 'English paragraph\n'},
        ],
        maxWidth: 500,
        pageContentHeight: 500,
      );
      final fragments = layout.pages.single.fragments;

      expect(fragments.any((item) => item.sourceOperationIndex == 0), isTrue);
      expect(fragments.any((item) => item.sourceOperationIndex == 1), isTrue);
      expect(
        fragments.where((item) => item.sourceOperationIndex == 1)
            .every((item) => item.documentOffset >= 'বাংলা '.length),
        isTrue,
      );
      expect(layout.documentLength, 'বাংলা English paragraph\n'.length);
    });

    test('heading block formatting increases measured line height', () {
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': 'শিরোনাম\n'}],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      final heading = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'শিরোনাম'},
          {'insert': '\n', 'attributes': {'header': 1}},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(
        heading.pages.single.fragments.first.height,
        greaterThan(normal.pages.single.fragments.first.height),
      );
    });

    test('paragraph line height and before/after spacing affect page geometry', () {
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': 'A paragraph with custom vertical rhythm.\nSecond paragraph.\n'}],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      final spaced = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'A paragraph with custom vertical rhythm.'},
          {
            'insert': '\n',
            'attributes': {
              'lineHeight': 2.0,
              'spaceBefore': 12.0,
              'spaceAfter': 18.0,
            },
          },
          {'insert': 'Second paragraph.\n'},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(
        spaced.pages.single.usedHeight,
        greaterThan(normal.pages.single.usedHeight + 25),
      );
      expect(
        spaced.pages.single.fragments.first.height,
        greaterThan(normal.pages.single.fragments.first.height),
      );
    });

    test('canonical Quill line-height changes page geometry', () {
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': 'A paragraph with normal line spacing.\n'}],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      final spacious = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {
            'insert': 'A paragraph with normal line spacing.\n',
            'attributes': {'line-height': 2.0},
          },
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(
        spacious.pages.single.usedHeight,
        greaterThan(normal.pages.single.usedHeight),
      );
    });

    test('persisted paragraph spacing metadata affects page geometry', () {
      final style = encodeWriterParagraphMetrics(
        const {},
        {'spaceBefore': 24.0, 'spaceAfter': 16.0},
      );
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': 'A paragraph.\\n'}],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      final spaced = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {
            'insert': 'A paragraph.\\n',
            'attributes': {'style': style},
          },
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      expect(
        spaced.pages.single.usedHeight,
        greaterThan(normal.pages.single.usedHeight),
      );
    });

    test('paragraph indentation reduces available line width', () {
      const text = 'বাংলা অনুচ্ছেদের দীর্ঘ লেখা যা নির্দিষ্ট প্রস্থে একাধিক লাইনে '
          'ভাঙবে এবং ইন্ডেন্ট থাকলে আরও বেশি জায়গা নেবে।';
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': '$text\n'}],
        maxWidth: 100,
        pageContentHeight: 52,
      );
      final indented = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': text},
          {'insert': '\n', 'attributes': {'indent': 2}},
        ],
        maxWidth: 100,
        pageContentHeight: 52,
      );

      expect(indented.pageCount, greaterThanOrEqualTo(normal.pageCount));
      expect(
        indented.pages.expand((page) => page.fragments).length,
        greaterThan(normal.pages.expand((page) => page.fragments).length),
      );
    });

    test('blank paragraphs consume measured page height and retain source offsets', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': '\n\n'}],
        maxWidth: 300,
        pageContentHeight: 25,
      );

      expect(layout.pageCount, 2);
      expect(layout.pages[0].fragments.single.documentOffset, 0);
      expect(layout.pages[0].fragments.single.sourceTextStart, 0);
      expect(layout.pages[0].fragments.single.sourceTextEnd, 1);
      expect(layout.pages[1].startOffset, 1);
      expect(layout.pages[1].fragments.single.documentOffset, 1);
      expect(layout.documentLength, 2);
    });

    test('blank heading paragraphs reserve the heading line height', () {
      final normal = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': '\n'}],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      final heading = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': '\n', 'attributes': {'header': 1}},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(
        heading.pages.single.fragments.single.height,
        greaterThan(normal.pages.single.fragments.single.height),
      );
    });

    test('explicit page breaks create structural pages including trailing empties', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'প্রথম পৃষ্ঠা\n'},
          {'insert': {'offynexbd-writer-page-break': 'page'}},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(layout.pageCount, 2);
      expect(layout.pages.first.fragments.last.kind, 'pageBreak');
      expect(layout.pages.last.fragments, isEmpty);
      expect(layout.documentLength, 'প্রথম পৃষ্ঠা\n'.length + 1);
    });

    test('image and table embeds remain indivisible mapped blocks', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'Text\n'},
          {'insert': {'image': '/private/image.png'}},
          {
            'insert': {
              'offynexbd-writer-table': {
                'rows': [['A', 'B'], ['C', 'D']],
              },
            },
          },
        ],
        maxWidth: 300,
        pageContentHeight: 120,
      );

      final embeds = layout.pages.expand((page) => page.fragments)
          .where((fragment) => fragment.kind == 'image' ||
              fragment.kind == 'table')
          .toList();
      expect(embeds.map((fragment) => fragment.kind), ['image', 'table']);
      expect(embeds.every((fragment) => fragment.documentLength == 1), isTrue);
      expect(layout.documentLength, 'Text\n'.length + 2);
    });

    test('rejects invalid page dimensions', () {
      expect(
        () => WriterAutomaticPageLayout.fromDelta(
          delta: [{'insert': 'text'}],
          maxWidth: 0,
          pageContentHeight: 100,
        ),
        throwsArgumentError,
      );
    });

    test('empty documents still expose one editable page', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: const [],
        maxWidth: 300,
        pageContentHeight: 500,
      );
      expect(layout.pageCount, 1);
      expect(layout.documentLength, 0);
      expect(layout.pages.single.fragments, isEmpty);
    });

    test('keeps UTF-16 source offsets stable across formatted runs and pages', () {
      const first = 'বাংলা 😀 লেখার একটি দীর্ঘ অংশ ';
      const second = 'যা পরের লাইনে এবং পৃষ্ঠায় প্রবাহিত হবে।\n';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': first, 'attributes': {'bold': true}},
          {'insert': second, 'attributes': {'italic': true}},
        ],
        maxWidth: 74,
        pageContentHeight: 44,
      );

      expect(layout.pageCount, greaterThan(1));
      expect(layout.documentLength, first.length + second.length);

      final fragments = layout.pages
          .expand((page) => page.fragments)
          .where((fragment) => fragment.kind == 'text')
          .toList()
        ..sort((a, b) => a.documentOffset.compareTo(b.documentOffset));

      expect(fragments, isNotEmpty);
      expect(fragments.every((fragment) =>
          fragment.documentOffset >= 0 &&
          fragment.documentOffset + fragment.documentLength <=
              layout.documentLength), isTrue);
      expect(fragments.any((fragment) => fragment.sourceOperationIndex == 0), isTrue);
      expect(fragments.any((fragment) => fragment.sourceOperationIndex == 1), isTrue);
      expect(fragments.any((fragment) =>
          fragment.pageIndex > 0 && fragment.sourceOperationIndex == 1), isTrue);
    });

    test('moves an indivisible image to the next page when remaining space is insufficient', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'শুরু\n'},
          {'insert': {'image': '/private/image.png'}},
          {'insert': 'শেষ\n'},
        ],
        maxWidth: 300,
        pageContentHeight: 120,
      );

      final image = layout.pages
          .expand((page) => page.fragments)
          .singleWhere((fragment) => fragment.kind == 'image');
      expect(image.pageIndex, greaterThan(0));
      expect(image.documentLength, 1);
      expect(layout.pages[image.pageIndex].fragments.first, image);
    });

    test('preserves explicit page-break offsets between measured paragraphs', () {
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': 'প্রথম অংশ\n'},
          {'insert': {'offynexbd-writer-page-break': 'page'}},
          {'insert': 'দ্বিতীয় অংশ\n'},
        ],
        maxWidth: 300,
        pageContentHeight: 500,
      );

      expect(layout.pageCount, 2);
      final pageBreak = layout.pages.first.fragments
          .singleWhere((fragment) => fragment.kind == 'pageBreak');
      expect(pageBreak.documentLength, 1);
      expect(layout.pages.last.startOffset, pageBreak.documentOffset + 1);
      expect(layout.pages.last.fragments.first.documentOffset,
          'প্রথম অংশ\n'.length + 1);
    });


    test('maps every UTF-16 text unit exactly once across page fragments', () {
      const first = 'বাংলা যুক্তাক্ষর ক্ষ ত্র জ্ঞ এবং emoji 😀 ';
      const second = 'formatted দ্বিতীয় অংশ with wrapping across multiple pages.\n';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': first, 'attributes': {'bold': true}},
          {'insert': second, 'attributes': {'italic': true}},
        ],
        maxWidth: 58,
        pageContentHeight: 34,
      );

      final ranges = layout.pages
          .expand((page) => page.fragments)
          .where((fragment) => fragment.kind == 'text')
          .map((fragment) => (
                start: fragment.documentOffset,
                end: fragment.documentOffset + fragment.documentLength,
              ))
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));

      expect(layout.pageCount, greaterThan(1));
      expect(layout.documentLength, first.length + second.length);
      var expectedOffset = 0;
      for (final range in ranges) {
        expect(
          range.start,
          expectedOffset,
          reason: 'Unexpected gap or overlap in source mapping at $expectedOffset',
        );
        expect(range.end, greaterThan(range.start));
        expectedOffset = range.end;
      }
      expect(expectedOffset, layout.documentLength);
    });


    test('keeps Bangla conjuncts and joined emoji intact at page fragment boundaries', () {
      const text = 'বাংলা ক্ষ ত্র জ্ঞ শ্র কার-ফলা-রেফ 👩🏽‍💻 👨‍👩‍👧‍👦 😀‍❤️‍💋‍😀 লেখা চলবে একাধিক পাতায়।\n';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [{'insert': text}],
        maxWidth: 46,
        pageContentHeight: 32,
      );
      final boundaries = <int>{0};
      var cursor = 0;
      for (final grapheme in text.characters) {
        cursor += grapheme.length;
        boundaries.add(cursor);
      }
      final fragments = layout.pages
          .expand((page) => page.fragments)
          .where((fragment) => fragment.kind == 'text')
          .toList()
        ..sort((a, b) => a.documentOffset.compareTo(b.documentOffset));
      expect(layout.pageCount, greaterThan(1));
      expect(fragments, isNotEmpty);
      for (final fragment in fragments) {
        expect(boundaries, contains(fragment.sourceTextStart));
        expect(boundaries, contains(fragment.sourceTextEnd));
      }
      expect(
        fragments.map((fragment) =>
          text.substring(fragment.sourceTextStart, fragment.sourceTextEnd)).join(),
        text,
      );
    });


    test('does not paginate inside a grapheme split across formatted Delta runs', () {
      const firstRun = 'ক';
      const secondRun = '্ষ বাংলা যুক্তাক্ষরের দীর্ঘ অনুচ্ছেদ যা একাধিক পৃষ্ঠায় যাবে।\n';
      final completeText = '$firstRun$secondRun';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': firstRun, 'attributes': {'bold': true}},
          {'insert': secondRun, 'attributes': {'italic': true}},
        ],
        maxWidth: 52,
        pageContentHeight: 32,
      );
      final boundaries = <int>{0};
      var cursor = 0;
      for (final grapheme in completeText.characters) {
        cursor += grapheme.length;
        boundaries.add(cursor);
      }
      expect(layout.pageCount, greaterThan(1));
      for (final page in layout.pages) {
        expect(boundaries, contains(page.startOffset));
        expect(boundaries, contains(page.endOffset));
      }
      final splitConjunct = layout.pages
          .expand((page) => page.fragments)
          .where((fragment) => fragment.sourceOperationIndex == 0 ||
              fragment.sourceOperationIndex == 1)
          .toList();
      expect(splitConjunct.any((fragment) => fragment.pageIndex == 0 &&
          fragment.sourceOperationIndex == 0), isTrue);
      expect(splitConjunct.any((fragment) => fragment.pageIndex == 0 &&
          fragment.sourceOperationIndex == 1), isTrue);
    });

    test('keeps grapheme-safe page offsets after a preceding paragraph', () {
      const prefix = 'আগে\n';
      const firstRun = 'ক';
      const secondRun =
          '্ষ বাংলা যুক্তাক্ষরের দীর্ঘ অনুচ্ছেদ যা একাধিক পৃষ্ঠায় যাবে।\n';
      final completeText = '$prefix$firstRun$secondRun';
      final layout = WriterAutomaticPageLayout.fromDelta(
        delta: [
          {'insert': prefix},
          {'insert': firstRun, 'attributes': {'bold': true}},
          {'insert': secondRun, 'attributes': {'italic': true}},
        ],
        maxWidth: 52,
        pageContentHeight: 48,
      );
      final boundaries = <int>{0};
      var cursor = 0;
      for (final grapheme in completeText.characters) {
        cursor += grapheme.length;
        boundaries.add(cursor);
      }

      expect(layout.pageCount, greaterThan(1));
      expect(
        layout.pages.skip(1).any((page) =>
            page.startOffset > prefix.length &&
            page.startOffset < completeText.length),
        isTrue,
        reason: 'Expected a page break inside the formatted second paragraph',
      );
      for (final page in layout.pages) {
        expect(boundaries, contains(page.startOffset));
        expect(boundaries, contains(page.endOffset));
      }
    });

  });
}
