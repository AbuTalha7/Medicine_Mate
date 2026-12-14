import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/prescription.dart';
import '../repositories/medicine_repository.dart';
import '../services/photo_service.dart';
import '../services/prescription_storage_service.dart';
import '../utils/friendly_errors.dart';
import '../utils/medicine_photo_utils.dart';

class PrescriptionProvider extends ChangeNotifier {
  final MedicineRepository repository;
  PrescriptionStorage? _storage;
  List<Prescription> _prescriptions = [];
  final Map<String, String?> _imageCache = {};
  bool isLoading = true;
  String? error;
  String? _loadedUserId;
  int _loadGeneration = 0;
  int _uploadSequence = 0;
  double? uploadProgress;
  String? lastStorageWarning;

  PrescriptionProvider(this.repository, {this._storage}) {
    unawaited(load());
  }

  PrescriptionStorage get storage => _storage ??= PrescriptionStorageService();

  List<Prescription> get prescriptions => List.unmodifiable(_prescriptions);

  List<Prescription> search(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return prescriptions;
    return List.unmodifiable(
      _prescriptions.where(
        (prescription) =>
            prescription.title.toLowerCase().contains(normalized) ||
            prescription.doctorName.toLowerCase().contains(normalized) ||
            prescription.notes.toLowerCase().contains(normalized),
      ),
    );
  }

  String get friendlyError =>
      loadingErrorMessage(error, itemName: 'prescriptions');

  Uint8List? thumbnailBytes(Prescription prescription) =>
      decodePhotoBase64(prescription.thumbBase64);

