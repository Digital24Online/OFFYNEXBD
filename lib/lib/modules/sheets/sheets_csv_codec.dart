import 'sheets_workbook_limits.dart';

/// RFC 4180-style CSV codec used by OFFYNEX Sheets.
class SheetsCsvCodec {
  static const int maxCellCharacters = 1000000;
  const SheetsCsvCodec._();

  static List<List<String>> decode(String source) {
    var text = source;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    if (text.isEmpty) return const [];

    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var quoteClosed = false;
    var rowStarted = false;

    void writeCharacter(String value) {
      field.write(value);
      if (field.length > maxCellCharacters) {
        throw const FormatException('CSV cell exceeds the 1,000,000-character limit.');
      }
    }

    void addField() {
      if (row.length >= SheetsWorkbookLimits.maxColumns) {
        throw const FormatException('CSV exceeds the 100-column worksheet limit.');
      }
      row.add(field.toString());
      field.clear();
    }

    void addRow() {
      if (rows.length >= SheetsWorkbookLimits.maxRows) {
        throw const FormatException('CSV exceeds the 1,000-row worksheet limit.');
      }
      rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            writeCharacter('"');
            i++;
          } else {
            inQuotes = false;
            quoteClosed = true;
          }
        } else {
          writeCharacter(char);
        }
        continue;
      }

      if (quoteClosed) {
        if (char == ',') {
          addField();
          quoteClosed = false;
          rowStarted = true;
        } else if (char == '\n' || char == '\r') {
          row.add(field.toString());
          field.clear();
          addRow();
          quoteClosed = false;
          rowStarted = false;
          if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        } else {
          throw const FormatException('Unexpected character after closing CSV quote');
        }
        continue;
      }

      if (char == '"') {
        if (field.isNotEmpty) {
          throw const FormatException('CSV quote must begin at the start of a field');
        }
        inQuotes = true;
        rowStarted = true;
      } else if (char == ',') {
        row.add(field.toString());
        field.clear();
        rowStarted = true;
      } else if (char == '\n' || char == '\r') {
        addField();
        addRow();
        rowStarted = false;
        if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      } else {
        writeCharacter(char);
        rowStarted = true;
      }
    }

    if (inQuotes) throw const FormatException('Unclosed quoted CSV field');
    if (rowStarted || row.isNotEmpty || quoteClosed || field.isNotEmpty) {
      addField();
      addRow();
    }
    return rows;
  }

  static String encode(List<List<String>> rows) {
    String encodeField(String value) {
      final trimmed = value.trimLeft();
      final safe = trimmed.isNotEmpty && '=+-@'.contains(trimmed[0]) ? "'$value" : value;
      if (safe.contains(',') ||
          safe.contains('"') ||
          safe.contains('\r') ||
          safe.contains('\n')) {
        final escaped = safe.replaceAll('"', '""');
      return '"$escaped"';
      }
      return safe;
    }

    return rows
        .map((row) => row.map(encodeField).join(','))
        .join('\r\n');
  }
}
