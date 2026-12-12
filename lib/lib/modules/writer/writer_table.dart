import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'writer_resource_lifecycle.dart';

/// Measures wrapped cell text so preview rows expand instead of clipping it.
/// Merged cells are measured at their full grid width and height is distributed
/// across their row span without reducing manually enlarged row heights.
List<double> measureWriterTableRowHeights({
  required List<List<String>> rows,
  required List<double> columnWidths,
  required List<double> minimumHeights,
  required TextStyle textStyle,
  required TextDirection textDirection,
  List<Map<String, int>> merges = const <Map<String, int>>[],
  bool wrapText = true,
}) {
  final heights = List<double>.generate(
    rows.length,
    (rowIndex) => rowIndex < minimumHeights.length
        ? minimumHeights[rowIndex]
        : 56.0,
  );
  final columnCount = rows.fold<int>(
    0,
    (maximum, row) => math.max(maximum, row.length).toInt(),
  );
  final validMerges = WriterTableBlockEmbed.normalizedMerges(
    <String, dynamic>{'merges': merges},
    rowCount: rows.length,
    columnCount: columnCount,
  );
  final mergeByCell = <String, Map<String, int>>{};
  for (final merge in validMerges) {
    for (var row = merge['row']!;
        row < merge['row']! + merge['rowSpan']!;
        row++) {
      for (var column = merge['column']!;
          column < merge['column']! + merge['columnSpan']!;
          column++) {
        mergeByCell['$row:$column'] = merge;
      }
    }
  }

  final mergedRequiredHeights = <Map<String, double>>[];
  for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    final row = rows[rowIndex];
    for (var columnIndex = 0;
        columnIndex < row.length && columnIndex < columnWidths.length;
        columnIndex++) {
      final merge = mergeByCell['$rowIndex:$columnIndex'];
      if (merge != null &&
          (merge['row'] != rowIndex || merge['column'] != columnIndex)) {
        continue;
      }
      final span = merge?['columnSpan'] ?? 1;
      final cellWidth = columnWidths
          .skip(columnIndex)
          .take(span)
          .fold<double>(0, (sum, width) => sum + width);
      final availableWidth = math.max(1.0, cellWidth - 16.0).toDouble();
      final painter = TextPainter(
        text: TextSpan(text: row[columnIndex], style: textStyle),
        textDirection: textDirection,
        maxLines: wrapText ? null : 1,
      );
      try {
        painter.layout(maxWidth: availableWidth);
        final requiredHeight = painter.height + 16.0;
        if ((merge?['rowSpan'] ?? 1) > 1) {
          mergedRequiredHeights.add(<String, double>{
            'row': rowIndex.toDouble(),
            'rowSpan': (merge!['rowSpan']!).toDouble(),
            'height': requiredHeight,
          });
        } else {
          heights[rowIndex] = math.max(
            heights[rowIndex],
            requiredHeight,
          ).toDouble();
        }
      } finally {
        painter.dispose();
      }
    }
  }

  for (final required in mergedRequiredHeights) {
    final start = required['row']!.toInt();
    final span = required['rowSpan']!.toInt();
    final end = math.min(rows.length, start + span).toInt();
    final currentHeight = heights
        .skip(start)
        .take(end - start)
        .fold<double>(0, (sum, height) => sum + height);
    final deficit = required['height']! - currentHeight;
    if (deficit <= 0 || end <= start) continue;
    final addition = deficit / (end - start);
    for (var row = start; row < end; row++) {
      heights[row] += addition;
    }
  }
  return heights;
}

/// A text move required before deleting the anchor row or column of a merge.
class WriterTableCellTextTransfer {
  const WriterTableCellTextTransfer({required this.row, required this.column, required this.text});
  final int row;
  final int column;
  final String text;
}
/// Custom Quill block for Writer tables.
/// Keep this type unchanged so previously saved table blocks remain readable.
class WriterTableBlockEmbed extends CustomBlockEmbed {
  static const String embedType = 'offynexbd-writer-table';
  static const int maxRows = 100;
  static const int maxColumns = 50;
  static const int maxCellCharacters = 100000;

  const WriterTableBlockEmbed(String value) : super(embedType, value);

  /// Existing tables default to a header row for backward compatibility,
  /// while an explicit false value must survive editing and round-trips.
  static bool hasHeaderRow(Map<String, dynamic> data) {
    final value = data['headerRow'];
    return value is bool ? value : true;
  }

