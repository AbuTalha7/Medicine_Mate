import 'map_helpers.dart';

class Appointment {
  final String id;
  final String doctorName;
  final String reason;
  final DateTime dateTime;
  final String location;
  final String notes;
  final bool remind24Hours;
  final bool remind2Hours;

  const Appointment({
    required this.id,
    required this.doctorName,
    required this.reason,
    required this.dateTime,
    required this.location,
    required this.notes,
    this.remind24Hours = true,
    this.remind2Hours = true,
  });

  void validateForSave({required DateTime now, Appointment? existing}) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'An appointment ID is required.');
    }
    if (doctorName.trim().isEmpty) {
      throw ArgumentError.value(
        doctorName,
        'doctorName',
        'A doctor name is required.',
      );
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'A reason is required.');
    }
    if (!dateTime.isAfter(now) &&
        (existing == null ||
            existing.dateTime.isAfter(now) ||
            !dateTime.isAtSameMomentAs(existing.dateTime))) {
      throw ArgumentError.value(
        dateTime,
        'dateTime',
        'A new or rescheduled appointment must be in the future.',
      );
    }
  }

  Appointment copyWith({
    String? id,
    String? doctorName,
    String? reason,
    DateTime? dateTime,
    String? location,
    String? notes,
    bool? remind24Hours,
    bool? remind2Hours,
  }) {
    return Appointment(
      id: id ?? this.id,
      doctorName: doctorName ?? this.doctorName,
      reason: reason ?? this.reason,
      dateTime: dateTime ?? this.dateTime,
      location: location ?? this.location,
      notes: notes ?? this.notes,
      remind24Hours: remind24Hours ?? this.remind24Hours,
      remind2Hours: remind2Hours ?? this.remind2Hours,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'doctorName': doctorName,
    'reason': reason,
    'dateTime': dateTime.toIso8601String(),
    'location': location,
    'notes': notes,
    'remind24Hours': remind24Hours,
    'remind2Hours': remind2Hours,
  };

  factory Appointment.fromMap(Map<String, dynamic> map, {String? id}) =>
      Appointment(
        id: id ?? mapString(map['id']),
        doctorName: mapString(map['doctorName']),
        reason: mapString(map['reason']),
        dateTime:
            mapDate(map['dateTime']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        location: mapString(map['location']),
        notes: mapString(map['notes']),
        remind24Hours: map['remind24Hours'] is bool
            ? map['remind24Hours'] as bool
            : true,
        remind2Hours: map['remind2Hours'] is bool
            ? map['remind2Hours'] as bool
            : true,
      );
}
