import 'map_helpers.dart';

class Appointment {
  final String id;
  final String doctorName;
  final String reason;
  final DateTime dateTime;
  final String location;
  final String notes;

  const Appointment({
    required this.id,
    required this.doctorName,
    required this.reason,
    required this.dateTime,
    required this.location,
    required this.notes,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'doctorName': doctorName,
    'reason': reason,
    'dateTime': dateTime.toIso8601String(),
    'location': location,
    'notes': notes,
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
      );
}
