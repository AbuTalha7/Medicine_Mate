import 'package:flutter/material.dart';

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/prescription.dart';
import '../models/refill_record.dart';
import 'medicine_repository.dart';

class InMemoryRepository implements MedicineRepository {
  final List<Medicine> _medicines = [
    const Medicine(
      id: 'panadol',
      name: 'Panadol',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:00 AM',
      foodInstruction: 'After food',
      category: 'Tablet',
      doseTimes: [
        TimeOfDay(hour: 8, minute: 0),
        TimeOfDay(hour: 20, minute: 0),
      ],
      totalStock: 20,
      remainingStock: 12,
    ),
    const Medicine(
      id: 'insulin',
      name: 'Insulin',
      dosage: '10 units',
      frequency: 'Once daily',
      time: '9:00 AM',
      foodInstruction: 'Before food',
      category: 'Injection',
      doseTimes: [TimeOfDay(hour: 9, minute: 0)],
      totalStock: 10,
      remainingStock: 5,
      isCritical: true,
    ),
    const Medicine(
      id: 'vitamin-d',
      name: 'Vitamin D',
      dosage: '1000 IU',
      frequency: 'Once daily',
      time: '1:00 PM',
      foodInstruction: 'With food',
      category: 'Tablet',
      doseTimes: [TimeOfDay(hour: 13, minute: 0)],
      totalStock: 30,
      remainingStock: 30,
    ),
    const Medicine(
      id: 'metformin',
      name: 'Metformin',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:00 PM',
      foodInstruction: 'After food',
      category: 'Tablet',
      doseTimes: [
        TimeOfDay(hour: 8, minute: 0),
        TimeOfDay(hour: 20, minute: 0),
      ],
      totalStock: 30,
      remainingStock: 18,
    ),
  ];

  final List<DoseLog> _doseLogs = [];
  final List<RefillRecord> _refills = [];
  final List<Prescription> _prescriptions = [];
  final Map<String, String> _prescriptionImages = {};
  final List<Appointment> _appointments = [
    Appointment(
      id: 'appointment-1',
      doctorName: 'Dr. Ahmed Khan',
      reason: 'Regular check-up',
      dateTime: DateTime(2026, 11, 15, 10),
      location: 'City Medical Center',
      notes: '',
    ),
    Appointment(
      id: 'appointment-2',
      doctorName: 'Dr. Sara Ali',
      reason: 'Medication review',
      dateTime: DateTime(2026, 11, 20, 14, 30),
      location: 'Health Clinic',
      notes: '',
    ),
  ];

  @override
  Future<List<Medicine>> getMedicines() async => List.unmodifiable(_medicines);

  @override
  Future<void> addMedicine(Medicine medicine) async {
    medicine.validateStockValues();
    _medicines.add(medicine);
  }

  @override
  Future<void> updateMedicine(Medicine medicine) async {
    medicine.validateStockValues();
    final index = _medicines.indexWhere((item) => item.id == medicine.id);
    if (index < 0) {
      throw StateError('The medicine no longer exists.');
    }
    final current = _medicines[index];
    _medicines[index] = medicine.copyWith(
      totalStock: current.totalStock,
      remainingStock: current.remainingStock,
    );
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
    final index = _medicines.indexWhere(
      (medicine) => medicine.id == medicineId,
    );
    if (index < 0) {
      throw StateError('The medicine no longer exists.');
    }
    final medicine = _medicines[index];
    final updatedStock = medicine.remainingStock + amount;
    if (updatedStock < 0 || updatedStock > medicine.totalStock) {
      throw StateError('The stock adjustment is outside the valid range.');
    }
    _medicines[index] = medicine.copyWith(remainingStock: updatedStock);
  }

  @override
  Future<void> deleteMedicine(String medicineId) async {
    _medicines.removeWhere((medicine) => medicine.id == medicineId);
    final now = DateTime.now();
    _doseLogs.removeWhere(
      (log) =>
          log.medicineId == medicineId &&
          (log.status == DoseStatus.upcoming ||
              log.status == DoseStatus.snoozed) &&
          log.scheduledTime.isAfter(now),
    );
  }

  @override
  Future<List<DoseLog>> getDoseLogs() async => List.unmodifiable(_doseLogs);

  @override
  Future<List<DoseLog>> getDoseLogsSince(DateTime from) async {
    final cutoff = from.toLocal();
    return List.unmodifiable(
      _doseLogs.where((log) => !log.scheduledTime.toLocal().isBefore(cutoff)),
    );
  }