  /// Reads merged-cell rectangles without changing the legacy rows matrix.
  /// Each entry is {row, column, rowSpan, columnSpan}; invalid/overlapping
  /// entries are discarded so old or malformed documents remain editable.
  static List<Map<String, int>> normalizedMerges(
    Map<String, dynamic> data, {
    required int rowCount,
    required int columnCount,
  }) {
    final raw = data['merges'];
    if (raw is! List || rowCount < 1 || columnCount < 1) {
      return <Map<String, int>>[];
    }
    final result = <Map<String, int>>[];
    final occupied = <String>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final row = item['row'];
      final column = item['column'];
      final rowSpan = item['rowSpan'];
      final columnSpan = item['columnSpan'];
      if (row is! int || column is! int ||
          rowSpan is! int || columnSpan is! int ||
          row < 0 || column < 0 || rowSpan < 1 || columnSpan < 1 ||
          row + rowSpan > rowCount || column + columnSpan > columnCount ||
          (rowSpan == 1 && columnSpan == 1)) {
        continue;
      }
      final keys = <String>[
        for (var r = row; r < row + rowSpan; r++)
          for (var c = column; c < column + columnSpan; c++) '$r:$c',
      ];
      if (keys.any(occupied.contains)) continue;
      occupied.addAll(keys);
      result.add(<String, int>{
        'row': row,
        'column': column,
        'rowSpan': rowSpan,
        'columnSpan': columnSpan,
      });
    }
    return result;
  }

  /// Merges a rectangular selection into its top-left cell. Text from other
  /// cells is retained in order, separated by newlines, rather than discarded.
  static Map<String, dynamic> mergeCells(
    Map<String, dynamic> data, {
    required int firstRow,
    required int firstColumn,
    required int lastRow,
    required int lastColumn,
  }) {
    final rawRows = data['rows'];
    if (rawRows is! List || rawRows.isEmpty) {
      throw ArgumentError('Cannot merge an empty Writer table.');
    }
    final rows = rawRows.map<List<String>>((row) =>
      row is List ? row.map((v) => v?.toString() ?? '').toList()
                  : <String>[row?.toString() ?? '']
    ).toList();
    final rowCount = rows.length;
    final columnCount = rows.fold<int>(1,
      (max, row) => row.length > max ? row.length : max);
    for (final row in rows) {
      while (row.length < columnCount) { row.add(''); }
    }
    final top = firstRow < lastRow ? firstRow : lastRow;
    final bottom = firstRow > lastRow ? firstRow : lastRow;
    final left = firstColumn < lastColumn ? firstColumn : lastColumn;
    final right = firstColumn > lastColumn ? firstColumn : lastColumn;
    if (top < 0 || left < 0 || bottom >= rowCount || right >= columnCount ||
        (top == bottom && left == right)) {
      throw ArgumentError('Select at least two valid Writer table cells.');
    }
    final merges = normalizedMerges(data,
      rowCount: rowCount, columnCount: columnCount);
    for (final merge in merges) {
      final r0 = merge['row']!;
      final c0 = merge['column']!;
      final r1 = r0 + merge['rowSpan']! - 1;
      final c1 = c0 + merge['columnSpan']! - 1;
      final intersects = top <= r1 && bottom >= r0 &&
          left <= c1 && right >= c0;
      final contained = top <= r0 && bottom >= r1 &&
          left <= c0 && right >= c1;
      if (intersects && !contained) {
        throw ArgumentError('Selection cuts through an existing merged cell.');
      }
    }
    final values = <String>[];
    for (var r = top; r <= bottom; r++) {
      for (var c = left; c <= right; c++) {
        final value = rows[r][c];
        if (value.isNotEmpty) values.add(value);
      }
    }
    rows[top][left] = values.join('\n');
    for (var r = top; r <= bottom; r++) {
      for (var c = left; c <= right; c++) {
        if (r != top || c != left) rows[r][c] = '';
      }
    }
    final kept = merges.where((merge) {
      final r = merge['row']!, c = merge['column']!;
      return !(r >= top && r + merge['rowSpan']! - 1 <= bottom &&
          c >= left && c + merge['columnSpan']! - 1 <= right);
    }).toList();
    kept.add(<String, int>{
      'row': top, 'column': left,
      'rowSpan': bottom - top + 1,
      'columnSpan': right - left + 1,
    });
    return <String, dynamic>{...data, 'rows': rows, 'merges': kept};
  }

  /// Splits a merged rectangle at its top-left anchor. Covered cells become
  /// empty cells; the anchor's text is preserved.
  static Map<String, dynamic> splitCell(
    Map<String, dynamic> data, {
    required int row,
    required int column,
  }) {
    final rawRows = data['rows'];
    final rows = rawRows is List ? rawRows : const <dynamic>[];
    final columns = rows.fold<int>(1, (max, item) =>
      item is List && item.length > max ? item.length : max);
    final merges = normalizedMerges(data,
      rowCount: rows.length, columnCount: columns);
    final remaining = merges.where((merge) =>
      merge['row'] != row || merge['column'] != column).toList();
    if (remaining.length == merges.length) return Map<String, dynamic>.from(data);
    return <String, dynamic>{...data, 'merges': remaining};
  }

  /// Calculates text moves needed before deleting a merged anchor row.
  static List<WriterTableCellTextTransfer> rowAnchorTextTransfers({
    required List<List<String>> cellTexts,
    required List<Map<String, int>> merges,
    required int removedRow,
  }) {
    if (removedRow < 0 || removedRow >= cellTexts.length) {
      throw RangeError.range(removedRow, 0, cellTexts.length - 1, 'removedRow');
    }
    final columnCount = cellTexts.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    final valid = normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: cellTexts.length,
      columnCount: columnCount,
    );
    final transfers = <WriterTableCellTextTransfer>[];
    for (final merge in valid) {
      if (merge['row'] != removedRow || merge['rowSpan']! <= 1) continue;
      final column = merge['column']!;
      if (column >= cellTexts[removedRow].length ||
          removedRow + 1 >= cellTexts.length ||
          column >= cellTexts[removedRow + 1].length) {
        continue;
      }
      final moved = cellTexts[removedRow][column];
      if (moved.isEmpty) continue;
      final remaining = cellTexts[removedRow + 1][column];
      transfers.add(WriterTableCellTextTransfer(
        row: removedRow + 1,
        column: column,
        text: remaining.isEmpty ? moved : '$moved\n$remaining',
      ));
    }
    return transfers;
  }

  /// Calculates text moves needed before deleting a merged anchor column.
  static List<WriterTableCellTextTransfer> columnAnchorTextTransfers({
    required List<List<String>> cellTexts,
    required List<Map<String, int>> merges,
    required int removedColumn,
  }) {
    final columnCount = cellTexts.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    if (removedColumn < 0 || removedColumn >= columnCount) {
      throw RangeError.range(removedColumn, 0, columnCount - 1, 'removedColumn');
    }
    final valid = normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: cellTexts.length,
      columnCount: columnCount,
    );
    final transfers = <WriterTableCellTextTransfer>[];
    for (final merge in valid) {
      if (merge['column'] != removedColumn || merge['columnSpan']! <= 1) continue;
      final row = merge['row']!;
      if (row >= cellTexts.length ||
          removedColumn >= cellTexts[row].length ||
          removedColumn + 1 >= cellTexts[row].length) {
        continue;
      }
      final moved = cellTexts[row][removedColumn];
      if (moved.isEmpty) continue;
      final remaining = cellTexts[row][removedColumn + 1];
      transfers.add(WriterTableCellTextTransfer(
        row: row,
        column: removedColumn + 1,
        text: remaining.isEmpty ? moved : '$moved\n$remaining',
      ));
    }
    return transfers;
  }

  /// Keeps merged-cell rectangles attached to the same logical cells when
  /// rows or columns are inserted or removed in the table editor.
  static List<Map<String, int>> insertRowInMerges(
    List<Map<String, int>> merges, {
    required int rowCount,
    required int columnCount,
    required int index,
  }) {
    if (index < 0 || index > rowCount) {
      throw RangeError.range(index, 0, rowCount, 'index');
    }
    return normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: rowCount,
      columnCount: columnCount,
    ).map((merge) {
      final row = merge['row']!;
      final span = merge['rowSpan']!;
      if (index <= row) return <String, int>{...merge, 'row': row + 1};
      if (index < row + span) {
        return <String, int>{...merge, 'rowSpan': span + 1};
      }
      return Map<String, int>.from(merge);
    }).toList(growable: false);
  }

  static List<Map<String, int>> removeRowFromMerges(
    List<Map<String, int>> merges, {
    required int rowCount,
    required int columnCount,
    required int index,
  }) {
    if (index < 0 || index >= rowCount) {
      throw RangeError.range(index, 0, rowCount - 1, 'index');
    }
    final result = <Map<String, int>>[];
    for (final merge in normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: rowCount,
      columnCount: columnCount,
    )) {
      final row = merge['row']!;
      final span = merge['rowSpan']!;
      if (index < row) {
        result.add(<String, int>{...merge, 'row': row - 1});
      } else if (index >= row && index < row + span) {
        if (span > 1) {
          result.add(<String, int>{...merge, 'rowSpan': span - 1});
        }
      } else {
        result.add(Map<String, int>.from(merge));
      }
    }
    return result;
  }

  static List<Map<String, int>> insertColumnInMerges(
    List<Map<String, int>> merges, {
    required int rowCount,
    required int columnCount,
    required int index,
  }) {
    if (index < 0 || index > columnCount) {
      throw RangeError.range(index, 0, columnCount, 'index');
    }
    return normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: rowCount,
      columnCount: columnCount,
    ).map((merge) {
      final column = merge['column']!;
      final span = merge['columnSpan']!;
      if (index <= column) {
        return <String, int>{...merge, 'column': column + 1};
      }
      if (index < column + span) {
        return <String, int>{...merge, 'columnSpan': span + 1};
      }
      return Map<String, int>.from(merge);
    }).toList(growable: false);
  }

  static List<Map<String, int>> removeColumnFromMerges(
    List<Map<String, int>> merges, {
    required int rowCount,
    required int columnCount,
    required int index,
  }) {
    if (index < 0 || index >= columnCount) {
      throw RangeError.range(index, 0, columnCount - 1, 'index');
    }
    final result = <Map<String, int>>[];
    for (final merge in normalizedMerges(
      <String, dynamic>{'merges': merges},
      rowCount: rowCount,
      columnCount: columnCount,
    )) {
      final column = merge['column']!;
      final span = merge['columnSpan']!;
      if (index < column) {
        result.add(<String, int>{...merge, 'column': column - 1});
      } else if (index >= column && index < column + span) {
        if (span > 1) {
          result.add(<String, int>{...merge, 'columnSpan': span - 1});
        }
      } else {
        result.add(Map<String, int>.from(merge));
      }
    }
    return result;
  }

  factory WriterTableBlockEmbed.fromData(Map<String, dynamic> data) {
    return WriterTableBlockEmbed(jsonEncode(data));
  }

  Map<String, dynamic> get tableData {
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Keep malformed/older table data from crashing the editor.
    }
    return <String, dynamic>{'rows': <List<String>>[]};
  }
}

