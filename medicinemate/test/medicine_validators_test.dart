import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/medicine_validators.dart';

void main() {
  group('validateMedicineName', () {
    test('accepts valid names', () {
      expect(validateMedicineName('abc'), isNull);
    });

    test('rejects empty and one-character names', () {
      expect(validateMedicineName(''), isNotNull);
      expect(validateMedicineName('a'), isNotNull);
    });
  });

  group('validateMedicineDosage', () {
    test('accepts a dosage', () {
      expect(validateMedicineDosage('500 mg'), isNull);
    });

    test('rejects an empty dosage', () {
      expect(validateMedicineDosage(''), isNotNull);
    });
  });

  group('validateMedicineStock', () {
    test('accepts boundary values', () {
      expect(validateMedicineStock('0'), isNull);
      expect(validateMedicineStock('10000'), isNull);
    });

    test('rejects empty, negative, and out-of-range values', () {
      expect(validateMedicineStock(''), isNotNull);
      expect(validateMedicineStock('-5'), isNotNull);
      expect(validateMedicineStock('10001'), isNotNull);
      expect(validateMedicineStock('12.5'), isNotNull);
    });
  });

  group('validateMedicineFrequency', () {
    test('requires a frequency', () {
      expect(validateMedicineFrequency(null), isNotNull);
      expect(validateMedicineFrequency('Once daily'), isNull);
    });
  });
}
