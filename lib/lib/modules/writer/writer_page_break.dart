import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// Explicit hard page break stored as a stable Quill custom block.
class WriterPageBreakEmbed extends CustomBlockEmbed {
  static const String embedType = 'offynexbd-writer-page-break';
  const WriterPageBreakEmbed() : super(embedType, 'page');
}

/// Visible editing marker for an explicit page break.
class WriterPageBreakEmbedBuilder extends EmbedBuilder {
  const WriterPageBreakEmbedBuilder({
    this.isBangla = false,
    this.heightForOffset,
  });

  final bool isBangla;
  final double Function(int documentOffset)? heightForOffset;

  @override
  String get key => WriterPageBreakEmbed.embedType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final resolvedHeight =
        heightForOffset?.call(embedContext.node.documentOffset);
    final height = resolvedHeight != null && resolvedHeight > 0
        ? resolvedHeight
        : 28.0;
    final markerHeight = height.clamp(1.0, 28.0).toDouble();
    return SizedBox(
      height: height,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: markerHeight,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: Color(0xFF8A98AA), width: 1),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              isBangla ? 'পৃষ্ঠা বিরতি' : 'PAGE BREAK',
              style: const TextStyle(
                color: Color(0xFF52647A),
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