typedef WriterTableEditCallback = Future<void> Function(
  BuildContext context,
  Map<String, dynamic> data,
  int offset,
);

/// Opens the table creator/editor. Returns null when cancelled.
Future<Map<String, dynamic>?> showWriterTableEditor(
  BuildContext context, {
  Map<String, dynamic>? initialData,
  bool isBangla = false,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _WriterTableDialog(
      initialData: initialData,
      isBangla: isBangla,
    ),
  );
}

class _WriterTableDialog extends StatefulWidget {
  const _WriterTableDialog({this.initialData, required this.isBangla});

  final Map<String, dynamic>? initialData;
  final bool isBangla;

  @override
  State<_WriterTableDialog> createState() => _WriterTableDialogState();
}

class _WriterTableDialogState extends State<_WriterTableDialog> {
  late List<List<TextEditingController>> cells;
  late List<double> rowHeights;
  late List<double> columnWidths;
  String _t(String bn, String en) => widget.isBangla ? bn : en;
  int borderColor = 0xFF333333;
  int backgroundColor = 0xFFFFFFFF;
  int selectedRow = 0;
  int selectedColumn = 0;
  bool headerRow = true;
  bool wrapText = true;
  List<Map<String, int>> merges = <Map<String, int>>[];
  Map<String, Map<String, dynamic>> cellStyles = <String, Map<String, dynamic>>{};
  bool _captureMergeStart = true;
  int? _mergeStartRow;
  int? _mergeStartColumn;
  int? _mergeEndRow;
  int? _mergeEndColumn;

