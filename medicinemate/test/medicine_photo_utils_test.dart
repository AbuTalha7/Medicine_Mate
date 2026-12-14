import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/medicine_photo_utils.dart';

void main() {
  test('photo size guard accepts short and rejects oversized values', () {
    expect(isPhotoBase64WithinLimit('aGVsbG8='), isTrue);
    expect(isPhotoBase64WithinLimit('a' * 300001), isFalse);
  });

  test('photo decoder returns null for invalid base64 without throwing', () {
    expect(decodePhotoBase64('%%%'), isNull);
  });

  test('photo decoder returns decoded bytes for valid base64', () {
    expect(decodePhotoBase64(base64Encode([1, 2, 3])), [1, 2, 3]);
  });

  test('account changes can clear cached private photo bytes', () {
    final encoded = base64Encode([4, 5, 6]);
    final first = decodePhotoBase64(encoded);

    clearDecodedPhotoCache();

    expect(identical(decodePhotoBase64(encoded), first), isFalse);
  });
}
