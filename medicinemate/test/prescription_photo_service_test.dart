import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/services/photo_service.dart';
import 'package:medicinemate/services/prescription_storage_service.dart';

void main() {
  test('prescription full image size guard includes 700000 characters', () {
    expect(PhotoService.isPrescriptionImageWithinLimit('a' * 700000), isTrue);
    expect(PhotoService.isPrescriptionImageWithinLimit('a' * 700001), isFalse);
  });

  test('prescription thumbnail size guard includes 30000 characters', () {
    expect(
      PhotoService.isPrescriptionThumbnailWithinLimit('a' * 30000),
      isTrue,
    );
    expect(
      PhotoService.isPrescriptionThumbnailWithinLimit('a' * 30001),
      isFalse,
    );
  });

  test(
    'prescription Storage rejects unsupported types and oversized files',
    () {
      expect(
        () => PrescriptionStorageService.validateUpload(
          fileName: 'prescription.png',
          data: Uint8List.fromList([1]),
          contentType: 'image/png',
        ),
        returnsNormally,
      );
      expect(
        () => PrescriptionStorageService.validateUpload(
          fileName: 'prescription.gif',
          data: Uint8List.fromList([1]),
          contentType: 'image/gif',
        ),
        throwsArgumentError,
      );
      expect(
        () => PrescriptionStorageService.validateUpload(
          fileName: 'prescription.jpg',
          data: Uint8List(10 * 1024 * 1024),
          contentType: 'image/jpeg',
        ),
        throwsArgumentError,
      );
    },
  );

  test('prescription Storage paths are UID-scoped', () {
    expect(
      () => PrescriptionStorageService.validateStoragePath(
        'users/user-a/prescriptions/prescription.jpg',
        userId: 'user-a',
      ),
      returnsNormally,
    );
    expect(
      () => PrescriptionStorageService.validateStoragePath(
        'users/user-b/prescriptions/prescription.jpg',
        userId: 'user-a',
      ),
      throwsArgumentError,
    );
  });
}