  @override
  void initState() {
    super.initState();
    final data = widget.initialData;
    headerRow = WriterTableBlockEmbed.hasHeaderRow(data ?? const <String, dynamic>{});
    borderColor = data?['borderColor'] is int
        ? data!['borderColor'] as int
        : 0xFF333333;
    backgroundColor = data?['backgroundColor'] is int
        ? data!['backgroundColor'] as int
        : 0xFFFFFFFF;

    wrapText = data?['wrapText'] is bool ? data!['wrapText'] as bool : true;

    final rawRows = data?['rows'];
    if (rawRows is List && rawRows.isNotEmpty) {
      final values = rawRows.map<List<String>>((row) {
        if (row is List) {
          return row.map((value) => value?.toString() ?? '').toList();
        }
        return <String>[row?.toString() ?? ''];
      }).toList();

      final columnCount = values.fold<int>(
        1,
        (count, row) => row.length > count ? row.length : count,
      ).toInt();

      cells = values.map<List<TextEditingController>>((row) {
        return List.generate(
          columnCount,
          (index) => TextEditingController(
            text: index < row.length ? row[index] : '',
          ),
        );
      }).toList();
      if (cells.isEmpty) cells = _createEmptyCells();
    } else {
      cells = _createEmptyCells();
    }

    final rawHeights = data?['rowHeights'];
    rowHeights = List<double>.generate(
      cells.length,
      (index) => rawHeights is List && index < rawHeights.length
          ? (rawHeights[index] as num?)?.toDouble().clamp(36.0, 240.0).toDouble() ?? 56.0
          : 56.0,
    );
    final rawWidths = data?['columnWidths'];
    columnWidths = List<double>.generate(
      columnCount,
      (index) => rawWidths is List && index < rawWidths.length
          ? (rawWidths[index] as num?)?.toDouble().clamp(70.0, 480.0).toDouble() ?? 150.0
          : 150.0,
    );
    merges = WriterTableBlockEmbed.normalizedMerges(
      data ?? const <String, dynamic>{},
      rowCount: cells.length,
      columnCount: columnCount,
    );
    final rawCellStyles = data?['cellStyles'];
    if (rawCellStyles is Map) {
      for (final entry in rawCellStyles.entries) {
        final coordinates = entry.key.toString().split(':');
        final style = entry.value;
        if (coordinates.length != 2 || style is! Map) continue;
        final row = int.tryParse(coordinates[0]);
        final column = int.tryParse(coordinates[1]);
        if (row == null || column == null || row < 0 || row >= cells.length ||
            column < 0 || column >= columnCount) {
          continue;
        }
        final normalized = <String, dynamic>{};
        for (final property in ['bold', 'italic', 'underline']) {
          if (style[property] is bool) normalized[property] = style[property];
        }
        if (style['fontSize'] is num) {
          normalized['fontSize'] = (style['fontSize'] as num).toDouble().clamp(8.0, 72.0);
        }
        if (style['color'] is int) normalized['color'] = style['color'];
        if (style['alignment'] is String &&
            const ['left', 'center', 'right', 'justify'].contains(style['alignment'])) {
          normalized['alignment'] = style['alignment'];
        }
        if (normalized.isNotEmpty) cellStyles['$row:$column'] = normalized;
      }
    }
  }

  List<List<TextEditingController>> _createEmptyCells() {
    return List.generate(
      1,
      (_) => List.generate(1, (_) => TextEditingController()),
    );
  }

  int get columnCount => cells.isEmpty ? 1 : cells.first.length;

  String _cellStyleKey(int row, int column) => '$row:$column';

  Map<String, dynamic> _styleForCell(int row, int column) =>
      cellStyles[_cellStyleKey(row, column)] ?? const <String, dynamic>{};

  void _setSelectedCellStyle(String property, dynamic value) {
    setState(() {
      final key = _cellStyleKey(selectedRow, selectedColumn);
      final style = Map<String, dynamic>.from(cellStyles[key] ?? const {});
      if (value == null) {
        style.remove(property);
      } else {
        style[property] = value;
      }
      if (style.isEmpty) {
        cellStyles.remove(key);
      } else {
        cellStyles[key] = style;
      }
    });
  }

  void _toggleSelectedCellStyle(String property) {
    _setSelectedCellStyle(
      property,
      _styleForCell(selectedRow, selectedColumn)[property] != true,
    );
  }

  void _shiftCellStyles({
    required bool rows,
    required int index,
    required bool insert,
  }) {
    final shifted = <String, Map<String, dynamic>>{};
    for (final entry in cellStyles.entries) {
      final coordinates = entry.key.split(':');
      if (coordinates.length != 2) continue;
      var row = int.tryParse(coordinates[0]);
      var column = int.tryParse(coordinates[1]);
      if (row == null || column == null) continue;
      final position = rows ? row : column;
      if (!insert && position == index) continue;
      if (position > index || (insert && position == index)) {
        if (rows) {
          row += insert ? 1 : -1;
        } else {
          column += insert ? 1 : -1;
        }
      }
      shifted['$row:$column'] = Map<String, dynamic>.from(entry.value);
    }
    cellStyles = shifted;
  }

