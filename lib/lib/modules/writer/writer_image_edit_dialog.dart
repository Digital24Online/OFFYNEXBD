import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// A non-destructive image editor for Writer embeds.
///
/// The source image is never overwritten. Edited images are saved as new PNG
/// files and the Quill image embed is replaced only after the edit succeeds.
class WriterImageEditDialog extends StatefulWidget {
  const WriterImageEditDialog({
    super.key,
    required this.imagePath,
    required this.isBangla,
  });

  final String imagePath;
  final bool isBangla;

  static Future<String?> show(
    BuildContext context, {
    required String imagePath,
    required bool isBangla,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => WriterImageEditDialog(
        imagePath: imagePath,
        isBangla: isBangla,
      ),
    );
  }

  static const int maxSourceImagePixels = 40 * 1000 * 1000;

  static void validateSourceDimensions(int width, int height) {
    if (width <= 0 ||
        height <= 0 ||
        width > maxSourceImagePixels ~/ height) {
      throw const FormatException(
        'Writer images must not exceed 40 megapixels.',
      );
    }
  }

  /// Crops equally from all four sides, then resizes while preserving the
  /// resulting aspect ratio. The output is a new PNG beside the source file.
  static Future<String> processImage({
    required String imagePath,
    required double cropFraction,
    required double scale,
    int rotationQuarterTurns = 0,
    bool flipHorizontal = false,
    bool flipVertical = false,
    double brightness = 0,
    double contrast = 1,
  }) async {
    if (!brightness.isFinite || brightness < -0.5 || brightness > 0.5) {
      throw ArgumentError.value(brightness, 'brightness');
    }
    if (!contrast.isFinite || contrast < 0.5 || contrast > 1.5) {
      throw ArgumentError.value(contrast, 'contrast');
    }
    if (!cropFraction.isFinite || cropFraction < 0 || cropFraction > 0.3) {
      throw ArgumentError.value(cropFraction, 'cropFraction');
    }
    if (!scale.isFinite || scale < 0.25 || scale > 2) {
      throw ArgumentError.value(scale, 'scale');
    }
    if (rotationQuarterTurns < 0 || rotationQuarterTurns > 3) {
      throw ArgumentError.value(rotationQuarterTurns, 'rotationQuarterTurns');
    }

    final sourceFile = File(imagePath);
    final sourceLength = await sourceFile.length();
    if (sourceLength <= 0 || sourceLength > 15 * 1024 * 1024) {
      throw const FormatException(
        'Writer source image is empty or exceeds the 15 MB image limit.',
      );
    }
    final sourceBytes = await sourceFile.readAsBytes();
    if (sourceBytes.length != sourceLength) {
      throw const FileSystemException('Writer source image changed while being read.');
    }
    final codec = await ui.instantiateImageCodec(sourceBytes);
    late final ui.Image decodedSource;
    try {
      final frame = await codec.getNextFrame();
      decodedSource = frame.image;
      try {
        validateSourceDimensions(decodedSource.width, decodedSource.height);
      } catch (_) {
        decodedSource.dispose();
        rethrow;
      }
    } catch (_) {
      codec.dispose();
      rethrow;
    }
    ui.Image? rotatedSource;
    ui.Image? transformedSource;
    try {
      var source = decodedSource;
      if (rotationQuarterTurns != 0) {
        final swapsDimensions = rotationQuarterTurns.isOdd;
        final rotatedWidth = swapsDimensions ? source.height : source.width;
        final rotatedHeight = swapsDimensions ? source.width : source.height;
        final rotationRecorder = ui.PictureRecorder();
        final rotationCanvas = ui.Canvas(rotationRecorder);
        switch (rotationQuarterTurns) {
          case 1:
            rotationCanvas
              ..translate(source.height.toDouble(), 0)
              ..rotate(math.pi / 2);
            break;
          case 2:
            rotationCanvas
              ..translate(source.width.toDouble(), source.height.toDouble())
              ..rotate(math.pi);
            break;
          case 3:
            rotationCanvas
              ..translate(0, source.width.toDouble())
              ..rotate(3 * math.pi / 2);
            break;
        }
        rotationCanvas.drawImage(source, ui.Offset.zero, ui.Paint());
        rotatedSource = await rotationRecorder
            .endRecording()
            .toImage(rotatedWidth, rotatedHeight);
        source = rotatedSource;
      }
      if (flipHorizontal || flipVertical) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas
          ..translate(
            flipHorizontal ? source.width.toDouble() : 0,
            flipVertical ? source.height.toDouble() : 0,
          )
          ..scale(flipHorizontal ? -1.0 : 1.0, flipVertical ? -1.0 : 1.0)
          ..drawImage(source, ui.Offset.zero, ui.Paint());
        transformedSource = await recorder
            .endRecording()
            .toImage(source.width, source.height);
        source = transformedSource;
      }
      final insetX = source.width * cropFraction;
      final insetY = source.height * cropFraction;
      final sourceRect = ui.Rect.fromLTRB(
        insetX,
        insetY,
        source.width - insetX,
        source.height - insetY,
      );
      // Fit both dimensions with one scale factor so the aspect ratio is
      // preserved even when a very large source reaches the output limits.
      final outputScale = math.min(
        scale,
        math.min(
          math.min(4096 / sourceRect.width, 8192 / sourceRect.height),
          math.sqrt(24 * 1000 * 1000 / (sourceRect.width * sourceRect.height)),
        ),
      );
      final targetWidth = (sourceRect.width * outputScale).round().clamp(1, 4096).toInt();
      final targetHeight = (sourceRect.height * outputScale).round().clamp(1, 8192).toInt();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        source,
        sourceRect,
        ui.Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
        ui.Paint()
          ..filterQuality = ui.FilterQuality.high
          ..colorFilter = ui.ColorFilter.matrix([
            contrast, 0, 0, 0, 128 * (1 - contrast) + brightness * 255,
            0, contrast, 0, 0, 128 * (1 - contrast) + brightness * 255,
            0, 0, contrast, 0, 128 * (1 - contrast) + brightness * 255,
            0, 0, 0, 1, 0,
          ]),
      );
      final outputImage = await recorder
          .endRecording()
          .toImage(targetWidth, targetHeight);
      try {
        final png = await outputImage.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (png == null || png.lengthInBytes == 0) {
          throw StateError('Could not encode the edited Writer image.');
        }
        if (png.lengthInBytes > 15 * 1024 * 1024) {
          throw const FormatException(
            'Edited Writer image exceeds the 15 MB image limit.',
          );
        }
        final sourceFile = File(imagePath);
        final sourceName = sourceFile.uri.pathSegments.isEmpty
            ? 'writer_image'
            : sourceFile.uri.pathSegments.last;
        final extensionIndex = sourceName.lastIndexOf('.');
        final stem = extensionIndex > 0
            ? sourceName.substring(0, extensionIndex)
            : sourceName;
        final outputFile = File(
          '${sourceFile.parent.path}${Platform.pathSeparator}'
          '${stem}_edited_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        final temporaryFile = File('${outputFile.path}.tmp');
        try {
          await temporaryFile.writeAsBytes(
            png.buffer.asUint8List(),
            flush: true,
          );
          final committedFile = await temporaryFile.rename(outputFile.path);
          return committedFile.path;
        } catch (_) {
          try {
            if (await temporaryFile.exists()) await temporaryFile.delete();
          } catch (_) {}
          try {
            if (await outputFile.exists()) await outputFile.delete();
          } catch (_) {}
          rethrow;
        }
      } finally {
        outputImage.dispose();
      }
    } finally {
      transformedSource?.dispose();
      rotatedSource?.dispose();
      decodedSource.dispose();
      codec.dispose();
    }
  }

  @override
  State<WriterImageEditDialog> createState() => _WriterImageEditDialogState();
}

