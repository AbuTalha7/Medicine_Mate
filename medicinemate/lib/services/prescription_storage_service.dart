import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

class PrescriptionStorageService {
  static const _maxFileSize = 10 * 1024 * 1024;

  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  PrescriptionStorageService({FirebaseStorage? storage, FirebaseAuth? auth})
    : _storage = storage ?? FirebaseStorage.instance,
      _auth = auth ?? FirebaseAuth.instance;

  Future<String> upload({
    required String fileName,
    required Uint8List data,
    required String contentType,
  }) async {
    _validateFileName(fileName);
    if (data.isEmpty || data.lengthInBytes >= _maxFileSize) {
      throw ArgumentError.value(
        data,
        'data',
        'The file must be non-empty and smaller than 10 MB.',
      );
    }

    final userId = _requireUserId();
    final reference = _storage.ref().child(
      'users/$userId/prescriptions/$fileName',
    );
    await reference.putData(data, SettableMetadata(contentType: contentType));
    return reference.fullPath;
  }

  Future<Uint8List> download(String fileName) async {
    _validateFileName(fileName);
    final userId = _requireUserId();
    final data = await _storage
        .ref()
        .child('users/$userId/prescriptions/$fileName')
        .getData(_maxFileSize);
    if (data == null) {
      throw StateError('The prescription file has no downloadable data.');
    }
    return data;
  }

  Future<void> delete(String fileName) async {
    _validateFileName(fileName);
    final userId = _requireUserId();
    await _storage
        .ref()
        .child('users/$userId/prescriptions/$fileName')
        .delete();
  }

  String _requireUserId() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw StateError('Sign in before managing prescription files.');
    }
    return userId;
  }

  void _validateFileName(String fileName) {
    if (fileName.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(fileName)) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Use a file name containing only letters, numbers, dots, underscores, or hyphens.',
      );
    }
  }
}