  void _showTableLimitMessage({required bool rows}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(rows
            ? _t('একটি টেবিলে সর্বোচ্চ ১০০টি সারি রাখা যাবে।', 'A Writer table can contain at most 100 rows.')
            : _t('একটি টেবিলে সর্বোচ্চ ৫০টি কলাম রাখা যাবে।', 'A Writer table can contain at most 50 columns.')),
      ),
    );
  }

  void addRow() {
    if (cells.length >= WriterTableBlockEmbed.maxRows) {
      _showTableLimitMessage(rows: true);
      return;
    }
    setState(() {
      merges = WriterTableBlockEmbed.insertRowInMerges(
        merges, rowCount: cells.length, columnCount: columnCount, index: cells.length,
      );
      cells.add(List.generate(columnCount, (_) => TextEditingController()));
      rowHeights.add(56.0);
    });
  }

  void insertRowBefore() {
    if (cells.length >= WriterTableBlockEmbed.maxRows) {
      _showTableLimitMessage(rows: true);
      return;
    }
    setState(() {
      final index = selectedRow.clamp(0, cells.length).toInt();
      _shiftCellStyles(rows: true, index: index, insert: true);
      merges = WriterTableBlockEmbed.insertRowInMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      cells.insert(index, List.generate(columnCount, (_) => TextEditingController()));
      rowHeights.insert(index, 56.0);
    });
  }

  void insertRowAfter() {
    if (cells.length >= WriterTableBlockEmbed.maxRows) {
      _showTableLimitMessage(rows: true);
      return;
    }
    setState(() {
      final index = (selectedRow + 1).clamp(0, cells.length).toInt();
      _shiftCellStyles(rows: true, index: index, insert: true);
      merges = WriterTableBlockEmbed.insertRowInMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      cells.insert(index, List.generate(columnCount, (_) => TextEditingController()));
      rowHeights.insert(index, 56.0);
      selectedRow = index;
    });
  }

  void removeRow() {
    if (cells.length <= 1) return;
    setState(() {
      final index = selectedRow.clamp(0, cells.length - 1).toInt();
      _shiftCellStyles(rows: true, index: index, insert: false);
      final cellTexts = cells.map((row) => row.map((cell) => cell.text).toList()).toList();
      for (final transfer in WriterTableBlockEmbed.rowAnchorTextTransfers(
        cellTexts: cellTexts,
        merges: merges,
        removedRow: index,
      )) {
        cells[transfer.row][transfer.column].text = transfer.text;
      }
      merges = WriterTableBlockEmbed.removeRowFromMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      for (final controller in cells.removeAt(index)) {
        controller.dispose();
      }
      rowHeights.removeAt(index);
      selectedRow = index.clamp(0, cells.length - 1).toInt();
    });
  }

  void addColumn() {
    if (columnCount >= WriterTableBlockEmbed.maxColumns) {
      _showTableLimitMessage(rows: false);
      return;
    }
    setState(() {
      merges = WriterTableBlockEmbed.insertColumnInMerges(
        merges, rowCount: cells.length, columnCount: columnCount, index: columnCount,
      );
      for (final row in cells) {
        row.add(TextEditingController());
      }
      columnWidths.add(150.0);
    });
  }

  void insertColumnBefore() {
    if (columnCount >= WriterTableBlockEmbed.maxColumns) {
      _showTableLimitMessage(rows: false);
      return;
    }
    setState(() {
      final index = selectedColumn.clamp(0, columnCount).toInt();
      _shiftCellStyles(rows: false, index: index, insert: true);
      merges = WriterTableBlockEmbed.insertColumnInMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      for (final row in cells) {
        row.insert(index, TextEditingController());
      }
      columnWidths.insert(index, 150.0);
    });
  }

  void insertColumnAfter() {
    if (columnCount >= WriterTableBlockEmbed.maxColumns) {
      _showTableLimitMessage(rows: false);
      return;
    }
    setState(() {
      final index = (selectedColumn + 1).clamp(0, columnCount).toInt();
      _shiftCellStyles(rows: false, index: index, insert: true);
      merges = WriterTableBlockEmbed.insertColumnInMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      for (final row in cells) {
        row.insert(index, TextEditingController());
      }
      columnWidths.insert(index, 150.0);
      selectedColumn = index;
    });
  }

  void removeColumn() {
    if (columnCount <= 1) return;
    setState(() {
      final index = selectedColumn.clamp(0, columnCount - 1).toInt();
      _shiftCellStyles(rows: false, index: index, insert: false);
      final cellTexts = cells.map((row) => row.map((cell) => cell.text).toList()).toList();
      for (final transfer in WriterTableBlockEmbed.columnAnchorTextTransfers(
        cellTexts: cellTexts,
        merges: merges,
        removedColumn: index,
      )) {
        cells[transfer.row][transfer.column].text = transfer.text;
      }
      merges = WriterTableBlockEmbed.removeColumnFromMerges(
        merges,
        rowCount: cells.length,
        columnCount: columnCount,
        index: index,
      );
      for (final row in cells) {
        row.removeAt(index).dispose();
      }
      columnWidths.removeAt(index);
      selectedColumn = index.clamp(0, columnCount - 1).toInt();
    });
  }

  void resizeSelectedRow(double delta) {
    setState(() {
      final index = selectedRow.clamp(0, rowHeights.length - 1).toInt();
      rowHeights[index] = (rowHeights[index] + delta).clamp(36.0, 240.0).toDouble();
    });
  }

  void resizeSelectedColumn(double delta) {
    setState(() {
      final index = selectedColumn.clamp(0, columnWidths.length - 1).toInt();
      columnWidths[index] = (columnWidths[index] + delta).clamp(70.0, 480.0).toDouble();
    });
  }

  Future<void> chooseColor({required bool chooseBorder}) async {
    const colors = <int>[
      0xFF000000,
      0xFF333333,
      0xFF1565C0,
      0xFF008577,
      0xFFB71C1C,
      0xFFFFC107,
      0xFFFFFFFF,
      0xFFE3F2FD,
      0xFFFFF3E0,
      0xFFE8F5E9,
      0xFFFCE4EC,
    ];

    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(chooseBorder
            ? _t('বর্ডারের রং', 'Border Color')
            : _t('পটভূমির রং', 'Background Color')),
        content: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: colors.map((color) {
            return InkWell(
              onTap: () => Navigator.pop(dialogContext, color),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Color(color),
                  border: Border.all(color: Colors.grey),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );

    if (!mounted || selected == null) return;
    setState(() {
      if (chooseBorder) {
        borderColor = selected;
      } else {
        backgroundColor = selected;
      }
    });
  }

  void mergeSelectedRange() {
    if (_mergeStartRow == null || _mergeStartColumn == null ||
        _mergeEndRow == null || _mergeEndColumn == null) {
      return;
    }
    try {
      final data = WriterTableBlockEmbed.mergeCells(
        <String, dynamic>{
          'rows': cells.map((row) => row.map((cell) => cell.text).toList()).toList(),
          'merges': merges,
        },
        firstRow: _mergeStartRow!,
        firstColumn: _mergeStartColumn!,
        lastRow: _mergeEndRow!,
        lastColumn: _mergeEndColumn!,
      );
      final rows = data['rows'] as List;
      setState(() {
        for (var r = 0; r < cells.length; r++) {
          for (var c = 0; c < columnCount; c++) {
            cells[r][c].text = rows[r][c].toString();
          }
        }
        merges = WriterTableBlockEmbed.normalizedMerges(
          data, rowCount: cells.length, columnCount: columnCount);
        selectedRow = _mergeStartRow!;
        selectedColumn = _mergeStartColumn!;
      });
    } on ArgumentError catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t('সেলের নির্বাচনটি বৈধ নয়: ${error.message ?? ''}', 'Invalid cell selection: ${error.message ?? ''}'))),
      );
    }
  }

  void splitSelectedCell() {
    final data = WriterTableBlockEmbed.splitCell(
      <String, dynamic>{'rows': cells.map((row) =>
        row.map((cell) => cell.text).toList()).toList(), 'merges': merges},
      row: selectedRow,
      column: selectedColumn,
    );
    setState(() {
      merges = WriterTableBlockEmbed.normalizedMerges(
        data, rowCount: cells.length, columnCount: columnCount);
    });
  }

  void saveTable() {
    final rows = cells
        .map((row) => row.map((controller) => controller.text).toList())
        .toList();

    Navigator.of(context).pop(<String, dynamic>{
      'rows': rows,
      'headerRow': headerRow,
      'wrapText': wrapText,
      'version': 1,
      'borderColor': borderColor,
      'backgroundColor': backgroundColor,
      'rowHeights': rowHeights,
      'columnWidths': columnWidths,
      'cellStyles': cellStyles,
      'merges': merges,
    });
  }

  @override
  void dispose() {
    final controllers = cells.expand((row) => row).toList(growable: false);
    disposeWriterResourcesAfterTransition(() {
      for (final controller in controllers) {
        controller.dispose();
      }
    });
    super.dispose();
  }

  /// Keeps icon-and-label actions inside the available phone width.
  /// A Flexible label wraps long translations instead of overflowing its Row.
  Widget _actionButton({
    Key? key,
    required VoidCallback? onPressed,
    required Widget icon,
    required Widget label,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 8),
          Flexible(child: label),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final screenHeight = screenSize.height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenHeight * 0.90),
        child: SizedBox(
          width: (screenSize.width * 0.88).clamp(280.0, 720.0),
          child: Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.initialData == null
                        ? _t('টেবিল তৈরি করুন', 'Create Table')
                        : _t('টেবিল সম্পাদনা', 'Edit Table'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
            SizedBox(
              height: (MediaQuery.sizeOf(context).height * 0.18).clamp(88.0, 140.0),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                _actionButton(
                  onPressed: addRow,
                  icon: const Icon(Icons.add),
                  label: Text(_t('সারি যোগ', 'Add Row')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-insert-row-before'),
                  onPressed: insertRowBefore,
                  icon: const Icon(Icons.arrow_upward),
                  label: Text(_t('উপরে সারি', 'Insert Above')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-insert-row-after'),
                  onPressed: insertRowAfter,
                  icon: const Icon(Icons.arrow_downward),
                  label: Text(_t('নিচে সারি', 'Insert Below')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-delete-selected-row'),
                  onPressed: cells.length <= 1 ? null : removeRow,
                  icon: const Icon(Icons.remove),
                  label: Text(_t('নির্বাচিত সারি মুছুন', 'Delete Selected Row')),
                ),
                _actionButton(
                  onPressed: addColumn,
                  icon: const Icon(Icons.add),
                  label: Text(_t('কলাম যোগ', 'Add Column')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-insert-column-before'),
                  onPressed: insertColumnBefore,
                  icon: const Icon(Icons.arrow_back),
                  label: Text(_t('বামে কলাম', 'Insert Left')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-insert-column-after'),
                  onPressed: insertColumnAfter,
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(_t('ডানে কলাম', 'Insert Right')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-delete-selected-column'),
                  onPressed: columnCount <= 1 ? null : removeColumn,
                  icon: const Icon(Icons.remove),
                  label: Text(_t('নির্বাচিত কলাম মুছুন', 'Delete Selected Column')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-row-height-decrease'),
                  onPressed: () => resizeSelectedRow(-8),
                  icon: const Icon(Icons.height),
                  label: Text(_t('সারি ছোট', 'Shorter Row')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-row-height-increase'),
                  onPressed: () => resizeSelectedRow(8),
                  icon: const Icon(Icons.height),
                  label: Text(_t('সারি বড়', 'Taller Row')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-column-width-decrease'),
                  onPressed: () => resizeSelectedColumn(-12),
                  icon: const Icon(Icons.width_normal),
                  label: Text(_t('কলাম সরু', 'Narrower Column')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-column-width-increase'),
                  onPressed: () => resizeSelectedColumn(12),
                  icon: const Icon(Icons.width_full),
                  label: Text(_t('কলাম চওড়া', 'Wider Column')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-merge-range-start'),
                  onPressed: () => setState(() => _captureMergeStart = true),
                  icon: const Icon(Icons.first_page),
                  label: Text(_t('মার্জের শুরু', 'Set Merge Start')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-merge-range-end'),
                  onPressed: () => setState(() => _captureMergeStart = false),
                  icon: const Icon(Icons.last_page),
                  label: Text(_t('মার্জের শেষ', 'Set Merge End')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-merge-selected-range'),
                  onPressed: _mergeStartRow != null && _mergeEndRow != null
                      ? mergeSelectedRange : null,
                  icon: const Icon(Icons.call_merge),
                  label: Text(_t('ঘর মার্জ', 'Merge Cells')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-split-selected-cell'),
                  onPressed: merges.any((merge) =>
                    merge['row'] == selectedRow &&
                    merge['column'] == selectedColumn) ? splitSelectedCell : null,
                  icon: const Icon(Icons.call_split),
                  label: Text(_t('ঘর আলাদা', 'Split Cell')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-bold'),
                  onPressed: () => _toggleSelectedCellStyle('bold'),
                  icon: const Icon(Icons.format_bold),
                  label: Text(_t('গাঢ়', 'Bold')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-italic'),
                  onPressed: () => _toggleSelectedCellStyle('italic'),
                  icon: const Icon(Icons.format_italic),
                  label: Text(_t('তির্যক', 'Italic')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-underline'),
                  onPressed: () => _toggleSelectedCellStyle('underline'),
                  icon: const Icon(Icons.format_underline),
                  label: Text(_t('আন্ডারলাইন', 'Underline')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-align-left'),
                  onPressed: () => _setSelectedCellStyle('alignment', 'left'),
                  icon: const Icon(Icons.format_align_left),
                  label: Text(_t('বামে', 'Align Left')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-align-center'),
                  onPressed: () => _setSelectedCellStyle('alignment', 'center'),
                  icon: const Icon(Icons.format_align_center),
                  label: Text(_t('মাঝে', 'Center')),
                ),
                _actionButton(
                  key: const ValueKey('writer-table-cell-align-right'),
                  onPressed: () => _setSelectedCellStyle('alignment', 'right'),
                  icon: const Icon(Icons.format_align_right),
                  label: Text(_t('ডানে', 'Align Right')),
                ),
                OutlinedButton(
                  onPressed: () => chooseColor(chooseBorder: true),
                  child: Text(_t('বর্ডারের রং', 'Border Color')),
                ),
                OutlinedButton(
                  onPressed: () => chooseColor(chooseBorder: false),
                  child: Text(_t('ঘরের রং', 'Cell Fill')),
                  ),
                ],
              ),
            ),
            ),
            const SizedBox(height: 10),
            Text(_t('${cells.length} সারি  ·  $columnCount কলাম', '${cells.length} rows  ·  $columnCount columns')),
            const SizedBox(height: 8),
            Text(_t('নির্বাচিত ঘর: ${selectedRow + 1}, ${selectedColumn + 1}', 'Selected cell: ${selectedRow + 1}, ${selectedColumn + 1}')),
            Text(_t('মার্জ নির্বাচন: শুরু ${_mergeStartRow == null ? '-' : '${_mergeStartRow! + 1},${_mergeStartColumn! + 1}'} → ${_mergeEndRow == null ? '-' : '${_mergeEndRow! + 1},${_mergeEndColumn! + 1}'}', 'Merge selection: ${_mergeStartRow == null ? '-' : '${_mergeStartRow! + 1},${_mergeStartColumn! + 1}'} → ${_mergeEndRow == null ? '-' : '${_mergeEndRow! + 1},${_mergeEndColumn! + 1}'}')),
            SwitchListTile(
              key: const ValueKey('writer-table-wrap-text-toggle'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: wrapText,
              title: Text(_t('ঘরের লেখার Wrap', 'Wrap text in cells')),
              onChanged: (value) => setState(() => wrapText = value),
            ),
            CheckboxListTile(
              key: const ValueKey('writer-table-header-row-toggle'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: headerRow,
              title: Text(_t('প্রথম সারি হেডার', 'First row is a header')),
              onChanged: (value) => setState(() => headerRow = value ?? false),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: (screenHeight * 0.14).clamp(72.0, 112.0),
              child: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Table(
                    columnWidths: <int, TableColumnWidth>{
                      for (var column = 0; column < columnCount; column++)
                        column: FixedColumnWidth(columnWidths[column]),
                    },
                    border: TableBorder.all(color: Color(borderColor)),
                    children: List.generate(cells.length, (rowIndex) {
                      return TableRow(
                        children: List.generate(columnCount, (columnIndex) {
                          return Container(
                            constraints: BoxConstraints(minHeight: rowHeights[rowIndex]),
                            color: Color(backgroundColor),
                            padding: const EdgeInsets.all(5),
                            child: TextField(
                              key: ValueKey('writer-table-cell-$rowIndex-$columnIndex'),
                              keyboardType: TextInputType.multiline,
                              textAlignVertical: TextAlignVertical.top,
                              textAlign: switch (_styleForCell(rowIndex, columnIndex)['alignment']) {
                                'center' => TextAlign.center,
                                'right' => TextAlign.right,
                                'justify' => TextAlign.justify,
                                _ => TextAlign.left,
                              },
                              style: TextStyle(
                                fontWeight: _styleForCell(rowIndex, columnIndex)['bold'] == true
                                    ? FontWeight.bold : FontWeight.normal,
                                fontStyle: _styleForCell(rowIndex, columnIndex)['italic'] == true
                                    ? FontStyle.italic : FontStyle.normal,
                                decoration: _styleForCell(rowIndex, columnIndex)['underline'] == true
                                    ? TextDecoration.underline : TextDecoration.none,
                                fontSize: (_styleForCell(rowIndex, columnIndex)['fontSize'] as num?)?.toDouble(),
                                color: (_styleForCell(rowIndex, columnIndex)['color'] as int?) == null
                                    ? null : Color(_styleForCell(rowIndex, columnIndex)['color'] as int),
                              ),
                              onTap: () {
                                setState(() {
                                  selectedRow = rowIndex;
                                  selectedColumn = columnIndex;
                                  if (_captureMergeStart) {
                                    _mergeStartRow = rowIndex;
                                    _mergeStartColumn = columnIndex;
                                  } else {
                                    _mergeEndRow = rowIndex;
                                    _mergeEndColumn = columnIndex;
                                    _captureMergeStart = true;
                                  }
                                });
                              },
                              controller: cells[rowIndex][columnIndex],
                              maxLength: math.max(
                                WriterTableBlockEmbed.maxCellCharacters,
                                cells[rowIndex][columnIndex].text.length,
                              ).toInt(),
                              maxLines: wrapText ? null : 1,
                              minLines: 1,
                              decoration: InputDecoration(
                                hintText: '${rowIndex + 1}.${columnIndex + 1}',
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.all(8),
                              ),
                            ),
                          );
                        }),
                      );
                    }),
                  ),
                ),
              ),
            ),

                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(_t('বাতিল', 'Cancel')),
                    ),
                    FilledButton.icon(
                      onPressed: saveTable,
                      icon: const Icon(Icons.check),
                      label: Text(_t('টেবিল প্রয়োগ', 'Apply Table')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Map<String, dynamic> _writerTableStyleForCell(
  Map<String, dynamic> data,
  int row,
  int column,
) {
  final styles = data['cellStyles'];
  if (styles is! Map) return const <String, dynamic>{};
  final style = styles['$row:$column'];
  return style is Map
      ? Map<String, dynamic>.from(style)
      : const <String, dynamic>{};
}

/// Renders and edits a table block in the Quill document.
class WriterTableEmbedBuilder extends EmbedBuilder {
  WriterTableEmbedBuilder({required this.onEdit, this.isBangla = false});

  final WriterTableEditCallback onEdit;
  final bool isBangla;

  String _t(String bn, String en) => isBangla ? bn : en;

  @override
  String get key => WriterTableBlockEmbed.embedType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final embed = embedContext.node.value;
    final rawData = embed.data;
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(rawData);
      data = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      data = <String, dynamic>{};
    }

    final rawRows = data['rows'];
    final rows = rawRows is List
        ? rawRows.map<List<String>>((row) {
            if (row is List) {
              return row.map((value) => value?.toString() ?? '').toList();
            }
            return <String>[row?.toString() ?? ''];
          }).toList()
        : <List<String>>[];
    final columnCount = rows.fold<int>(
      1,
      (count, row) => row.length > count ? row.length : count,
    );

    final border = data['borderColor'] is int
        ? data['borderColor'] as int
        : 0xFF333333;
    final background = data['backgroundColor'] is int
        ? data['backgroundColor'] as int
        : 0xFFFFFFFF;
    final hasHeaderRow = WriterTableBlockEmbed.hasHeaderRow(data);
    final rawWidths = data['columnWidths'];
    final widths = List<double>.generate(
      columnCount,
      (index) => rawWidths is List && index < rawWidths.length
          ? (rawWidths[index] as num?)?.toDouble().clamp(70.0, 480.0) ?? 150.0
          : 150.0,
    );
    final rawHeights = data['rowHeights'];
    final minimumHeights = List<double>.generate(
      rows.length,
      (index) => rawHeights is List && index < rawHeights.length
          ? (rawHeights[index] as num?)?.toDouble().clamp(36.0, 240.0) ?? 56.0
          : 56.0,
    );
    final merges = WriterTableBlockEmbed.normalizedMerges(
      data, rowCount: rows.length, columnCount: columnCount);
    final mergeAtCell = <String, Map<String, int>>{};
    for (final merge in merges) {
      for (var r = merge['row']!; r < merge['row']! + merge['rowSpan']!; r++) {
        for (var c = merge['column']!; c < merge['column']! + merge['columnSpan']!; c++) {
          mergeAtCell['$r:$c'] = merge;
        }
      }
    }
    final heights = measureWriterTableRowHeights(
      rows: rows,
      columnWidths: widths,
      minimumHeights: minimumHeights,
      textStyle: Theme.of(context).textTheme.bodyMedium ??
          const TextStyle(fontSize: 14),
      textDirection: Directionality.of(context),
      merges: merges,
      wrapText: data['wrapText'] != false,
    );
    final VoidCallback? editTable = embedContext.readOnly
        ? null
        : () => onEdit(context, data, embedContext.node.documentOffset);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Semantics(
              button: true,
              enabled: editTable != null,
              onTap: editTable,
              child: Tooltip(
                message: _t('টেবিল সম্পাদনা', 'Edit Table'),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 120;
                    return GestureDetector(
                      key: const ValueKey('writer-table-edit-button'),
                      behavior: HitTestBehavior.opaque,
                      onTap: editTable,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: compact
                            ? Icon(
                                Icons.edit,
                                size: 20,
                                color: Theme.of(context).colorScheme.primary,
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.edit,
                                    size: 16,
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _t('টেবিল সম্পাদনা', 'Edit Table'),
                                    style: TextStyle(
                                      color: Theme.of(context).colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (rows.isEmpty)
            Text(_t('টেবিল খালি', 'Empty table'))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: widths.fold<double>(0, (sum, width) => sum + width),
                child: Column(
                  children: List.generate(rows.length, (rowIndex) {
                    final rowHeight = heights[rowIndex];
                    Widget cellWidget(String value, double width, double height, {int? contentRowIndex, required int contentColumnIndex}) {
                      final styleRow = contentRowIndex ?? rowIndex;
                      final cellStyle = _writerTableStyleForCell(data, styleRow, contentColumnIndex);
                      return SizedBox(
                        width: width,
                        height: height,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Color(background),
                            border: Border.all(color: Color(border)),
                          ),
                          padding: const EdgeInsets.all(8),
                          alignment: Alignment.centerLeft,
                          child: Text(
                            value,
                            maxLines: data['wrapText'] == false ? 1 : null,
                            overflow: data['wrapText'] == false ? TextOverflow.clip : TextOverflow.visible,
                            softWrap: data['wrapText'] != false,
                            textAlign: switch (cellStyle['alignment']) {
                              'center' => TextAlign.center,
                              'right' => TextAlign.right,
                              'justify' => TextAlign.justify,
                              _ => TextAlign.left,
                            },
                            style: TextStyle(
                              fontWeight: cellStyle['bold'] == true || (styleRow == 0 && hasHeaderRow)
                                  ? FontWeight.w600 : FontWeight.normal,
                              fontStyle: cellStyle['italic'] == true ? FontStyle.italic : FontStyle.normal,
                              decoration: cellStyle['underline'] == true
                                  ? TextDecoration.underline : TextDecoration.none,
                              fontSize: (cellStyle['fontSize'] as num?)?.toDouble(),
                              color: (cellStyle['color'] as int?) == null ? null : Color(cellStyle['color'] as int),
                            ),
                          ),
                        ),
                      );
                    }

                    final rowCells = <Widget>[];
                    var columnIndex = 0;
                    while (columnIndex < columnCount) {
                      final merge = mergeAtCell['$rowIndex:$columnIndex'];
                      if (merge == null) {
                        rowCells.add(cellWidget(
                          rows[rowIndex][columnIndex], widths[columnIndex], rowHeight, contentColumnIndex: columnIndex));
                        columnIndex++;
                        continue;
                      }
                      final anchorRow = merge['row']!;
                      final anchorColumn = merge['column']!;
                      if (anchorRow < rowIndex) {
                        rowCells.add(SizedBox(width: widths[columnIndex]));
                        columnIndex++;
                        continue;
                      }
                      if (anchorRow == rowIndex && anchorColumn == columnIndex) {
                        final span = merge['columnSpan']!;
                        final mergedWidth = widths.skip(columnIndex).take(span)
                            .fold<double>(0, (sum, width) => sum + width);
                        if (merge['rowSpan']! > 1) {
                          rowCells.add(SizedBox(width: mergedWidth));
                        } else {
                          rowCells.add(cellWidget(
                            rows[rowIndex][columnIndex], mergedWidth, rowHeight, contentColumnIndex: columnIndex));
                        }
                        columnIndex += span;
                        continue;
                      }
                      // A horizontally covered slot is already included in its anchor.
                      columnIndex++;
                    }
                    return SizedBox(
                      width: widths.fold<double>(0, (sum, width) => sum + width),
                      height: rowHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Row(children: rowCells),
                          for (final merge in merges.where((item) =>
                              item['row']! + item['rowSpan']! - 1 == rowIndex &&
                              item['rowSpan']! > 1))
                            Positioned(
                              left: widths.take(merge['column']!)
                                  .fold<double>(0, (sum, width) => sum + width),
                              top: -heights.skip(merge['row']!)
                                  .take(merge['rowSpan']! - 1)
                                  .fold<double>(0, (sum, height) => sum + height),
                              width: widths.skip(merge['column']!)
                                  .take(merge['columnSpan']!)
                                  .fold<double>(0, (sum, width) => sum + width),
                              height: heights.skip(merge['row']!)
                                  .take(merge['rowSpan']!)
                                  .fold<double>(0, (sum, height) => sum + height),
                              child: cellWidget(
                                rows[merge['row']!][merge['column']!],
                                widths.skip(merge['column']!)
                                    .take(merge['columnSpan']!)
                                    .fold<double>(0, (sum, width) => sum + width),
                                heights.skip(merge['row']!).take(merge['rowSpan']!)
                                    .fold<double>(0, (sum, height) => sum + height),
                                contentRowIndex: merge['row'],
                                contentColumnIndex: merge['column']!,
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                ),
              )
            ),
        ],
      ),
    );
  }
}
