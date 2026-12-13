import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/profile_validators.dart';

void main() {
  test('profile name requires at least two non-whitespace characters', () {
    expect(validateProfileName(null), isNotNull);
    expect(validateProfileName('  '), isNotNull);
    expect(validateProfileName('A'), isNotNull);
    expect(validateProfileName('Ab'), isNull);
    expect(validateProfileName('  Abu  '), isNull);
  });

  test('profile phone requires 10 to 13 digits', () {
    expect(validateProfilePhone('123456789'), isNotNull);
    expect(validateProfilePhone('1234567890'), isNull);
    expect(validateProfilePhone('1234567890123'), isNull);
    expect(validateProfilePhone('12345678901234'), isNotNull);
    expect(validateProfilePhone('123-456-7890'), isNotNull);
  });
}
