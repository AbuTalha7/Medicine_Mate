import '../models/medicine.dart';
import 'dose_schedule.dart';

class DoseReminderPlan {
  final int id;
  final String medicineId;
  final int slotIndex;
  final DateTime scheduledTime;
  final String medicineName;
  final String dosage;
  final String foodInstruction;
  final bool isCritical;

  const DoseReminderPlan({
    required this.id,
    required this.medicineId,
    required this.slotIndex,
    required this.scheduledTime,
    required this.medicineName,
    required this.dosage,
    required this.foodInstruction,
    required this.isCritical,
  });

  String get title => 'Time for $medicineName';
  String get body => '$dosage • $foodInstruction';
}

abstract interface class DoseReminderPlugin {
  Future<void> schedule(DoseReminderPlan reminder);
}

List<DoseReminderPlan> planDoseReminders(
  List<Medicine> medicines,
  DateTime date,
) {
  final plans = <DoseReminderPlan>[];
  for (final medicine in medicines) {
    final doses = generateDailyDoses(medicine, date);
    for (var slot = 0; slot < doses.length; slot++) {
      plans.add(
        DoseReminderPlan(
          id: medicineReminderNotificationId(medicine.id, slot),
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

Future<void> schedulePlannedDoseReminders(
  List<Medicine> medicines,
  DateTime date,
  DoseReminderPlugin plugin,
) async {
  for (final reminder in planDoseReminders(medicines, date)) {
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
