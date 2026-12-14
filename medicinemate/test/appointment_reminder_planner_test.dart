import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/appointment.dart';
import 'package:medicinemate/utils/appointment_reminder_planner.dart';

void main() {
  test('plans only enabled future reminders with stable UID-scoped IDs', () {
    final now = DateTime(2026, 12, 13, 9);
    final appointment = _appointment(
      id: 'checkup-1',
      dateTime: DateTime(2026, 12, 14, 12),
    );

    final first = planAppointmentReminders(
      [appointment],
      now,
      userId: 'user-a',
    );
    final retry = planAppointmentReminders(
      [appointment],
      now,
      userId: 'user-a',
    );
    final otherUser = planAppointmentReminders(
      [appointment],
      now,
      userId: 'user-b',
    );

    expect(first, hasLength(2));
    expect(first.map((plan) => plan.id), retry.map((plan) => plan.id));
    expect(
      first
          .map((plan) => plan.id)
          .toSet()
          .intersection(otherUser.map((plan) => plan.id).toSet()),
      isEmpty,
    );
    expect(first.map((plan) => plan.scheduledTime), [
      DateTime(2026, 12, 13, 12),
      DateTime(2026, 12, 14, 10),
    ]);
  });

  test('omits reminders disabled per appointment and past appointments', () {
    final now = DateTime(2026, 12, 13, 9);
    final appointment = _appointment(
      id: 'one-reminder',
      dateTime: DateTime(2026, 12, 13, 12),
      remind24Hours: false,
    );
    final past = _appointment(
      id: 'past',
      dateTime: now.subtract(const Duration(minutes: 1)),
    );

    final plans = planAppointmentReminders(
      [appointment, past],
      now,
      userId: 'user-a',
    );

    expect(plans, hasLength(1));
    expect(plans.single.reminderIndex, 1);
    expect(plans.single.scheduledTime, DateTime(2026, 12, 13, 10));
  });

  test('uses local timezone instants when computing reminder boundaries', () {
    final appointmentTime = DateTime.parse('2026-12-15T01:30:00+02:00');
    final reminderAt = appointmentTime.subtract(const Duration(hours: 2));
    final now = reminderAt.subtract(const Duration(minutes: 1));
    final plans = planAppointmentReminders(
      [
        _appointment(
          id: 'timezone',
          dateTime: appointmentTime,
          remind24Hours: false,
        ),
      ],
      now,
      userId: 'user-a',
    );

    expect(plans, hasLength(1));
    expect(plans.single.scheduledTime.isAtSameMomentAs(reminderAt), isTrue);
  });

  test('notification payload ownership is exact and malformed payloads fail closed', () {
    final payload = jsonEncode({
      'type': 'appointment',
      'userId': 'user-a',
      'appointmentId': 'checkup-1',
    });

    expect(appointmentReminderBelongsToUser(payload, 'user-a'), isTrue);
    expect(appointmentReminderBelongsToUser(payload, 'user-b'), isFalse);
    expect(appointmentReminderBelongsToUser('not-json', 'user-a'), isFalse);
    expect(appointmentReminderUserId('{"type":"appointment"}'), isNull);
  });
}

Appointment _appointment({
  required String id,
  required DateTime dateTime,
  bool remind24Hours = true,
  bool remind2Hours = true,
}) {
  return Appointment(
    id: id,
    doctorName: 'Dr. Example',
    reason: 'Checkup',
    dateTime: dateTime,
    location: 'Clinic',
    notes: '',
    remind24Hours: remind24Hours,
    remind2Hours: remind2Hours,
  );
}
