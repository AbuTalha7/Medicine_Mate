import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/appointment.dart';
import '../providers/appointment_provider.dart';
import '../services/notification_service.dart';
import '../widgets/appointment_card.dart';
import '../widgets/state_views.dart';
import '../utils/friendly_errors.dart';
import 'add_appointment_screen.dart';
import 'appointment_detail_screen.dart';

class AppointmentsScreen extends StatelessWidget {
  const AppointmentsScreen({super.key});

  Future<void> _addAppointment(BuildContext context) async {
    final result = await Navigator.push<AppointmentReminderSyncResult>(
      context,
      MaterialPageRoute(builder: (_) => const AddAppointmentScreen()),
    );
    if (result == null || !context.mounted) return;
    _showAppointmentResult(context, result, 'Appointment added');
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Appointments'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Past'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _AppointmentsList(
              showPast: false,
              onAddAppointment: () => _addAppointment(context),
            ),
            const _AppointmentsList(showPast: true),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _addAppointment(context),
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

class _AppointmentsList extends StatelessWidget {
  final bool showPast;
  final VoidCallback? onAddAppointment;

  const _AppointmentsList({required this.showPast, this.onAddAppointment});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppointmentProvider>(
      builder: (context, provider, _) {
        final now = DateTime.now();
        final appointments = provider.appointments
            .where(
              (appointment) => showPast
                  ? appointment.dateTime.isBefore(now)
                  : !appointment.dateTime.isBefore(now),
            )
            .toList();
        final children = <Widget>[];

        if (provider.isLoading) {
          children.add(
            const SizedBox(
              height: 240,
              child: LoadingView(message: 'Loading appointments'),
            ),
          );
        } else if (provider.error != null) {
          children.add(
            SizedBox(
              height: 250,
              child: ErrorView(
                message: loadingErrorMessage(
                  provider.error,
                  itemName: 'appointments',
                ),
                onRetry: () => provider.load(),
              ),
            ),
          );
        } else if (appointments.isEmpty) {
          children.add(
            SizedBox(
              height: 250,
              child: EmptyView(
                icon: Icons.event_busy_outlined,
                title: showPast
                    ? 'No past appointments'
                    : 'No upcoming appointments',
                message: showPast
                    ? 'Your completed appointments will appear here.'
                    : 'Schedule an appointment to keep track of your care.',
                actionLabel: showPast ? null : 'Add appointment',
                onAction: onAddAppointment,
              ),
            ),
          );
        } else {
          children.addAll(
            appointments.map(
              (appointment) =>
                  _AppointmentTile(appointment: appointment, past: showPast),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: provider.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            children: children,
          ),
        );
      },
    );
  }
}

class _AppointmentTile extends StatelessWidget {
  final Appointment appointment;
  final bool past;

  const _AppointmentTile({required this.appointment, required this.past});

  @override
  Widget build(BuildContext context) {
    final date = appointment.dateTime;
    final reminders = [
      if (appointment.remind24Hours) '24 hr',
      if (appointment.remind2Hours) '2 hr',
    ];
    final reminderLabel = reminders.isEmpty
        ? 'No reminders'
        : 'Reminder: ${reminders.join(' and ')} before';
    return AppointmentCard(
      day: date.day.toString().padLeft(2, '0'),
      month: _monthName(date.month),
      doctor: appointment.doctorName,
      specialty: appointment.reason,
      time: TimeOfDay.fromDateTime(date).format(context),
      location: appointment.location,
      past: past,
      reminderLabel: reminderLabel,
      onTap: () {
        Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AppointmentDetailScreen(appointment: appointment),
          ),
        );
      },
    );
  }

  String _monthName(int month) => const [
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ][month - 1];
}

void _showAppointmentResult(
  BuildContext context,
  AppointmentReminderSyncResult result,
  String successMessage,
) {
  final message = switch (result) {
    AppointmentReminderSyncResult.synchronized ||
    AppointmentReminderSyncResult.disabled => successMessage,
    AppointmentReminderSyncResult.permissionDenied =>
      '$successMessage, but notification permission is off.',
    AppointmentReminderSyncResult.unsupported =>
      '$successMessage; local reminders are not supported on this device.',
    AppointmentReminderSyncResult.accountChanged =>
      '$successMessage, but the account changed before reminders were updated.',
    AppointmentReminderSyncResult.failed =>
      '$successMessage, but its reminder could not be updated.',
  };
  final canRetry =
      result == AppointmentReminderSyncResult.failed ||
      result == AppointmentReminderSyncResult.permissionDenied;
  final messenger = ScaffoldMessenger.of(context);
  final provider = context.read<AppointmentProvider>();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      action: canRetry
          ? SnackBarAction(
              label: 'RETRY',
              onPressed: () async {
                final retryResult = await provider.retryReminderSync();
                if (!context.mounted) return;
                _showAppointmentResult(
                  context,
                  retryResult,
                  'Appointment reminders updated',
                );
              },
            )
          : null,
    ),
  );
}
