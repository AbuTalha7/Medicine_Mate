import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/emergency_number.dart';

void main() {
  test('validates emergency numbers with digits and optional leading plus', () {
    expect(validateEmergencyNumber('1122'), isNull);
    expect(validateEmergencyNumber('+44123456789'), isNull);
    expect(validateEmergencyNumber('12'), isNotNull);
    expect(validateEmergencyNumber('1234567890123456'), isNotNull);
    expect(validateEmergencyNumber('12 34'), isNotNull);
    expect(validateEmergencyNumber('1+23'), isNotNull);
    expect(validateEmergencyNumber(''), isNotNull);
  });

  test('optional emergency contact accepts an empty value', () {
    expect(validateOptionalEmergencyContact(''), isNull);
    expect(validateOptionalEmergencyContact('+44123456789'), isNull);
    expect(validateOptionalEmergencyContact('abc'), isNotNull);
  });
}
