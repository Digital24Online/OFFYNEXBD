import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offynexbd/lib/modules/writer/writer_image_edit_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Writer image crop and resize creates a new correctly sized PNG', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 40, 20),
      ui.Paint()..color = const Color(0xFF336699),
    );
    final sourceImage = await recorder.endRecording().toImage(40, 20);
    final sourceData = await sourceImage.toByteData(
      format: ui.ImageByteFormat.png,
    );
    expect(sourceData, isNotNull);

    final directory = await Directory.systemTemp.createTemp(
      'offynexbd_writer_image_test_',
    );
    final source = File('${directory.path}/source.png');
    await source.writeAsBytes(sourceData!.buffer.asUint8List(), flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0.1,
      scale: 0.5,
    );

    final output = File(outputPath);
    expect(output.existsSync(), isTrue);
    expect(output.path, isNot(source.path));
    final codec = await ui.instantiateImageCodec(await output.readAsBytes());
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 16);
    expect(frame.image.height, 8);
    expect(source.existsSync(), isTrue);

    frame.image.dispose();
    codec.dispose();
    sourceImage.dispose();
    await directory.delete(recursive: true);
  });


  test('Writer image editor supports aspect-ratio-safe upscaling', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 40, 20),
      ui.Paint()..color = const Color(0xFF336699),
    );
    final sourceImage = await recorder.endRecording().toImage(40, 20);
    final sourceData = await sourceImage.toByteData(
      format: ui.ImageByteFormat.png,
    );
    final directory = await Directory.systemTemp.createTemp(
      'offynexbd_writer_upscale_test_',
    );
    final source = File('${directory.path}/source.png');
    await source.writeAsBytes(sourceData!.buffer.asUint8List(), flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0,
      scale: 2,
    );
    final codec = await ui.instantiateImageCodec(await File(outputPath).readAsBytes());
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 80);
    expect(frame.image.height, 40);
    expect(frame.image.width / frame.image.height, 2);
    expect(source.existsSync(), isTrue);

    frame.image.dispose();
    codec.dispose();
    sourceImage.dispose();
    await directory.delete(recursive: true);
  });

  test('Writer image editor rejects unsafe crop and resize values', () async {
    expect(
      () => WriterImageEditDialog.processImage(
        imagePath: 'missing.png',
        cropFraction: 0.4,
        scale: 1,
      ),
      throwsArgumentError,
    );
    expect(
      () => WriterImageEditDialog.processImage(
        imagePath: 'missing.png',
        cropFraction: 0,
        scale: 0.1,
      ),
      throwsArgumentError,
    );
    expect(
      () => WriterImageEditDialog.processImage(
        imagePath: 'missing.png',
        cropFraction: 0,
        scale: 2.1,
      ),
      throwsArgumentError,
    );
  });

  test('Writer image rotation swaps output dimensions without modifying source', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 40, 20),
      ui.Paint()..color = const Color(0xFF336699),
    );
    final sourceImage = await recorder.endRecording().toImage(40, 20);
    final sourceData = await sourceImage.toByteData(
      format: ui.ImageByteFormat.png,
    );
    final directory = await Directory.systemTemp.createTemp(
      'offynexbd_writer_rotation_test_',
    );
    final source = File('${directory.path}/source.png');
    await source.writeAsBytes(sourceData!.buffer.asUint8List(), flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0,
      scale: 1,
      rotationQuarterTurns: 1,
    );

    final outputBytes = await File(outputPath).readAsBytes();
    final codec = await ui.instantiateImageCodec(outputBytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 20);
    expect(frame.image.height, 40);
    expect(source.existsSync(), isTrue);

    frame.image.dispose();
    codec.dispose();
    sourceImage.dispose();
    await directory.delete(recursive: true);
  });


  test('Writer image editor flips images without changing their dimensions', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 40, 20),
      ui.Paint()..color = const Color(0xFF336699),
    );
    final sourceImage = await recorder.endRecording().toImage(40, 20);
    final sourceData = await sourceImage.toByteData(format: ui.ImageByteFormat.png);
    final directory = await Directory.systemTemp.createTemp(
      'offynexbd_writer_flip_test_',
    );
    final source = File('${directory.path}/source.png');
    await source.writeAsBytes(sourceData!.buffer.asUint8List(), flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0,
      scale: 1,
      flipHorizontal: true,
      flipVertical: true,
    );
    final codec = await ui.instantiateImageCodec(await File(outputPath).readAsBytes());
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 40);
    expect(frame.image.height, 20);
    expect(source.existsSync(), isTrue);

    frame.image.dispose();
    codec.dispose();
    sourceImage.dispose();
    await directory.delete(recursive: true);
  });

  test('Writer image editor rejects invalid rotation values', () {
    expect(
      () => WriterImageEditDialog.processImage(
        imagePath: 'missing.png',
        cropFraction: 0,
        scale: 1,
        rotationQuarterTurns: 4,
      ),
      throwsArgumentError,
    );
  });

  test('Writer image flips mirror actual pixel positions on both axes', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 10, 10),
        ui.Paint()..color = const Color(0xFFFF0000),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(10, 0, 10, 10),
        ui.Paint()..color = const Color(0xFF00FF00),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(0, 10, 10, 10),
        ui.Paint()..color = const Color(0xFF0000FF),
      )
      ..drawRect(
        const ui.Rect.fromLTWH(10, 10, 10, 10),
        ui.Paint()..color = const Color(0xFFFFFF00),
      );
    final sourceImage = await recorder.endRecording().toImage(20, 20);
    final sourceData = await sourceImage.toByteData(format: ui.ImageByteFormat.png);
    final directory = await Directory.systemTemp.createTemp(
      'offynexbd_writer_flip_pixels_test_',
    );
    final source = File('${directory.path}/quadrants.png');
    await source.writeAsBytes(sourceData!.buffer.asUint8List(), flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0,
      scale: 1,
      flipHorizontal: true,
      flipVertical: true,
    );
    final outputCodec = await ui.instantiateImageCodec(
      await File(outputPath).readAsBytes(),
    );
    final outputFrame = await outputCodec.getNextFrame();
    final outputPixels = (await outputFrame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    // After flipping both axes, the original bottom-right yellow pixel
    // becomes the output's top-left quadrant. Sample well inside that
    // quadrant so the resampling filter cannot blend adjacent colors.
    const topLeftPixel = (5 * 20 + 5) * 4;
    expect(outputPixels.getUint8(topLeftPixel), 255);
    expect(outputPixels.getUint8(topLeftPixel + 1), 255);
    expect(outputPixels.getUint8(topLeftPixel + 2), 0);
    expect(outputPixels.getUint8(topLeftPixel + 3), 255);
    expect(source.existsSync(), isTrue);

    outputFrame.image.dispose();
    outputCodec.dispose();
    sourceImage.dispose();
    await directory.delete(recursive: true);
  });

  test('Writer image brightness and contrast alter output pixels without modifying source', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 8, 8),
      ui.Paint()..color = const Color(0xFF5A6E82),
    );
    final sourceImage = await recorder.endRecording().toImage(8, 8);
    final sourceData = await sourceImage.toByteData(format: ui.ImageByteFormat.png);
    sourceImage.dispose();
    expect(sourceData, isNotNull);

    final directory = await Directory.systemTemp.createTemp('writer-image-tone-test-');
    addTearDown(() => directory.delete(recursive: true));
    final source = File('${directory.path}/source.png');
    final originalBytes = sourceData!.buffer.asUint8List();
    await source.writeAsBytes(originalBytes, flush: true);

    final outputPath = await WriterImageEditDialog.processImage(
      imagePath: source.path,
      cropFraction: 0,
      scale: 1,
      brightness: 0.25,
      contrast: 1.2,
    );
    final output = File(outputPath);
    expect(await output.exists(), isTrue);
    expect(outputPath, isNot(source.path));
    expect(await output.readAsBytes(), isNot(equals(originalBytes)));
    expect(await source.readAsBytes(), originalBytes);

    final codec = await ui.instantiateImageCodec(await output.readAsBytes());
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 8);
    expect(frame.image.height, 8);
    frame.image.dispose();
    codec.dispose();
  });

  test('Writer image brightness and contrast reject out-of-range values', () async {
    await expectLater(
      WriterImageEditDialog.processImage(
        imagePath: 'missing.png', cropFraction: 0, scale: 1, brightness: 0.6,
      ),
      throwsArgumentError,
    );
    await expectLater(
      WriterImageEditDialog.processImage(
        imagePath: 'missing.png', cropFraction: 0, scale: 1, contrast: 2,
      ),
      throwsArgumentError,
    );
  });
  testWidgets('Writer image editor exposes crop, resize and rotation controls', (tester) async {
    // This widget test verifies the editor controls, not the platform image
    // decoder. A missing preview file exercises the dialog's safe fallback
    // and avoids waiting on asynchronous file-image decoding in CI.
    final missingPreviewPath = '${Directory.systemTemp.path}/offynexbd_missing_writer_preview.png';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WriterImageEditDialog(
            imagePath: missingPreviewPath,
            isBangla: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('writer-image-crop-slider')), findsOneWidget);
    final resizeSliderFinder = find.byKey(const ValueKey('writer-image-resize-slider'));
    expect(resizeSliderFinder, findsOneWidget);
    expect(tester.widget<Slider>(resizeSliderFinder).max, 2);
    expect(find.byKey(const ValueKey('writer-image-flip-horizontal')), findsOneWidget);
    expect(find.byKey(const ValueKey('writer-image-flip-vertical')), findsOneWidget);
    final rotate90 = find.byKey(const ValueKey('writer-image-rotate-90'));
    expect(rotate90, findsOneWidget);
    await tester.tap(rotate90);
    await tester.pump();

    final preview = tester.widget<RotatedBox>(
      find.byKey(const ValueKey('writer-image-rotation-preview')),
    );
    expect(preview.quarterTurns, 1);
    expect(find.byKey(const ValueKey('writer-image-rotation-preview')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
