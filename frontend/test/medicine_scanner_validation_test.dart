import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/medicine_scanner_page.dart';

void main() {
  group('medicine OCR validation', () {
    test('rejects blank and unreadable OCR text', () {
      expect(hasCredibleMedicineText(''), isFalse);
      expect(hasCredibleMedicineText('... ---'), isFalse);
      expect(hasCredibleMedicineText('X Q'), isFalse);
      expect(classifyMedicineOcrText(''), MedicineOcrResult.unreadable);
    });

    test('rejects unrelated text without medicine evidence', () {
      expect(
        hasCredibleMedicineText(
          'Annual report for the department. Revenue increased this year.',
        ),
        isFalse,
      );
      expect(hasCredibleMedicineText('Model specification 500 mg output'),
          isFalse);
      expect(
        classifyMedicineOcrText(
            'Annual report for the department. Revenue increased this year.'),
        MedicineOcrResult.unrelated,
      );
    });

    test('accepts text with a strength and medicine form', () {
      expect(
        hasCredibleMedicineText('Metformin 500 mg tablet'),
        isTrue,
      );
    });

    test('accepts explicit prescription details', () {
      expect(
        hasCredibleMedicineText('Rx: Metformin 500 mg'),
        isTrue,
      );
    });

    test('keeps name and strength without surrounding cues reviewable', () {
      expect(
        classifyMedicineOcrText('Metformin 500 mg'),
        MedicineOcrResult.partial,
      );
      expect(
        classifyMedicineOcrText('Rx: Metformin 500 mg tablet'),
        MedicineOcrResult.extracted,
      );
    });
  });
}
