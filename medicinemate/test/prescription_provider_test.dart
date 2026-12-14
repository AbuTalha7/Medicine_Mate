import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/prescription.dart';
import 'package:medicinemate/providers/prescription_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/services/prescription_storage_service.dart';

void main() {
  late InMemoryRepository repository;
  late PrescriptionProvider provider;

  setUp(() async {
    repository = InMemoryRepository();
    await repository.clearAllUserData();
    provider = PrescriptionProvider(
      repository,
      storage: _FakePrescriptionStorage(),
    );
    await provider.load();
  });

  tearDown(() {
    provider.dispose();
  });

  test('adds, updates and deletes prescription and its full image', () async {
    final prescription = _prescription(
      id: 'prescription-a',
      title: 'Initial visit',
      date: DateTime(2026, 12, 1),
    );
    await provider.add(prescription, fullImageBase64: 'full-image');

    expect(provider.prescriptions, [prescription]);
    expect(await provider.loadImage(prescription.id), 'full-image');

    final updated = prescription.copyWith(title: 'Follow-up');
    await provider.update(updated);
    expect(provider.prescriptions.single.title, 'Follow-up');
    expect(await provider.loadImage(prescription.id), 'full-image');

    await provider.delete(prescription.id);
    expect(provider.prescriptions, isEmpty);
    expect(await repository.getPrescriptionImage(prescription.id), isNull);
  });

  test('sorts prescriptions newest first', () async {
    await provider.add(
      _prescription(id: 'old', title: 'Old', date: DateTime(2026, 1, 1)),
      fullImageBase64: null,
    );
    await provider.add(
      _prescription(id: 'new', title: 'New', date: DateTime(2026, 12, 1)),
      fullImageBase64: null,
    );
    await provider.add(
      _prescription(id: 'middle', title: 'Middle', date: DateTime(2026, 6, 1)),
      fullImageBase64: null,
    );

    expect(provider.prescriptions.map((item) => item.id), [
      'new',
      'middle',
      'old',
    ]);
  });

  test('searches title, doctor and notes', () async {
    await provider.add(
      _prescription(
        id: 'search',
        title: 'Annual check',
        doctorName: 'Dr. Sara',
        notes: 'Take after meals',
        date: DateTime(2026, 12, 1),
      ),
      fullImageBase64: null,
    );

    expect(provider.search('annual').map((item) => item.id), ['search']);
    expect(provider.search('sara').map((item) => item.id), ['search']);
    expect(provider.search('after meals').map((item) => item.id), ['search']);
    expect(provider.search('not found'), isEmpty);
  });

  test('image loads are cached in memory until evicted', () async {
    final prescription = _prescription(
      id: 'cached',
      title: 'Cached photo',
      date: DateTime(2026, 12, 1),
    );
    await provider.add(prescription, fullImageBase64: 'first-image');
    expect(await provider.loadImage('cached'), 'first-image');

    await repository.updatePrescription(
      prescription,
      fullImageBase64: 'second-image',
    );
    expect(await provider.loadImage('cached'), 'first-image');
    provider.evictImage('cached');
    expect(await provider.loadImage('cached'), 'second-image');
  });

  test('uploads a full image and stores only Storage metadata', () async {
    final storage = _FakePrescriptionStorage();
    provider.dispose();
    provider = PrescriptionProvider(repository, storage: storage);
    await provider.load();
    final bytes = Uint8List.fromList([0xff, 0xd8, 0xff]);

    await provider.add(
      _prescription(id: 'stored', title: 'Stored', date: DateTime(2026, 12, 1)),
      fullImageBase64: base64Encode(bytes),
      uploadBytes: bytes,
      contentType: 'image/jpeg',
    );

    final stored = provider.prescriptions.single;
    expect(
      stored.storagePath,
      startsWith('users/user-a/prescriptions/stored-'),
    );
    expect(stored.storagePath, endsWith('.jpg'));
    expect(stored.storageContentType, 'image/jpeg');
    expect(await repository.getPrescriptionImage(stored.id), isNull);
    expect(await provider.loadImage(stored.id), base64Encode(bytes));
    expect(storage.uploaded, hasLength(1));
  });

  test('replacing an image deletes the previous Storage object', () async {
    final storage = _FakePrescriptionStorage();
    provider.dispose();
    provider = PrescriptionProvider(repository, storage: storage);
    await provider.load();
    final first = _prescription(
      id: 'replace',
      title: 'Replace',
      date: DateTime(2026, 12, 1),
    );
    await provider.add(
      first,
      fullImageBase64: base64Encode([1, 2]),
      uploadBytes: Uint8List.fromList([1, 2]),
      contentType: 'image/jpeg',
    );
    final oldPath = provider.prescriptions.single.storagePath!;

    await provider.update(
      provider.prescriptions.single.copyWith(title: 'Replaced'),
      fullImageBase64: base64Encode([3, 4]),
      uploadBytes: Uint8List.fromList([3, 4]),
      contentType: 'image/jpeg',
    );

    expect(storage.deletedPaths, contains(oldPath));
    expect(provider.prescriptions.single.storagePath, isNot(oldPath));
  });

  test('repository failure cleans the newly uploaded object', () async {
    final storage = _FakePrescriptionStorage();
    final failingRepository = _FailingPrescriptionRepository();
    provider.dispose();
    provider = PrescriptionProvider(failingRepository, storage: storage);
    await provider.load();

    await expectLater(
      provider.add(
        _prescription(
          id: 'failed',
          title: 'Failed',
          date: DateTime(2026, 12, 1),
        ),
        fullImageBase64: base64Encode([1]),
        uploadBytes: Uint8List.fromList([1]),
        contentType: 'image/jpeg',
      ),
      throwsStateError,
    );

    expect(storage.deletedPaths, hasLength(1));
    expect(
      storage.deletedPaths.single,
      startsWith('users/user-a/prescriptions/failed-'),
    );
  });

  test(
    'migrates legacy Base64 safely and removes only legacy image data',
    () async {
      final storage = _FakePrescriptionStorage();
      final legacy = _prescription(
        id: 'legacy',
        title: 'Legacy',
        date: DateTime(2026, 12, 1),
      );
      await repository.addPrescription(
        legacy,
        base64Encode([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      );
      provider.dispose();
      provider = PrescriptionProvider(repository, storage: storage);
      await provider.load();

      await provider.migrateLegacyImage(provider.prescriptions.single);

      final migrated = provider.prescriptions.single;
      expect(
        migrated.storagePath,
        startsWith('users/user-a/prescriptions/legacy-'),
      );
      expect(migrated.storagePath, endsWith('.png'));
      expect(await repository.getPrescriptionImage(migrated.id), isNull);
      expect(storage.uploaded.single.contentType, 'image/png');
    },
  );
}

class _FakePrescriptionStorage implements PrescriptionStorage {
  final List<_UploadRecord> uploaded = [];
  final List<String> deletedPaths = [];
  final Map<String, Uint8List> files = {};

  @override
  Future<String> upload({
    required String fileName,
    required Uint8List data,
    required String contentType,
    void Function(double)? onProgress,
  }) async {
    uploaded.add(_UploadRecord(fileName, contentType));
    onProgress?.call(0.5);
    onProgress?.call(1);
    final path = 'users/user-a/prescriptions/$fileName';
    files[path] = data;
    return path;
  }

  @override
  Future<Uint8List> downloadPath(String storagePath) async =>
      files[storagePath] ??
      (throw StateError('The fake Storage object does not exist.'));

  @override
  Future<void> deletePath(String storagePath) async {
    deletedPaths.add(storagePath);
    files.remove(storagePath);
  }

  @override
  Future<void> deleteAllForCurrentUser() async {
    files.clear();
  }
}

class _UploadRecord {
  final String fileName;
  final String contentType;

  const _UploadRecord(this.fileName, this.contentType);
}

class _FailingPrescriptionRepository extends InMemoryRepository {
  @override
  Future<void> addPrescription(
    Prescription prescription,
    String? fullImageBase64,
  ) async {
    throw StateError('Repository write failed.');
  }
}

Prescription _prescription({
  required String id,
  required String title,
  required DateTime date,
  String doctorName = 'Dr. Ali',
  String notes = '',
}) => Prescription(
  id: id,
  title: title,
  doctorName: doctorName,
  date: date,
  notes: notes,
  createdAt: date,
);
