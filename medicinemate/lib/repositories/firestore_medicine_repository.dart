import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/map_helpers.dart';
import '../models/medicine.dart';
import '../models/prescription.dart';
import '../models/refill_record.dart';
import 'medicine_repository.dart';

class _DoseLogPageRecord {
  final String id;
  final DoseLog? log;
  final bool isTimestamp;
  final String? stringTime;
  final DateTime? timestampTime;
  final DateTime sortTime;

  const _DoseLogPageRecord({
    required this.id,
    required this.log,
    required this.isTimestamp,
    required this.stringTime,
    required this.timestampTime,
    required this.sortTime,
  });

  factory _DoseLogPageRecord.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document, {
    required bool isTimestamp,
  }) {
    final data = document.data();
    final rawTime = data['scheduledTime'];
    final parsedTime = mapDate(rawTime);
    DoseLog? log;
    try {
      log = DoseLog.fromMap(data, id: document.id);
    } catch (_) {
      debugPrint('Skipping a malformed dose log document.');
    }
    return _DoseLogPageRecord(
      id: document.id,
      log: log,
      isTimestamp: isTimestamp,
      stringTime: rawTime is String ? rawTime : null,
      timestampTime: rawTime is Timestamp ? rawTime.toDate() : null,
      sortTime: parsedTime ?? DateTime.utc(1),
    );
  }
}

int _compareDoseLogPageRecords(
  _DoseLogPageRecord first,
  _DoseLogPageRecord second,
) {
  final dateOrder = second.sortTime.compareTo(first.sortTime);
  return dateOrder != 0 ? dateOrder : second.id.compareTo(first.id);
}