class _WriterImageEditDialogState extends State<WriterImageEditDialog> {
  double _cropFraction = 0;
  double _scale = 1;
  double _brightness = 0;
  double _contrast = 1;
  int _rotationQuarterTurns = 0;

  List<double> get _colorMatrix {
    final offset = 128 * (1 - _contrast) + _brightness * 255;
    return [
      _contrast, 0, 0, 0, offset,
      0, _contrast, 0, 0, offset,
      0, 0, _contrast, 0, offset,
      0, 0, 0, 1, 0,
    ];
  }
  bool _flipHorizontal = false;
  bool _flipVertical = false;
  bool _working = false;
  String? _error;

  String _t(String bn, String en) => widget.isBangla ? bn : en;

  Future<void> _apply() async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final path = await WriterImageEditDialog.processImage(
        imagePath: widget.imagePath,
        cropFraction: _cropFraction,
        scale: _scale,
        rotationQuarterTurns: _rotationQuarterTurns,
        flipHorizontal: _flipHorizontal,
        flipVertical: _flipVertical,
        brightness: _brightness,
        contrast: _contrast,
      );
      if (!mounted) return;
      Navigator.of(context).pop(path);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = _t('ছবি সম্পাদনা করা যায়নি: $error', 'Could not edit image: $error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_t('ছবি সম্পাদনা', 'Edit Image')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ColorFiltered(
                  colorFilter: ui.ColorFilter.matrix(_colorMatrix),
                  child: RotatedBox(
                    key: const ValueKey('writer-image-rotation-preview'),
                    quarterTurns: _rotationQuarterTurns,
                    child: Image.file(
                      File(widget.imagePath),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(_t(
                'Crop — চারপাশ থেকে কাটুন: ${(_cropFraction * 100).round()}%',
                'Crop — trim each edge: ${(_cropFraction * 100).round()}%',
              )),
              Slider(
                key: const ValueKey('writer-image-crop-slider'),
                value: _cropFraction,
                min: 0,
                max: 0.3,
                divisions: 6,
                onChanged: _working
                    ? null
                    : (value) => setState(() => _cropFraction = value),
              ),
              Text(_t('ঘোরান', 'Rotate')),
              Wrap(
                spacing: 8,
                children: List.generate(4, (turns) {
                  final degrees = turns * 90;
                  return ChoiceChip(
                    key: ValueKey('writer-image-rotate-$degrees'),
                    label: Text('$degrees°'),
                    selected: _rotationQuarterTurns == turns,
                    onSelected: _working
                        ? null
                        : (_) => setState(() => _rotationQuarterTurns = turns),
                  );
                }),
              ),
              Text(_t('উল্টান', 'Flip')),
              Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    key: const ValueKey('writer-image-flip-horizontal'),
                    label: Text(_t('আড়াআড়ি', 'Horizontal')),
                    selected: _flipHorizontal,
                    onSelected: _working
                        ? null
                        : (value) => setState(() => _flipHorizontal = value),
                  ),
                  FilterChip(
                    key: const ValueKey('writer-image-flip-vertical'),
                    label: Text(_t('লম্বালম্বি', 'Vertical')),
                    selected: _flipVertical,
                    onSelected: _working
                        ? null
                        : (value) => setState(() => _flipVertical = value),
                  ),
                ],
              ),
              Text(_t(
                'উজ্জ্বলতা: ${(_brightness * 100).round()}%',
                'Brightness: ${(_brightness * 100).round()}%',
              )),
              Slider(
                key: const ValueKey('writer-image-brightness-slider'),
                value: _brightness,
                min: -0.5,
                max: 0.5,
                divisions: 20,
                onChanged: _working
                    ? null
                    : (value) => setState(() => _brightness = value),
              ),
              Text(_t(
                'কনট্রাস্ট: ${(_contrast * 100).round()}%',
                'Contrast: ${(_contrast * 100).round()}%',
              )),
              Slider(
                key: const ValueKey('writer-image-contrast-slider'),
                value: _contrast,
                min: 0.5,
                max: 1.5,
                divisions: 20,
                onChanged: _working
                    ? null
                    : (value) => setState(() => _contrast = value),
              ),
              Text(_t(
                'Resize — মূল আকারের ${(_scale * 100).round()}%',
                'Resize — ${(_scale * 100).round()}% of original',
              )),
              Slider(
                key: const ValueKey('writer-image-resize-slider'),
                value: _scale,
                min: 0.25,
                max: 2,
                divisions: 35,
                onChanged: _working
                    ? null
                    : (value) => setState(() => _scale = value),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(),
          child: Text(_t('বাতিল', 'Cancel')),
        ),
        FilledButton.icon(
          onPressed: _working ? null : _apply,
          icon: _working
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: Text(_t('প্রয়োগ করুন', 'Apply')),
        ),
      ],
    );
  }
}
