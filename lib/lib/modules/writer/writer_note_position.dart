int writerFootnoteInsertionOffset({
  required String plainText,
  required int selectionOffset,
  required int markerLength,
}) {
  final safeSelection = selectionOffset.clamp(0, plainText.length);
  final paragraphEnd = plainText.indexOf('\n', safeSelection);
  final baseOffset = paragraphEnd < 0 ? plainText.length : paragraphEnd;
  return baseOffset + (baseOffset >= safeSelection ? markerLength : 0);
}
