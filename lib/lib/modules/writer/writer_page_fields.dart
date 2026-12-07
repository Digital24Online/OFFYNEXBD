/// Resolves page-number fields used by Writer headers and footers.
class WriterPageFields {
  const WriterPageFields._();

  static String formatNumber(int value, {required bool isBangla}) {
    final ascii = value.toString();
    if (!isBangla) return ascii;
    const digits = '০১২৩৪৫৬৭৮৯';
    return ascii.replaceAllMapped(
      RegExp(r'\d'),
      (match) => digits[int.parse(match.group(0)!)],
    );
  }

  static String resolve(
    String template, {
    required int page,
    required int pages,
    required bool isBangla,
  }) {
    return template
        .replaceAll('{page}', formatNumber(page, isBangla: isBangla))
        .replaceAll('{pages}', formatNumber(pages, isBangla: isBangla));
  }
}
