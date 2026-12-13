import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../providers/appointment_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/preferences_service.dart';
import '../utils/friendly_errors.dart';
import '../utils/in_app_notifications.dart';
import '../widgets/state_views.dart';
import 'appointments_screen.dart';
import 'inventory_screen.dart';
import 'medicine_detail_screen.dart';
import 'streaks_badges_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _preferences = PreferencesService();
  Set<String> _readIds = {};
  bool _includeRefills = true;
  bool _includeAppointments = false;
  bool _loadingPreferences = true;
  String? _preferencesError;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    PreferencesService.notificationPreferencesRevision.addListener(
      _loadPreferences,
    );
    unawaited(_loadPreferences());
  }

  @override
  void dispose() {
    PreferencesService.notificationPreferencesRevision.removeListener(
      _loadPreferences,
    );
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        _loadingPreferences = true;
        _preferencesError = null;
      });
    }
    try {
      final readIds = await _preferences.loadReadNotificationIds();
      final includeRefills = await _preferences.loadRefillAlertsEnabled();
      final includeAppointments = await _preferences
          .loadAppointmentRemindersEnabled();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _readIds = readIds;
        _includeRefills = includeRefills;
        _includeAppointments = includeAppointments;
        _loadingPreferences = false;
      });
    } catch (error) {
      debugPrint('Loading notification preferences failed: $error');
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _preferencesError = 'Could not load notification preferences.';
        _loadingPreferences = false;
      });
    }
  }

  Future<void> _refresh() async {
    await Future.wait([
      context.read<MedicineProvider>().load(),
      context.read<DoseProvider>().load(),
      context.read<AppointmentProvider>().load(),
      _loadPreferences(),
    ]);
  }

  List<InAppNotification> _notifications({
    required MedicineProvider medicines,
    required DoseProvider doses,
    required AppointmentProvider appointments,
  }) {
    return buildInAppNotifications(
      medicines: medicines.medicines,
      doseLogs: doses.history,
      appointments: appointments.appointments,
      refills: medicines.refillRecords,
      now: DateTime.now(),
      includeAppointmentReminders: _includeAppointments,
      includeRefillAlerts: _includeRefills,
    );
  }

  Future<void> _markRead(Iterable<String> ids) async {
    final updated = {..._readIds, ...ids};
    try {
      await _preferences.saveReadNotificationIds(updated);
      if (mounted) setState(() => _readIds = updated);
    } catch (error) {
      debugPrint('Saving notification read status failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update notification status.')),
      );
    }
  }

  Future<void> _markAllRead() async {
    final notifications = _notifications(
      medicines: context.read<MedicineProvider>(),
      doses: context.read<DoseProvider>(),
      appointments: context.read<AppointmentProvider>(),
    );
    await _markRead(notifications.map((notification) => notification.id));
  }

  Future<void> _openNotification(
    InAppNotification notification,
    MedicineProvider medicines,
  ) async {
    await _markRead([notification.id]);
    if (!mounted) return;
    switch (notification.type) {
      case InAppNotificationType.missedDose:
        final medicine = notification.medicineId == null
            ? null
            : medicines.findById(notification.medicineId!);
        _openMedicine(medicine);
      case InAppNotificationType.lowStock:
      case InAppNotificationType.refill:
        _openInventory();
      case InAppNotificationType.appointment:
        Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const AppointmentsScreen()),
        );
      case InAppNotificationType.streak:
        Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const StreaksBadgesScreen()),
        );
    }
  }

  void _openMedicine(Medicine? medicine) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => medicine == null
            ? const InventoryScreen()
            : MedicineDetailScreen(medicine: medicine),
      ),
    );
  }

  void _openInventory() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const InventoryScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          Consumer3<MedicineProvider, DoseProvider, AppointmentProvider>(
            builder: (context, medicines, doses, appointments, _) {
              final notifications = _notifications(
                medicines: medicines,
                doses: doses,
                appointments: appointments,
              );
              final hasUnread = notifications.any(
                (notification) => !_readIds.contains(notification.id),
              );
              return TextButton(
                onPressed: hasUnread ? _markAllRead : null,
                child: const Text('Mark all read'),
              );
            },
          ),
        ],
      ),
      body: Consumer3<MedicineProvider, DoseProvider, AppointmentProvider>(
        builder: (context, medicines, doses, appointments, _) {
          final notifications = _notifications(
            medicines: medicines,
            doses: doses,
            appointments: appointments,
          );
          final isLoading =
              _loadingPreferences ||
              medicines.isLoading ||
              doses.isLoading ||
              appointments.isLoading;
          final error =
              _preferencesError ??
              (medicines.error != null
                  ? loadingErrorMessage(
                      medicines.error,
                      itemName: 'notifications',
                    )
                  : medicines.refillError != null
                  ? loadingErrorMessage(
                      medicines.refillError,
                      itemName: 'notifications',
                    )
                  : doses.error != null
                  ? loadingErrorMessage(doses.error, itemName: 'notifications')
                  : appointments.error != null
                  ? loadingErrorMessage(
                      appointments.error,
                      itemName: 'notifications',
                    )
                  : null);
          final Widget state = isLoading
              ? const LoadingView(message: 'Loading notifications')
              : error != null
              ? ErrorView(message: error, onRetry: _refresh)
              : notifications.isEmpty
              ? const EmptyView(
                  icon: Icons.notifications_none,
                  title: "You're all caught up",
                  message: 'No recent notifications.',
                )
              : _NotificationList(
                  notifications: notifications,
                  readIds: _readIds,
                  onTap: (notification) =>
                      _openNotification(notification, medicines),
                );

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 24),
              children: [SizedBox(height: 400, child: state)],
            ),
          );
        },
      ),
    );
  }
}

class _NotificationList extends StatelessWidget {
  final List<InAppNotification> notifications;
  final Set<String> readIds;
  final ValueChanged<InAppNotification> onTap;

  const _NotificationList({
    required this.notifications,
    required this.readIds,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: notifications.map((notification) {
        final unread = !readIds.contains(notification.id);
        final (icon, color) = _notificationAppearance(notification.type);
        final scheduled = notification.createdAt.toLocal();
        final time = MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(scheduled));
        final date = MaterialLocalizations.of(context)
            .formatMediumDate(scheduled);
        return Card(
          color: unread
              ? Theme.of(context).colorScheme.primaryContainer
                    .withValues(alpha: 0.35)
              : null,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(icon, color: color),
            ),
            title: Row(
              children: [
                Expanded(child: Text(notification.title)),
                if (unread)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.circle, size: 9, color: Colors.teal),
                  ),
              ],
            ),
            subtitle: Text('$date • $time'),
            onTap: () => onTap(notification),
          ),
        );
      }).toList(),
    );
  }
}

(IconData, Color) _notificationAppearance(InAppNotificationType type) {
  return switch (type) {
    InAppNotificationType.missedDose => (Icons.warning_amber, Colors.red),
    InAppNotificationType.lowStock => (Icons.inventory_2, Colors.orange),
    InAppNotificationType.appointment => (Icons.event, Colors.blue),
    InAppNotificationType.streak => (Icons.local_fire_department, Colors.teal),
    InAppNotificationType.refill => (Icons.medication, Colors.purple),
  };
}
