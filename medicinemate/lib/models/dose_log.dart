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
