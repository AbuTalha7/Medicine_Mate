import '../models/dose_log.dart';
import '../models/medicine.dart';
import 'next_dose.dart';

List<DoseLog> generateDailyDoses(Medicine medicine, DateTime date) {
  final time = parseMedicineTime(medicine.time);
  if (time == null || medicine.id.isEmpty) return const [];

  final localDate = date.toLocal();
  final day = DateTime(localDate.year, localDate.month, localDate.day);
  final startDate = medicine.startDate?.toLocal();
  if (startDate != null &&
      day.isBefore(DateTime(startDate.year, startDate.month, startDate.day))) {
    return const [];
  }

  final frequency = medicine.frequency.trim().toLowerCase();
  final count = switch (frequency) {
    'once daily' || 'custom' => 1,
    'twice daily' => 2,
    'three times daily' => 3,
    _ => 0,
  };
  if (count == 0) return const [];

  final startMinutes = time.hour * 60 + time.minute;
  return List.generate(count, (slot) {
    final minutes = (startMinutes + slot * (24 ~/ count) * 60) % (24 * 60);
    final scheduledTime = DateTime(
      day.year,
      day.month,
      day.day,
      minutes ~/ 60,
      minutes % 60,
    );
    return DoseLog(
      id: doseLogIdForSlot(medicine.id, day, slot),
      medicineId: medicine.id,
      scheduledTime: scheduledTime,
      status: DoseStatus.upcoming,
    );
  });
}

String doseLogIdForSlot(String medicineId, DateTime date, int slotIndex) {
  if (slotIndex < 0) {
    throw ArgumentError.value(slotIndex, 'slotIndex', 'Must be non-negative.');
  }
  final day = DateTime(date.year, date.month, date.day);
  final dateId =
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
  return '${medicineId}_${dateId}_$slotIndex';
}
