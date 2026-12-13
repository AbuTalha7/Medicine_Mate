import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/utils/next_dose.dart';

void main() {
  group('parseMedicineTime', () {
    test('parses AM and PM values', () {
      expect(parseMedicineTime('8:05 AM'), const TimeOfDay(hour: 8, minute: 5));
      expect(
        parseMedicineTime('8:05 PM'),
        const TimeOfDay(hour: 20, minute: 5),
      );
    });

    test('parses 24-hour values', () {
      expect(parseMedicineTime('08:00'), const TimeOfDay(hour: 8, minute: 0));
      expect(parseMedicineTime('23:45'), const TimeOfDay(hour: 23, minute: 45));
    });

    test('returns null for invalid text', () {
      expect(parseMedicineTime('later'), isNull);
      expect(parseMedicineTime('13:00 PM'), isNull);
      expect(parseMedicineTime('8:60 AM'), isNull);
    });
  });

  group('findNextDose', () {
    test('returns the soonest remaining dose today', () {
      final medicines = [
        _medicine('Morning', '8:00 AM'),
        _medicine('Afternoon', '1:30 PM'),
      ];

      final result = findNextDose(medicines, DateTime(2026, 12, 11, 9, 0));

      expect(result?.medicine.name, 'Afternoon');
      expect(result?.time, const TimeOfDay(hour: 13, minute: 30));
      expect(result?.isTomorrow, isFalse);
    });

    test(
      'returns tomorrow with the earliest time when nothing remains today',
      () {
        final medicines = [
          _medicine('Late', '10:00 PM'),
          _medicine('Early', '8:00 AM'),
          _medicine('Invalid', 'whenever'),
        ];

        final result = findNextDose(medicines, DateTime(2026, 12, 11, 23, 0));

        expect(result?.medicine.name, 'Early');
        expect(result?.time, const TimeOfDay(hour: 8, minute: 0));
        expect(result?.isTomorrow, isTrue);
      },
    );

    test('ignores invalid times and returns null when none are valid', () {
      expect(
        findNextDose([
          _medicine('Invalid', 'not a time'),
        ], DateTime(2026, 12, 11, 9, 0)),
        isNull,
      );
    });
  });
}

Medicine _medicine(String name, String time) {
  return Medicine(
    id: name.toLowerCase(),
    name: name,
    dosage: '10 mg',
    frequency: 'Once daily',
    time: time,
    foodInstruction: 'After food',
    remainingStock: 10,
  );
}
