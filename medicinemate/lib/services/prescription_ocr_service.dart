import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class PrescriptionOcrException implements Exception {
  final String message;

  const PrescriptionOcrException(this.message);

  @override
  String toString() => message;
}

abstract class PrescriptionOcrService {
  Future<String> recognizeFilePath(String filePath);
  Future<void> close();
}

class MlKitPrescriptionOcrService implements PrescriptionOcrService {
  final TextRecognizer _recognizer;

  MlKitPrescriptionOcrService({TextRecognizer? recognizer})
    : _recognizer = recognizer ?? TextRecognizer();

  @override
  Future<String> recognizeFilePath(String filePath) async {
    if (filePath.isEmpty) {
      throw const PrescriptionOcrException(
        'The selected prescription image is unavailable.',
      );
    }
    try {
      final recognized = await _recognizer.processImage(
        InputImage.fromFilePath(filePath),
      );
      return recognized.text.trim();
    } on PlatformException catch (_) {
      throw const PrescriptionOcrException(
        'Text recognition failed. Try a clearer, well-lit image.',
      );
    } catch (_) {
      throw const PrescriptionOcrException(
        'Text recognition is unavailable. Try again or enter details manually.',
      );
    }
  }

  @override
  Future<void> close() => _recognizer.close();
}
