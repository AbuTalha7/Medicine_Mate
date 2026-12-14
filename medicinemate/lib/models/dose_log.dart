import 'map_helpers.dart';

enum DoseStatus { upcoming, taken, missed, skipped, snoozed }

class DoseLog {
  final String id;
  final String medicineId;
  final DateTime scheduledTime;
  final DateTime? actualTime;
  final DoseStatus status;

  const DoseLog({
    required this.id,
    required this.medicineId,
    required this.scheduledTime,
    this.actualTime,
    required this.status,
  });

  DoseLog copyWith({
    DateTime? actualTime,
    DoseStatus? status,
    DateTime? scheduledTime,
    bool clearActualTime = false,
  }) {
    return DoseLog(
      id: id,
      medicineId: medicineId,
      scheduledTime: scheduledTime ?? this.scheduledTime,
      actualTime: clearActualTime ? null : actualTime ?? this.actualTime,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'medicineId': medicineId,
    'scheduledTime': scheduledTime.toIso8601String(),
    'actualTime': actualTime?.toIso8601String(),
    'status': status.name,
  };

  factory DoseLog.fromMap(Map<String, dynamic> map, {String? id}) {
    final statusName = mapString(map['status']);
    final status =
        DoseStatus.values
            .where((value) => value.name == statusName)
            .firstOrNull ??
        DoseStatus.upcoming;
    return DoseLog(
      id: id ?? mapString(map['id']),
      medicineId: mapString(map['medicineId']),
      scheduledTime:
          mapDate(map['scheduledTime']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      actualTime: mapDate(map['actualTime']),
      status: status,
    );
  }
}

bool isValidDoseTransition(
  DoseLog current,
  DoseLog updated, {
  required int stockDelta,
}) {
  if (current.id != updated.id || current.medicineId != updated.medicineId) {
    return false;
  }

  // Open states may resolve; terminal states only reopen through Undo.
  final canTransition = switch (current.status) {
    DoseStatus.upcoming => const {
      DoseStatus.upcoming,
      DoseStatus.taken,
      DoseStatus.missed,
      DoseStatus.skipped,
      DoseStatus.snoozed,
    }.contains(updated.status),
    DoseStatus.snoozed => const {
      DoseStatus.upcoming,
      DoseStatus.taken,
      DoseStatus.missed,
      DoseStatus.skipped,
      DoseStatus.snoozed,
    }.contains(updated.status),
    DoseStatus.taken =>
      updated.status == DoseStatus.upcoming ||
          updated.status == DoseStatus.snoozed,
    DoseStatus.skipped =>
      updated.status == DoseStatus.upcoming ||
          updated.status == DoseStatus.snoozed,
    DoseStatus.missed => false,
  };
  if (!canTransition) return false;

  if (updated.status == DoseStatus.taken) {
    return stockDelta == -1 && updated.actualTime != null;
  }
  if (current.status == DoseStatus.taken) {
    return stockDelta == 1 && updated.actualTime == null;
  }
  return stockDelta == 0 && updated.actualTime == null;
}
