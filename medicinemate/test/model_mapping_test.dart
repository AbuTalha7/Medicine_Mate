import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/appointment.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/models/refill_record.dart';
import 'package:medicinemate/models/user_profile.dart';

void main() {
  group('round-trip mappings', () {
    test('Medicine', () {
      const medicine = Medicine(
        id: 'medicine-id',
        name: 'Panadol',
        dosage: '500 mg',
        frequency: 'Twice daily',
        time: '8:00 AM',
        foodInstruction: 'After food',
        category: 'Tablet',
        startDate: null,
        doseTimes: [TimeOfDay(hour: 8, minute: 0)],
        totalStock: 20,
        remainingStock: 12,
        lowStockThreshold: 5,
        isCritical: true,
        notes: 'Take with water',
        photoBase64: null,
      );

      expect(Medicine.fromMap(medicine.toMap()).toMap(), medicine.toMap());
    });

    test('Appointment', () {
      final appointment = Appointment(
        id: 'appointment-id',
        doctorName: 'Dr. Ali',
        reason: 'Review',
        dateTime: DateTime(2026, 12, 15, 10, 30),
        location: 'Clinic',
        notes: 'Bring records',
      );

      expect(
        Appointment.fromMap(appointment.toMap()).toMap(),
        appointment.toMap(),
      );
    });

    test('DoseLog', () {
      final doseLog = DoseLog(
        id: 'dose-id',
        medicineId: 'medicine-id',
        scheduledTime: DateTime(2026, 12, 15, 8),
        actualTime: DateTime(2026, 12, 15, 8, 5),
        status: DoseStatus.taken,
      );

      expect(DoseLog.fromMap(doseLog.toMap()).toMap(), doseLog.toMap());
    });

    test('RefillRecord', () {
      final refill = RefillRecord(
        id: 'refill-id',
        medicineId: 'medicine-id',
        quantityAdded: 10,
        date: DateTime(2026, 12, 15, 9),
        pharmacy: 'Local pharmacy',
      );

      expect(RefillRecord.fromMap(refill.toMap()).toMap(), refill.toMap());
    });

    test('UserProfile', () {
      const profile = UserProfile(
        name: 'Abu Talha',
        email: 'user@example.com',
        phone: '1234567890',
      );

      expect(UserProfile.fromMap(profile.toMap()).toMap(), profile.toMap());
    });
  });

  group('safe defaults', () {
    test('all models tolerate empty maps', () {
      expect(Medicine.fromMap({}).toMap(), {
        'id': '',
        'name': '',
        'dosage': '',
        'frequency': 'Once daily',
        'time': '',
        'foodInstruction': '',
        'category': 'Tablet',
        'startDate': null,
        'doseTimes': <Map<String, int>>[],
        'totalStock': 0,
        'remainingStock': 0,
        'lowStockThreshold': 10,
        'isCritical': false,
        'notes': '',
        'photoBase64': null,
      });
      expect(
        Appointment.fromMap({}).toMap(),
        containsPair(
          'dateTime',
          DateTime.fromMillisecondsSinceEpoch(0).toIso8601String(),
        ),
      );
      expect(
        DoseLog.fromMap({}).toMap(),
        containsPair('status', DoseStatus.upcoming.name),
      );
      expect(RefillRecord.fromMap({}).toMap()['quantityAdded'], 0);
      expect(UserProfile.fromMap({}).toMap(), {
        'name': '',
        'email': '',
        'phone': '',
      });
    });
  });

  test('Medicine accepts stock as int, double, and numeric string', () {
    for (final stock in [12, 12.5, '12']) {
      final medicine = Medicine.fromMap({
        'remainingStock': stock,
        'totalStock': stock,
      });
      expect(medicine.remainingStock, 12);
      expect(medicine.totalStock, 12);
    }
  });

  test('Medicine accepts Firestore Timestamp and document id override', () {
    final date = DateTime(2026, 12, 15, 8);
    final medicine = Medicine.fromMap({
      'id': 'map-id',
      'startDate': Timestamp.fromDate(date),
    }, id: 'document-id');

    expect(medicine.id, 'document-id');
    expect(medicine.startDate, date);
  });

  test('Medicine photo round-trips and old maps default to no photo', () {
    const withPhoto = Medicine(
      name: 'Vitamin D',
      dosage: '1000 IU',
      frequency: 'Once daily',
      time: '8:00 AM',
      foodInstruction: 'With food',
      remainingStock: 30,
      photoBase64: 'aGVsbG8=',
    );
    const withoutPhoto = Medicine(
      name: 'Vitamin D',
      dosage: '1000 IU',
      frequency: 'Once daily',
      time: '8:00 AM',
      foodInstruction: 'With food',
      remainingStock: 30,
    );

    expect(Medicine.fromMap(withPhoto.toMap()).toMap(), withPhoto.toMap());
    expect(Medicine.fromMap(withoutPhoto.toMap()).photoBase64, isNull);
    final oldMap = withoutPhoto.toMap()..remove('photoBase64');
    expect(Medicine.fromMap(oldMap).photoBase64, isNull);
    expect(withPhoto.copyWith(removePhoto: true).photoBase64, isNull);
  });

  test('DoseLog unknown status falls back to upcoming', () {
    final doseLog = DoseLog.fromMap({'status': 'unknown'});
    expect(doseLog.status, DoseStatus.upcoming);
  });
}
