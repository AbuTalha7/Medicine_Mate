import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/prescription_ocr_result.dart';
import 'package:medicinemate/utils/prescription_ocr_parser.dart';

void main() {
  test('extracts medicine fields without inventing missing values', () {
    final result = parsePrescriptionOcrText(
      'Panadol 500 mg twice daily for 5 days after food',
    );

    expect(result.confidence, OcrConfidence.high);
    expect(result.candidates, hasLength(1));
    final candidate = result.candidates.single;
    expect(candidate.medicineName, 'Panadol');
    expect(candidate.strength, '500 mg');
    expect(candidate.frequency, 'twice daily');
    expect(candidate.duration, '5 days');
    expect(candidate.instructions, 'after food');
    expect(candidate.uncertainFields, isEmpty);
  });

  test('marks missing dosage and schedule fields as uncertain', () {
    final result = parsePrescriptionOcrText('Amoxicillin twice daily');

    expect(result.confidence, OcrConfidence.medium);
    final candidate = result.candidates.single;
    expect(candidate.medicineName, 'Amoxicillin');
    expect(candidate.strength, isNull);
    expect(candidate.frequency, 'twice daily');
    expect(candidate.uncertainFields, contains('strength'));
    expect(candidate.uncertainFields, contains('duration'));
    expect(candidate.uncertainFields, contains('instructions'));
  });

  test('malformed and unrelated text produce a safe low-confidence result', () {
    expect(parsePrescriptionOcrText('').confidence, OcrConfidence.low);
    expect(parsePrescriptionOcrText('not a prescription').candidates, isEmpty);
    expect(
      parsePrescriptionOcrText('??? 999!! @@').confidence,
      OcrConfidence.low,
    );
  });

  test('does not infer a medicine name from a strength-only line', () {
    final result = parsePrescriptionOcrText('500 mg');

    expect(result.candidates.single.medicineName, isNull);
    expect(result.candidates.single.uncertainFields, contains('medicine name'));
  });
}
