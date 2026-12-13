import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offynexbd/lib/modules/writer/writer_table.dart';

void main() {
  group('Writer table editing limits', () {
    test('exposes bounded rows, columns and cell text while retaining legacy data', () {
      expect(WriterTableBlockEmbed.maxRows, 100);
      expect(WriterTableBlockEmbed.maxColumns, 50);
      expect(WriterTableBlockEmbed.maxCellCharacters, 100000);
      final legacy = <String, dynamic>{
        'rows': <List<String>>[
          List<String>.filled(51, 'legacy'),
        ],
      };
      expect(
        WriterTableBlockEmbed.normalizedMerges(
          legacy,
          rowCount: 1,
          columnCount: 51,
        ),
        isEmpty,
      );
      expect((legacy['rows'] as List).single, hasLength(51));
    });
  });

  group('Writer table header-row metadata', () {
    test('defaults older tables to a header row', () {
      expect(
        WriterTableBlockEmbed.hasHeaderRow(const <String, dynamic>{'rows': []}),
        isTrue,
      );
    });

    test('preserves an explicit header row setting', () {
      expect(
        WriterTableBlockEmbed.hasHeaderRow(const <String, dynamic>{
          'rows': [],
          'headerRow': false,
        }),
        isFalse,
      );
      expect(
        WriterTableBlockEmbed.hasHeaderRow(const <String, dynamic>{
          'rows': [],
          'headerRow': true,
        }),
        isTrue,
      );
    });
  });

  group('Writer merged-cell structure after row/column edits', () {
    const merged = <Map<String, int>>[
      <String, int>{
        'row': 1,
        'column': 1,
        'rowSpan': 2,
        'columnSpan': 2,
      },
    ];

    test('inserting before a merged range moves its anchor', () {
      expect(
        WriterTableBlockEmbed.insertRowInMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 1,
        ).single,
        <String, int>{
          'row': 2,
          'column': 1,
          'rowSpan': 2,
          'columnSpan': 2,
        },
      );
    });

    test('inserting inside a merged range expands its span', () {
      expect(
        WriterTableBlockEmbed.insertRowInMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 2,
        ).single['rowSpan'],
        3,
      );
      expect(
        WriterTableBlockEmbed.insertColumnInMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 2,
        ).single['columnSpan'],
        3,
      );
    });

    test('removing the anchor row or column preserves the remaining merged cells', () {
      expect(
        WriterTableBlockEmbed.removeRowFromMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 1,
        ).single,
        <String, int>{
          'row': 1,
          'column': 1,
          'rowSpan': 1,
          'columnSpan': 2,
        },
      );
      expect(
        WriterTableBlockEmbed.removeColumnFromMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 1,
        ).single,
        <String, int>{
          'row': 1,
          'column': 1,
          'rowSpan': 2,
          'columnSpan': 1,
        },
      );
    });

    test('removing before a merged range shifts its anchor', () {
      expect(
        WriterTableBlockEmbed.removeRowFromMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 0,
        ).single['row'],
        0,
      );
      expect(
        WriterTableBlockEmbed.removeColumnFromMerges(
          merged,
          rowCount: 4,
          columnCount: 4,
          index: 0,
        ).single['column'],
        0,
      );
    });

    test('removing the only row or column in a merged range drops the merge', () {
      const singleCellMerge = <Map<String, int>>[
        <String, int>{
          'row': 1,
          'column': 1,
          'rowSpan': 1,
          'columnSpan': 2,
        },
      ];
      expect(
        WriterTableBlockEmbed.removeRowFromMerges(
          singleCellMerge,
          rowCount: 3,
          columnCount: 3,
          index: 1,
        ),
        isEmpty,
      );
      const singleColumnMerge = <Map<String, int>>[
        <String, int>{
          'row': 1,
          'column': 1,
          'rowSpan': 2,
          'columnSpan': 1,
        },
      ];
      expect(
        WriterTableBlockEmbed.removeColumnFromMerges(
          singleColumnMerge,
          rowCount: 3,
          columnCount: 3,
          index: 1,
        ),
        isEmpty,
      );
    });
  });

  group('Writer merged-cell anchor text preservation', () {
    test('deleting a vertical merge anchor transfers and joins its text', () {
      final transfers = WriterTableBlockEmbed.rowAnchorTextTransfers(
        cellTexts: <List<String>>[['top anchor'], ['existing lower text'], ['']],
        merges: const <Map<String, int>>[{'row': 0, 'column': 0, 'rowSpan': 3, 'columnSpan': 1}],
        removedRow: 0,
      );
      expect(transfers, hasLength(1));
      expect(transfers.single.row, 1);
      expect(transfers.single.column, 0);
      expect(transfers.single.text, 'top anchor\nexisting lower text');
    });
    test('deleting a horizontal merge anchor transfers and joins its text', () {
      final transfers = WriterTableBlockEmbed.columnAnchorTextTransfers(
        cellTexts: <List<String>>[['left anchor', 'existing right text', ''], ['', '', '']],
        merges: const <Map<String, int>>[{'row': 0, 'column': 0, 'rowSpan': 1, 'columnSpan': 2}],
        removedColumn: 0,
      );
      expect(transfers, hasLength(1));
      expect(transfers.single.row, 0);
      expect(transfers.single.column, 1);
      expect(transfers.single.text, 'left anchor\nexisting right text');
    });
    test('does not create empty transfers', () {
      final transfers = WriterTableBlockEmbed.rowAnchorTextTransfers(
        cellTexts: <List<String>>[[''], ['keep']],
        merges: const <Map<String, int>>[{'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 1}],
        removedRow: 0,
      );
      expect(transfers, isEmpty);
    });
  });
  group('Writer merged-cell model', () {
    const table = <String, dynamic>{
      'rows': <List<String>>[
        <String>['A', 'B', 'C'],
        <String>['D', 'E', 'F'],
      ],
    };

    test('merges a rectangle and retains cell text in reading order', () {
      final merged = WriterTableBlockEmbed.mergeCells(table,
        firstRow: 0, firstColumn: 0, lastRow: 1, lastColumn: 1);
      expect((merged['rows'] as List)[0][0], 'A\nB\nD\nE');
      expect(WriterTableBlockEmbed.normalizedMerges(merged,
        rowCount: 2, columnCount: 3), <Map<String, int>>[
        <String, int>{'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
      ]);
      expect((merged['rows'] as List)[1], <String>['', '', 'F']);
    });

    test('rejects one-cell and out-of-bounds selections', () {
      expect(() => WriterTableBlockEmbed.mergeCells(table,
        firstRow: 0, firstColumn: 0, lastRow: 0, lastColumn: 0),
        throwsArgumentError);
      expect(() => WriterTableBlockEmbed.mergeCells(table,
        firstRow: 0, firstColumn: 0, lastRow: 3, lastColumn: 0),
        throwsArgumentError);
    });

    test('split removes span metadata without losing anchor text', () {
      final merged = WriterTableBlockEmbed.mergeCells(table,
        firstRow: 0, firstColumn: 0, lastRow: 0, lastColumn: 1);
      final split = WriterTableBlockEmbed.splitCell(merged, row: 0, column: 0);
      expect(split['merges'], isEmpty);
      expect((split['rows'] as List)[0][0], 'A\nB');
    });

    test('ignores malformed, out-of-range and overlapping spans', () {
      final spans = WriterTableBlockEmbed.normalizedMerges(<String, dynamic>{
        'merges': <dynamic>[
          <String, int>{'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
          <String, int>{'row': 1, 'column': 1, 'rowSpan': 1, 'columnSpan': 2},
          <String, int>{'row': 8, 'column': 0, 'rowSpan': 2, 'columnSpan': 1},
        ],
      }, rowCount: 2, columnCount: 3);
      expect(spans, hasLength(1));
    });
  });

  test('table preview row height expands for wrapped cell content', () {
    final heights = measureWriterTableRowHeights(
      rows: <List<String>>[
        <String>[''],
        <String>['A long cell value that must wrap across several lines.'],
      ],
      columnWidths: <double>[72],
      minimumHeights: <double>[56, 56],
      textStyle: const TextStyle(fontSize: 14),
      textDirection: TextDirection.ltr,
    );

    expect(heights[0], 56);
    expect(heights[1], greaterThan(56));
  });

  test('no-wrap table cells do not inflate measured row height', () {
    const rows = <List<String>>[
      <String>[
        'A very long cell value that would otherwise wrap across many lines.',
      ],
    ];
    final wrapped = measureWriterTableRowHeights(
      rows: rows,
      columnWidths: const <double>[70],
      minimumHeights: const <double>[36],
      textStyle: const TextStyle(fontSize: 14),
      textDirection: TextDirection.ltr,
    );
    final clipped = measureWriterTableRowHeights(
      rows: rows,
      columnWidths: const <double>[70],
      minimumHeights: const <double>[36],
      textStyle: const TextStyle(fontSize: 14),
      textDirection: TextDirection.ltr,
      wrapText: false,
    );

    expect(wrapped.single, greaterThan(clipped.single));
    expect(clipped.single, 36);
  });

  test('vertically merged table cells expand their combined row height', () {
    final heights = measureWriterTableRowHeights(
      rows: <List<String>>[
        <String>[
          'A long merged cell paragraph that must wrap over many lines '
              'without clipping at the bottom of the merged cell.',
          '',
        ],
        <String>['', ''],
      ],
      columnWidths: <double>[60, 60],
      minimumHeights: <double>[36, 36],
      textStyle: const TextStyle(fontSize: 14),
      textDirection: TextDirection.ltr,
      merges: const <Map<String, int>>[
        <String, int>{
          'row': 0,
          'column': 0,
          'rowSpan': 2,
          'columnSpan': 2,
        },
      ],
    );

    expect(heights[0] + heights[1], greaterThan(72));
    expect(heights[0], greaterThanOrEqualTo(36));
    expect(heights[1], greaterThanOrEqualTo(36));
  });

  test('horizontally merged cells measure text using the combined width', () {
    const rows = <List<String>>[
      <String>[
        'A long merged cell paragraph that should wrap into fewer lines '
            'when both columns are available to the text.',
        '',
      ],
    ];
    const widths = <double>[48, 48];
    const style = TextStyle(fontSize: 14);
    final unmerged = measureWriterTableRowHeights(
      rows: rows,
      columnWidths: widths,
      minimumHeights: const <double>[36],
      textStyle: style,
      textDirection: TextDirection.ltr,
    );
    final merged = measureWriterTableRowHeights(
      rows: rows,
      columnWidths: widths,
      minimumHeights: const <double>[36],
      textStyle: style,
      textDirection: TextDirection.ltr,
      merges: const <Map<String, int>>[
        <String, int>{
          'row': 0,
          'column': 0,
          'rowSpan': 1,
          'columnSpan': 2,
        },
      ],
    );

    expect(merged.single, lessThan(unmerged.single));
  });

  testWidgets('Writer table cell formatting persists and follows inserted rows and columns', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              saved = await showWriterTableEditor(
                context,
                initialData: {'rows': [['A', 'B'], ['C', 'D']]},
              );
            },
            child: const Text('Open styled table'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open styled table'));
    await tester.pumpAndSettle();
    final cell = find.byKey(const ValueKey('writer-table-cell-0-0'));
    await tester.tap(cell);
    final bold = find.byKey(const ValueKey('writer-table-cell-bold'));
    await tester.ensureVisible(bold);
    await tester.tap(bold);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(cell).style?.fontWeight, FontWeight.bold);

    final insertColumn = find.byKey(const ValueKey('writer-table-insert-column-before'));
    if (insertColumn.evaluate().isNotEmpty) {
      await tester.ensureVisible(insertColumn);
      await tester.tap(insertColumn);
      await tester.pumpAndSettle();
    }
    final insertRow = find.byKey(const ValueKey('writer-table-insert-row-before'));
    if (insertRow.evaluate().isNotEmpty) {
      await tester.ensureVisible(insertRow);
      await tester.tap(insertRow);
      await tester.pumpAndSettle();
    }
    final apply = find.text('Apply Table');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    final styles = saved!['cellStyles'] as Map<String, dynamic>;
    expect((styles['1:1'] as Map)['bold'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer table cells grow to show wrapped multiline content', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showWriterTableEditor(context),
              child: const Text('Open table'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open table'));
    await tester.pumpAndSettle();

    final cell = find.byKey(const ValueKey('writer-table-cell-0-0'));
    expect(cell, findsOneWidget);
    final field = tester.widget<TextField>(cell);
    expect(field.maxLines, isNull);
    expect(field.keyboardType, TextInputType.multiline);
    expect(field.textAlignVertical, TextAlignVertical.top);

    await tester.enterText(cell, 'A long table cell\nwith multiple lines\nand wrapped content.');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(cell).controller!.text,
        'A long table cell\nwith multiple lines\nand wrapped content.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('merged tables keep structural row and column actions enabled', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showWriterTableEditor(
              context,
              initialData: {
                'rows': [['A', 'B'], ['C', 'D']],
                'merges': [
                  {'row': 0, 'column': 0, 'rowSpan': 1, 'columnSpan': 2},
                ],
              },
            ),
            child: const Text('Open merged table'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open merged table'));
    await tester.pumpAndSettle();
    for (final label in const ['Add Row', 'Add Column']) {
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, label),
      );
      expect(button.onPressed, isNotNull, reason: '$label should work with merged cells');
    }
    for (final key in const [
      'writer-table-insert-row-before',
      'writer-table-insert-row-after',
      'writer-table-delete-selected-row',
      'writer-table-insert-column-before',
      'writer-table-insert-column-after',
      'writer-table-delete-selected-column',
    ]) {
      final button = tester.widget<OutlinedButton>(find.byKey(ValueKey(key)));
      expect(button.onPressed, isNotNull, reason: '$key should work with merged cells');
    }
    expect(tester.takeException(), isNull);
  });

  test('appending rows and columns preserves existing merged ranges', () {
    const merges = <Map<String, int>>[
      {'row': 0, 'column': 0, 'rowSpan': 2, 'columnSpan': 2},
    ];
    expect(
      WriterTableBlockEmbed.insertRowInMerges(
        merges, rowCount: 2, columnCount: 3, index: 2,
      ),
      merges,
    );
    expect(
      WriterTableBlockEmbed.insertColumnInMerges(
        merges, rowCount: 2, columnCount: 3, index: 3,
      ),
      merges,
    );
  });

}
