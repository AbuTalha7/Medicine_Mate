import '../models/dose_log.dart';
import '../models/medicine.dart';
import 'dose_schedule.dart';

class DoseReminderPlan {
  final int id;
  final String userId;
  final String medicineId;
  final int slotIndex;
  final DateTime scheduledTime;
  final String medicineName;
  final String dosage;
  final String foodInstruction;
  final bool isCritical;
  final DateTime? firstReminderAt;

  const DoseReminderPlan({
    required this.id,
    required this.userId,
    required this.medicineId,
    required this.slotIndex,
    required this.scheduledTime,
    required this.medicineName,
    required this.dosage,
    required this.foodInstruction,
    required this.isCritical,
    this.firstReminderAt,
  });

  String get title => 'Time for $medicineName';
  String get body => '$dosage • $foodInstruction';
}

class DoseReminderReconciliationPlan {
  final DoseReminderPlan? recurringReminder;
  final DateTime? snoozeAt;

  const DoseReminderReconciliationPlan({
    required this.recurringReminder,
    required this.snoozeAt,
  });
}

abstract interface class DoseReminderPlugin {
  Future<void> schedule(DoseReminderPlan reminder);
}

List<DoseReminderPlan> planDoseReminders(
  List<Medicine> medicines,
  DateTime date, {
  required String userId,
}) {
  if (userId.trim().isEmpty) {
    throw ArgumentError.value(userId, 'userId', 'A user ID is required.');
  }
  final plans = <DoseReminderPlan>[];
  for (final medicine in medicines) {
    final localDate = date.toLocal();
    final today = DateTime(localDate.year, localDate.month, localDate.day);
    final startDate = medicine.startDate?.toLocal();
    final firstActiveDay = startDate == null
        ? today
        : DateTime(startDate.year, startDate.month, startDate.day);
    final reminderDate = firstActiveDay.isAfter(today) ? firstActiveDay : today;
    final doses = generateDailyDoses(medicine, reminderDate);
    for (var slot = 0; slot < doses.length; slot++) {
      plans.add(
        DoseReminderPlan(
          id: medicineReminderNotificationId(medicine.id, slot),
          userId: userId,
          medicineId: medicine.id,
          slotIndex: slot,
          scheduledTime: doses[slot].scheduledTime,
          medicineName: medicine.name,
          dosage: medicine.dosage,
          foodInstruction: medicine.foodInstruction,
          isCritical: medicine.isCritical,
        ),
      );
    }
  }
  return plans;
}

DoseReminderReconciliationPlan planDoseReminderReconciliation({
  required DoseLog doseLog,
  required Medicine? medicine,
  required int? slotIndex,
  required DateTime now,
  required String userId,
}) {
  if (medicine == null || slotIndex == null) {
    return const DoseReminderReconciliationPlan(
      recurringReminder: null,
      snoozeAt: null,
    );
  }

  DoseReminderPlan? scheduledPlan;
  for (final plan in planDoseReminders([medicine], now, userId: userId)) {
    if (plan.slotIndex == slotIndex) {
      scheduledPlan = plan;
      break;
    }
  }
  if (scheduledPlan == null) {
    return const DoseReminderReconciliationPlan(
      recurringReminder: null,
      snoozeAt: null,
    );
  }

  final nowLocal = now.toLocal();
  final doseTime = doseLog.scheduledTime.toLocal();
  final shouldDefer =
      doseLog.status != DoseStatus.upcoming || !doseTime.isAfter(nowLocal);
  final firstReminderAt = shouldDefer
      ? DateTime(
          nowLocal.year,
          nowLocal.month,
          nowLocal.day + 1,
          scheduledPlan.scheduledTime.hour,
          scheduledPlan.scheduledTime.minute,
        )
      : doseTime;
  final recurringReminder = DoseReminderPlan(
    id: scheduledPlan.id,
    userId: scheduledPlan.userId,
    medicineId: scheduledPlan.medicineId,
    slotIndex: scheduledPlan.slotIndex,
    scheduledTime: scheduledPlan.scheduledTime,
    medicineName: scheduledPlan.medicineName,
    dosage: scheduledPlan.dosage,
    foodInstruction: scheduledPlan.foodInstruction,
    isCritical: scheduledPlan.isCritical,
    firstReminderAt: firstReminderAt,
  );
  return DoseReminderReconciliationPlan(
    recurringReminder: recurringReminder,
    snoozeAt: doseLog.status == DoseStatus.snoozed ? doseTime : null,
  );
}

int? doseSlotIndexFromLog(DoseLog doseLog) {
  final prefix = '${doseLog.medicineId}_';
  if (!doseLog.id.startsWith(prefix)) return null;
  final separator = doseLog.id.lastIndexOf('_');
  if (separator <= prefix.length) return null;
  final slot = int.tryParse(doseLog.id.substring(separator + 1));
  return slot != null && slot >= 0 && slot <= 2 ? slot : null;
}

Future<void> schedulePlannedDoseReminders(
  List<Medicine> medicines,
  DateTime date,
  DoseReminderPlugin plugin, {
  required String userId,
}) async {
  for (final reminder in planDoseReminders(medicines, date, userId: userId)) {
    await plugin.schedule(reminder);
  }
}

int medicineReminderNotificationId(String medicineId, int slotIndex) {
  if (slotIndex < 0) {
    throw ArgumentError.value(slotIndex, 'slotIndex', 'Must be non-negative.');
  }

  var hash = 0x811c9dc5;
  for (final codeUnit in '$medicineId:dose:$slotIndex'.codeUnits) {
    hash = ((hash ^ codeUnit) * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}
