import 'package:flutter_test/flutter_test.dart';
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
}
