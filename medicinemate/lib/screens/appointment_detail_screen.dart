import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/appointment.dart';
import '../providers/appointment_provider.dart';
import '../services/notification_service.dart';
import 'add_appointment_screen.dart';

class AppointmentDetailScreen extends StatefulWidget {
  final Appointment appointment;

  const AppointmentDetailScreen({super.key, required this.appointment});

  @override
  State<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState extends State<AppointmentDetailScreen> {
  late Appointment _appointment = widget.appointment;
  bool _isDeleting = false;

  Future<void> _editAppointment() async {
    final result = await Navigator.push<AppointmentReminderSyncResult>(
      context,
      MaterialPageRoute(
        builder: (_) => AddAppointmentScreen(appointment: _appointment),
      ),
    );
    if (result == null || !mounted) return;
    Appointment? updated;
    for (final item in context.read<AppointmentProvider>().appointments) {
      if (item.id == _appointment.id) {
        updated = item;
        break;
      }
    }
    final updatedAppointment = updated;
    if (updatedAppointment != null) {
      setState(() => _appointment = updatedAppointment);
    }
    _showResult(result, 'Appointment updated');
  }

  Future<void> _deleteAppointment() async {
    if (_isDeleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel appointment?'),
        content: const Text(
          'This appointment will be removed from your schedule.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep appointment'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cancel appointment'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<AppointmentProvider>();
    try {
      final result = await provider.delete(_appointment.id);
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(_resultMessage(result, 'Appointment canceled')),
          action: _retryAction(result, provider),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not cancel the appointment.')),
      );
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  void _showResult(AppointmentReminderSyncResult result, String success) {
    final provider = context.read<AppointmentProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_resultMessage(result, success)),
        action: _retryAction(result, provider),
      ),
    );
  }

  SnackBarAction? _retryAction(
    AppointmentReminderSyncResult result,
    AppointmentProvider provider,
  ) {
    if (result != AppointmentReminderSyncResult.failed &&
        result != AppointmentReminderSyncResult.permissionDenied) {
      return null;
    }
    return SnackBarAction(
      label: 'RETRY',
      onPressed: () async {
        final retryResult = await provider.retryReminderSync();
        if (!mounted) return;
        _showResult(retryResult, 'Appointment reminders updated');
      },
    );
  }

  String _resultMessage(
    AppointmentReminderSyncResult result,
    String successMessage,
  ) {
    return switch (result) {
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
  }

  @override
  Widget build(BuildContext context) {
    final dateTime = _appointment.dateTime;
    final reminderNames = [
      if (_appointment.remind24Hours) '24 hours before',
      if (_appointment.remind2Hours) '2 hours before',
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appointment details'),
        actions: [
          IconButton(
            tooltip: 'Edit appointment',
            onPressed: _editAppointment,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            _appointment.doctorName,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(_appointment.reason),
          const SizedBox(height: 20),
          _DetailRow(
            icon: Icons.calendar_today,
            label: MaterialLocalizations.of(context).formatFullDate(dateTime),
          ),
          _DetailRow(
            icon: Icons.access_time,
            label: TimeOfDay.fromDateTime(dateTime).format(context),
          ),
          if (_appointment.location.trim().isNotEmpty)
            _DetailRow(
              icon: Icons.location_on_outlined,
              label: _appointment.location,
            ),
          if (_appointment.notes.trim().isNotEmpty)
            _DetailRow(icon: Icons.notes, label: _appointment.notes),
          _DetailRow(
            icon: Icons.notifications_none,
            label: reminderNames.isEmpty
                ? 'No appointment reminders'
                : reminderNames.join(' and '),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _isDeleting ? null : _deleteAppointment,
            icon: const Icon(Icons.event_busy_outlined),
            label: const Text('Cancel appointment'),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _DetailRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}
