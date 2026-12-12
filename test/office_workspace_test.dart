import 'dart:convert';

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
    await tester.enterText(find.byType(TextFormField).at(1), '01700000000');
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
    await tester.enterText(find.byType(TextFormField).at(0), 'Test Customer');
    await tester.enterText(find.byType(TextFormField).at(1), '01700000000');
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
    await tester.enterText(find.byType(TextFormField).at(0), 'Updated Customer');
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

  testWidgets('Database row edit preserves a saved choice removed from the current schema',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {
          'id': 'table-legacy-choice',
          'title': 'Customers',
          'content': 'Name:text, Department:choice|Sales|Support',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_database_rows_v1': jsonEncode({
        'table-legacy-choice': [
          {
            'id': 'row-legacy-choice',
            'values': {'Name': 'Rahim', 'Department': 'Marketing'},
          },
        ],
      }),
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit row'));
    await tester.pumpAndSettle();

    expect(find.text('Marketing (saved value)'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Rahim Updated');
    await tester.tap(find.text('Save row'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('offynex_database_rows_v1')!) as Map;
    final rows = saved['table-legacy-choice'] as List;
    expect(rows.single['values'], {
      'Name': 'Rahim Updated',
      'Department': 'Marketing',
    });
  });

  testWidgets('Database row editor accepts an empty optional choice field',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_workspace_database_v1': jsonEncode([
        {
          'id': 'table-empty-choice',
          'title': 'Customers',
          'content': 'Name:text, Department:choice|Sales|Support',
          'updatedAt': '2026-11-18T10:00:00Z',
        },
      ]),
      'offynex_database_rows_v1': jsonEncode({
        'table-empty-choice': [
          {
            'id': 'row-empty-choice',
            'values': {'Name': 'Rahim', 'Department': ''},
          },
        ],
      }),
    });

    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Database', isBangla: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Manage table rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit row'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final choiceField = find.byType(DropdownButtonFormField<String>).last;
    expect(choiceField, findsOneWidget);
    await tester.tap(choiceField);
    await tester.pumpAndSettle();
    expect(find.text('Sales'), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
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



  testWidgets('Scan records can be renamed, tagged and found by tag search',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_writer_documents': jsonEncode([
        {
          'id': 'writer-1',
          'title': 'Old title',
          'content': [{'insert': 'Recognized contract text\\n'}],
          'updated': '2026-12-01T10:00:00Z',
        },
      ]),
      'offynex_workspace_scan_v1': jsonEncode([
        {
          'id': 'scan-1',
          'writerDocumentId': 'writer-1',
          'title': 'Old title',
          'content': 'Recognized contract text',
          'scanPdfPath': '/tmp/scan-1.pdf',
          'pageCount': 2,
          'updatedAt': '2026-12-01T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Scan', isBangla: false),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Old title'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Old title'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit name and tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Lease Agreement');
    await tester.enterText(find.byType(TextField).at(2), 'urgent, legal');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final records = jsonDecode(
      prefs.getString('offynex_workspace_scan_v1')!,
    ) as List;
    expect(records.single['title'], 'Lease Agreement');
    expect(records.single['tags'], ['urgent', 'legal']);
    final writerRecords = jsonDecode(
      prefs.getString('offynex_writer_documents')!,
    ) as List;
    expect(writerRecords.single['title'], 'Lease Agreement');

    await tester.enterText(find.byType(TextField).first, 'urgent');
    await tester.pumpAndSettle();
    expect(find.text('Lease Agreement'), findsOneWidget);
    expect(find.textContaining('Tags: urgent, legal'), findsOneWidget);
  });

  testWidgets('Scan page OCR corrections persist in order and update linked Writer text',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'offynex_writer_documents': jsonEncode([
        {
          'id': 'writer-pages',
          'title': 'Scanned pages',
          'content': [{'insert': 'First page\\n\\nSecond page\\n'}],
          'updated': '2026-12-01T10:00:00Z',
        },
      ]),
      'offynex_workspace_scan_v1': jsonEncode([
        {
          'id': 'scan-pages',
          'writerDocumentId': 'writer-pages',
          'title': 'Scanned pages',
          'content': 'First page\\n\\nSecond page',
          'pageTexts': ['First page', 'Second page'],
          'scanPdfPath': '/tmp/scan-pages.pdf',
          'pageCount': 2,
          'updatedAt': '2026-12-01T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Scan', isBangla: false),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Scanned pages'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Scanned pages'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit OCR by page'));
    await tester.pumpAndSettle();
    final pageFields = find.byType(TextField);
    expect(pageFields, findsNWidgets(3));
    await tester.enterText(pageFields.at(2), 'Corrected second page');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final scans = jsonDecode(
      prefs.getString('offynex_workspace_scan_v1')!,
    ) as List;
    expect(scans.single['pageTexts'], ['First page', 'Corrected second page']);
    expect(scans.single['content'], 'First page\n\nCorrected second page');

    final writers = jsonDecode(
      prefs.getString('offynex_writer_documents')!,
    ) as List;
    expect(
      writers.single['content'],
      [{'insert': 'First page\n\nCorrected second page\n'}],
    );
  });


  testWidgets('Scan warns before page OCR can replace a whole-document correction',
      (tester) async {
    const correctedText = 'Manually corrected complete document';
    SharedPreferences.setMockInitialValues({
      'offynex_writer_documents': jsonEncode([
        {
          'id': 'writer-whole',
          'title': 'Corrected scan',
          'content': [{'insert': '$correctedText\\n'}],
        },
      ]),
      'offynex_workspace_scan_v1': jsonEncode([
        {
          'id': 'scan-whole',
          'writerDocumentId': 'writer-whole',
          'title': 'Corrected scan',
          'content': correctedText,
          'wholeTextCorrected': true,
          'pageTexts': ['Original page OCR', 'Second page OCR'],
          'pageCount': 2,
          'scanPdfPath': '/tmp/scan-whole.pdf',
          'updatedAt': '2026-12-12T10:00:00Z',
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(
      home: OfficeWorkspaceScreen(module: 'Scan', isBangla: false),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Corrected scan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Corrected scan'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit OCR by page'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'New OCR from individual pages or page images will replace',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final scans = jsonDecode(
      prefs.getString('offynex_workspace_scan_v1')!,
    ) as List;
    expect(scans.single['wholeTextCorrected'], isTrue);
    expect(scans.single['content'], correctedText);
    expect(scans.single['pageTexts'], ['Original page OCR', 'Second page OCR']);
    final writers = jsonDecode(
      prefs.getString('offynex_writer_documents')!,
    ) as List;
    expect(writers.single['content'], [{'insert': '$correctedText\\n'}]);
  });

}
