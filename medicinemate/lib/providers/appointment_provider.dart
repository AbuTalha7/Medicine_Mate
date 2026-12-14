import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/appointment.dart';
import '../repositories/medicine_repository.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';

class AppointmentProvider extends ChangeNotifier {
  final MedicineRepository repository;
  final AppointmentReminderCoordinator _reminders;
  final PreferencesService _preferences;
  final DateTime Function() _now;
  List<Appointment> _appointments = [];
  final List<Appointment> _removedAppointmentsPendingCleanup = [];
  bool isLoading = true;
  String? error;
  String? reminderError;
  String? _loadedUserId;
  int _loadGeneration = 0;

  AppointmentProvider(
    this.repository, {
    AppointmentReminderCoordinator? reminders,
    PreferencesService? preferences,
    DateTime Function()? now,
  }) : _reminders = reminders ?? NotificationService.instance,
       _preferences = preferences ?? PreferencesService(),
       _now = now ?? DateTime.now {
    unawaited(load());
  }

  List<Appointment> get appointments => List.unmodifiable(_appointments);

  List<Appointment> get upcoming =>
      _sorted(_appointments.where((item) => !item.dateTime.isBefore(_now())));

  List<Appointment> get past =>
      _sorted(_appointments.where((item) => item.dateTime.isBefore(_now())));

  Future<void> load() async {
    final generation = ++_loadGeneration;
    var shouldReconcileReminders = false;
    isLoading = true;
    notifyListeners();
    try {
      final loadedAppointments = await repository.getAppointments();
      if (generation != _loadGeneration) return;
      _appointments = loadedAppointments;
      error = null;
      shouldReconcileReminders = true;
    } catch (exception) {
      if (generation != _loadGeneration) return;
      debugPrint('Loading appointments failed: ${exception.runtimeType}');
      error = exception.toString();
    } finally {
      if (generation == _loadGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
    if (shouldReconcileReminders && _loadedUserId != null) {
      await reconcileReminders();
    }
  }

  void reloadForUser(String? userId) {
    if (_loadedUserId == userId) return;
    final previousUserId = _loadedUserId;
    final previousAppointments = [
      ..._appointments,
      ..._removedAppointmentsPendingCleanup,
    ];
    _loadedUserId = userId;
    _loadGeneration++;
    _appointments = [];
    _removedAppointmentsPendingCleanup.clear();
    isLoading = true;
    reminderError = null;
    notifyListeners();
    if (previousUserId != null) {
      unawaited(
        _cancelPreviousAccountReminders(previousAppointments, previousUserId),
      );
    }
    scheduleMicrotask(() => unawaited(load()));
  }

  Future<AppointmentReminderSyncResult> add(Appointment appointment) async {
    final userId = _requireUserId();
    appointment.validateForSave(now: _now());
    if (_appointments.any((item) => item.id == appointment.id)) {
      throw StateError('An appointment with this ID already exists.');
    }
    await repository.addAppointment(appointment);
    if (_loadedUserId != userId) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    _appointments = _sorted([..._appointments, appointment]);
    error = null;
    notifyListeners();
    return reconcileReminders();
  }

  Future<AppointmentReminderSyncResult> update(Appointment appointment) async {
    final userId = _requireUserId();
    final index = _appointments.indexWhere((item) => item.id == appointment.id);
    if (index < 0) {
      throw StateError('The appointment no longer exists.');
    }
    final existing = _appointments[index];
    appointment.validateForSave(now: _now(), existing: existing);
    await repository.updateAppointment(appointment);
    if (_loadedUserId != userId) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    final updatedAppointments = List<Appointment>.from(_appointments);
    updatedAppointments[index] = appointment;
    _appointments = _sorted(updatedAppointments);
    error = null;
    notifyListeners();
    return reconcileReminders();
  }

  Future<AppointmentReminderSyncResult> delete(String id) async {
    final userId = _requireUserId();
    Appointment? removed;
    for (final appointment in _appointments) {
      if (appointment.id == id) {
        removed = appointment;
        break;
      }
    }
    if (removed == null) {
      throw StateError('The appointment no longer exists.');
    }
    await repository.deleteAppointment(id);
    if (_loadedUserId != userId) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    _appointments = _appointments.where((item) => item.id != id).toList();
    _removedAppointmentsPendingCleanup.add(removed);
    error = null;
    notifyListeners();
    return reconcileReminders();
  }

  Future<AppointmentReminderSyncResult> reconcileReminders({
    bool? enabled,
  }) async {
    final userId = _loadedUserId;
    if (userId == null || userId.trim().isEmpty) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    final remindersEnabled =
        enabled ??
        await _preferences.loadAppointmentRemindersEnabled(userId: userId);
    if (_loadedUserId != userId) {
      return AppointmentReminderSyncResult.accountChanged;
    }

    AppointmentReminderSyncResult result;
    try {
      result = await _reminders.reconcileAppointmentReminders(
        appointments: List.unmodifiable(_appointments),
        removedAppointments: List.unmodifiable(
          _removedAppointmentsPendingCleanup,
        ),
        enabled: remindersEnabled,
        userId: userId,
      );
    } catch (exception) {
      debugPrint(
        'Appointment reminder reconciliation failed: ${exception.runtimeType}',
      );
      result = AppointmentReminderSyncResult.failed;
    }
    if (_loadedUserId != userId) {
      return AppointmentReminderSyncResult.accountChanged;
    }

    switch (result) {
      case AppointmentReminderSyncResult.synchronized ||
          AppointmentReminderSyncResult.disabled ||
          AppointmentReminderSyncResult.permissionDenied:
        _removedAppointmentsPendingCleanup.clear();
        reminderError = result == AppointmentReminderSyncResult.permissionDenied
            ? 'Appointment saved, but notification permission is off.'
            : null;
      case AppointmentReminderSyncResult.unsupported:
        reminderError =
            'Local appointment reminders are not supported on this device.';
      case AppointmentReminderSyncResult.accountChanged:
        reminderError = 'Appointment reminders were not updated because the account changed.';
      case AppointmentReminderSyncResult.failed:
        reminderError =
            'Appointment saved, but its reminder could not be updated.';
    }
    notifyListeners();
    return result;
  }

  Future<AppointmentReminderSyncResult> retryReminderSync() =>
      reconcileReminders();

  String _requireUserId() {
    final userId = _loadedUserId;
    if (userId == null || userId.trim().isEmpty) {
      throw StateError('Sign in before managing appointments.');
    }
    if (!_reminders.isAuthenticatedFor(userId)) {
      throw StateError('Sign in again before managing appointments.');
    }
    return userId;
  }

  Future<void> _cancelPreviousAccountReminders(
    List<Appointment> appointments,
    String userId,
  ) async {
    for (final appointment in appointments) {
      try {
        await _reminders.cancelAppointmentRemindersForUser(
          appointment,
          userId: userId,
        );
      } catch (exception) {
        debugPrint(
          'Previous appointment reminder cleanup failed: ${exception.runtimeType}',
        );
      }
    }
  }

  List<Appointment> _sorted(Iterable<Appointment> items) {
    final result = items.toList();
    result.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return result;
  }
}
