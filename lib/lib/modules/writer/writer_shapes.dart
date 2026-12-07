import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// JSON-backed custom block. Existing unknown blocks remain untouched.
class WriterShapeEmbed extends CustomBlockEmbed {
  static const String embedType = 'offynexbd-writer-shape';
  const WriterShapeEmbed(String value) : super(embedType, value);

  factory WriterShapeEmbed.fromData(Map<String, dynamic> data) =>
      WriterShapeEmbed(jsonEncode(normalize(data)));

  static Map<String, dynamic> normalize(Map<String, dynamic> value) {
    const types = {'rectangle', 'roundedRectangle', 'ellipse', 'line', 'arrow'};
    final rawText = value['text'] is String ? value['text'] as String : '';
    double number(String key, double fallback, double min, double max) {
      final raw = value[key];
      final parsed = raw is num ? raw.toDouble() : double.tryParse('$raw');
      return parsed != null && parsed.isFinite
          ? parsed.clamp(min, max).toDouble()
          : fallback;
    }
    int color(String key, int fallback) =>
        value[key] is int ? value[key] as int : fallback;
    return {
      'version': 1,
      'type': types.contains(value['type']) ? value['type'] : 'rectangle',
      'width': number('width', 240, 40, 900),
      'height': number('height', 120, 24, 600),
      'fillColor': color('fillColor', 0xFFEAF2FF),
      'strokeColor': color('strokeColor', 0xFF2457A6),
      'strokeWidth': number('strokeWidth', 2, 0, 20),
      'rotation': number('rotation', 0, -360, 360),
      'alignment': const {'left', 'center', 'right'}.contains(value['alignment']) ? value['alignment'] : 'left',
      'textAlignment': const {'left', 'center', 'right', 'justify'}.contains(value['textAlignment']) ? value['textAlignment'] : 'center',
      'text': rawText.length > 500 ? rawText.substring(0, 500) : rawText,
    };
  }

  static Map<String, dynamic> decode(String raw) {
    try {
      final value = jsonDecode(raw);
      return normalize(value is Map ? Map<String, dynamic>.from(value) : {});
    } catch (_) {
      return normalize({});
    }
  }
}

