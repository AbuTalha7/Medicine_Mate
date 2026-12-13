import 'package:flutter/material.dart';

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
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
  Future<void> addMedicine(Medicine medicine) async => _medicines.add(medicine);

  @override
  Future<void> updateMedicine(Medicine medicine) async {
    final index = _medicines.indexWhere((item) => item.id == medicine.id);
    if (index >= 0) {
      _medicines[index] = medicine;
    }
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
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
  }) async {
    final doseIndex = _doseLogs.indexWhere((log) => log.id == doseLog.id);
    final medicineIndex = _medicines.indexWhere(
      (medicine) => medicine.id == doseLog.medicineId,
    );
    if (doseIndex < 0 || medicineIndex < 0) return false;

    final currentDose = _doseLogs[doseIndex];
    final medicine = _medicines[medicineIndex];
    final updatedStock = medicine.remainingStock + stockDelta;
    if (!allowedStatuses.contains(currentDose.status) || updatedStock < 0) {
      return false;
    }
    _doseLogs[doseIndex] = doseLog;
    _medicines[medicineIndex] = medicine.copyWith(remainingStock: updatedStock);
    return true;
  }

  @override
  Future<List<RefillRecord>> getRefillRecords() async =>
      List.unmodifiable(_refills);

  @override
  Future<void> addRefill(RefillRecord refill) async => _refills.add(refill);

  @override
  Future<List<Appointment>> getAppointments() async =>
      List.unmodifiable(_appointments);

  @override
  Future<void> addAppointment(Appointment appointment) async =>
      _appointments.add(appointment);

  @override
  Future<void> updateAppointment(Appointment appointment) async {
    final index = _appointments.indexWhere((item) => item.id == appointment.id);
    if (index >= 0) {
      _appointments[index] = appointment;
    }
  }

  @override
  Future<void> deleteAppointment(String appointmentId) async {
    _appointments.removeWhere((item) => item.id == appointmentId);
  }

  @override
  Future<void> saveDemoData({
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
    required List<RefillRecord> refills,
  }) async {
    _upsertAll(_medicines, medicines, (item) => item.id);
    _upsertAll(_doseLogs, doseLogs, (item) => item.id);
    _upsertAll(_appointments, appointments, (item) => item.id);
    _upsertAll(_refills, refills, (item) => item.id);
  }

  @override
  Future<void> clearAllUserData() async {
    _medicines.clear();
    _doseLogs.clear();
    _appointments.clear();
    _refills.clear();
  }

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
}
