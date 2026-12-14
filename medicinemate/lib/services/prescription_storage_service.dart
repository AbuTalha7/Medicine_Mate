import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

abstract class PrescriptionStorage {
  Future<String> upload({
    required String fileName,
    required Uint8List data,
    required String contentType,
    void Function(double)? onProgress,
  });

  Future<Uint8List> downloadPath(String storagePath);
  Future<void> deletePath(String storagePath);
  Future<void> deleteAllForCurrentUser();
}

class PrescriptionStorageService implements PrescriptionStorage {
  static const _maxFileSize = 10 * 1024 * 1024;

  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  PrescriptionStorageService({FirebaseStorage? storage, FirebaseAuth? auth})
    : _storage = storage ?? FirebaseStorage.instance,
      _auth = auth ?? FirebaseAuth.instance;

  @override
  Future<String> upload({
    required String fileName,
    required Uint8List data,
    required String contentType,
    void Function(double)? onProgress,
  }) async {
    validateUpload(fileName: fileName, data: data, contentType: contentType);

    final userId = _requireUserId();
    final reference = _storage.ref().child(
      'users/$userId/prescriptions/$fileName',
    );
    final task = reference.putData(
      data,
      SettableMetadata(contentType: contentType),
    );
    if (onProgress != null) {
      task.snapshotEvents.listen((snapshot) {
        final total = snapshot.totalBytes;
        if (total > 0) onProgress(snapshot.bytesTransferred / total);
      });
    }
    await task;
    return reference.fullPath;
  }

  Future<Uint8List> download(String fileName) async {
    _validateFileNameStatic(fileName);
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

  @override
  Future<Uint8List> downloadPath(String storagePath) async {
    final reference = _referenceForPath(storagePath);
    final data = await reference.getData(_maxFileSize);
    if (data == null) {
      throw StateError('The prescription file has no downloadable data.');
    }
    return data;
  }

  Future<void> delete(String fileName) async {
    _validateFileNameStatic(fileName);
    final userId = _requireUserId();
    await _storage
        .ref()
        .child('users/$userId/prescriptions/$fileName')
        .delete();
  }

  @override
  Future<void> deletePath(String storagePath) async {
    await _referenceForPath(storagePath).delete();
  }

  @override
  Future<void> deleteAllForCurrentUser() async {
    final userId = _requireUserId();
    await _deleteRecursively(_storage.ref().child('users/$userId'));
  }

  Future<void> _deleteRecursively(Reference reference) async {
    final contents = await reference.listAll();
    await Future.wait([
      for (final item in contents.items) item.delete(),
      for (final prefix in contents.prefixes) _deleteRecursively(prefix),
    ]);
  }

  String _requireUserId() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw StateError('Sign in before managing prescription files.');
    }
    return userId;
  }

  Reference _referenceForPath(String storagePath) {
    final userId = _requireUserId();
    validateStoragePath(storagePath, userId: userId);
    return _storage.ref().child(storagePath);
  }

  static void validateUpload({
    required String fileName,
    required Uint8List data,
    required String contentType,
  }) {
    _validateFileNameStatic(fileName);
    if (data.isEmpty || data.lengthInBytes >= _maxFileSize) {
      throw ArgumentError.value(
        data,
        'data',
        'The file must be non-empty and smaller than 10 MB.',
      );
    }
    if (!const {'image/jpeg', 'image/png'}.contains(contentType)) {
      throw ArgumentError.value(
        contentType,
        'contentType',
        'Only JPEG and PNG prescription files are supported.',
      );
    }
  }

  static void validateStoragePath(
    String storagePath, {
    required String userId,
  }) {
    final expectedPrefix = 'users/$userId/prescriptions/';
    if (!storagePath.startsWith(expectedPrefix)) {
      throw ArgumentError.value(
        storagePath,
        'storagePath',
        'The prescription file belongs to another account.',
      );
    }
    final fileName = storagePath.substring(expectedPrefix.length);
    _validateFileNameStatic(fileName);
  }

  static void _validateFileNameStatic(String fileName) {
    if (fileName.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(fileName)) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Use a file name containing only letters, numbers, dots, underscores, or hyphens.',
      );
    }
  }
}
