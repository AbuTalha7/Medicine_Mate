import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/appointment_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/preferences_service.dart';
import '../utils/in_app_notifications.dart';
import '../screens/notifications_screen.dart';

class NotificationBadgeButton extends StatefulWidget {
  const NotificationBadgeButton({super.key});

  @override
  State<NotificationBadgeButton> createState() =>
      _NotificationBadgeButtonState();
}

class _NotificationBadgeButtonState extends State<NotificationBadgeButton> {
  final _preferences = PreferencesService();
  Set<String> _readIds = {};
  bool _includeRefills = true;
  bool _includeAppointments = false;
  bool _preferencesLoaded = false;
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
        _preferencesLoaded = true;
      });
    } catch (error) {
      debugPrint('Loading notification badge preferences failed: $error');
    }
  }

  void _openNotifications() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer3<MedicineProvider, DoseProvider, AppointmentProvider>(
      builder: (context, medicines, doses, appointments, _) {
        var unreadCount = 0;
        if (_preferencesLoaded &&
            !medicines.isLoading &&
            !doses.isLoading &&
            !appointments.isLoading) {
          final notifications = buildInAppNotifications(
            medicines: medicines.medicines,
            doseLogs: doses.history,
            appointments: appointments.appointments,
            refills: medicines.refillRecords,
            now: DateTime.now(),
            includeAppointmentReminders: _includeAppointments,
            includeRefillAlerts: _includeRefills,
          );
          unreadCount = notifications
              .where((notification) => !_readIds.contains(notification.id))
              .length;
        }

        return IconButton(
          tooltip: unreadCount == 0
              ? 'Notifications'
              : 'Notifications, $unreadCount unread',
          onPressed: _openNotifications,
          icon: unreadCount == 0
              ? const Icon(Icons.notifications_none)
              : Badge(
                  label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
                  child: const Icon(Icons.notifications),
                ),
        );
      },
    );
  }
}
