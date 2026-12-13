import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/appointment.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/models/refill_record.dart';
import 'package:medicinemate/utils/in_app_notifications.dart';

void main() {
  final now = DateTime(2026, 12, 13, 12);
  final medicine = Medicine(
    id: 'med-1',
    name: 'Panadol',
    dosage: '500 mg',
    frequency: 'Once daily',
    time: '8:00 AM',
    foodInstruction: 'After food',
    remainingStock: 2,
    lowStockThreshold: 5,
  );

  test(
    'builds each notification type with stable IDs and newest-first order',
    () {
      final notifications = buildInAppNotifications(
        medicines: [medicine],
        doseLogs: _streakLogs(now, endsYesterday: true)
          ..add(_log('missed', now, DoseStatus.missed)),
        appointments: [
          Appointment(
            id: 'appt-1',
            doctorName: 'Dr. Ali',
            reason: 'Check-up',
            dateTime: now.add(const Duration(hours: 24)),
            location: '',
            notes: '',
          ),
        ],
        refills: [
          RefillRecord(
            id: 'refill-1',
            medicineId: medicine.id,
            quantityAdded: 30,
            date: now.subtract(const Duration(days: 1)),
            pharmacy: '',
          ),
        ],
        now: now,
      );

      expect(
        notifications.map((item) => item.type).toSet(),
        InAppNotificationType.values.toSet(),
      );
      expect(notifications.map((item) => item.id), [
        'appointment:appt-1',
        'low-stock:med-1',
        'missed-dose:missed',
        'streak:3',
        'refill:refill-1',
      ]);
      expect(
        notifications.first.title,
        contains('Upcoming appointment: Dr. Ali'),
      );
      expect(notifications.last.title, 'Refill added: Panadol +30');
      final secondBuild = buildInAppNotifications(
        medicines: [medicine],
        doseLogs: _streakLogs(now, endsYesterday: true)
          ..add(_log('missed', now, DoseStatus.missed)),
        appointments: [
          Appointment(
            id: 'appt-1',
            doctorName: 'Dr. Ali',
            reason: 'Check-up',
            dateTime: now.add(const Duration(hours: 24)),
            location: '',
            notes: '',
          ),
        ],
        refills: [
          RefillRecord(
            id: 'refill-1',
            medicineId: medicine.id,
            quantityAdded: 30,
            date: now.subtract(const Duration(days: 1)),
            pharmacy: '',
          ),
        ],
        now: now,
      );
      expect(
        secondBuild.map((item) => item.id),
        notifications.map((item) => item.id),
      );
    },
  );

  test('includes appointments through 48 hours but not after', () {
    final notifications = buildInAppNotifications(
      medicines: const [],
      doseLogs: const [],
      appointments: [
        _appointment('in-window', now.add(const Duration(hours: 48))),
        _appointment(
          'out-of-window',
          now.add(const Duration(hours: 48, minutes: 1)),
        ),
      ],
      refills: const [],
      now: now,
    );

    expect(notifications.map((item) => item.id), ['appointment:in-window']);
  });

  test('only includes active conditions and reached streak milestones', () {
    final staleMissed = _log(
      'stale-missed',
      now.subtract(const Duration(days: 4)),
      DoseStatus.missed,
    );
    final upcoming = _log(
      'upcoming',
      now.add(const Duration(hours: 1)),
      DoseStatus.upcoming,
    );
    final notifications = buildInAppNotifications(
      medicines: [medicine.copyWith(remainingStock: 20)],
      doseLogs: [staleMissed, upcoming, ..._streakLogs(now, days: 2)],
      appointments: [_appointment('late', now.add(const Duration(hours: 49)))],
      refills: [
        RefillRecord(
          id: 'old-refill',
          medicineId: medicine.id,
          quantityAdded: 30,
          date: now.subtract(const Duration(days: 8)),
          pharmacy: '',
        ),
      ],
      now: now,
    );

    expect(notifications, isEmpty);
  });

  test('uses the highest reached streak milestone only', () {
    final notifications = buildInAppNotifications(
      medicines: const [],
      doseLogs: _streakLogs(now, days: 8),
      appointments: const [],
      refills: const [],
      now: now,
    );

    expect(
      notifications.where((item) => item.type == InAppNotificationType.streak),
      hasLength(1),
    );
    expect(notifications.single.id, 'streak:7');
  });

  test('settings can suppress appointment and refill notifications', () {
    final notifications = buildInAppNotifications(
      medicines: const [],
      doseLogs: const [],
      appointments: [_appointment('appt', now.add(const Duration(hours: 1)))],
      refills: [
        RefillRecord(
          id: 'refill',
          medicineId: 'med-1',
          quantityAdded: 5,
          date: now,
          pharmacy: '',
        ),
      ],
      now: now,
      includeAppointmentReminders: false,
      includeRefillAlerts: false,
    );

    expect(notifications, isEmpty);
  });
}

Appointment _appointment(String id, DateTime date) => Appointment(
  id: id,
  doctorName: 'Dr. Ali',
  reason: 'Check-up',
  dateTime: date,
  location: '',
  notes: '',
);

List<DoseLog> _streakLogs(
  DateTime now, {
  int days = 3,
  bool endsYesterday = false,
}) {
  return [
    for (var daysAgo = days - 1; daysAgo >= 0; daysAgo--)
      _log(
        'taken-$daysAgo',
        DateTime(
          now.year,
          now.month,
          now.day - daysAgo - (endsYesterday ? 1 : 0),
          8,
        ),
        DoseStatus.taken,
      ),
  ];
}

DoseLog _log(String id, DateTime time, DoseStatus status) =>
    DoseLog(id: id, medicineId: 'med-1', scheduledTime: time, status: status);
