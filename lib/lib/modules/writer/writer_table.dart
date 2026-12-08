import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';

String _writerTableCellText(Object? value) {
  final text = value?.toString() ?? '';
  if (text.length > 20000) {
    throw const FormatException('Writer table cell exceeds the 20,000-character limit.');
  }
  return text;
}

List<List<String>> _writerTableRows(Object? rawRows) {
  if (rawRows == null) return <List<String>>[];
  if (rawRows is! List || rawRows.length > 20) {
    throw const FormatException('Writer table exceeds the 20-row limit.');
  }
  return rawRows.map<List<String>>((row) {
    if (row is List && row.length > 10) {
      throw const FormatException('Writer table exceeds the 10-column limit.');
    }
    return row is List
        ? row.map(_writerTableCellText).toList(growable: false)
        : <String>[_writerTableCellText(row)];
  }).toList(growable: false);
}

/// Custom Quill block for Writer tables.
/// Keep this type unchanged so previously saved table blocks remain readable.
class WriterTableBlockEmbed extends CustomBlockEmbed {
  static const String embedType = 'offynexbd-writer-table';

  const WriterTableBlockEmbed(String value) : super(embedType, value);

  factory WriterTableBlockEmbed.fromData(Map<String, dynamic> data) {
    return WriterTableBlockEmbed(jsonEncode(data));
  }

