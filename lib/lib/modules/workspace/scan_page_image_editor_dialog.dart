import 'dart:io';

import 'package:material_ui/material_ui.dart';

class ScanPageImageEdit {
  const ScanPageImageEdit({
    required this.rotationDegrees,
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.brightness,
    required this.contrast,
    required this.blackAndWhite,
    required this.removeShadows,
    required this.reduceGlare,
  });

  final int rotationDegrees;
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final double brightness;
  final double contrast;
  final bool blackAndWhite;
  final bool removeShadows;
  final bool reduceGlare;
}

class ScanPageImageEditorDialog extends StatefulWidget {
  const ScanPageImageEditorDialog({
    super.key,
    required this.imagePath,
    required this.isBangla,
  });

  final String imagePath;
  final bool isBangla;

  @override
  State<ScanPageImageEditorDialog> createState() =>
      _ScanPageImageEditorDialogState();
}

class _ScanPageImageEditorDialogState extends State<ScanPageImageEditorDialog> {
  int _rotation = 0;
  double _left = 0;
  double _top = 0;
  double _right = 0;
  double _bottom = 0;
  double _brightness = 1;
  double _contrast = 1;
  bool _blackAndWhite = false;
  bool _removeShadows = false;
  bool _reduceGlare = false;

  bool get _bn => widget.isBangla;

  Widget _slider({
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
    double min = 0,
    double max = 0.4,
    int divisions = 20,
    String Function(double value)? format,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(format?.call(value) ?? '${(value * 100).round()}%'),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return AlertDialog(
      title: Text(_bn ? 'পৃষ্ঠা Crop ও Image Adjust' : 'Crop and adjust page'),
      content: SizedBox(
        width: size.width * 0.88,
        height: size.height * 0.66,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 150,
                  color: Colors.black12,
                  alignment: Alignment.center,
                  child: Image.file(
                    File(widget.imagePath),
                    fit: BoxFit.contain,
                    cacheWidth: 1000,
                    cacheHeight: 1400,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(_bn ? 'Rotation' : 'Rotation'),
              Wrap(
                spacing: 8,
                children: [0, 90, 180, 270].map((degrees) => ChoiceChip(
                  label: Text('$degrees°'),
                  selected: _rotation == degrees,
                  onSelected: (_) => setState(() => _rotation = degrees),
                )).toList(growable: false),
              ),
              const Divider(),
              Text(_bn ? 'Crop margin' : 'Crop margins'),
              _slider(
                label: _bn ? 'বাম' : 'Left',
                value: _left,
                onChanged: (value) => setState(() => _left = value),
              ),
              _slider(
                label: _bn ? 'উপর' : 'Top',
                value: _top,
                onChanged: (value) => setState(() => _top = value),
              ),
              _slider(
                label: _bn ? 'ডান' : 'Right',
                value: _right,
                onChanged: (value) => setState(() => _right = value),
              ),
              _slider(
                label: _bn ? 'নিচ' : 'Bottom',
                value: _bottom,
                onChanged: (value) => setState(() => _bottom = value),
              ),
              const Divider(),
              _slider(
                label: _bn ? 'Brightness' : 'Brightness',
                value: _brightness,
                min: 0.5,
                max: 1.5,
                divisions: 20,
                onChanged: (value) => setState(() => _brightness = value),
                format: (value) => value.toStringAsFixed(2),
              ),
              _slider(
                label: _bn ? 'Contrast' : 'Contrast',
                value: _contrast,
                min: 0.5,
                max: 1.5,
                divisions: 20,
                onChanged: (value) => setState(() => _contrast = value),
                format: (value) => value.toStringAsFixed(2),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _blackAndWhite,
                onChanged: (value) => setState(() => _blackAndWhite = value ?? false),
                title: Text(_bn ? 'সাদা-কালো' : 'Black and white'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _removeShadows,
                onChanged: (value) => setState(() => _removeShadows = value ?? false),
                title: Text(_bn ? 'কাগজের ছায়া কমান' : 'Flatten paper shadows'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _reduceGlare,
                onChanged: (value) => setState(() => _reduceGlare = value ?? false),
                title: Text(_bn ? 'ছোট glare কমান' : 'Reduce small glare spots'),
              ),
              Text(
                _bn
                    ? 'Glare পুরোপুরি সাদা হয়ে গেলে হারানো লেখা ফিরিয়ে আনা সম্ভব নয়।'
                    : 'Clipped white glare cannot be fully reconstructed.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_bn ? 'বাতিল' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            ScanPageImageEdit(
              rotationDegrees: _rotation,
              cropLeft: _left,
              cropTop: _top,
              cropRight: _right,
              cropBottom: _bottom,
              brightness: _brightness,
              contrast: _contrast,
              blackAndWhite: _blackAndWhite,
              removeShadows: _removeShadows,
              reduceGlare: _reduceGlare,
            ),
          ),
          child: Text(_bn ? 'পরিবর্তন প্রয়োগ' : 'Apply changes'),
        ),
      ],
    );
  }
}
