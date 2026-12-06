import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offynexbd/lib/modules/writer/writer_shapes.dart';

void main() {
  test('Writer shape data round-trips supported geometry and style', () {
    final source = <String, dynamic>{
      'type': 'ellipse',
      'width': 320,
      'height': 180,
      'fillColor': 0xFFFFF0D9,
      'strokeColor': 0xFF2457A6,
      'strokeWidth': 4,
      'rotation': 25,
      'text': 'OFFYNEXBD',
      'textAlignment': 'right',
    };
    final encoded = WriterShapeEmbed.fromData(source);
    final decoded = WriterShapeEmbed.decode(encoded.data);
    expect(decoded['type'], 'ellipse');
    expect(decoded['width'], 320);
    expect(decoded['height'], 180);
    expect(decoded['fillColor'], 0xFFFFF0D9);
    expect(decoded['strokeColor'], 0xFF2457A6);
    expect(decoded['strokeWidth'], 4);
    expect(decoded['rotation'], 25);
    expect(decoded['alignment'], 'left');
    expect(decoded['textAlignment'], 'right');
    expect(decoded['text'], 'OFFYNEXBD');
  });

  test('Writer shape data clamps unsafe dimensions and limits text', () {
    final decoded = WriterShapeEmbed.normalize({
      'type': 'not-a-shape',
      'width': -100,
      'height': 9000,
      'strokeWidth': 200,
      'rotation': 9999,
      'alignment': 'center',
      'text': List.filled(600, 'x').join(),
    });
    expect(decoded['type'], 'rectangle');
    expect(decoded['width'], 40);
    expect(decoded['height'], 600);
    expect(decoded['strokeWidth'], 20);
    expect(decoded['rotation'], 360);
    expect(decoded['alignment'], 'center');
    expect(decoded['textAlignment'], 'center');
    expect((decoded['text'] as String).length, 500);
  });

  testWidgets('Writer shape embed exposes a working edit action', (tester) async {
    final controller = QuillController(
      document: Document.fromJson([
        {'insert': 'prefix'},
        {'insert': {WriterShapeEmbed.embedType: WriterShapeEmbed.fromData({'text': 'shape'}).data}},
        {'insert': '\n'},
      ]),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final focusNode = FocusNode();
    var editCalled = false;
    int? editedOffset;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        ...FlutterQuillLocalizations.localizationsDelegates,
      ],
      supportedLocales: FlutterQuillLocalizations.supportedLocales,
      home: Scaffold(
        body: QuillEditor.basic(
          controller: controller,
          focusNode: focusNode,
          config: QuillEditorConfig(
            embedBuilders: [
              WriterShapeEmbedBuilder(
                onEdit: (raw, offset) async {
                  editCalled = raw.isNotEmpty;
                  editedOffset = offset;
                },
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final editButton = find.byTooltip('Edit shape');
    expect(editButton, findsOneWidget);
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    expect(editCalled, isTrue);
    expect(editedOffset, 6);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
    focusNode.dispose();
  });

  testWidgets('shape editor accepts saved rotations across the full supported range', (tester) async {
    Map<String, dynamic>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showWriterShapeEditor(
                  context,
                  isBangla: false,
                  initial: {'rotation': 270},
                );
              },
              child: const Text('Open shape editor'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open shape editor'));
    await tester.pumpAndSettle();

    final rotationSlider = tester.widget<Slider>(find.byType(Slider).at(3));
    expect(rotationSlider.min, -360);
    expect(rotationSlider.max, 360);
    expect(rotationSlider.value, 270);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result?['rotation'], 270);
  });

}
