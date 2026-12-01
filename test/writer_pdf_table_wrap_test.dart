import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_pdf_export_service.dart';

void main() {
  test('Writer PDF table respects persisted cell text wrapping', () {
    const longCellText =
        'This is a deliberately long table cell value that needs several lines '
        'when wrapping is enabled.';
    final base = <String, dynamic>{
      'rows': <List<String>>[
        <String>[longCellText],
      ],
      'columnWidths': <double>[60],
      'rowHeights': <double>[24],
    };

    final wrapped = WriterPdfExportService.tableCellRectangles(
      data: <String, dynamic>{...base, 'wrapText': true},
      availableWidth: 60,
    );
    final unwrapped = WriterPdfExportService.tableCellRectangles(
      data: <String, dynamic>{...base, 'wrapText': false},
      availableWidth: 60,
    );
    final legacyDefault = WriterPdfExportService.tableCellRectangles(
      data: base,
      availableWidth: 60,
    );

    expect(wrapped.single['height'], greaterThan(unwrapped.single['height']!));
    expect(legacyDefault.single['height'], wrapped.single['height']);
    expect(unwrapped.single['height'], 24);

    final explicitLineBreaks = WriterPdfExportService.tableCellRectangles(
      data: <String, dynamic>{
        ...base,
        'rows': <List<String>>[
          <String>['First line\\nSecond line'],
        ],
        'wrapText': false,
      },
      availableWidth: 60,
    );
    expect(explicitLineBreaks.single['height'], greaterThan(24));
  });
}