class FirestoreMedicineRepository implements MedicineRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FirestoreMedicineRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  @override
  Future<List<Medicine>> getMedicines() => _read('medicines', Medicine.fromMap);

  @override
  Future<void> addMedicine(Medicine medicine) =>
      _addValidatedMedicine(medicine);

  @override
  Future<void> updateMedicine(Medicine medicine) async {
    medicine.validateStockValues();
    if (medicine.id.isEmpty) {
      throw ArgumentError.value(
        medicine.id,
        'medicine.id',
        'A medicine ID is required.',
      );
    }

    final reference = _currentUserCollection('medicines').doc(medicine.id);
    final updatedFields = medicine.toMap()
      ..remove('totalStock')
      ..remove('remainingStock');
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        throw StateError('The medicine no longer exists.');
      }
      Medicine.fromMap(snapshot.data()!, id: snapshot.id).validateStockValues();
      transaction.update(reference, updatedFields);
    });
  }

  Future<void> _addValidatedMedicine(Medicine medicine) {
    medicine.validateStockValues();
    return _add('medicines', medicine.id, medicine.toMap());
  }

  @override
  Future<void> adjustStock(String medicineId, int amount) async {
    if (medicineId.trim().isEmpty) {
      throw ArgumentError.value(
        medicineId,
        'medicineId',
        'A medicine ID is required.',
      );
    }
    if (amount == 0) return;

    final reference = _currentUserCollection('medicines').doc(medicineId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        throw StateError('The medicine no longer exists.');
      }
      final medicine = Medicine.fromMap(snapshot.data()!, id: snapshot.id);
      medicine.validateStockValues();
      final updatedStock = medicine.remainingStock + amount;
      if (updatedStock < 0 || updatedStock > medicine.totalStock) {
        throw StateError('The stock adjustment is outside the valid range.');
      }
      transaction.update(reference, {'remainingStock': updatedStock});
    });
  }

  @override
  Future<void> deleteMedicine(String medicineId) async {
    if (medicineId.isEmpty) {
      throw ArgumentError.value(medicineId, 'medicineId', 'An ID is required.');
    }
    final medicineReference = _currentUserCollection('medicines')
        .doc(medicineId);
    final logs = _currentUserCollection('doseLogs');
    await medicineReference.delete();

    final snapshots = await logs
        .where('medicineId', isEqualTo: medicineId)
        .get();
    final now = DateTime.now();
    for (final document in snapshots.docs) {
      try {
        final log = DoseLog.fromMap(document.data(), id: document.id);
        if ((log.status == DoseStatus.upcoming ||
                log.status == DoseStatus.snoozed) &&
            log.scheduledTime.isAfter(now)) {
          await deleteDoseLogIfStatus(document.id, const {
            DoseStatus.upcoming,
            DoseStatus.snoozed,
          });
        }
      } catch (_) {
        debugPrint('Could not inspect a dose log during medicine deletion.');
      }
    }
  }

  @override
  Future<List<DoseLog>> getDoseLogs() => _read('doseLogs', DoseLog.fromMap);

  @override
  Future<List<DoseLog>> getDoseLogsSince(DateTime from) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return [];

    final collection = _userCollection(userId, 'doseLogs');
    final stringQuery = collection
        .where('scheduledTime', isGreaterThanOrEqualTo: from.toIso8601String())
        .where('scheduledTime', isLessThan: '\uf8ff');
    final timestampQuery = collection
        .where(
          'scheduledTime',
          isGreaterThanOrEqualTo: Timestamp.fromDate(from.toUtc()),
        )
        .where(
          'scheduledTime',
          isLessThanOrEqualTo: Timestamp.fromDate(DateTime.utc(9999, 12, 31)),
        );
    final snapshots = await Future.wait([
      stringQuery.get(),
      timestampQuery.get(),
    ]);
    final uniqueById = <String, DoseLog>{};
    for (final document in snapshots.expand((snapshot) => snapshot.docs)) {
      try {
        final log = DoseLog.fromMap(document.data(), id: document.id);
        if (!log.scheduledTime.toLocal().isBefore(from.toLocal())) {
          uniqueById[log.id] = log;
        }
      } catch (_) {
        debugPrint('Skipping a malformed dose log document.');
      }
    }
    return uniqueById.values.toList()..sort((first, second) {
      final dateOrder = second.scheduledTime.compareTo(first.scheduledTime);
      return dateOrder != 0 ? dateOrder : second.id.compareTo(first.id);
    });
  }

  @override
  Future<DoseLogPage> getDoseLogsPage({
    int pageSize = 50,
    DoseLogPageCursor? cursor,
  }) async {
    if (pageSize <= 0) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be positive.');
    }
    final userId = _auth.currentUser?.uid;
    if (userId == null) return const DoseLogPage(logs: [], nextCursor: null);
    final collection = _userCollection(userId, 'doseLogs');
    final olderThan = cursor?.olderThan;

    QuerySnapshot<Map<String, dynamic>>? stringSnapshot;
    if (cursor?.stringsDone != true) {
      Query<Map<String, dynamic>> query = collection.where(
        'scheduledTime',
        isGreaterThanOrEqualTo: '',
      );
      if (olderThan != null) {
        query = query.where(
          'scheduledTime',
          isLessThan: olderThan.toIso8601String(),
        );
      } else {
        query = query.where('scheduledTime', isLessThan: '\uf8ff');
      }
      query = query
          .orderBy('scheduledTime', descending: true)
          .orderBy(FieldPath.documentId, descending: true)
          .limit(pageSize);
      if (cursor?.stringTime != null && cursor?.stringId != null) {
        query = query.startAfter([cursor!.stringTime!, cursor.stringId!]);
      }
      stringSnapshot = await query.get();
    }

    QuerySnapshot<Map<String, dynamic>>? timestampSnapshot;
    if (cursor?.timestampsDone != true) {
      Query<Map<String, dynamic>> query = collection.where(
        'scheduledTime',
        isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime.utc(1)),
      );
      if (olderThan != null) {
        query = query.where(
          'scheduledTime',
          isLessThan: Timestamp.fromDate(olderThan.toUtc()),
        );
      } else {
        query = query.where(
          'scheduledTime',
          isLessThanOrEqualTo: Timestamp.fromDate(DateTime.utc(9999, 12, 31)),
        );
      }
      query = query
          .orderBy('scheduledTime', descending: true)
          .orderBy(FieldPath.documentId, descending: true)
          .limit(pageSize);
      if (cursor?.timestampTime != null && cursor?.timestampId != null) {
        query = query.startAfter([
          Timestamp.fromDate(cursor!.timestampTime!.toUtc()),
          cursor.timestampId,
        ]);
      }
      timestampSnapshot = await query.get();
    }

    final candidates = <_DoseLogPageRecord>[
      for (final document in stringSnapshot?.docs ?? const [])
        _DoseLogPageRecord.fromDocument(document, isTimestamp: false),
      for (final document in timestampSnapshot?.docs ?? const [])
        _DoseLogPageRecord.fromDocument(document, isTimestamp: true),
    ]..sort(_compareDoseLogPageRecords);
    final selected = candidates.take(pageSize).toList();
    final selectedStrings = selected
        .where((item) => !item.isTimestamp)
        .toList();
    final selectedTimestamps = selected
        .where((item) => item.isTimestamp)
        .toList();
    final lastString = selectedStrings.isEmpty ? null : selectedStrings.last;
    final lastTimestamp = selectedTimestamps.isEmpty
        ? null
        : selectedTimestamps.last;
    final stringsDone =
        cursor?.stringsDone == true ||
        (stringSnapshot?.docs.isEmpty ?? true) ||
        ((stringSnapshot?.docs.length ?? 0) < pageSize &&
            selectedStrings.length == stringSnapshot?.docs.length);
    final timestampsDone =
        cursor?.timestampsDone == true ||
        (timestampSnapshot?.docs.isEmpty ?? true) ||
        ((timestampSnapshot?.docs.length ?? 0) < pageSize &&
            selectedTimestamps.length == timestampSnapshot?.docs.length);
    final hasMore = !stringsDone || !timestampsDone;

    return DoseLogPage(
      logs: List.unmodifiable(
        selected.map((record) => record.log).whereType<DoseLog>(),
      ),
      nextCursor: hasMore
          ? DoseLogPageCursor(
              olderThan: olderThan,
              stringTime: lastString?.stringTime ?? cursor?.stringTime,
              stringId: lastString?.id ?? cursor?.stringId,
              timestampTime:
                  lastTimestamp?.timestampTime ?? cursor?.timestampTime,
              timestampId: lastTimestamp?.id ?? cursor?.timestampId,
              stringsDone: stringsDone,
              timestampsDone: timestampsDone,
            )
          : null,
    );
  }

  @override
  Future<void> logDose(DoseLog doseLog) =>
      _add('doseLogs', doseLog.id, doseLog.toMap());

  @override
  Future<DoseLog> createDoseLogIfMissing(DoseLog doseLog) async {
    if (doseLog.id.isEmpty || doseLog.medicineId.isEmpty) {
      throw ArgumentError('Dose and medicine IDs are required.');
    }
    final reference = _currentUserCollection('doseLogs').doc(doseLog.id);
    final medicineReference = _currentUserCollection('medicines')
        .doc(doseLog.medicineId);
    return _firestore.runTransaction((transaction) async {
      final medicineSnapshot = await transaction.get(medicineReference);
      if (!medicineSnapshot.exists) {
        throw StateError('Cannot create a dose for a deleted medicine.');
      }
      final snapshot = await transaction.get(reference);
      if (snapshot.exists) {
        return DoseLog.fromMap(snapshot.data()!, id: snapshot.id);
      }
      transaction.set(reference, doseLog.toMap());
      return doseLog;
    });
  }

  @override
  Future<void> deleteDoseLog(String doseLogId) =>
      _delete('doseLogs', doseLogId);

  @override
  Future<bool> deleteDoseLogIfStatus(
    String doseLogId,
    Set<DoseStatus> allowedStatuses,
  ) async {
    if (doseLogId.isEmpty) {
      throw ArgumentError.value(doseLogId, 'doseLogId', 'An ID is required.');
    }
    final reference = _currentUserCollection('doseLogs').doc(doseLogId);
    return _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) return false;
      final dose = DoseLog.fromMap(snapshot.data()!, id: snapshot.id);
      if (!allowedStatuses.contains(dose.status)) return false;
      transaction.delete(reference);
      return true;
    });
  }

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    if (doseLog.id.isEmpty || doseLog.medicineId.isEmpty) {
      throw ArgumentError('Dose and medicine IDs are required.');
    }
    final userId = _requireUserId();
    if (expectedUserId != null && userId != expectedUserId) return false;
    final doseReference = _userCollection(userId, 'doseLogs').doc(doseLog.id);
    final medicineReference = _userCollection(
      userId,
      'medicines',
    ).doc(doseLog.medicineId);

    return _firestore.runTransaction((transaction) async {
      if (expectedUserId != null && _auth.currentUser?.uid != expectedUserId) {
        return false;
      }
      final doseSnapshot = await transaction.get(doseReference);
      final medicineSnapshot = await transaction.get(medicineReference);
      if (!doseSnapshot.exists || !medicineSnapshot.exists) return false;

      final currentDose = DoseLog.fromMap(
        doseSnapshot.data()!,
        id: doseSnapshot.id,
      );
      final medicine = Medicine.fromMap(
        medicineSnapshot.data()!,
        id: medicineSnapshot.id,
      );
      medicine.validateStockValues();
      final updatedStock = medicine.remainingStock + stockDelta;
      if (!allowedStatuses.contains(currentDose.status) ||
          !isValidDoseTransition(
            currentDose,
            doseLog,
            stockDelta: stockDelta,
          ) ||
          updatedStock < 0 ||
          updatedStock > medicine.totalStock) {
        return false;
      }
      if (expectedUserId != null && _auth.currentUser?.uid != expectedUserId) {
        return false;
      }

      transaction.set(doseReference, doseLog.toMap());
      if (stockDelta != 0) {
        transaction.update(medicineReference, {'remainingStock': updatedStock});
      }
      return true;
    });
  }

  @override
  Future<List<RefillRecord>> getRefillRecords() =>
      _read('refillRecords', RefillRecord.fromMap);

  @override
  Future<void> addRefill(RefillRecord refill) =>
      _add('refillRecords', refill.id, refill.toMap());

  @override
  Future<bool> applyRefill(RefillRecord refill) async {
    _validateRefill(refill);
    final refillReference = _currentUserCollection('refillRecords')
        .doc(refill.id);
    final medicineReference = _currentUserCollection('medicines')
        .doc(refill.medicineId);

    return _firestore.runTransaction((transaction) async {
      final refillSnapshot = await transaction.get(refillReference);
      if (refillSnapshot.exists) {
        final existing = RefillRecord.fromMap(
          refillSnapshot.data()!,
          id: refillSnapshot.id,
        );
        if (_isSameRefill(existing, refill)) return false;
        throw StateError('A different refill already uses this ID.');
      }

      final medicineSnapshot = await transaction.get(medicineReference);
      if (!medicineSnapshot.exists) {
        throw StateError('The medicine for this refill no longer exists.');
      }

      final medicine = Medicine.fromMap(
        medicineSnapshot.data()!,
        id: medicineSnapshot.id,
      );
      medicine.validateStockValues();
      final updatedMedicine = medicine.copyWith(
        totalStock: medicine.totalStock + refill.quantityAdded,
        remainingStock: medicine.remainingStock + refill.quantityAdded,
      );
      updatedMedicine.validateStockValues();
      transaction.update(medicineReference, {
        'totalStock': updatedMedicine.totalStock,
        'remainingStock': updatedMedicine.remainingStock,
      });
      transaction.set(refillReference, {...refill.toMap(), 'id': refill.id});
      return true;
    });
  }

  void _validateRefill(RefillRecord refill) {
    if (refill.id.trim().isEmpty) {
      throw ArgumentError.value(refill.id, 'refill.id', 'An ID is required.');
    }
    if (refill.medicineId.trim().isEmpty) {
      throw ArgumentError.value(
        refill.medicineId,
        'refill.medicineId',
        'A medicine ID is required.',
      );
    }
    if (refill.quantityAdded <= 0) {
      throw ArgumentError.value(
        refill.quantityAdded,
        'refill.quantityAdded',
        'The refill quantity must be greater than zero.',
      );
    }
  }

  bool _isSameRefill(RefillRecord existing, RefillRecord requested) {
    // The timestamp may be regenerated when the same request is retried.
    return existing.medicineId == requested.medicineId &&
        existing.quantityAdded == requested.quantityAdded &&
        existing.pharmacy == requested.pharmacy;
  }

  @override
  Future<List<Prescription>> getPrescriptions() =>
      _read('prescriptions', Prescription.fromMap);

  @override
  Future<void> addPrescription(
    Prescription prescription,
    String? fullImageBase64,
  ) async {
    final batch = _firestore.batch();
    final prescriptions = _currentUserCollection('prescriptions');
    final images = _currentUserCollection('prescriptionImages');
    final id = prescription.id.isEmpty
        ? prescriptions.doc().id
        : prescription.id;
    batch.set(prescriptions.doc(id), {
      ...prescription.copyWith(id: id).toMap(),
      'id': id,
    });
    if (fullImageBase64 != null) {
      batch.set(images.doc(id), {'imageBase64': fullImageBase64});
    }
    await batch.commit();
  }

  @override
  Future<void> updatePrescription(
    Prescription prescription, {
    String? fullImageBase64,
  }) async {
    if (prescription.id.isEmpty) {
      throw ArgumentError.value(
        prescription.id,
        'prescription.id',
        'An ID is required.',
      );
    }
    final batch = _firestore.batch();
    batch.set(
      _currentUserCollection('prescriptions').doc(prescription.id),
      prescription.toMap(),
    );
    if (fullImageBase64 != null) {
      batch.set(
        _currentUserCollection('prescriptionImages').doc(prescription.id),
        {'imageBase64': fullImageBase64},
      );
    }
    await batch.commit();
  }

  @override
  Future<void> deletePrescription(String prescriptionId) async {
    if (prescriptionId.isEmpty) {
      throw ArgumentError.value(
        prescriptionId,
        'prescriptionId',
        'An ID is required.',
      );
    }
    final batch = _firestore.batch();
    batch.delete(_currentUserCollection('prescriptions').doc(prescriptionId));
    batch.delete(
      _currentUserCollection('prescriptionImages').doc(prescriptionId),
    );
    await batch.commit();
  }

  @override
  Future<void> deleteLegacyPrescriptionImage(String prescriptionId) async {
    if (prescriptionId.isEmpty) {
      throw ArgumentError.value(
        prescriptionId,
        'prescriptionId',
        'An ID is required.',
      );
    }
    await _currentUserCollection('prescriptionImages')
        .doc(prescriptionId)
        .delete();
  }

  @override
  Future<String?> getPrescriptionImage(String prescriptionId) async {
    if (prescriptionId.isEmpty) return null;
    final snapshot = await _currentUserCollection('prescriptionImages')
        .doc(prescriptionId)
        .get();
    final image = snapshot.data()?['imageBase64'];
    return image is String ? image : null;
  }

  @override
  Future<List<Appointment>> getAppointments() =>
      _read('appointments', Appointment.fromMap);

  @override
  Future<void> addAppointment(Appointment appointment) async {
    appointment.validateForSave(now: DateTime.now());
    final reference = _currentUserCollection('appointments')
        .doc(appointment.id);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (snapshot.exists) {
        throw StateError('An appointment with this ID already exists.');
      }
      transaction.set(reference, appointment.toMap());
    });
  }

  @override
  Future<void> updateAppointment(Appointment appointment) async {
    if (appointment.id.trim().isEmpty) {
      throw ArgumentError.value(
        appointment.id,
        'appointment.id',
        'An appointment ID is required.',
      );
    }
    final reference = _currentUserCollection('appointments')
        .doc(appointment.id);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        throw StateError('The appointment no longer exists.');
      }
      final existing = Appointment.fromMap(snapshot.data()!, id: snapshot.id);
      appointment.validateForSave(now: DateTime.now(), existing: existing);
      transaction.update(reference, appointment.toMap());
    });
  }

  @override
  Future<void> deleteAppointment(String appointmentId) async {
    if (appointmentId.trim().isEmpty) {
      throw ArgumentError.value(
        appointmentId,
        'appointmentId',
        'An appointment ID is required.',
      );
    }
    final reference = _currentUserCollection('appointments').doc(appointmentId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        throw StateError('The appointment no longer exists.');
      }
      transaction.delete(reference);
    });
  }

  @override
  Future<void> saveDemoData({
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
    required List<RefillRecord> refills,
    List<Prescription> prescriptions = const [],
    Map<String, String> prescriptionImages = const {},
  }) async {
    for (final medicine in medicines) {
      medicine.validateStockValues();
    }
    final batch = _firestore.batch();
    void setRecords<T>(
      String collection,
      List<T> records,
      String Function(T) idOf,
      Map<String, dynamic> Function(T) toMap,
    ) {
      for (final record in records) {
        final id = idOf(record);
        if (id.isEmpty) {
          throw ArgumentError.value(id, 'record.id', 'An ID is required.');
        }
        batch.set(_currentUserCollection(collection).doc(id), toMap(record));
      }
    }

    setRecords(
      'medicines',
      medicines,
      (item) => item.id,
      (item) => item.toMap(),
    );
    setRecords('doseLogs', doseLogs, (item) => item.id, (item) => item.toMap());
    setRecords(
      'appointments',
      appointments,
      (item) => item.id,
      (item) => item.toMap(),
    );
    setRecords(
      'refillRecords',
      refills,
      (item) => item.id,
      (item) => item.toMap(),
    );
    setRecords(
      'prescriptions',
      prescriptions,
      (item) => item.id,
      (item) => item.toMap(),
    );
    for (final entry in prescriptionImages.entries) {
      if (entry.key.isEmpty) {
        throw ArgumentError.value(
          entry.key,
          'prescriptionImages',
          'Image IDs must not be empty.',
        );
      }
      batch.set(_currentUserCollection('prescriptionImages').doc(entry.key), {
        'imageBase64': entry.value,
      });
    }
    await batch.commit();
  }

  @override
  Future<void> clearAllUserData() async {
    final userId = _requireUserId();
    const collections = [
      'medicines',
      'doseLogs',
      'appointments',
      'refillRecords',
      'prescriptions',
      'prescriptionImages',
    ];
    await _deleteUserCollections(userId, collections);
  }

  @override
  Future<void> deleteAccountData() async {
    final userId = _requireUserId();
    const collections = [
      'medicines',
      'doseLogs',
      'appointments',
      'refillRecords',
      'prescriptions',
      'prescriptionImages',
      'devices',
    ];
    await _deleteUserCollections(userId, collections);
    await _firestore.collection('users').doc(userId).delete();
  }

  Future<void> _deleteUserCollections(
    String userId,
    List<String> collectionNames,
  ) async {
    for (final collectionName in collectionNames) {
      final collection = _userCollection(userId, collectionName);
      while (true) {
        final snapshot = await collection.limit(450).get();
        if (snapshot.docs.isEmpty) break;
        final batch = _firestore.batch();
        for (final document in snapshot.docs) {
          batch.delete(document.reference);
        }
        await batch.commit();
      }
    }
  }

  Future<List<T>> _read<T>(
    String collection,
    T Function(Map<String, dynamic>, {String? id}) decode,
  ) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return [];

    final snapshot = await _userCollection(userId, collection).get();
    final results = <T>[];
    for (final document in snapshot.docs) {
      try {
        results.add(decode(document.data(), id: document.id));
      } catch (_) {
        debugPrint('Skipping a malformed personal-data document.');
      }
    }
    return results;
  }

  Future<void> _add(
    String collection,
    String id,
    Map<String, dynamic> data,
  ) async {
    final documents = _currentUserCollection(collection);
    final documentId = id.isEmpty ? documents.doc().id : id;
    await documents.doc(documentId).set({...data, 'id': documentId});
  }

  Future<void> _delete(String collection, String id) async {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'A document ID is required.');
    }
    await _currentUserCollection(collection).doc(id).delete();
  }

  CollectionReference<Map<String, dynamic>> _currentUserCollection(
    String collection,
  ) {
    return _userCollection(_requireUserId(), collection);
  }

  String _requireUserId() {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw StateError('Sign in before managing personal health data.');
    }
    return userId;
  }

  CollectionReference<Map<String, dynamic>> _userCollection(
    String userId,
    String collection,
  ) {
    return _firestore.collection('users').doc(userId).collection(collection);
  }
}
