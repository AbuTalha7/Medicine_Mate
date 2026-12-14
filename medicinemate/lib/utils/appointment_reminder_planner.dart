import 'dart:convert';

import '../models/appointment.dart';

class AppointmentReminderPlan {
  final int id;
  final String userId;
  final String appointmentId;
  final int reminderIndex;
  final DateTime scheduledTime;
  final String title;
  final String body;

  const AppointmentReminderPlan({
    required this.id,
    required this.userId,
    required this.appointmentId,
    required this.reminderIndex,
    required this.scheduledTime,
    required this.title,
    required this.body,
  });
}

List<AppointmentReminderPlan> planAppointmentReminders(
  List<Appointment> appointments,
  DateTime now, {
  required String userId,
}) {
  if (userId.trim().isEmpty) {
    throw ArgumentError.value(userId, 'userId', 'A user ID is required.');
  }

  final localNow = now.toLocal();
  final plans = <AppointmentReminderPlan>[];
  for (final appointment in appointments) {
    final dateTime = appointment.dateTime.toLocal();
    if (!dateTime.isAfter(localNow)) continue;

    final reminders = <(int, Duration, String, bool)>[
      (
        0,
        const Duration(hours: 24),
        'Appointment tomorrow',
        appointment.remind24Hours,
      ),
      (
        1,
        const Duration(hours: 2),
        'Appointment in 2 hours',
        appointment.remind2Hours,
      ),
    ];
    for (final (index, offset, title, enabled) in reminders) {
      final reminderTime = dateTime.subtract(offset);
      if (!enabled || !reminderTime.isAfter(localNow)) continue;
      plans.add(
        AppointmentReminderPlan(
          id: appointmentReminderNotificationId(userId, appointment.id, index),
          userId: userId,
          appointmentId: appointment.id,
          reminderIndex: index,
          scheduledTime: reminderTime,
          title: title,
          body: '${appointment.doctorName} • ${appointment.reason}',
        ),
      );
    }
  }
  return plans;
}

int appointmentReminderNotificationId(
  String userId,
  String appointmentId,
  int reminderIndex,
) {
  if (userId.trim().isEmpty || appointmentId.trim().isEmpty) {
    throw ArgumentError('User and appointment IDs are required.');
  }
  if (reminderIndex < 0) {
    throw ArgumentError.value(
      reminderIndex,
      'reminderIndex',
      'Must be non-negative.',
    );
  }
  return _stableHash('$userId:$appointmentId:appointment:$reminderIndex');
}

int legacyAppointmentReminderNotificationId(
  String appointmentId,
  int reminderIndex,
) {
  if (reminderIndex < 0) {
    throw ArgumentError.value(
      reminderIndex,
      'reminderIndex',
      'Must be non-negative.',
    );
  }
  return _stableHash('$appointmentId:appointment:$reminderIndex');
}

String? appointmentReminderUserId(String? payload) {
  if (payload == null || payload.isEmpty) return null;
  try {
    final value = jsonDecode(payload);
    if (value is! Map ||
        value['type'] != 'appointment' ||
        value['userId'] is! String) {
      return null;
    }
    final userId = (value['userId'] as String).trim();
    return userId.isEmpty ? null : userId;
  } on FormatException {
    return null;
  }
}

bool appointmentReminderBelongsToUser(String? payload, String userId) =>
    userId.trim().isNotEmpty && appointmentReminderUserId(payload) == userId;

int _stableHash(String value) {
  var hash = 0x811c9dc5;
  for (final codeUnit in value.codeUnits) {
    hash = ((hash ^ codeUnit) * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}
