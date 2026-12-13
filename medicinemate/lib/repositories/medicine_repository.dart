import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/refill_record.dart';

abstract class MedicineRepository {
  Future<List<Medicine>> getMedicines();
  Future<void> addMedicine(Medicine medicine);
  Future<void> updateMedicine(Medicine medicine);
  Future<void> deleteMedicine(String medicineId);
  Future<List<DoseLog>> getDoseLogs();
  Future<List<DoseLog>> getDoseLogsSince(DateTime from);
  Future<void> logDose(DoseLog doseLog);
  Future<DoseLog> createDoseLogIfMissing(DoseLog doseLog);
  Future<void> deleteDoseLog(String doseLogId);
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
  });
  Future<List<RefillRecord>> getRefillRecords();
  Future<void> addRefill(RefillRecord refill);
  Future<List<Appointment>> getAppointments();
  Future<void> addAppointment(Appointment appointment);
  Future<void> updateAppointment(Appointment appointment);
  Future<void> deleteAppointment(String appointmentId);
  Future<void> saveDemoData({
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
    required List<RefillRecord> refills,
  });
  Future<void> clearAllUserData();
}
