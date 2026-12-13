import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/medicine_photo_utils.dart';

class PhotoPickException implements Exception {
  final String message;

  const PhotoPickException(this.message);

  @override
  String toString() => message;
}

class PhotoService {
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
}
