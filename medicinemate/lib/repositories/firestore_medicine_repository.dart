import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/refill_record.dart';
import 'medicine_repository.dart';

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
      _add('medicines', medicine.id, medicine.toMap());

  @override
  Future<void> updateMedicine(Medicine medicine) =>
      _update('medicines', medicine.id, medicine.toMap());

  @override
  Future<void> deleteMedicine(String medicineId) async {
    if (medicineId.isEmpty) {
      throw ArgumentError.value(medicineId, 'medicineId', 'An ID is required.');
    }
    final medicines = _currentUserCollection('medicines');
    final logs = _currentUserCollection('doseLogs');
    final snapshots = await logs
        .where('medicineId', isEqualTo: medicineId)
        .get();
    final now = DateTime.now();
    final batch = _firestore.batch();
    batch.delete(medicines.doc(medicineId));
    for (final document in snapshots.docs) {
      try {
        final log = DoseLog.fromMap(document.data(), id: document.id);
        if ((log.status == DoseStatus.upcoming ||
                log.status == DoseStatus.snoozed) &&
            log.scheduledTime.isAfter(now)) {
          batch.delete(document.reference);
        }
      } catch (error) {
        debugPrint(
          'Could not inspect dose log ${document.id} during medicine '
          'deletion: $error',
        );
      }
    }
    await batch.commit();
  }

  @override
  Future<List<DoseLog>> getDoseLogs() => _read('doseLogs', DoseLog.fromMap);

  @override
  Future<List<DoseLog>> getDoseLogsSince(DateTime from) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return [];

    final snapshot = await _userCollection(userId, 'doseLogs')
        .where('scheduledTime', isGreaterThanOrEqualTo: from.toIso8601String())
        .get();
    final logs = <DoseLog>[];
    for (final document in snapshot.docs) {
      try {
        logs.add(DoseLog.fromMap(document.data(), id: document.id));
      } catch (error) {
        debugPrint(
          'Skipping malformed doseLogs document ${document.id}: $error',
        );
      }
    }
    return logs;
  }

  @override
  Future<void> logDose(DoseLog doseLog) =>
      _add('doseLogs', doseLog.id, doseLog.toMap());

  @override
  Future<DoseLog> createDoseLogIfMissing(DoseLog doseLog) async {
    if (doseLog.id.isEmpty) {
      throw ArgumentError.value(doseLog.id, 'doseLog.id', 'An ID is required.');
    }
    final reference = _currentUserCollection('doseLogs').doc(doseLog.id);
    return _firestore.runTransaction((transaction) async {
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
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
  }) async {
    if (doseLog.id.isEmpty || doseLog.medicineId.isEmpty) {
      throw ArgumentError('Dose and medicine IDs are required.');
    }
    final doseReference = _currentUserCollection('doseLogs').doc(doseLog.id);
    final medicineReference = _currentUserCollection('medicines')
        .doc(doseLog.medicineId);

    return _firestore.runTransaction((transaction) async {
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
      final updatedStock = medicine.remainingStock + stockDelta;
      if (!allowedStatuses.contains(currentDose.status) || updatedStock < 0) {
        return false;
      }

      transaction.set(doseReference, doseLog.toMap());
      transaction.update(medicineReference, {'remainingStock': updatedStock});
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
  Future<List<Appointment>> getAppointments() =>
      _read('appointments', Appointment.fromMap);

  @override
  Future<void> addAppointment(Appointment appointment) =>
      _add('appointments', appointment.id, appointment.toMap());

  @override
  Future<void> updateAppointment(Appointment appointment) =>
      _update('appointments', appointment.id, appointment.toMap());

  @override
  Future<void> deleteAppointment(String appointmentId) =>
      _delete('appointments', appointmentId);

  @override
  Future<void> saveDemoData({
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
    required List<RefillRecord> refills,
  }) async {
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
    await batch.commit();
  }

  @override
  Future<void> clearAllUserData() async {
    const collections = [
      'medicines',
      'doseLogs',
      'appointments',
      'refillRecords',
    ];
    for (final collection in collections) {
      final snapshot = await _currentUserCollection(collection).get();
      for (var start = 0; start < snapshot.docs.length; start += 450) {
        final batch = _firestore.batch();
        final end = start + 450 < snapshot.docs.length
            ? start + 450
            : snapshot.docs.length;
        for (final document in snapshot.docs.sublist(start, end)) {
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
      } catch (error) {
        debugPrint(
          'Skipping malformed $collection document ${document.id}: $error',
        );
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

  Future<void> _update(
    String collection,
    String id,
    Map<String, dynamic> data,
  ) async {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'A document ID is required.');
    }
    await _currentUserCollection(collection).doc(id).set(data);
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
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      throw StateError('Sign in before saving personal health data.');
    }
    return _userCollection(userId, collection);
  }

  CollectionReference<Map<String, dynamic>> _userCollection(
    String userId,
    String collection,
  ) {
    return _firestore.collection('users').doc(userId).collection(collection);
  }
}
