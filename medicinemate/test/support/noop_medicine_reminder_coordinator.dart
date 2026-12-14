import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/services/notification_service.dart';

class NoopMedicineReminderCoordinator
    implements MedicineReminderCoordinator, DoseActionReminderCoordinator {
  String? activeUserId;
  DoseReminderSyncResult reconciliationResult =
      DoseReminderSyncResult.unsupported;
  final List<DoseLog> reconciledDoses = [];
  final List<DoseLog> cancelledDoses = [];

  @override
  String? get authenticatedUserId => activeUserId;

  @override
  bool isAuthenticatedFor(String userId) => activeUserId == userId;

  @override
  bool get isSupported => false;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> cancelUserReminders(String userId) async {}

  @override
  Future<void> cancelMedicine(String medicineId) async {}

  @override
  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
    required String userId,
  }) async {}

  @override
  Future<void> syncMedicine(
    Medicine medicine, {
    required bool enabled,
    required String userId,
  }) async {}

  @override
  Future<DoseReminderSyncResult> reconcileDoseAction({
    required DoseLog doseLog,
    required int? slotIndex,
    required Medicine? medicine,
    required bool enabled,
    required String userId,
  }) async {
    if (!isAuthenticatedFor(userId)) {
      return DoseReminderSyncResult.accountChanged;
    }
    if (enabled) {
      reconciledDoses.add(doseLog);
    } else {
      cancelledDoses.add(doseLog);
    }
    return reconciliationResult;
  }
}
