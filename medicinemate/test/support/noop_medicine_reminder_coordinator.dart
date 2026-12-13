import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/services/notification_service.dart';

class NoopMedicineReminderCoordinator implements MedicineReminderCoordinator {
  @override
  bool get isSupported => false;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> cancelMedicine(String medicineId) async {}

  @override
  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
  }) async {}

  @override
  Future<void> syncMedicine(Medicine medicine, {required bool enabled}) async {}
}
