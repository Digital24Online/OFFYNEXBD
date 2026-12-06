import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_content_metrics.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';

void main() {
  group('WriterContentMetrics', () {
    const pageHeight = 100.0;

    test('measures actual Quill text and wraps to the available width', () {
      final short = WriterContentMetrics.estimateHeight(
        delta: [{'insert': 'Short line\n'}],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final narrow = WriterContentMetrics.estimateHeight(
        delta: [{'insert': 'A long line of text that must wrap over multiple lines\n'}],
        maxWidth: 55,
        pageContentHeight: pageHeight,
      );
      expect(short, greaterThan(0));
      expect(narrow, greaterThan(short));
    });

    test('larger inline font sizes increase the estimated document height', () {
      final normal = WriterContentMetrics.estimateHeight(
        delta: [{'insert': 'বাংলা English\n'}],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final large = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'বাংলা English', 'attributes': {'size': '48'}},
          {'insert': '\n'},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(large, greaterThan(normal));
    });

    test('list indentation reduces paragraph width in the content estimate', () {
      const text = 'A long paragraph that wraps across several lines when its width is reduced by list indentation.';
      final plain = WriterContentMetrics.estimateHeight(
        delta: [{'insert': '$text\n'}],
        maxWidth: 115,
        pageContentHeight: pageHeight,
      );
      final listed = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': text},
          {'insert': '\n', 'attributes': {'list': 'bullet'}},
        ],
        maxWidth: 115,
        pageContentHeight: pageHeight,
      );
      expect(listed, greaterThan(plain));
    });

    test('paragraph line height and before/after spacing increase the content estimate', () {
      final normal = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'A paragraph with measured line spacing.'},
          {'insert': '\n'},
        ],
        maxWidth: 180,
        pageContentHeight: pageHeight,
      );
      final spaced = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'A paragraph with measured line spacing.'},
          {
            'insert': '\n',
            'attributes': {
              'line-height': 2.0,
              'spaceBefore': 12.0,
              'spaceAfter': 18.0,
            },
          },
        ],
        maxWidth: 180,
        pageContentHeight: pageHeight,
      );
      expect(spaced, greaterThan(normal + 25));
    });

    test('persisted paragraph spacing metadata increases canvas height', () {
      final style = encodeWriterParagraphMetrics(
        const {},
        {'spaceBefore': 12.0, 'spaceAfter': 18.0},
      );
      final normal = WriterContentMetrics.estimateHeight(
        delta: [{'insert': 'Paragraph\\n'}],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final spaced = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'Paragraph\\n', 'attributes': {'style': style}},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(spaced, greaterThan(normal + 25));
    });

    test('heading paragraph attributes increase the content estimate', () {
      final normal = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'Heading text'},
          {'insert': '\n'},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final heading = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'Heading text'},
          {'insert': '\n', 'attributes': {'header': 1}},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(heading, greaterThan(normal));
    });

    test('image and table embeds reserve space in the page estimate', () {
      final text = WriterContentMetrics.estimateHeight(
        delta: [{'insert': 'Text\n'}],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final withImage = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'Text\n'},
          {'insert': {'image': '/private/image.png'}},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final withTable = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'Text\n'},
          {'insert': {'offynexbd-writer-table': '{"rows":[["A","B"],["long cell text","C"]]}' }},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(withImage, greaterThan(text));
      expect(withTable, greaterThan(text));
    });

    test('table page estimate includes rows beyond the first twenty and saved row heights', () {
      final rows = List.generate(
        25,
        (index) => ['Row ${index + 1}', 'বাংলা তথ্য'],
      );
      final height = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': {
            'offynexbd-writer-table': {
              'rows': rows,
              'rowHeights': List<double>.filled(25, 56),
            },
          }},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(height, greaterThanOrEqualTo(25 * 56));
    });

    test('table page estimate accounts for text in vertically merged cells', () {
      final height = WriterContentMetrics.estimateHeight(
        delta: [
          {
            'insert': {
              'offynexbd-writer-table': {
                'rows': [
                  [
                    'A long merged cell paragraph that must wrap over many lines '
                        'without clipping at the bottom of the merged cell.',
                    '',
                  ],
                  ['', ''],
                ],
                'columnWidths': [70, 70],
                'rowHeights': [36, 36],
                'merges': [
                  {
                    'row': 0,
                    'column': 0,
                    'rowSpan': 2,
                    'columnSpan': 2,
                  },
                ],
              },
            },
          },
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );

      expect(height, greaterThan(80));
    });

    test('table page estimate measures horizontal merges at their combined width', () {
      final rows = [
        [
          'A long merged cell paragraph that wraps across several lines '
              'when only one narrow column is available.',
          '',
        ],
      ];
      double estimate(List<Map<String, dynamic>> merges) {
        return WriterContentMetrics.estimateHeight(
          delta: [
            {
              'insert': {
                'offynexbd-writer-table': {
                  'rows': rows,
                  'columnWidths': [70, 70],
                  'rowHeights': [36],
                  'merges': merges,
                },
              },
            },
          ],
          maxWidth: 300,
          pageContentHeight: pageHeight,
        );
      }

      final unmerged = estimate(const <Map<String, dynamic>>[]);
      final merged = estimate(const <Map<String, dynamic>>[
        {
          'row': 0,
          'column': 0,
          'rowSpan': 1,
          'columnSpan': 2,
        },
      ]);

      expect(merged, lessThan(unmerged));
    });

    test('table page estimate respects cells with wrapping disabled', () {
      final rows = [
        ['A very long table cell value that would otherwise wrap many times.'],
      ];
      double estimate(bool wrapText) {
        return WriterContentMetrics.estimateHeight(
          delta: [
            {
              'insert': {
                'offynexbd-writer-table': {
                  'rows': rows,
                  'columnWidths': [70],
                  'rowHeights': [36],
                  'wrapText': wrapText,
                },
              },
            },
          ],
          maxWidth: 300,
          pageContentHeight: pageHeight,
        );
      }

      expect(estimate(true), greaterThan(estimate(false)));
    });

    test('explicit page break advances the estimate to the next page', () {
      final height = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': 'First page\n'},
          {'insert': {'offynexbd-writer-page-break': 'page'}},
          {'insert': 'Second page\n'},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(height, greaterThanOrEqualTo(pageHeight));
    });

    test('explicit page break is counted as a separate page in the page count', () {
      final delta = [
        {'insert': 'First page\n'},
        {'insert': {'offynexbd-writer-page-break': 'page'}},
        {'insert': 'Second page\n'},
      ];

      expect(
        WriterContentMetrics.estimatePageCount(
          delta: delta,
          maxWidth: 300,
          pageContentHeight: pageHeight,
        ),
        2,
      );
    });

    test('counts consecutive and empty-document page breaks as structural pages', () {
      expect(
        WriterContentMetrics.estimatePageCount(
          delta: [
            {'insert': {'offynexbd-writer-page-break': 'page'}},
            {'insert': {'offynexbd-writer-page-break': 'page'}},
          ],
          maxWidth: 300,
          pageContentHeight: pageHeight,
        ),
        3,
      );

      expect(
        WriterContentMetrics.estimatePageCount(
          delta: [
            {'insert': 'First page\n'},
            {'insert': {'offynexbd-writer-page-break': 'page'}},
          ],
          maxWidth: 300,
          pageContentHeight: pageHeight,
        ),
        2,
      );
    });

    test('calculates page count from content-aware estimate', () {
      expect(WriterContentMetrics.estimatePageCount(
        delta: [{'insert': 'Short paragraph\n'}],
        maxWidth: 300, pageContentHeight: 1000,
      ), 1);
      expect(WriterContentMetrics.estimatePageCount(
        delta: [{'insert': List.filled(100, 'বাংলা লেখা\n').join()}],
        maxWidth: 100, pageContentHeight: 100,
      ), greaterThan(1));
    });

    test('preserves imported font family names from Quill attributes', () {
      expect(
        WriterContentMetrics.fontFamilyFromAttributes({'font': 'Noto Serif Bengali'}),
        'Noto Serif Bengali',
      );
      expect(
        WriterContentMetrics.fontFamilyFromAttributes({'font': 'My Custom Bangla Font'}),
        'My Custom Bangla Font',
      );
      expect(
        WriterContentMetrics.fontFamilyFromAttributes({'font': 'serif'}),
        'serif',
      );
      expect(
        WriterContentMetrics.fontFamilyFromAttributes(const {}),
        'sans-serif',
      );
    });

    test('rejects invalid layout dimensions', () {
      expect(
        () => WriterContentMetrics.estimateHeight(
          delta: [{'insert': 'Text\n'}],
          maxWidth: 0,
          pageContentHeight: pageHeight,
        ),
        throwsArgumentError,
      );
    });
    test('shape embeds reserve their configured visual height', () {
      final short = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': {'offynexbd-writer-shape': '{"height":24}'}},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      final tall = WriterContentMetrics.estimateHeight(
        delta: [
          {'insert': {'offynexbd-writer-shape': '{"height":180}'}},
        ],
        maxWidth: 300,
        pageContentHeight: pageHeight,
      );
      expect(short, greaterThan(40));
      expect(tall, greaterThan(short));
      expect(tall - short, closeTo(156, 0.001));
    });

  });
}
