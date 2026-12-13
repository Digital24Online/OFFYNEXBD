import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offynexbd/lib/modules/writer/writer_screen.dart';
import 'package:offynexbd/lib/modules/writer/writer_custom_embed.dart';
import 'package:offynexbd/lib/modules/writer/writer_viewport.dart';
import 'package:offynexbd/lib/modules/writer/writer_image_edit_dialog.dart';
import 'package:offynexbd/lib/modules/writer/writer_paragraph_metrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _writerTestApp(Widget home) => MaterialApp(
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        ...FlutterQuillLocalizations.localizationsDelegates,
      ],
      supportedLocales: FlutterQuillLocalizations.supportedLocales,
      home: home,
    );

void main() {
  testWidgets('Writer page-local editor exposes complete paragraph and font controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText).last, 'Page-local formatting test');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();

    final editPage = find.text('Edit Current Page');
    await tester.ensureVisible(editPage);
    await tester.tap(editPage);
    await tester.pumpAndSettle();

    expect(find.text('Edit page 1'), findsOneWidget);
    expect(find.byIcon(Icons.format_align_left), findsWidgets);
    expect(find.byIcon(Icons.format_list_numbered), findsWidgets);
    expect(find.byIcon(Icons.format_list_bulleted), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer Home exposes color palettes, text scripts and clear formatting', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Home'));
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    final fontImport = find.byKey(const ValueKey('writer-home-import-font'));
    expect(fontImport, findsOneWidget);
    await tester.ensureVisible(fontImport);

    final fontColor = find.byKey(const ValueKey('writer-home-font-color'));
    final highlight = find.byKey(const ValueKey('writer-home-text-highlight'));
    final superscript = find.byKey(const ValueKey('writer-home-superscript'));
    final subscript = find.byKey(const ValueKey('writer-home-subscript'));
    final clear = find.byKey(const ValueKey('writer-home-clear-formatting'));
    for (final control in [fontColor, highlight, superscript, subscript, clear]) {
      expect(control, findsOneWidget);
      await tester.ensureVisible(control);
    }

    await tester.tap(fontColor);
    await tester.pumpAndSettle();
    expect(find.text('Blue'), findsOneWidget);
    await tester.tap(find.text('Blue'));
    await tester.pumpAndSettle();

    await tester.tap(highlight);
    await tester.pumpAndSettle();
    expect(find.text('Bright Green'), findsOneWidget);
    await tester.tap(find.text('Bright Green'));
    await tester.pumpAndSettle();

    await tester.tap(superscript);
    await tester.pumpAndSettle();
    await tester.tap(subscript);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer Home exposes Word-style paragraph heading styles', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Home'));
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    final styles = find.byKey(const ValueKey('writer-home-paragraph-styles'));
    expect(styles, findsOneWidget);
    await tester.tap(styles);
    await tester.pumpAndSettle();
    for (final label in [
      'Normal',
      'Title / Heading 1',
      'Subtitle / Heading 2',
      'Heading 3',
      'Heading 4',
      'Heading 5',
      'Heading 6',
    ]) {
      // "Normal" is intentionally visible both as the currently selected
      // paragraph style and as an option in the open menu.
      expect(
        find.text(label),
        label == 'Normal' ? findsNWidgets(2) : findsOneWidget,
      );
    }
    await tester.tap(find.text('Title / Heading 1'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer Home exposes paragraph indentation levels', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Home'));
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    final indent = find.byKey(const ValueKey('writer-home-paragraph-indent'));
    expect(indent, findsOneWidget);
    await tester.tap(indent);
    await tester.pumpAndSettle();
    expect(find.text('No Indent'), findsOneWidget);
    expect(find.text('Indent 1'), findsOneWidget);
    expect(find.text('Indent 8'), findsOneWidget);
    await tester.tap(find.text('Indent 2'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('offynex_writer_documents');
    expect(saved, isNotNull);
    expect(saved, contains('"indent":2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer File ribbon exposes PDF and image OCR imports', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('File'));
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();

    expect(find.text('PDF to Document'), findsOneWidget);
    expect(find.text('Image to Text'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer Home exposes native line spacing controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Home'));
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    final lineSpacing = find.byKey(const ValueKey('writer-home-line-spacing'));
    expect(lineSpacing, findsOneWidget);

    await tester.ensureVisible(lineSpacing);
    await tester.tap(lineSpacing);
    await tester.pumpAndSettle();
    expect(find.text('1.15×'), findsOneWidget);
    expect(find.text('1.5×'), findsOneWidget);
    expect(find.text('2.0×'), findsOneWidget);
    await tester.tap(find.text('1.5×'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Line height text');
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 1));

    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('offynex_writer_documents');
    expect(saved, isNotNull);
    expect(saved, contains('"line-height":1.5'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer File ribbon exposes the automatic document scanner', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('File'));
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Scan Document'));
    expect(find.text('Scan Document'), findsOneWidget);
    await tester.tap(find.text('Scan Document'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Android only'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer Home applies paragraph spacing before and after', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Home'));
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText).last, 'Paragraph spacing text');
    await tester.pumpAndSettle();

    final before = find.byKey(const ValueKey('writer-home-space-before'));
    final after = find.byKey(const ValueKey('writer-home-space-after'));
    expect(before, findsOneWidget);
    expect(after, findsOneWidget);

    await tester.ensureVisible(before);
    await tester.tap(before);
    await tester.pumpAndSettle();
    await tester.tap(find.text('18 pt'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(after);
    await tester.tap(after);
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 pt'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 1));

    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('offynex_writer_documents');
    expect(saved, isNotNull);
    final documents = jsonDecode(saved!) as List;
    final content = documents.single['content'] as List;
    final style = (content.single['attributes'] as Map)['style'] as String;
    final metrics = <String, dynamic>{'style': style};
    expect(writerParagraphMetric(metrics, 'spaceBefore'), 18.0);
    expect(writerParagraphMetric(metrics, 'spaceAfter'), 12.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer captions use localized Bengali figure labels and numbering', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('রেফারেন্স'));
    await tester.tap(find.text('রেফারেন্স'));
    await tester.pumpAndSettle();

    for (final caption in const ['প্রথম চিত্র', 'দ্বিতীয় চিত্র']) {
      await tester.ensureVisible(find.text('ক্যাপশন'));
      await tester.tap(find.text('ক্যাপশন'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, caption);
      await tester.tap(find.text('যোগ করুন'));
      await tester.pumpAndSettle();
    }

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final text = editor.controller.document.toPlainText();
    expect(text, contains('চিত্র ১: প্রথম চিত্র'));
    expect(text, contains('চিত্র ২: দ্বিতীয় চিত্র'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer footnotes and endnotes use localized Bengali labels and numbers', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('রেফারেন্স'));
    await tester.tap(find.text('রেফারেন্স'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('পাদটীকা'));
    await tester.tap(find.text('পাদটীকা'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'প্রথম নোট');
    await tester.tap(find.text('যোগ করুন'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('শেষটীকা'));
    await tester.tap(find.text('শেষটীকা'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'শেষের নোট');
    await tester.tap(find.text('যোগ করুন'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final text = editor.controller.document.toPlainText();
    expect(text, contains('[১]'));
    expect(text, contains('পাদটীকা ১: প্রথম নোট'));
    expect(text, contains('শেষটীকা ১: শেষের নোট'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer review comments can be resolved and reopened', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Review'));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('New Comment'));
    await tester.tap(find.text('New Comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Check this paragraph');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Comments'));
    await tester.tap(find.text('Comments'));
    await tester.pumpAndSettle();
    expect(find.text('Status: Open'), findsOneWidget);

    final resolve = find.byKey(const ValueKey('writer-comment-resolve-0'));
    expect(resolve, findsOneWidget);
    await tester.tap(resolve);
    await tester.pumpAndSettle();
    expect(find.text('Status: Resolved'), findsOneWidget);

    await tester.tap(find.byTooltip('Reopen comment'));
    await tester.pumpAndSettle();
    expect(find.text('Status: Open'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('offynex_writer_documents');
    expect(saved, isNotNull);
    expect(saved, contains('"resolved":false'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer refreshes an existing table of contents without duplicating it across language modes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(
      WriterEditorScreen(
        document: {
          'id': 'toc-refresh-test',
          'title': 'TOC refresh',
          'content': [
            {'insert': 'Heading One\n', 'attributes': {'header': 1}},
            {'insert': '\n\nসূচিপত্র\nHeading One ........ ১\n\n\nTable of Contents\nHeading One ........ 1\n'},
          ],
        },
        isBangla: false,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('References'));
    await tester.tap(find.text('References'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Table of Contents'));
    await tester.tap(find.text('Table of Contents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table of Contents'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final text = editor.controller.document.toPlainText();
    expect('Table of Contents'.allMatches(text).length, 1);
    expect('সূচিপত্র'.allMatches(text), isEmpty);
    expect('Heading One'.allMatches(text).length, 2);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Writer View navigation pane jumps to document headings and exposes bookmarks', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(
      WriterEditorScreen(
        document: {
          'id': 'navigation-test',
          'title': 'Navigation test',
          'content': [
            {'insert': 'Heading One\n', 'attributes': {'header': 1}},
            {'insert': 'Heading Two\n', 'attributes': {'header': 2}},
          ],
        },
        isBangla: false,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Navigation Pane'));
    await tester.tap(find.text('Navigation Pane'));
    await tester.pumpAndSettle();
    expect(find.text('Heading One'), findsOneWidget);
    expect(find.text('Heading Two'), findsOneWidget);
    await tester.tap(find.text('Heading Two'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    expect(editor.controller.selection.extentOffset, 12);

    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add Bookmark'));
    await tester.tap(find.text('Add Bookmark'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Heading Two Bookmark');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Bookmarks'));
    await tester.tap(find.text('Bookmarks'));
    await tester.pumpAndSettle();
    expect(find.text('Heading Two Bookmark'), findsOneWidget);
    await tester.tap(find.text('Heading Two Bookmark'));
    await tester.pumpAndSettle();
    final bookmarkedEditor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    expect(bookmarkedEditor.controller.selection.extentOffset, 12);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Writer bibliography refreshes old English entries into one Bangla references block', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(
      WriterEditorScreen(
        document: {
          'id': 'bibliography-refresh-test',
          'title': 'Bibliography refresh',
          'content': [
            {'insert': 'Introduction\n\nReferences\nAda Lovelace (1843). Outdated bibliography title.\n'},
          ],
          'writerMeta': {
            'citations': [
              {
                'author': 'Ada Lovelace',
                'year': '1843',
                'title': 'Notes on the Analytical Engine',
              },
            ],
          },
        },
        isBangla: true,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('রেফারেন্স'));
    await tester.tap(find.text('রেফারেন্স'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('তথ্যসূত্র'));
    await tester.tap(find.text('তথ্যসূত্র'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('তথ্যসূত্র'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final text = editor.controller.document.toPlainText();
    expect('তথ্যসূত্র'.allMatches(text).length, 1);
    expect('References'.allMatches(text), isEmpty);
    expect('Ada Lovelace (1843). Notes on the Analytical Engine.'.allMatches(text).length, 1);
    expect(text, isNot(contains('Outdated bibliography title')));
    expect(tester.takeException(), isNull);
  });
  testWidgets('Writer navigation pane falls back to Markdown-style headings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(
      WriterEditorScreen(
        document: {
          'id': 'markdown-navigation-test',
          'title': 'Markdown navigation',
          'content': [
            {'insert': '# Intro\n## Details\n'},
          ],
        },
        isBangla: false,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Navigation Pane'));
    await tester.pumpAndSettle();
    expect(find.text('Intro'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    expect(editor.controller.selection.extentOffset, 8);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Writer table editor follows Bangla and English language settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ইনসার্ট'));
    await tester.tap(find.text('ইনসার্ট'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('টেবিল'));
    await tester.pumpAndSettle();

    expect(find.text('টেবিল তৈরি করুন'), findsOneWidget);
    expect(find.text('সারি যোগ'), findsOneWidget);
    expect(find.text('কলাম যোগ'), findsOneWidget);
    expect(find.text('টেবিল প্রয়োগ'), findsOneWidget);
    await tester.tap(find.text('বাতিল'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Insert'));
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();

    expect(find.text('Create Table'), findsOneWidget);
    expect(find.text('Add Row'), findsOneWidget);
    expect(find.text('Add Column'), findsOneWidget);
    expect(find.text('Apply Table'), findsOneWidget);
  });

  testWidgets('Writer table editor does not overflow on a compact phone viewport', (tester) async {
    final flutterErrors = <FlutterErrorDetails>[];
    final previousFlutterErrorHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      flutterErrors.add(details);
      previousFlutterErrorHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousFlutterErrorHandler);
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Insert'));
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply Table'));
    await tester.pumpAndSettle();

    final editTableButton = find.byKey(const ValueKey('writer-table-edit-button'));
    expect(editTableButton, findsOneWidget);
    expect(tester.widget<GestureDetector>(editTableButton).onTap, isNotNull);
    // Scroll the actual embed action into the unobstructed viewport. A drag
    // centered on QuillEditor can land on a nested table cell instead of its
    // vertical scrollable, leaving the action underneath the compact viewport.
    await tester.drag(
      find.byKey(const ValueKey('writer-document-scrollview')),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    // Then scroll the Quill editor's own viewport so the embed action is
    // inside its hit-testable area, not merely inside the outer page scroll.
    await Scrollable.ensureVisible(tester.element(editTableButton), alignment: 0.0);
    await tester.pumpAndSettle();
    expect(tester.getCenter(editTableButton).dy, lessThanOrEqualTo(580));
    await tester.tap(editTableButton);
    await tester.pumpAndSettle();

    // The table action remains visible behind the dialog, so the label is
    // present once on the action and once as the dialog title.
    expect(find.text('Edit Table'), findsOneWidget);
    expect(find.byKey(const ValueKey('writer-table-insert-row-before')), findsOneWidget);
    expect(find.byKey(const ValueKey('writer-table-insert-column-before')), findsOneWidget);
    final renderException = tester.takeException();
    expect(
      renderException,
      isNull,
      reason: flutterErrors.map((details) => details.toString()).join('\n'),
    );
  });

  testWidgets('Writer ribbon follows Bangla and English app language', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();

    expect(find.text('নতুন ডকুমেন্ট'), findsOneWidget);
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    expect(find.text('ফাইল'), findsOneWidget);
    expect(find.text('হোম'), findsOneWidget);
    expect(find.text('ইনসার্ট'), findsOneWidget);
    expect(find.text('লেআউট'), findsOneWidget);
    expect(find.text('রেফারেন্স'), findsOneWidget);
    expect(find.text('রিভিউ'), findsOneWidget);
    expect(find.text('ভিউ'), findsOneWidget);
    expect(find.text('ডিজাইন'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();

    expect(find.text('New Document'), findsOneWidget);
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    expect(find.text('File'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Insert'), findsOneWidget);
    expect(find.text('Layout'), findsOneWidget);
    expect(find.text('References'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    expect(find.text('Design'), findsNothing);
  });

  testWidgets('Writer page layout controls follow the selected language', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('লেআউট'));
    await tester.tap(find.text('লেআউট'));
    await tester.pumpAndSettle();

    expect(find.text('পৃষ্ঠার আকার'), findsOneWidget);
    expect(find.text('দিকনির্দেশ'), findsOneWidget);
    expect(find.text('মার্জিন'), findsOneWidget);
    expect(find.text('স্বাভাবিক'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Layout'));
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();

    expect(find.text('Page Size'), findsOneWidget);
    expect(find.text('Orientation'), findsOneWidget);
    expect(find.text('Margins'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('Writer View ribbon exposes page fit, zoom and pinch canvas', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ভিউ'));
    await tester.tap(find.text('ভিউ'));
    await tester.pumpAndSettle();

    final pageFitLabel = find.text('সম্পূর্ণ পৃষ্ঠা').first;
    final pageWidthLabel = find.text('পৃষ্ঠার প্রস্থ').first;
    expect(find.text('সম্পূর্ণ পৃষ্ঠা'), findsAtLeastNWidgets(1));
    expect(find.text('পৃষ্ঠার প্রস্থ'), findsAtLeastNWidgets(1));
    // The editor also has a compact bottom zoom slider; both controls are valid.
    expect(find.byType(Slider), findsAtLeastNWidgets(1));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).panEnabled,
      isTrue,
      reason: 'The page canvas must support drag panning as well as pinch zoom.',
    );

    await tester.tap(pageWidthLabel);
    await tester.pumpAndSettle();
    final widthChip = tester.widget<ChoiceChip>(
      find.ancestor(
        of: pageWidthLabel,
        matching: find.byType(ChoiceChip),
      ).first,
    );
    expect(widthChip.selected, isTrue);

    await tester.tap(pageFitLabel);
    await tester.pumpAndSettle();
    final pageChip = tester.widget<ChoiceChip>(
      find.ancestor(
        of: pageFitLabel,
        matching: find.byType(ChoiceChip),
      ).first,
    );
    expect(pageChip.selected, isTrue);
  });

  testWidgets('Writer Insert ribbon offers an explicit page break', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ইনসার্ট'));
    await tester.tap(find.text('ইনসার্ট'));
    await tester.pumpAndSettle();
    final pageBreakButton = find.byKey(const ValueKey('writer-insert-page-break'));
    expect(pageBreakButton, findsOneWidget);
    await tester.tap(pageBreakButton);
    await tester.pumpAndSettle();
    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    expect(
      editor.controller.document.toDelta().toJson().any(
        (operation) => operation['insert'] is Map && writerHasCustomEmbed(operation['insert'] as Map, 'offynexbd-writer-page-break'),
      ),
      isTrue,
    );
  });

  testWidgets('Writer header and footer settings persist with document metadata', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ফাইল'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('হেডার / ফুটার'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(1), 'OFFYNEXBD');
    await tester.enterText(fields.at(2), 'পৃষ্ঠা {page} / {pages}');
    await tester.tap(find.text('সংরক্ষণ').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('offynex_writer_documents');
    expect(raw, isNotNull);
    expect(raw, contains('OFFYNEXBD'));
    expect(raw, contains('{page}'));
    expect(raw, contains('{pages}'));
  });

  testWidgets('Writer View ribbon has direct zoom controls within supported zoom bounds', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ভিউ'));
    await tester.tap(find.text('ভিউ'));
    await tester.pumpAndSettle();

    final sliderFinder = find.byKey(const ValueKey('writer-zoom-slider'));
    expect(sliderFinder, findsOneWidget);
    var slider = tester.widget<Slider>(sliderFinder);
    expect(slider.min, WriterViewportLayout.minimumZoom);
    expect(slider.max, WriterViewportLayout.maximumZoom);
    expect(slider.value, 1.0);

    await tester.tap(find.byKey(const ValueKey('writer-zoom-in')));
    await tester.pumpAndSettle();
    slider = tester.widget<Slider>(sliderFinder);
    expect(slider.value, closeTo(1.1, 0.001));

    await tester.tap(find.byKey(const ValueKey('writer-zoom-out')));
    await tester.pumpAndSettle();
    slider = tester.widget<Slider>(sliderFinder);
    expect(slider.value, closeTo(1.0, 0.001));
  });

  testWidgets('new Writer documents persist Full Page as their initial view', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    final savedDocuments = preferences.getString('offynex_writer_documents');
    expect(savedDocuments, isNotNull);
    expect(savedDocuments, contains('"viewFit":"Page"'));
    expect(savedDocuments, contains('"viewFitVersion":2'));
  });

  testWidgets('Writer opens with page width filling the mobile editor viewport', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    final page = tester.getSize(find.byKey(const ValueKey('writer-page-canvas')));
    expect(page.width, greaterThanOrEqualTo(380));
  });

  testWidgets('Writer Home exposes working undo, redo, paragraph alignment and list controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('হোম'));
    await tester.tap(find.text('হোম'));
    await tester.pumpAndSettle();

    const controlKeys = [
      'writer-home-undo',
      'writer-home-redo',
      'writer-home-align-left',
      'writer-home-align-center',
      'writer-home-align-right',
      'writer-home-align-justify',
      'writer-home-bullets',
      'writer-home-numbering',
    ];
    for (final key in controlKeys) {
      final finder = find.byKey(ValueKey(key));
      expect(finder, findsOneWidget, reason: 'Missing Home control: $key');
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // Each Home action must be rendered once, not repeated in the
    // secondary Quill toolbar beneath the ribbon.
    for (final icon in [
      Icons.undo,
      Icons.redo,
      Icons.format_align_left,
      Icons.format_align_center,
      Icons.format_align_right,
      Icons.format_align_justify,
      Icons.format_list_bulleted,
      Icons.format_list_numbered,
    ]) {
      expect(
        find.byIcon(icon),
        findsOneWidget,
        reason: 'Duplicate Home option detected for $icon',
      );
    }
  });

  testWidgets('Writer document body receives tap focus for Android text input', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('নতুন ডকুমেন্ট'));
    await tester.pumpAndSettle();

    final editor = find.byType(QuillEditor);
    expect(editor, findsOneWidget);
    await tester.ensureVisible(editor);
    await tester.tapAt(tester.getCenter(editor));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final quillEditor = tester.widget<QuillEditor>(editor);
    expect(
      quillEditor.focusNode.hasFocus,
      isTrue,
      reason: 'Tapping the Writer document body must focus the Quill editor so Android can show the soft keyboard.',
    );
  });

  testWidgets('Writer table supports persisted cell text wrapping control', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Insert'));
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();

    final wrapToggle = find.byKey(const ValueKey('writer-table-wrap-text-toggle'));
    expect(wrapToggle, findsOneWidget);
    expect(tester.widget<SwitchListTile>(wrapToggle).value, isTrue);
    await tester.ensureVisible(wrapToggle);
    await tester.tap(wrapToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(wrapToggle).value, isFalse);

    await tester.ensureVisible(find.text('Apply Table'));
    await tester.tap(find.text('Apply Table'));
    await tester.pumpAndSettle();
    final tableEditor = find.byKey(const ValueKey('writer-table-edit-button'));
    expect(tableEditor, findsOneWidget);
    expect(tester.takeException(), isNull);
  });



  testWidgets('Writer footnote inserts a superscript body reference and note text', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('References'));
    await tester.tap(find.text('References'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Footnote'));
    await tester.tap(find.text('Footnote'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'A verified note');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final delta = editor.controller.document.toDelta().toJson();
    final serialized = delta.toString();
    expect(serialized, contains('[1]'));
    expect(serialized, contains('Footnote 1: A verified note'));
    expect(serialized, contains('super'));

    await tester.ensureVisible(find.text('Endnote'));
    await tester.tap(find.text('Endnote'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'A separate endnote');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Insert'));
    await tester.pumpAndSettle();

    final updatedEditor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final updatedDelta = updatedEditor.controller.document.toDelta().toJson();
    final updatedSerialized = updatedDelta.toString();
    expect(updatedSerialized, contains('Footnote 1: A verified note'));
    expect(updatedSerialized, contains('Endnote 1: A separate endnote'));
    expect(tester.takeException(), isNull);
  });


  testWidgets('Writer File Save reports failure instead of false success', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('offynex_writer_documents');

    await tester.ensureVisible(find.text('File'));
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Save failed:'), findsOneWidget);
    expect(find.text('Document saved.'), findsNothing);
  });


  testWidgets('Writer image editor exposes live brightness and contrast controls', (tester) async {
    await tester.pumpWidget(_writerTestApp(
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => WriterImageEditDialog.show(
                context,
                imagePath: '/missing/writer-adjustment-preview.png',
                isBangla: false,
              ),
              child: const Text('Open image editor'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open image editor'));
    await tester.pumpAndSettle();

    final brightness = find.byKey(const ValueKey('writer-image-brightness-slider'));
    final contrast = find.byKey(const ValueKey('writer-image-contrast-slider'));
    expect(brightness, findsOneWidget);
    expect(contrast, findsOneWidget);
    expect(tester.widget<Slider>(brightness).min, -0.5);
    expect(tester.widget<Slider>(brightness).max, 0.5);
    expect(tester.widget<Slider>(contrast).min, 0.5);
    expect(tester.widget<Slider>(contrast).max, 1.5);
    await tester.drag(brightness, const Offset(60, 0));
    await tester.pumpAndSettle();
    await tester.drag(contrast, const Offset(60, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('Writer image embed exposes working edit and alt-text actions', (tester) async {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': 'prefix'},
        {'insert': {'image': '/missing/writer-preview-test.png'}},
        {'insert': '\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final focusNode = FocusNode();
    var imageEditCalled = false;
    int? imageEditOffset;
    var altTextEditCalled = false;
    String? imageAlignment;
    await tester.pumpWidget(_writerTestApp(
      Scaffold(
        body: QuillEditor.basic(
          controller: controller,
          focusNode: focusNode,
          config: QuillEditorConfig(
            embedBuilders: [
              WriterImageEmbedBuilder(
                isBangla: false,
                onEditImage: (path, offset) async {
                  imageEditCalled = path.isNotEmpty;
                  imageEditOffset = offset;
                },
                onEditAltText: (_) async { altTextEditCalled = true; },
                onAlignImage: (offset, alignment) {
                  imageAlignment = alignment;
                  final attribute = Attribute.fromKeyValue('align', alignment)!;
                  controller.formatText(offset + 1, 1, attribute);
                },
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final imageEdit = find.byKey(const ValueKey('writer-image-edit-button'));
    final altEdit = find.byKey(const ValueKey('writer-image-alt-text-button'));
    final alignmentMenu = find.byKey(const ValueKey('writer-image-alignment-menu'));
    expect(imageEdit, findsOneWidget);
    expect(altEdit, findsOneWidget);
    expect(alignmentMenu, findsOneWidget);
    await tester.tap(alignmentMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Align center'));
    await tester.pumpAndSettle();
    expect(imageAlignment, 'center');
    expect(
      controller.document.toDelta().toJson().any(
        (operation) => (operation['attributes'] as Map?)?['align'] == 'center',
      ),
      isTrue,
    );
    await tester.tap(imageEdit);
    await tester.pumpAndSettle();
    await tester.tap(altEdit);
    await tester.pumpAndSettle();
    expect(imageEditCalled, isTrue);
    expect(imageEditOffset, 6);
    expect(altTextEditCalled, isTrue);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
    focusNode.dispose();
  });


  testWidgets('Writer Shape ribbon inserts editable shape labels with text alignment', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_writerTestApp(const WriterScreen(isBangla: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New Document'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Insert'));
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Shape'));
    await tester.tap(find.text('Shape'));
    await tester.pumpAndSettle();

    expect(find.text('Insert / Edit Shape'), findsOneWidget);
    final textAlignment = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(textAlignment);
    await tester.tap(textAlignment);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Right').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
    final serialized = editor.controller.document.toDelta().toJson().toString();
    expect(serialized, contains('offynexbd-writer-shape'));
    expect(serialized, contains('textAlignment'));
    expect(serialized, contains('right'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer preserves original library data when a Delta cannot be opened', (tester) async {
    const originalLibrary = '[{"id":"preserve-me","title":"Original document","content":"Original saved text","updated":"2026-12-07T00:00:00.000"}]';
    SharedPreferences.setMockInitialValues({
      'offynex_writer_documents': originalLibrary,
    });

    await tester.pumpWidget(_writerTestApp(
      WriterEditorScreen(
        document: {
          'id': 'preserve-me',
          'title': 'Unreadable document',
          'content': [
            {'insert': 42},
          ],
        },
        isBangla: false,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Original document data has been protected'), findsOneWidget);
    expect(find.text('Return to Writer library'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('offynex_writer_documents'),
      originalLibrary,
      reason: 'Opening and disposing an unreadable Delta must never overwrite the original saved record.',
    );
    expect(tester.takeException(), isNull);
  });

}
