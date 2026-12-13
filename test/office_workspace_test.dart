import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offynexbd/lib/modules/workspace/office_workspace_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Forms workspace creates and persists a form draft',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Forms', isBangla: true),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('নতুন তৈরি'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'গ্রাহক ফরম');
    await tester.enterText(fields.at(2), 'নাম\nমোবাইল\nঠিকানা');
    await tester.tap(find.text('সংরক্ষণ'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('offynex_workspace_forms_v1');
    expect(raw, isNotNull);
    final items = jsonDecode(raw!) as List<dynamic>;
    expect(items, hasLength(1));
    expect(items.first['title'], 'গ্রাহক ফরম');
    expect(items.first['content'], 'নাম\nমোবাইল\nঠিকানা');
  });

  testWidgets('Scan OCR review updates both Scan history and its linked Writer document', (tester) async {
    const scanPath = '/app/documents/OFFYNEXBD/Scans/scan.pdf';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_scan_v1': jsonEncode([
        {
          'id': 'scan-1',
          'title': 'Scanned contract',
          'content': 'ভুল OCR লেখা',
          'updatedAt': '2026-12-13T10:00:00Z',
          'scanPdfPath': scanPath,
          'pageCount': 2,
          'ocrLanguage': 'ben+eng',
        },
      ]),
      'offynex_writer_documents': jsonEncode([
        {
          'id': 'writer-1',
          'title': 'Scanned contract',
          'content': [{'insert': 'ভুল OCR লেখা\n'}],
          'updated': '2026-12-13T10:00:00Z',
          'source': 'native_document_scan',
          'scanPdfPath': scanPath,
        },
      ]),
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Scan', isBangla: true),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('OCR লেখা যাচাই'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'সংশোধিত বাংলা লেখা');
    await tester.tap(find.text('সংশোধিত লেখা সংরক্ষণ'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final scans = jsonDecode(prefs.getString('offynex_workspace_scan_v1')!) as List;
    expect(scans.single['content'], 'সংশোধিত বাংলা লেখা');
    expect(scans.single['ocrOriginalText'], 'ভুল OCR লেখা');
    expect(scans.single['ocrReviewedAt'], isA<String>());
    expect(scans.single['ocrReviewedText'], 'সংশোধিত বাংলা লেখা');
    expect(scans.single['ocrReviewOutOfDate'], isFalse);
    final documents = jsonDecode(prefs.getString('offynex_writer_documents')!) as List;
    expect(documents.single['content'], [{'insert': 'সংশোধিত বাংলা লেখা\n'}]);
    expect(documents.single['scanPdfPath'], scanPath);
  });

  testWidgets('Scan OCR review preserves Writer content edited independently', (tester) async {
    const scanPath = '/app/documents/OFFYNEXBD/Scans/scan.pdf';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_scan_v1': jsonEncode([
        {
          'id': 'scan-2',
          'title': 'Scanned contract',
          'content': 'Original OCR text',
          'updatedAt': '2026-12-13T10:00:00Z',
          'scanPdfPath': scanPath,
          'pageCount': 1,
        },
      ]),
      'offynex_writer_documents': jsonEncode([
        {
          'id': 'writer-2',
          'title': 'Scanned contract',
          'content': [{'insert': 'User-edited Writer text\n'}],
          'updated': '2026-12-13T10:00:00Z',
          'source': 'native_document_scan',
          'scanPdfPath': scanPath,
        },
      ]),
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Scan', isBangla: true),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('OCR লেখা যাচাই'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Corrected OCR text');
    await tester.tap(find.text('সংশোধিত লেখা সংরক্ষণ'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final documents = jsonDecode(prefs.getString('offynex_writer_documents')!) as List;
    expect(documents.single['content'], [{'insert': 'User-edited Writer text\n'}]);
    expect(documents.single['scanOcrOutOfDate'], isTrue);
    final scans = jsonDecode(prefs.getString('offynex_workspace_scan_v1')!) as List;
    expect(scans.single['content'], 'Corrected OCR text');
  });

  testWidgets(
    'Scan deletion retains PDF when Writer reference data is damaged',
    (tester) async {
    final root = await Directory.systemTemp.createTemp('offynex-scan-reference-');
    final pdf = File('${root.path}/scan.pdf');
    await pdf.writeAsBytes([37, 80, 68, 70, 45, 49, 46, 55]);
    try {
      SharedPreferences.setMockInitialValues({
        'offynex_workspace_scan_v1': jsonEncode([
          {
            'id': 'scan-1',
            'title': 'Scanned document',
            'content': 'OCR text',
            'updatedAt': '2026-12-13T10:00:00Z',
            'scanPdfPath': pdf.path,
            'pageCount': 1,
          },
        ]),
        'offynex_writer_documents': '{malformed writer library',
      });
      await tester.pumpWidget(const MaterialApp(
        home: OfficeWorkspaceScreen(module: 'Scan', isBangla: false),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Delete').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(await pdf.exists(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      final scans = jsonDecode(prefs.getString('offynex_workspace_scan_v1')!) as List;
      expect(scans, isEmpty);
      expect(prefs.getString('offynex_writer_documents'), '{malformed writer library');
    } finally {
      await root.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Forms collects answers for each newline-separated question and shows responses',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_forms_v1': jsonEncode([
        {
          'id': 'form-1',
          'title': 'Customer Registration',
          'content': 'Full name\nMobile number\nAddress',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Forms', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Collect response'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(4));
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).decoration?.labelText,
      'Full name',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(2)).decoration?.labelText,
      'Mobile number',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(3)).decoration?.labelText,
      'Address',
    );

    await tester.enterText(find.byType(TextField).at(1), 'Test User');
    await tester.enterText(find.byType(TextField).at(2), '01700000000');
    await tester.enterText(find.byType(TextField).at(3), 'Rajshahi');
    await tester.tap(find.text('Save response'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('offynex_forms_responses_v1')!) as List;
    expect(saved, hasLength(1));
    expect(saved.single['formId'], 'form-1');
    expect(saved.single['answers'], [
      {
        'question': 'Full name',
        'answer': 'Test User',
        'type': 'text',
        'required': 'false',
      },
      {
        'question': 'Mobile number',
        'answer': '01700000000',
        'type': 'text',
        'required': 'false',
      },
      {
        'question': 'Address',
        'answer': 'Rajshahi',
        'type': 'text',
        'required': 'false',
      },
    ]);

    await tester.tap(find.text('Responses'));
    await tester.pumpAndSettle();
    expect(find.text('Full name: Test User'), findsOneWidget);
    expect(find.text('Mobile number: 01700000000'), findsOneWidget);
    expect(find.text('Address: Rajshahi'), findsOneWidget);
  });

  testWidgets('Forms preserves a partially malformed response archive and blocks a new submission',
      (tester) async {
    final damaged = jsonEncode([
      {
        'id': 'response-1',
        'formId': 'form-1',
        'formTitle': 'Customer Registration',
        'submittedAt': '2026-11-18T10:00:00Z',
        'answers': [
          {'question': 'Name', 'answer': 'Existing user'},
        ],
      },
      'malformed-response',
    ]);
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_forms_v1': jsonEncode([
        {
          'id': 'form-1',
          'title': 'Customer Registration',
          'content': 'Name',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_forms_responses_v1': damaged,
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Forms', isBangla: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Collect response'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'New submission');
    await tester.tap(find.text('Save response'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_forms_responses_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_forms_responses_v1'), damaged);
    expect(find.textContaining('response archive is damaged'), findsOneWidget);
  });

  testWidgets('Forms preserves a non-list response archive and does not show it as empty',
      (tester) async {
    const damaged = '{"unexpected":"object"}';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_forms_v1': jsonEncode([
        {
          'id': 'form-1',
          'title': 'Customer Registration',
          'content': 'Name',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_forms_responses_v1': damaged,
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Forms', isBangla: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Responses'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_forms_responses_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_forms_responses_v1'), damaged);
    expect(find.text('No responses yet.'), findsNothing);
    expect(find.textContaining('response archive is damaged'), findsOneWidget);
  });

  testWidgets('Database workspace creates and updates offline table rows',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {
          'id': 'table-1',
          'title': 'Customers',
          'content': 'Name, Phone',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add row'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Test Customer');
    await tester.enterText(find.byType(TextField).at(2), '01700000000');
    await tester.tap(find.text('Save row'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    var prefs = await SharedPreferences.getInstance();
    var database = jsonDecode(prefs.getString('offynex_database_rows_v1')!) as Map;
    var rows = database['table-1'] as List;
    expect(rows, hasLength(1));
    expect(rows.single['values'], {
      'Name': 'Test Customer',
      'Phone': '01700000000',
    });

    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit row'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Updated Customer');
    await tester.tap(find.text('Save row'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    prefs = await SharedPreferences.getInstance();
    database = jsonDecode(prefs.getString('offynex_database_rows_v1')!) as Map;
    rows = database['table-1'] as List;
    expect(rows.single['values']['Name'], 'Updated Customer');
    expect(rows.single['values']['Phone'], '01700000000');
  });

  testWidgets('Database workspace supports editing an existing schema note',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {'id': '1', 'title': 'Customers', 'content': 'name, phone', 'updatedAt': '2026-11-18'}
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Customers'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'name, phone, email');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final items = jsonDecode(prefs.getString('offynex_workspace_database_v1')!) as List;
    expect(items.single['content'], 'name, phone, email');
  });

  testWidgets('damaged workspace records are preserved before recovery',
      (tester) async {
    const damaged = '{"records":"not-a-list"}';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_slides_v1': damaged,
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Slides', isBangla: false),
    ));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_workspace_slides_v1_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_workspace_slides_v1'), damaged);
    expect(find.textContaining('Workspace records are damaged or invalid'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('Nothing saved yet.'), findsNothing);
  });

  testWidgets('workspace with a malformed record preserves the entire original list and blocks editing',
      (tester) async {
    final damaged = jsonEncode([
      {
        'id': 'valid-1',
        'title': 'Keep this record',
        'content': 'Do not discard',
        'updatedAt': '2026-11-18T10:00:00Z',
      },
      'malformed-record',
    ]);
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_slides_v1': damaged,
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Slides', isBangla: false),
    ));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_workspace_slides_v1_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_workspace_slides_v1'), damaged);
    expect(find.textContaining('Workspace records are damaged or invalid'), findsOneWidget);
    expect(find.text('Keep this record'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('Cloud backup panel explains local-only status and generates backup',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_writer_documents': '[{"id":"doc-1"}]',
      'offynex_sheets_workbook_v1': '{"name":"Sheet1"}',
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Cloud', isBangla: true),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('অনলাইন Cloud Sync এখনো সংযুক্ত নয়'), findsOneWidget);
    await tester.tap(find.text('ব্যাকআপ তৈরি'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    final backup = field.controller!.text;
    final decoded = jsonDecode(backup) as Map<String, dynamic>;
    expect(decoded['format'], 'OFFYNEXBD_LOCAL_BACKUP');
    final data = decoded['data'] as Map<String, dynamic>;
    expect(data['offynex_writer_documents'], contains('doc-1'));
    expect(data['offynex_sheets_workbook_v1'], contains('Sheet1'));
  });
  testWidgets('workspace search filters saved records by title and content',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_slides_v1': jsonEncode([
        {'id': '1', 'title': 'Annual Report', 'content': 'Revenue growth', 'updatedAt': '2026-11-18T10:00:00Z'},
        {'id': '2', 'title': 'Training', 'content': 'New staff onboarding', 'updatedAt': '2026-11-18T11:00:00Z'},
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Slides', isBangla: false),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Annual Report'), findsOneWidget);
    expect(find.text('Training'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'revenue');
    await tester.pumpAndSettle();

    expect(find.text('Annual Report'), findsOneWidget);
    expect(find.text('Training'), findsNothing);
    expect(find.text('No matching records found.'), findsNothing);
  });

  testWidgets('damaged database row store is preserved and editing is stopped',
      (tester) async {
    const damaged = '{"table-1": "not-a-row-list"}';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {
          'id': 'table-1',
          'title': 'Customers',
          'content': 'Name, Phone',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_database_rows_v1': damaged,
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_database_rows_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_database_rows_v1'), damaged);
    expect(find.text('Add row'), findsNothing);
  });

  testWidgets('database row with malformed field values is preserved unchanged',
      (tester) async {
    const damaged = '{"table-1":[{"id":"row-1","values":{"Name":7}}]}';
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {
          'id': 'table-1',
          'title': 'Customers',
          'content': 'Name, Phone',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_database_rows_v1': damaged,
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final recoveryKeys = prefs.getKeys()
        .where((key) => key.startsWith('offynex_database_rows_recovery_'))
        .toList();
    expect(recoveryKeys, hasLength(1));
    expect(prefs.getString(recoveryKeys.single), damaged);
    expect(prefs.getString('offynex_database_rows_v1'), damaged);
    expect(find.text('Add row'), findsNothing);
  });


  testWidgets('Slides workspace opens a navigable presentation preview', (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_slides_v1': jsonEncode([
        {
          'id': 'slides-1',
          'title': 'Project Overview',
          'content': 'Introduction\nProject goals\nNext steps',
          'updatedAt': '2026-11-19T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Slides', isBangla: false),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Preview presentation'));
    await tester.pumpAndSettle();
    expect(find.text('Presentation preview'), findsOneWidget);
    expect(find.text('Project Overview'), findsOneWidget);
    expect(find.text('Slide 1 of 3'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Slide 2 of 3'), findsOneWidget);
    expect(find.text('Project goals'), findsOneWidget);
  });


  testWidgets('workspace exposes only one Create action', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Slides', isBangla: false),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byTooltip('Create new'), findsNothing);
  });


}
