import 'package:flutter/material.dart';

import 'map_helpers.dart';

// toMap/fromMap convert between a Medicine and its Firestore document.
class Medicine {
  static const defaultLowStockThreshold = 10;

  final String id;
  final String name;
  final String dosage;
  final String frequency;
  final String time;
  final String foodInstruction;
  final String category;
  final DateTime? startDate;
  final List<TimeOfDay> doseTimes;
  final int totalStock;
  final int remainingStock;
  final int lowStockThreshold;
  final bool isCritical;
  final String notes;
  final String? photoBase64;

  const Medicine({
    this.id = '',
    required this.name,
    required this.dosage,
    required this.frequency,
    required this.time,
    required this.foodInstruction,
    required this.remainingStock,
    this.category = 'Tablet',
    this.startDate,
    this.doseTimes = const [],
    int? totalStock,
    this.lowStockThreshold = defaultLowStockThreshold,
    this.isCritical = false,
    this.notes = '',
    this.photoBase64,
  }) : totalStock = totalStock ?? remainingStock;

  void validateStockValues() {
    if (totalStock < 0 || remainingStock < 0 || remainingStock > totalStock) {
      throw ArgumentError(
        'Medicine stock must be non-negative and remaining stock cannot '
        'exceed total stock.',
      );
    }
    if (lowStockThreshold < 0) {
      throw ArgumentError.value(
        lowStockThreshold,
        'lowStockThreshold',
        'The low-stock threshold cannot be negative.',
      );
    }
  }

  Medicine copyWith({
    String? id,
    String? name,
    String? dosage,
    String? frequency,
    String? time,
    String? foodInstruction,
    String? category,
    DateTime? startDate,
    List<TimeOfDay>? doseTimes,
    int? totalStock,
    int? remainingStock,
    int? lowStockThreshold,
    bool? isCritical,
    String? notes,
    String? photoBase64,
    bool removePhoto = false,
  }) {
    return Medicine(
      id: id ?? this.id,
      name: name ?? this.name,
      dosage: dosage ?? this.dosage,
      frequency: frequency ?? this.frequency,
      time: time ?? this.time,
      foodInstruction: foodInstruction ?? this.foodInstruction,
      category: category ?? this.category,
      startDate: startDate ?? this.startDate,
      doseTimes: doseTimes ?? this.doseTimes,
      totalStock: totalStock ?? this.totalStock,
      remainingStock: remainingStock ?? this.remainingStock,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      isCritical: isCritical ?? this.isCritical,
      notes: notes ?? this.notes,
      photoBase64: removePhoto ? null : photoBase64 ?? this.photoBase64,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'dosage': dosage,
    'frequency': frequency,
    'time': time,
    'foodInstruction': foodInstruction,
    'category': category,
    'startDate': startDate?.toIso8601String(),
    'doseTimes': doseTimes.map(_timeToJson).toList(),
    'totalStock': totalStock,
    'remainingStock': remainingStock,
    'lowStockThreshold': lowStockThreshold,
    'isCritical': isCritical,
    'notes': notes,
    'photoBase64': photoBase64,
  };

  factory Medicine.fromMap(Map<String, dynamic> map, {String? id}) {
    final doseTimes =
        (map['doseTimes'] is List
                ? map['doseTimes'] as List
                : const <dynamic>[])
            .whereType<Map>()
            .map((item) => _timeFromMap(Map<String, dynamic>.from(item)))
            .toList();
    final storedRemainingStock = mapInt(map['remainingStock']);
    final remainingStock = storedRemainingStock < 0 ? 0 : storedRemainingStock;
    final storedTotalStock = map['totalStock'] == null
        ? remainingStock
        : mapInt(map['totalStock']);
    final totalStock = storedTotalStock < remainingStock
        ? remainingStock
        : storedTotalStock;
    final parsedLowStockThreshold = _parseThreshold(map['lowStockThreshold']);
    final lowStockThreshold =
        parsedLowStockThreshold ?? defaultLowStockThreshold;
    if (storedRemainingStock < 0 ||
        storedTotalStock < remainingStock ||
        (map['lowStockThreshold'] != null && parsedLowStockThreshold == null)) {
      debugPrint(
        'Invalid legacy medicine stock metadata was normalized to a safe '
        'baseline.',
      );
    }
    return Medicine(
      id: id ?? mapString(map['id']),
      name: mapString(map['name']),
      dosage: mapString(map['dosage']),
      frequency: mapString(map['frequency']).isEmpty
          ? 'Once daily'
          : mapString(map['frequency']),
      time: mapString(map['time']),
      foodInstruction: mapString(map['foodInstruction']),
      category: mapString(map['category']).isEmpty
          ? 'Tablet'
          : mapString(map['category']),
      startDate: mapDate(map['startDate']),
      doseTimes: doseTimes,
      totalStock: totalStock,
      remainingStock: remainingStock,
      lowStockThreshold: lowStockThreshold,
      isCritical: mapBool(map['isCritical']),
      notes: mapString(map['notes']),
      photoBase64: map['photoBase64'] is String
          ? map['photoBase64'] as String
          : null,
    );
  }

  static Map<String, dynamic> _timeToJson(TimeOfDay time) => {
    'hour': time.hour,
    'minute': time.minute,
  };

  static int? _parseThreshold(dynamic value) {
    if (value is int) return value < 0 ? null : value;
    if (value is num && value == value.toInt()) {
      final threshold = value.toInt();
      return threshold < 0 ? null : threshold;
    }
    if (value is String) {
      final threshold = int.tryParse(value.trim());
      return threshold == null || threshold < 0 ? null : threshold;
    }
    return null;
  }

  static TimeOfDay _timeFromMap(Map<String, dynamic> map) {
    return TimeOfDay(
      hour: mapInt(map['hour']).clamp(0, 23),
      minute: mapInt(map['minute']).clamp(0, 59),
    );
  }
}