class WriterShapePainter extends CustomPainter {
  const WriterShapePainter(this.data);
  final Map<String, dynamic> data;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = Color(data['fillColor'] as int)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = Color(data['strokeColor'] as int)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (data['strokeWidth'] as num).toDouble();
    final rect = Offset.zero & size;
    switch (data['type']) {
      case 'line':
      case 'arrow':
        final start = Offset(0, size.height / 2);
        final end = Offset(size.width, size.height / 2);
        canvas.drawLine(start, end, stroke);
        if (data['type'] == 'arrow') {
          final head = Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(end.dx - 16, end.dy - 9)
            ..lineTo(end.dx - 16, end.dy + 9)
            ..close();
          canvas.drawPath(head, Paint()..color = stroke.color);
        }
        break;
      case 'ellipse':
        canvas.drawOval(rect.deflate(stroke.strokeWidth / 2), fill);
        canvas.drawOval(rect.deflate(stroke.strokeWidth / 2), stroke);
        break;
      case 'roundedRectangle':
        final rounded = RRect.fromRectAndRadius(
          rect.deflate(stroke.strokeWidth / 2),
          const Radius.circular(16),
        );
        canvas.drawRRect(rounded, fill);
        canvas.drawRRect(rounded, stroke);
        break;
      default:
        canvas.drawRect(rect.deflate(stroke.strokeWidth / 2), fill);
        canvas.drawRect(rect.deflate(stroke.strokeWidth / 2), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant WriterShapePainter oldDelegate) =>
      oldDelegate.data.toString() != data.toString();
}

Future<Map<String, dynamic>?> showWriterShapeEditor(
  BuildContext context, {
  required bool isBangla,
  Map<String, dynamic>? initial,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _WriterShapeEditorDialog(
    isBangla: isBangla,
    initial: initial ?? const {},
  ),
);

class _WriterShapeEditorDialog extends StatefulWidget {
  const _WriterShapeEditorDialog({required this.isBangla, required this.initial});
  final bool isBangla;
  final Map<String, dynamic> initial;

  @override
  State<_WriterShapeEditorDialog> createState() => _WriterShapeEditorDialogState();
}

class _WriterShapeEditorDialogState extends State<_WriterShapeEditorDialog> {
  late Map<String, dynamic> data;
  late final TextEditingController textController;
  String t(String bn, String en) => widget.isBangla ? bn : en;

  @override
  void initState() {
    super.initState();
    data = WriterShapeEmbed.normalize(widget.initial);
    textController = TextEditingController(text: data['text'] as String);
  }

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const colors = [
      0xFFEAF2FF, 0xFFFFF0D9, 0xFFE4F5E9, 0xFFFFE8E8,
      0xFFFFFFFF, 0xFF263238,
    ];
    return AlertDialog(
      title: Text(t('Shape তৈরি / সম্পাদনা', 'Insert / Edit Shape')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: data['type'] as String,
                decoration: InputDecoration(labelText: t('আকৃতি', 'Shape')),
                items: [
                  DropdownMenuItem(value: 'rectangle', child: Text(t('আয়তক্ষেত্র', 'Rectangle'))),
                  DropdownMenuItem(value: 'roundedRectangle', child: Text(t('গোল কোণ', 'Rounded rectangle'))),
                  DropdownMenuItem(value: 'ellipse', child: Text(t('বৃত্ত / ডিম্বাকৃতি', 'Ellipse'))),
                  DropdownMenuItem(value: 'line', child: Text(t('রেখা', 'Line'))),
                  DropdownMenuItem(value: 'arrow', child: Text(t('তীর', 'Arrow'))),
                ],
                onChanged: (v) => setState(() => data['type'] = v ?? 'rectangle'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: data['alignment'] as String,
                decoration: InputDecoration(labelText: t('অবস্থান', 'Alignment')),
                items: [
                  DropdownMenuItem(value: 'left', child: Text(t('বামে', 'Left'))),
                  DropdownMenuItem(value: 'center', child: Text(t('মাঝে', 'Center'))),
                  DropdownMenuItem(value: 'right', child: Text(t('ডানে', 'Right'))),
                ],
                onChanged: (value) => setState(() => data['alignment'] = value ?? 'left'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: data['textAlignment'] as String,
                decoration: InputDecoration(labelText: t('Shape-এর লেখার অবস্থান', 'Text alignment')),
                items: [
                  DropdownMenuItem(value: 'left', child: Text(t('বামে', 'Left'))),
                  DropdownMenuItem(value: 'center', child: Text(t('মাঝে', 'Center'))),
                  DropdownMenuItem(value: 'right', child: Text(t('ডানে', 'Right'))),
                  DropdownMenuItem(value: 'justify', child: Text(t('সমান', 'Justify'))),
                ],
                onChanged: (value) => setState(() => data['textAlignment'] = value ?? 'center'),
              ),
              const SizedBox(height: 12),
              Text(t('ভরাটের রং', 'Fill color')),
              Wrap(
                spacing: 8,
                children: [
                  for (final color in colors)
                    GestureDetector(
                      onTap: () => setState(() => data['fillColor'] = color),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(color),
                          border: Border.all(
                            color: data['fillColor'] == color ? Colors.blue : Colors.grey,
                            width: data['fillColor'] == color ? 3 : 1,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(t('সীমানার রং', 'Outline color')),
              Wrap(
                spacing: 8,
                children: [
                  for (final color in colors)
                    GestureDetector(
                      onTap: () => setState(() => data['strokeColor'] = color),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(color),
                          border: Border.all(
                            color: data['strokeColor'] == color ? Colors.blue : Colors.grey,
                            width: data['strokeColor'] == color ? 3 : 1,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              Slider(
                value: (data['width'] as num).toDouble(),
                min: 40, max: 900, divisions: 86,
                onChanged: (v) => setState(() => data['width'] = v),
              ),
              Text('${t('প্রস্থ', 'Width')}: ${(data['width'] as num).round()} px'),
              Slider(
                value: (data['height'] as num).toDouble(),
                min: 24, max: 600, divisions: 48,
                onChanged: (v) => setState(() => data['height'] = v),
              ),
              Text('${t('উচ্চতা', 'Height')}: ${(data['height'] as num).round()} px'),
              Slider(
                value: (data['strokeWidth'] as num).toDouble(),
                min: 0, max: 20, divisions: 20,
                onChanged: (v) => setState(() => data['strokeWidth'] = v),
              ),
              Text('${t('সীমানার পুরুত্ব', 'Outline width')}: ${data['strokeWidth']} px'),
              Slider(
                value: (data['rotation'] as num).toDouble(),
                min: -360, max: 360, divisions: 144,
                onChanged: (v) => setState(() => data['rotation'] = v),
              ),
              Text('${t('ঘূর্ণন', 'Rotation')}: ${(data['rotation'] as num).round()}°'),
              TextField(
                controller: textController,
                maxLength: 500,
                decoration: InputDecoration(labelText: t('Shape-এর ভেতরের লেখা', 'Text inside shape')),
              ),
              const SizedBox(height: 8),
              Center(
                child: Transform.rotate(
                  angle: (data['rotation'] as num) * 3.141592653589793 / 180,
                  child: SizedBox(
                    width: (data['width'] as num).toDouble().clamp(40, 260),
                    height: (data['height'] as num).toDouble().clamp(24, 150),
                    child: CustomPaint(painter: WriterShapePainter(data)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('বাতিল', 'Cancel'))),
        ElevatedButton(
          onPressed: () => Navigator.pop(
            context,
            WriterShapeEmbed.normalize({...data, 'text': textController.text}),
          ),
          child: Text(t('প্রয়োগ', 'Apply')),
        ),
      ],
    );
  }
}

class WriterShapeEmbedBuilder extends EmbedBuilder {
  WriterShapeEmbedBuilder({this.onEdit, this.isBangla = false});
  final Future<void> Function(String raw, int documentOffset)? onEdit;
  final bool isBangla;

  @override
  String get key => WriterShapeEmbed.embedType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final raw = embedContext.node.value.data as String;
    final data = WriterShapeEmbed.decode(raw);
    final width = (data['width'] as num).toDouble();
    final height = (data['height'] as num).toDouble();
    final alignment = switch (data['alignment']) {
      'center' => Alignment.center,
      'right' => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };
    final crossAxisAlignment = switch (data['alignment']) {
      'center' => CrossAxisAlignment.center,
      'right' => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };
    final angle = (data['rotation'] as num) * 3.141592653589793 / 180;
    final label = data['text'] as String;
    final textAlignment = switch (data['textAlignment']) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      'justify' => TextAlign.justify,
      _ => TextAlign.center,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : width;
        final displayWidth = availableWidth < width
            ? availableWidth.clamp(1.0, width).toDouble()
            : width;
        final scale = displayWidth / width;
        final displayHeight = height * scale;
        final shape = Transform.rotate(
          angle: angle,
          child: SizedBox(
            width: displayWidth,
            height: displayHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: WriterShapePainter(data)),
                if (label.isNotEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(label, textAlign: textAlignment),
                    ),
                  ),
              ],
            ),
          ),
        );
        final editButton = onEdit == null
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: isBangla ? 'আকৃতি সম্পাদনা' : 'Edit shape',
                icon: const Icon(Icons.edit, size: 18),
                onPressed: () => onEdit!(
                  raw,
                  embedContext.node.documentOffset,
                ),
              );
        final needsCompactLayout =
            onEdit != null && displayWidth + 48 > availableWidth;

        return Align(
          alignment: alignment,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: needsCompactLayout
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: crossAxisAlignment,
                    children: [
                      shape,
                      editButton,
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      shape,
                      editButton,
                    ],
                  ),
          ),
        );
      },
    );
  }
}
