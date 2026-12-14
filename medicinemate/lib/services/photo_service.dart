import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/medicine_photo_utils.dart';

class PhotoPickException implements Exception {
  final String message;

  const PhotoPickException(this.message);

  @override
  String toString() => message;
}

class PrescriptionPhoto {
  final String fullImageBase64;
  final String thumbBase64;
  final Uint8List bytes;
  final String contentType;
  final String filePath;

  const PrescriptionPhoto({
    required this.fullImageBase64,
    required this.thumbBase64,
    required this.bytes,
    required this.contentType,
    required this.filePath,
  });
}

class PhotoService {
  static const prescriptionImageMaxLength = 700000;
  static const prescriptionThumbnailMaxLength = 30000;

  final ImagePicker _picker;

  PhotoService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  Future<String?> pickPhoto(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 600,
        maxHeight: 600,
        imageQuality: 70,
      );
      if (file == null) return null;

      final encoded = base64Encode(await file.readAsBytes());
      if (!isPhotoBase64WithinLimit(encoded)) {
        throw const PhotoPickException(
          'Photo is too large, please choose a smaller one',
        );
      }
      return encoded;
    } on PhotoPickException {
      rethrow;
    } on PlatformException catch (error) {
      if (error.code.contains('denied')) {
        throw const PhotoPickException(
          'Photo or camera permission was denied. Check your device settings.',
        );
      }
      if (error.code.contains('unavailable') ||
          error.code == 'not_implemented') {
        throw const PhotoPickException(
          'This photo source is not supported on this device.',
        );
      }
      throw const PhotoPickException(
        'Could not select the photo. Please try again.',
      );
    } on UnsupportedError {
      throw const PhotoPickException(
        'This photo source is not supported on this device.',
      );
    } catch (_) {
      throw const PhotoPickException(
        'Could not select the photo. Please try again.',
      );
    }
  }

  Future<PrescriptionPhoto?> pickPrescriptionPhoto(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1000,
        maxHeight: 1000,
        imageQuality: 70,
      );
      if (file == null) return null;

      final extension = file.name.split('.').last.toLowerCase();
      if (!const {'jpg', 'jpeg', 'png'}.contains(extension)) {
        throw const PhotoPickException(
          'Only JPEG or PNG prescription photos are supported.',
        );
      }

      final bytes = await file.readAsBytes();
      final fullImageBase64 = base64Encode(bytes);
      if (!isPrescriptionImageWithinLimit(fullImageBase64)) {
        throw const PhotoPickException(
          'Image is too large. Try a smaller photo.',
        );
      }
      final thumbBase64 = await createPrescriptionThumbnail(fullImageBase64);
      return PrescriptionPhoto(
        fullImageBase64: fullImageBase64,
        thumbBase64: thumbBase64,
        bytes: bytes,
        contentType: extension == 'png' ? 'image/png' : 'image/jpeg',
        filePath: file.path,
      );
    } on PhotoPickException {
      rethrow;
    } on PlatformException catch (error) {
      if (error.code.contains('denied')) {
        throw const PhotoPickException(
          'Photo or camera permission was denied. Check your device settings.',
        );
      }
      throw const PhotoPickException(
        'Could not select the prescription photo. Please try again.',
      );
    } on UnsupportedError {
      throw const PhotoPickException(
        'This photo source is not supported on this device.',
      );
    } catch (_) {
      debugPrint('Preparing prescription photo failed.');
      throw const PhotoPickException(
        'Could not prepare this prescription photo. Please try again.',
      );
    }
  }

  static bool isPrescriptionImageWithinLimit(String encoded) =>
      encoded.length <= prescriptionImageMaxLength;

  static bool isPrescriptionThumbnailWithinLimit(String encoded) =>
      encoded.length <= prescriptionThumbnailMaxLength;

  static Future<String> createPrescriptionThumbnail(
    String fullImageBase64,
  ) async {
    final bytes = base64Decode(fullImageBase64);
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final originalFrame = await codec.getNextFrame();
      originalFrame.image.dispose();
      for (final width in const [200, 160, 120, 96, 72]) {
        final thumbnailCodec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: width,
        );
        try {
          final thumbnailFrame = await thumbnailCodec.getNextFrame();
          try {
            final byteData = await thumbnailFrame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (byteData == null) continue;
            final encoded = base64Encode(
              byteData.buffer.asUint8List(
                byteData.offsetInBytes,
                byteData.lengthInBytes,
              ),
            );
            if (isPrescriptionThumbnailWithinLimit(encoded)) return encoded;
          } finally {
            thumbnailFrame.image.dispose();
          }
        } finally {
          thumbnailCodec.dispose();
        }
      }
      throw const PhotoPickException(
        'Could not make a small preview. Try a smaller photo.',
      );
    } finally {
      codec.dispose();
    }
  }
}