  Map<String, dynamic> get tableData {
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map && decoded['rows'] is List) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Keep malformed/older table data from crashing the editor.
    }
    return <String, dynamic>{'rows': <List<String>>[], 'invalid': true};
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
  String _t(String bn, String en) => widget.isBangla ? bn : en;
  int borderColor = 0xFF333333;
  int backgroundColor = 0xFFFFFFFF;
  bool headerRow = true;
  String? initializationError;

  @override
  void initState() {
    super.initState();
    final data = widget.initialData;
    headerRow = data?['headerRow'] is bool ? data!['headerRow'] as bool : true;
    borderColor = data?['borderColor'] is int
        ? data!['borderColor'] as int
        : 0xFF333333;
    backgroundColor = data?['backgroundColor'] is int
        ? data!['backgroundColor'] as int
        : 0xFFFFFFFF;

    final rawRows = data?['rows'];
    if (rawRows is List && rawRows.isNotEmpty) {
      if (rawRows.length > 20) {
        initializationError = _t(
          'এই টেবিলে ২০টির বেশি সারি আছে; ডেটা না কেটে সম্পাদনা বন্ধ রাখা হয়েছে।',
          'This table exceeds 20 rows. Editing is disabled to avoid truncating data.',
        );
        cells = _createEmptyCells();
        return;
      }
      final values = <List<String>>[];
      for (final row in rawRows) {
        if (row is List && row.length > 10) {
          initializationError = _t(
            'এই টেবিলে ১০টির বেশি কলাম আছে; ডেটা না কেটে সম্পাদনা বন্ধ রাখা হয়েছে।',
            'This table exceeds 10 columns. Editing is disabled to avoid truncating data.',
          );
          break;
        }
        try {
          final rowValues = row is List
              ? row.map(_writerTableCellText).toList(growable: false)
              : <String>[_writerTableCellText(row)];
          values.add(rowValues);
        } on FormatException {
          initializationError = _t(
            'একটি টেবিল সেলে ২০,০০০ অক্ষরের বেশি আছে; ডেটা না কেটে সম্পাদনা বন্ধ রাখা হয়েছে।',
            'A table cell exceeds 20,000 characters. Editing is disabled to avoid truncating data.',
          );
          break;
        }
      }
      if (initializationError != null) {
        cells = _createEmptyCells();
        return;
      }
      final columnCount = values.fold<int>(
        1,
        (count, row) => row.length > count ? row.length : count,
      );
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
  }

  List<List<TextEditingController>> _createEmptyCells() {
    return List.generate(
      3,
      (_) => List.generate(3, (_) => TextEditingController()),
    );
  }

  int get columnCount => cells.isEmpty ? 1 : cells.first.length;

  void addRow() {
    if (cells.length >= 20) return;
    setState(() {
      cells.add(List.generate(columnCount, (_) => TextEditingController()));
    });
  }

  void removeRow() {
    if (cells.length <= 1) return;
    setState(() {
      for (final controller in cells.removeLast()) {
        controller.dispose();
      }
    });
  }

  void addColumn() {
    if (columnCount >= 10) return;
    setState(() {
      for (final row in cells) {
        row.add(TextEditingController());
      }
    });
  }

  void removeColumn() {
    if (columnCount <= 1) return;
    setState(() {
      for (final row in cells) {
        row.removeLast().dispose();
      }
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

  void saveTable() {
    final rows = cells
        .map((row) => row.map((controller) => controller.text).toList())
        .toList();

    Navigator.of(context).pop(<String, dynamic>{
      'rows': rows,
      'headerRow': headerRow,
      'version': 1,
      'borderColor': borderColor,
      'backgroundColor': backgroundColor,
    });
  }

  @override
  void dispose() {
    for (final row in cells) {
      for (final controller in row) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: false,
      title: Text(widget.initialData == null
          ? _t('টেবিল তৈরি করুন', 'Create Table')
          : _t('টেবিল সম্পাদনা', 'Edit Table')),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width * 0.88).clamp(280.0, 720.0),
        height: (MediaQuery.sizeOf(context).height * 0.62).clamp(260.0, 620.0),
        child: initializationError == null
            ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: cells.length >= 20 ? null : addRow,
                  icon: const Icon(Icons.add),
                  label: Text(_t('সারি যোগ', 'Add Row')),
                ),
                OutlinedButton.icon(
                  onPressed: cells.length <= 1 ? null : removeRow,
                  icon: const Icon(Icons.remove),
                  label: Text(_t('সারি সরান', 'Remove Row')),
                ),
                OutlinedButton.icon(
                  onPressed: columnCount >= 10 ? null : addColumn,
                  icon: const Icon(Icons.add),
                  label: Text(_t('কলাম যোগ', 'Add Column')),
                ),
                OutlinedButton.icon(
                  onPressed: columnCount <= 1 ? null : removeColumn,
                  icon: const Icon(Icons.remove),
                  label: Text(_t('কলাম সরান', 'Remove Column')),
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
            const SizedBox(height: 10),
            Text(_t('${cells.length} সারি  ·  $columnCount কলাম', '${cells.length} rows  ·  $columnCount columns')),
            const SizedBox(height: 8),
            CheckboxListTile(
              value: headerRow,
              onChanged: (value) => setState(() => headerRow = value ?? false),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_t('প্রথম সারি শিরোনাম', 'First row is a header')),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Table(
                    defaultColumnWidth: const FixedColumnWidth(150),
                    border: TableBorder.all(color: Color(borderColor)),
                    children: List.generate(cells.length, (rowIndex) {
                      return TableRow(
                        children: List.generate(columnCount, (columnIndex) {
                          return Container(
                            color: Color(backgroundColor),
                            padding: const EdgeInsets.all(5),
                            child: TextField(
                              controller: cells[rowIndex][columnIndex],
                              maxLines: 3,
                              minLines: 1,
                              maxLength: 20000,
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
        )
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    initializationError!,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_t('বাতিল', 'Cancel')),
        ),
        FilledButton.icon(
          onPressed: initializationError == null ? saveTable : null,
          icon: const Icon(Icons.check),
          label: Text(_t('টেবিল প্রয়োগ', 'Apply Table')),
        ),
      ],
    );
  }
}

/// Renders and edits a table block in the Quill document.
class WriterTableEmbedBuilder extends EmbedBuilder {
  WriterTableEmbedBuilder({
    required this.onEdit,
    this.isBangla = false,
    this.scale = 1,
  });

  final WriterTableEditCallback onEdit;
  final bool isBangla;
  final double scale;

  double get _safeScale => scale.isFinite && scale > 0 ? scale : 1;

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
    List<List<String>> rows = <List<String>>[];
    String? tableError;
    if (data['invalid'] == true) {
      tableError = _t('টেবিলের ডেটা পড়া যাচ্ছে না; মূল ডেটা অপরিবর্তিত রাখা হয়েছে।', 'Table data is unreadable; the original data is preserved.');
    } else {
      try {
        rows = _writerTableRows(rawRows);
      } on FormatException {
        tableError = _t('টেবিলের আকার বা সেলের লেখা সীমার বেশি; ডেটা না কেটে সম্পাদনা বন্ধ।', 'Table dimensions or cell text exceed supported limits; editing is disabled to avoid truncation.');
      }
    }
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

    final layoutScale = _safeScale;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(vertical: 8 * layoutScale),
      padding: EdgeInsets.all(8 * layoutScale),
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).dividerColor,
          width: layoutScale,
        ),
        borderRadius: BorderRadius.circular(8 * layoutScale),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.symmetric(
                  horizontal: 8 * layoutScale,
                  vertical: 4 * layoutScale,
                ),
                minimumSize: Size(0, 32 * layoutScale),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: embedContext.readOnly || tableError != null
                  ? null
                  : () => onEdit(
                        context,
                        data,
                        embedContext.node.documentOffset,
                      ),
              icon: Icon(Icons.edit, size: 16 * layoutScale),
              label: Text(_t('টেবিল সম্পাদনা', 'Edit Table')),
            ),
          ),
          if (tableError != null)
            Text(tableError!)
          else if (rows.isEmpty)
            Text(_t('টেবিল খালি', 'Empty table'))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder.all(
                  color: Color(border),
                  width: layoutScale,
                ),
                children: List.generate(rows.length, (rowIndex) {
                  final row = rows[rowIndex];
                  return TableRow(
                    decoration: rowIndex == 0 && data['headerRow'] == true
                        ? BoxDecoration(
                            color: Color(background).withValues(alpha: 0.85),
                          )
                        : null,
                    children: List.generate(columnCount, (columnIndex) {
                      final value = columnIndex < row.length
                          ? row[columnIndex]
                          : '';
                      return Container(
                        color: Color(background),
                        padding: EdgeInsets.all(8 * layoutScale),
                        child: Text(
                          value,
                          style: TextStyle(
                            fontWeight: rowIndex == 0 && data['headerRow'] == true
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                        ),
                      );
                    }),
                  );
                }),
              ),
            ),
        ],
      ),
    );
  }
}
