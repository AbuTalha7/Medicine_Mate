import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/refill_record.dart';
import 'dose_stats.dart';

enum InAppNotificationType {
  missedDose,
  lowStock,
  appointment,
  streak,
  refill,
}

class InAppNotification {
  final String id;
  final InAppNotificationType type;
  final String title;
  final DateTime createdAt;
  final String? medicineId;
  final String? appointmentId;

  const InAppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.createdAt,
    this.medicineId,
    this.appointmentId,
  });
}

List<InAppNotification> buildInAppNotifications({
  required List<Medicine> medicines,
  required List<DoseLog> doseLogs,
  required List<Appointment> appointments,
  required List<RefillRecord> refills,
  required DateTime now,
  bool includeAppointmentReminders = true,
  bool includeRefillAlerts = true,
}) {
  final localNow = now.toLocal();
  final medicineById = {for (final medicine in medicines) medicine.id: medicine};
  final notifications = <InAppNotification>[];
  final missedSince = localNow.subtract(const Duration(days: 3));
  for (final log in doseLogs) {
    final scheduled = log.scheduledTime.toLocal();
    if (log.status != DoseStatus.missed ||
        scheduled.isBefore(missedSince) ||
        scheduled.isAfter(localNow)) {
      continue;
    }
    final medicine = medicineById[log.medicineId];
    notifications.add(
      InAppNotification(
        id: 'missed-dose:${log.id}',
        type: InAppNotificationType.missedDose,
        title:
            'Dose missed: ${medicine?.name ?? 'Deleted medicine'} at ${_formatTime(scheduled)}',
        createdAt: scheduled,
        medicineId: log.medicineId,
      ),
    );
  }

  for (final medicine in medicines) {
    if (medicine.remainingStock <= medicine.lowStockThreshold) {
      notifications.add(
        InAppNotification(
          id: 'low-stock:${medicine.id}',
          type: InAppNotificationType.lowStock,
          title: 'Low stock: ${medicine.name} has ${medicine.remainingStock} left',
          createdAt: localNow,
          medicineId: medicine.id,
        ),
      );
    }
  }

  if (includeAppointmentReminders) {
    final appointmentLimit = localNow.add(const Duration(hours: 48));
    for (final appointment in appointments) {
      final date = appointment.dateTime.toLocal();
      if (date.isAfter(localNow) && !date.isAfter(appointmentLimit)) {
        notifications.add(
          InAppNotification(
            id: 'appointment:${appointment.id}',
            type: InAppNotificationType.appointment,
            title:
                'Upcoming appointment: ${appointment.doctorName}, ${_formatDateTime(date)}',
            createdAt: date,
            appointmentId: appointment.id,
          ),
        );
      }
    }
  }

  final streak = currentStreak(doseLogs, now: localNow);
  final milestone = [30, 14, 7, 3].firstWhere(
    (days) => streak >= days,
    orElse: () => 0,
  );
  if (milestone > 0) {
    notifications.add(
      InAppNotification(
        id: 'streak:$milestone',
        type: InAppNotificationType.streak,
        title: 'Streak: you reached $milestone days',
        createdAt: localNow,
      ),
    );
  }

  if (includeRefillAlerts) {
    final refilledSince = localNow.subtract(const Duration(days: 7));
    for (final refill in refills) {
      final date = refill.date.toLocal();
      if (date.isBefore(refilledSince) || date.isAfter(localNow)) continue;
      final name = medicineById[refill.medicineId]?.name ?? 'Deleted medicine';
      notifications.add(
        InAppNotification(
          id: 'refill:${refill.id}',
          type: InAppNotificationType.refill,
          title: 'Refill added: $name +${refill.quantityAdded}',
          createdAt: date,
          medicineId: refill.medicineId,
        ),
      );
    }
  }

  notifications.sort((first, second) {
    final timeOrder = second.createdAt.compareTo(first.createdAt);
    return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
  });
  return notifications;
}

String _formatTime(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  return '$hour:${date.minute.toString().padLeft(2, '0')} '
      '${date.hour < 12 ? 'AM' : 'PM'}';
}

String _formatDateTime(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year} at ${_formatTime(date)}';
}
