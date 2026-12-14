import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/prescription.dart';
import '../models/refill_record.dart';

class DoseLogPageCursor {
  final DateTime? olderThan;
  final String? stringTime;
  final String? stringId;
  final DateTime? timestampTime;
  final String? timestampId;
  final int? memoryOffset;
  final bool stringsDone;
  final bool timestampsDone;

  const DoseLogPageCursor({
    this.olderThan,
    this.stringTime,
    this.stringId,
    this.timestampTime,
    this.timestampId,
    this.memoryOffset,
    this.stringsDone = false,
    this.timestampsDone = false,
  });
}

class DoseLogPage {
  final List<DoseLog> logs;
  final DoseLogPageCursor? nextCursor;

  const DoseLogPage({required this.logs, required this.nextCursor});

  bool get hasMore => nextCursor != null;
}

abstract class MedicineRepository {
  Future<List<Medicine>> getMedicines();
  Future<void> addMedicine(Medicine medicine);
  Future<void> updateMedicine(Medicine medicine);
  Future<void> adjustStock(String medicineId, int amount);
  Future<void> deleteMedicine(String medicineId);
  Future<List<DoseLog>> getDoseLogs();
  Future<List<DoseLog>> getDoseLogsSince(DateTime from);
  Future<DoseLogPage> getDoseLogsPage({
    int pageSize = 50,
    DoseLogPageCursor? cursor,
  });
  Future<void> logDose(DoseLog doseLog);
  Future<DoseLog> createDoseLogIfMissing(DoseLog doseLog);
  Future<void> deleteDoseLog(String doseLogId);
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  });
  Future<bool> deleteDoseLogIfStatus(
    String doseLogId,
    Set<DoseStatus> allowedStatuses,
  );
  Future<List<RefillRecord>> getRefillRecords();
  Future<void> addRefill(RefillRecord refill);
  Future<bool> applyRefill(RefillRecord refill);
  Future<List<Prescription>> getPrescriptions();
  Future<void> addPrescription(
    Prescription prescription,
    String? fullImageBase64,
  );
  Future<void> updatePrescription(
    Prescription prescription, {
    String? fullImageBase64,
  });
  Future<void> deletePrescription(String prescriptionId);
  Future<void> deleteLegacyPrescriptionImage(String prescriptionId);
  Future<String?> getPrescriptionImage(String prescriptionId);
  Future<List<Appointment>> getAppointments();
  Future<void> addAppointment(Appointment appointment);
  Future<void> updateAppointment(Appointment appointment);
  Future<void> deleteAppointment(String appointmentId);
  Future<void> saveDemoData({
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
    required List<RefillRecord> refills,
    List<Prescription> prescriptions = const [],
    Map<String, String> prescriptionImages = const {},
  });
  Future<void> clearAllUserData();
  Future<void> deleteAccountData();
}
