import 'map_helpers.dart';

class Prescription {
  final String id;
  final String title;
  final String doctorName;
  final DateTime date;
  final String notes;
  final List<String> medicineIds;
  final DateTime createdAt;
  final String? thumbBase64;
  final String? storagePath;
  final String? storageContentType;

  const Prescription({
    required this.id,
    required this.title,
    required this.doctorName,
    required this.date,
    required this.notes,
    this.medicineIds = const [],
    required this.createdAt,
    this.thumbBase64,
    this.storagePath,
    this.storageContentType,
  });

  Prescription copyWith({
    String? id,
    String? title,
    String? doctorName,
    DateTime? date,
    String? notes,
    List<String>? medicineIds,
    DateTime? createdAt,
    String? thumbBase64,
    String? storagePath,
    String? storageContentType,
    bool removeThumbnail = false,
    bool removeStoragePath = false,
    bool removeStorageContentType = false,
  }) => Prescription(
    id: id ?? this.id,
    title: title ?? this.title,
    doctorName: doctorName ?? this.doctorName,
    date: date ?? this.date,
    notes: notes ?? this.notes,
    medicineIds: medicineIds ?? this.medicineIds,
    createdAt: createdAt ?? this.createdAt,
    thumbBase64: removeThumbnail ? null : thumbBase64 ?? this.thumbBase64,
    storagePath: removeStoragePath ? null : storagePath ?? this.storagePath,
    storageContentType: removeStorageContentType
        ? null
        : storageContentType ?? this.storageContentType,
  );

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'title': title,
      'doctorName': doctorName,
      'date': date.toIso8601String(),
      'notes': notes,
      'medicineIds': medicineIds,
      'createdAt': createdAt.toIso8601String(),
      'thumbBase64': thumbBase64,
    };
    if (storagePath != null) map['storagePath'] = storagePath;
    if (storageContentType != null) {
      map['storageContentType'] = storageContentType;
    }
    return map;
  }

  factory Prescription.fromMap(Map<String, dynamic> map, {String? id}) {
    final rawMedicineIds = map['medicineIds'];
    return Prescription(
      id: id ?? mapString(map['id']),
      title: mapString(map['title']),
      doctorName: mapString(map['doctorName']),
      date: mapDate(map['date']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      notes: mapString(map['notes']),
      medicineIds: rawMedicineIds is List
          ? rawMedicineIds.whereType<String>().toList()
          : const [],
      createdAt:
          mapDate(map['createdAt']) ??
          mapDate(map['date']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      thumbBase64: map['thumbBase64'] is String
          ? map['thumbBase64'] as String
          : null,
      storagePath: map['storagePath'] is String
          ? map['storagePath'] as String
          : null,
      storageContentType: map['storageContentType'] is String
          ? map['storageContentType'] as String
          : null,
    );
  }
}