  @override
  Future<DoseLogPage> getDoseLogsPage({
    int pageSize = 50,
    DoseLogPageCursor? cursor,
  }) async {
    if (pageSize <= 0) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be positive.');
    }
    final olderThan = cursor?.olderThan?.toLocal();
    final uniqueById = <String, DoseLog>{};
    for (final log in _doseLogs) {
      if (olderThan != null &&
          !log.scheduledTime.toLocal().isBefore(olderThan)) {
        continue;
      }
      uniqueById[log.id] = log;
    }
    final ordered = uniqueById.values.toList()
      ..sort((first, second) {
        final dateOrder = second.scheduledTime.compareTo(first.scheduledTime);
        return dateOrder != 0 ? dateOrder : second.id.compareTo(first.id);
      });
    final offset = cursor?.memoryOffset ?? 0;
    final end = (offset + pageSize).clamp(0, ordered.length).toInt();
    final logs = ordered.sublist(offset.clamp(0, ordered.length).toInt(), end);
    final nextOffset = offset + logs.length;
    return DoseLogPage(
      logs: List.unmodifiable(logs),
      nextCursor: nextOffset < ordered.length
          ? DoseLogPageCursor(
              olderThan: cursor?.olderThan,
              memoryOffset: nextOffset,
            )
          : null,
    );
  }

  @override
  Future<void> logDose(DoseLog doseLog) async {
    final index = _doseLogs.indexWhere((log) => log.id == doseLog.id);
    if (index >= 0) {
      _doseLogs[index] = doseLog;
    } else {
      _doseLogs.add(doseLog);
    }
  }

  @override
  Future<DoseLog> createDoseLogIfMissing(DoseLog doseLog) async {
    if (!_medicines.any((medicine) => medicine.id == doseLog.medicineId)) {
      throw StateError('Cannot create a dose for a deleted medicine.');
    }
    final index = _doseLogs.indexWhere((log) => log.id == doseLog.id);
    if (index >= 0) return _doseLogs[index];
    _doseLogs.add(doseLog);
    return doseLog;
  }

  @override
  Future<void> deleteDoseLog(String doseLogId) async {
    _doseLogs.removeWhere((log) => log.id == doseLogId);
  }

  @override
  Future<bool> deleteDoseLogIfStatus(
    String doseLogId,
    Set<DoseStatus> allowedStatuses,
  ) async {
    if (doseLogId.isEmpty) {
      throw ArgumentError.value(doseLogId, 'doseLogId', 'An ID is required.');
    }
    final index = _doseLogs.indexWhere((log) => log.id == doseLogId);
    if (index < 0 || !allowedStatuses.contains(_doseLogs[index].status)) {
      return false;
    }
    _doseLogs.removeAt(index);
    return true;
  }

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    final doseIndex = _doseLogs.indexWhere((log) => log.id == doseLog.id);
    final medicineIndex = _medicines.indexWhere(
      (medicine) => medicine.id == doseLog.medicineId,
    );
    if (doseIndex < 0 || medicineIndex < 0) return false;

    final currentDose = _doseLogs[doseIndex];
    final medicine = _medicines[medicineIndex];
    medicine.validateStockValues();
    final updatedStock = medicine.remainingStock + stockDelta;
    if (!allowedStatuses.contains(currentDose.status) ||
        !isValidDoseTransition(currentDose, doseLog, stockDelta: stockDelta) ||
        updatedStock < 0 ||
        updatedStock > medicine.totalStock) {
      return false;
    }
    _doseLogs[doseIndex] = doseLog;
    if (stockDelta != 0) {
      _medicines[medicineIndex] = medicine.copyWith(
        remainingStock: updatedStock,
      );
    }
    return true;
  }

  @override
  Future<List<RefillRecord>> getRefillRecords() async =>
      List.unmodifiable(_refills);

  @override
  Future<void> addRefill(RefillRecord refill) async => _refills.add(refill);

  @override
  Future<bool> applyRefill(RefillRecord refill) async {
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

    final existingIndex = _refills.indexWhere((item) => item.id == refill.id);
    if (existingIndex >= 0) {
      final existing = _refills[existingIndex];
      if (existing.medicineId == refill.medicineId &&
          existing.quantityAdded == refill.quantityAdded &&
          existing.pharmacy == refill.pharmacy) {
        return false;
      }
      throw StateError('A different refill already uses this ID.');
    }

    final medicineIndex = _medicines.indexWhere(
      (item) => item.id == refill.medicineId,
    );
    if (medicineIndex < 0) {
      throw StateError('The medicine for this refill no longer exists.');
    }

    final medicine = _medicines[medicineIndex];
    medicine.validateStockValues();
    final updatedMedicine = medicine.copyWith(
      totalStock: medicine.totalStock + refill.quantityAdded,
      remainingStock: medicine.remainingStock + refill.quantityAdded,
    );
    updatedMedicine.validateStockValues();
    _medicines[medicineIndex] = updatedMedicine;
    _refills.add(refill);
    return true;
  }

  @override
  Future<List<Prescription>> getPrescriptions() async =>
      List.unmodifiable(_prescriptions);

  @override
  Future<void> addPrescription(
    Prescription prescription,
    String? fullImageBase64,
  ) async {
    _upsert(_prescriptions, prescription, (item) => item.id);
    if (fullImageBase64 != null) {
      _prescriptionImages[prescription.id] = fullImageBase64;
    }
  }

  @override
  Future<void> updatePrescription(
    Prescription prescription, {
    String? fullImageBase64,
  }) async {
    _upsert(_prescriptions, prescription, (item) => item.id);
    if (fullImageBase64 != null) {
      _prescriptionImages[prescription.id] = fullImageBase64;
    }
  }

  @override
  Future<void> deletePrescription(String prescriptionId) async {
    _prescriptions.removeWhere((item) => item.id == prescriptionId);
    _prescriptionImages.remove(prescriptionId);
  }

  @override
  Future<void> deleteLegacyPrescriptionImage(String prescriptionId) async {
    _prescriptionImages.remove(prescriptionId);
  }

  @override
  Future<String?> getPrescriptionImage(String prescriptionId) async =>
      _prescriptionImages[prescriptionId];

  @override
  Future<List<Appointment>> getAppointments() async =>
      List.unmodifiable(_appointments);

  @override
  Future<void> addAppointment(Appointment appointment) async {
    appointment.validateForSave(now: DateTime.now());
    if (_appointments.any((item) => item.id == appointment.id)) {
      throw StateError('An appointment with this ID already exists.');
    }
    _appointments.add(appointment);
  }

  @override
  Future<void> updateAppointment(Appointment appointment) async {
    final index = _appointments.indexWhere((item) => item.id == appointment.id);
    if (index < 0) {
      throw StateError('The appointment no longer exists.');
    }
    appointment.validateForSave(
      now: DateTime.now(),
      existing: _appointments[index],
    );
    _appointments[index] = appointment;
  }

  @override
  Future<void> deleteAppointment(String appointmentId) async {
    final exists = _appointments.any((item) => item.id == appointmentId);
    if (!exists) {
      throw StateError('The appointment no longer exists.');
    }
    _appointments.removeWhere((item) => item.id == appointmentId);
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
    _upsertAll(_medicines, medicines, (item) => item.id);
    _upsertAll(_doseLogs, doseLogs, (item) => item.id);
    _upsertAll(_appointments, appointments, (item) => item.id);
    _upsertAll(_refills, refills, (item) => item.id);
    _upsertAll(_prescriptions, prescriptions, (item) => item.id);
    _prescriptionImages.addAll(prescriptionImages);
  }

  @override
  Future<void> clearAllUserData() async {
    _medicines.clear();
    _doseLogs.clear();
    _appointments.clear();
    _refills.clear();
    _prescriptions.clear();
    _prescriptionImages.clear();
  }

  @override
  Future<void> deleteAccountData() => clearAllUserData();

  void _upsertAll<T>(
    List<T> existing,
    List<T> incoming,
    String Function(T) idOf,
  ) {
    for (final item in incoming) {
      final index = existing.indexWhere(
        (candidate) => idOf(candidate) == idOf(item),
      );
      if (index < 0) {
        existing.add(item);
      } else {
        existing[index] = item;
      }
    }
  }

  void _upsert<TItem>(
    List<TItem> existing,
    TItem incoming,
    String Function(TItem) idOf,
  ) {
    final index = existing.indexWhere(
      (candidate) => idOf(candidate) == idOf(incoming),
    );
    if (index < 0) {
      existing.add(incoming);
    } else {
      existing[index] = incoming;
    }
  }
}
