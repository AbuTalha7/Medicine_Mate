import 'package:cloud_firestore/cloud_firestore.dart';

String mapString(dynamic value) => value is String ? value : '';

int mapInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}

bool mapBool(dynamic value) => value is bool ? value : false;

DateTime? mapDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
