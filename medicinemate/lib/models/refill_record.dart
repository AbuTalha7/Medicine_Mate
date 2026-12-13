import 'map_helpers.dart';

class RefillRecord {
  final String id;
  final String medicineId;
  final int quantityAdded;
  final DateTime date;
  final String pharmacy;

  const RefillRecord({
    required this.id,
    required this.medicineId,
    required this.quantityAdded,
    required this.date,
    required this.pharmacy,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'medicineId': medicineId,
    'quantityAdded': quantityAdded,
    'date': date.toIso8601String(),
    'pharmacy': pharmacy,
  };

  factory RefillRecord.fromMap(Map<String, dynamic> map, {String? id}) =>
      RefillRecord(
        id: id ?? mapString(map['id']),
        medicineId: mapString(map['medicineId']),
        quantityAdded: mapInt(map['quantityAdded']),
        date: mapDate(map['date']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        pharmacy: mapString(map['pharmacy']),
      );
}
