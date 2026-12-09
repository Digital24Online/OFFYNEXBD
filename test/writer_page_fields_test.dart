import 'package:flutter_test/flutter_test.dart';
import 'package:offynexbd/lib/modules/writer/writer_page_fields.dart';

void main() {
  group('WriterPageFields', () {
    test('resolves page and total-page placeholders in English', () {
      expect(
        WriterPageFields.resolve(
          'Page {page} of {pages}',
          page: 2,
          pages: 12,
          isBangla: false,
        ),
        'Page 2 of 12',
      );
    });

    test('localizes page numbers to Bengali digits', () {
      expect(
        WriterPageFields.resolve(
          'পৃষ্ঠা {page} / মোট {pages}',
          page: 7,
          pages: 23,
          isBangla: true,
        ),
        'পৃষ্ঠা ৭ / মোট ২৩',
      );
    });

    test('resolves case-insensitive Word PAGE and NUMPAGES fields', () {
      expect(
        WriterPageFields.resolve(
          'Page { PAGE } / {NUMPAGES}',
          page: 3,
          pages: 18,
          isBangla: false,
        ),
        'Page { PAGE } / 18',
      );
      expect(
        WriterPageFields.resolve(
          '{PAGE} of {NUMPAGES}',
          page: 3,
          pages: 18,
          isBangla: true,
        ),
        '৩ of ১৮',
      );
    });

    test('leaves unknown fields unchanged', () {
      expect(
        WriterPageFields.resolve(
          'Page {page}; {unknown}',
          page: 1,
          pages: 1,
          isBangla: false,
        ),
        'Page 1; {unknown}',
      );
    });
  });
}