  Future<void> load() async {
    final generation = ++_loadGeneration;
    isLoading = true;
    notifyListeners();
    try {
      final records = (await repository.getPrescriptions()).toList();
      if (generation != _loadGeneration) return;
      records.sort((first, second) {
        final dateOrder = second.date.compareTo(first.date);
        return dateOrder != 0
            ? dateOrder
            : second.createdAt.compareTo(first.createdAt);
      });
      _prescriptions = records;
      error = null;
    } catch (exception) {
      if (generation != _loadGeneration) return;
      error = exception.toString();
      debugPrint('Loading prescriptions failed: ${exception.runtimeType}');
    } finally {
      if (generation == _loadGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  void reloadForUser(String? userId) {
    if (_loadedUserId == userId) return;
    _loadedUserId = userId;
    _loadGeneration++;
    _prescriptions = [];
    _imageCache.clear();
    error = null;
    isLoading = true;
    notifyListeners();
    if (userId == null) {
      isLoading = false;
      notifyListeners();
    } else {
      scheduleMicrotask(() => unawaited(load()));
    }
  }

  Future<void> add(
    Prescription prescription, {
    required String? fullImageBase64,
    Uint8List? uploadBytes,
    String? contentType,
  }) async {
    _validatePhoto(prescription, fullImageBase64);
    final storedPrescription = prescription.id.isEmpty
        ? prescription.copyWith(
            id: 'prescription-${DateTime.now().microsecondsSinceEpoch}',
          )
        : prescription;
    final upload = await _uploadForSave(
      storedPrescription,
      uploadBytes: uploadBytes,
      contentType: contentType,
    );
    final metadata = upload == null
        ? storedPrescription
        : storedPrescription.copyWith(
            storagePath: upload.path,
            storageContentType: upload.contentType,
          );
    try {
      await repository.addPrescription(
        metadata,
        upload == null ? fullImageBase64 : null,
      );
    } catch (_) {
      if (upload != null) {
        await _cleanupUploadedPath(upload.path);
      }
      rethrow;
    }
    _imageCache.remove(storedPrescription.id);
    await load();
  }

  Future<void> update(
    Prescription prescription, {
    String? fullImageBase64,
    Uint8List? uploadBytes,
    String? contentType,
  }) async {
    _validatePhoto(prescription, fullImageBase64);
    final upload = await _uploadForSave(
      prescription,
      uploadBytes: uploadBytes,
      contentType: contentType,
    );
    final metadata = upload == null
        ? prescription
        : prescription.copyWith(
            storagePath: upload.path,
            storageContentType: upload.contentType,
          );
    try {
      await repository.updatePrescription(
        metadata,
        fullImageBase64: upload == null ? fullImageBase64 : null,
      );
    } catch (_) {
      if (upload != null) {
        await _cleanupUploadedPath(upload.path);
      }
      rethrow;
    }
    if (upload != null && prescription.storagePath != null) {
      await _cleanupReplacedPath(prescription.storagePath!);
    }
    if (fullImageBase64 != null) {
      _imageCache[prescription.id] = fullImageBase64;
    }
    await load();
  }

  Future<void> delete(String prescriptionId) async {
    final prescription = _findPrescription(prescriptionId);
    await repository.deletePrescription(prescriptionId);
    if (prescription?.storagePath != null) {
      await _cleanupDeletedPath(prescription!.storagePath!);
    }
    _imageCache.remove(prescriptionId);
    await load();
  }

  Future<String?> loadImage(String prescriptionId) async {
    if (_imageCache.containsKey(prescriptionId)) {
      return _imageCache[prescriptionId];
    }
    final prescription = _findPrescription(prescriptionId);
    String? image;
    if (prescription?.storagePath != null) {
      try {
        final bytes = await storage.downloadPath(prescription!.storagePath!);
        image = base64Encode(bytes);
      } catch (_) {
        image = await repository.getPrescriptionImage(prescriptionId);
      }
    } else {
      image = await repository.getPrescriptionImage(prescriptionId);
    }
    _imageCache[prescriptionId] = image;
    return image;
  }

  Future<void> migrateLegacyImage(Prescription prescription) async {
    if (prescription.storagePath != null) return;
    final legacy = await repository.getPrescriptionImage(prescription.id);
    if (legacy == null) return;
    final bytes = base64Decode(legacy);
    final contentType = _contentTypeForBytes(bytes);
    final upload = await _upload(
      prescription,
      bytes: bytes,
      contentType: contentType,
    );
    final migrated = prescription.copyWith(
      storagePath: upload.path,
      storageContentType: upload.contentType,
    );
    try {
      await repository.updatePrescription(migrated);
    } catch (_) {
      await _cleanupUploadedPath(upload.path);
      rethrow;
    }
    try {
      await repository.deleteLegacyPrescriptionImage(prescription.id);
    } catch (_) {
      lastStorageWarning =
          'Prescription migrated, but legacy image cleanup is pending.';
      notifyListeners();
    }
    _imageCache[prescription.id] = legacy;
    await load();
  }

  Future<_PrescriptionUpload?> _uploadForSave(
    Prescription prescription, {
    Uint8List? uploadBytes,
    String? contentType,
  }) async {
    if (uploadBytes == null) return null;
    if (contentType == null) {
      throw ArgumentError.value(
        contentType,
        'contentType',
        'A content type is required for upload.',
      );
    }
    return _upload(prescription, bytes: uploadBytes, contentType: contentType);
  }

  Future<_PrescriptionUpload> _upload(
    Prescription prescription, {
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploadProgress = 0;
    lastStorageWarning = null;
    notifyListeners();
    try {
      final extension = contentType == 'image/png' ? 'png' : 'jpg';
      final uniqueSuffix =
          '${DateTime.now().microsecondsSinceEpoch}-${_uploadSequence++}';
      final path = await storage.upload(
        fileName: '${prescription.id}-$uniqueSuffix.$extension',
        data: bytes,
        contentType: contentType,
        onProgress: (progress) {
          uploadProgress = progress;
          notifyListeners();
        },
      );
      return _PrescriptionUpload(path, contentType);
    } finally {
      uploadProgress = null;
      notifyListeners();
    }
  }

  Future<void> _cleanupUploadedPath(String path) async {
    try {
      await storage.deletePath(path);
    } catch (_) {
      lastStorageWarning = 'The prescription could not be saved and temporary file cleanup is pending.';
      notifyListeners();
    }
  }

  Future<void> _cleanupReplacedPath(String path) async {
    try {
      await storage.deletePath(path);
    } catch (_) {
      lastStorageWarning =
          'Prescription updated, but the previous file cleanup is pending.';
      notifyListeners();
    }
  }

  Future<void> _cleanupDeletedPath(String path) async {
    try {
      await storage.deletePath(path);
    } catch (_) {
      lastStorageWarning =
          'Prescription removed, but its file cleanup is pending.';
      notifyListeners();
    }
  }

  String _contentTypeForBytes(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    return 'image/jpeg';
  }

  Prescription? _findPrescription(String id) {
    for (final prescription in _prescriptions) {
      if (prescription.id == id) return prescription;
    }
    return null;
  }

  void evictImage(String prescriptionId) {
    _imageCache.remove(prescriptionId);
  }

  void _validatePhoto(Prescription prescription, String? fullImageBase64) {
    final thumbnail = prescription.thumbBase64;
    if (thumbnail != null &&
        !PhotoService.isPrescriptionThumbnailWithinLimit(thumbnail)) {
      throw const PhotoPickException(
        'Could not make a small preview. Try a smaller photo.',
      );
    }

    if (fullImageBase64 != null &&
        !PhotoService.isPrescriptionImageWithinLimit(fullImageBase64)) {
      throw const PhotoPickException(
        'Image is too large. Try a smaller photo.',
      );
    }
  }
}

class _PrescriptionUpload {
  final String path;
  final String contentType;

  const _PrescriptionUpload(this.path, this.contentType);
}
