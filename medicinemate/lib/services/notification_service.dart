import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../utils/appointment_reminder_planner.dart';
import '../utils/dose_reminder_planner.dart';
import '../utils/dose_notification_action.dart';

typedef DoseNotificationHandler = Future<void> Function(
  String userId,
  String medicineId,
);

enum DoseReminderSyncResult {
  synchronized,
  disabled,
  permissionDenied,
  unsupported,
  accountChanged,
  failed,
}

abstract interface class DoseActionReminderCoordinator {
  String? get authenticatedUserId;

  bool isAuthenticatedFor(String userId);

  Future<DoseReminderSyncResult> reconcileDoseAction({
    required DoseLog doseLog,
    required int? slotIndex,
    required Medicine? medicine,
    required bool enabled,
    required String userId,
  });
}

abstract interface class MedicineReminderCoordinator {
  bool get isSupported;

  Future<void> cancelAll();

  Future<void> cancelUserReminders(String userId);

  Future<void> cancelMedicine(String medicineId);

  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
    required String userId,
  });

  Future<void> syncMedicine(
    Medicine medicine, {
    required bool enabled,
    required String userId,
  });
}

enum AppointmentReminderSyncResult {
  synchronized,
  disabled,
  permissionDenied,
  unsupported,
  accountChanged,
  failed,
}

abstract interface class AppointmentReminderCoordinator {
  bool isAuthenticatedFor(String userId);

  Future<AppointmentReminderSyncResult> reconcileAppointmentReminders({
    required List<Appointment> appointments,
    required List<Appointment> removedAppointments,
    required bool enabled,
    required String userId,
  });

  Future<void> cancelAppointmentRemindersForUser(
    Appointment appointment, {
    required String userId,
    bool includeLegacy = false,
  });
}

class NotificationService
    implements
        DoseReminderPlugin,
        MedicineReminderCoordinator,
        AppointmentReminderCoordinator,
        DoseActionReminderCoordinator {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static const MethodChannel _settingsChannel = MethodChannel(
    'com.example.medicine_mate/notification_settings',
  );
  bool _initialized = false;
  bool _exactAlarmFallbackReported = false;
  Future<void>? _initializing;
  DoseNotificationHandler? _doseNotificationHandler;
  VoidCallback? _pendingDoseActionListener;
  final Map<String, String> _pendingMedicineIds = {};
  String? _authenticatedUserId;
  bool _authStateResolved = false;
  final PendingDoseActionHolder pendingDoseActions = PendingDoseActionHolder();

  @override
  String? get authenticatedUserId =>
      _authStateResolved ? _authenticatedUserId : null;

  @override
  bool isAuthenticatedFor(String userId) =>
      userId.trim().isNotEmpty &&
      _authStateResolved &&
      _authenticatedUserId == userId;

  static const doseChannelId = 'dose_reminders';
  static const appointmentChannelId = 'appointment_reminders';
  static const refillChannelId = 'refill_alerts';
  static const criticalChannelId = 'critical_dose_alerts';

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void setDoseNotificationHandler(DoseNotificationHandler handler) {
    _doseNotificationHandler = handler;
  }

  void setPendingDoseActionListener(VoidCallback? listener) {
    _pendingDoseActionListener = listener;
  }

  void setAuthenticatedUser(String? userId) {
    final normalizedId = userId?.trim();
    final nextUserId = normalizedId == null || normalizedId.isEmpty
        ? null
        : normalizedId;
    final previousUserId = _authenticatedUserId;
    if (_authStateResolved &&
        previousUserId != null &&
        previousUserId != nextUserId) {
      discardPendingActionsForUser(previousUserId);
      unawaited(cancelUserReminders(previousUserId));
    }
    _authenticatedUserId = nextUserId;
    _authStateResolved = true;
    pendingDoseActions.setAuthenticatedUser(nextUserId);
  }

  void discardPendingActionsForUser(String userId) {
    if (userId.isEmpty) return;
    pendingDoseActions.discardPendingForUser(userId);
    _pendingMedicineIds.remove(userId);
  }

  String? takePendingMedicineId(String? userId) {
    if (userId == null ||
        !_authStateResolved ||
        _authenticatedUserId != userId) {
      return null;
    }
    return _pendingMedicineIds.remove(userId);
  }

  void rememberPendingMedicineId(String userId, String medicineId) {
    if (userId.isEmpty || medicineId.trim().isEmpty) return;
    if (_authStateResolved && _authenticatedUserId != userId) return;
    _pendingMedicineIds[userId] = medicineId;
  }

  Future<void> handleDoseNotification(String userId, String medicineId) async {
    if (userId.isEmpty ||
        medicineId.trim().isEmpty ||
        (_authStateResolved && _authenticatedUserId != userId)) {
      return;
    }
    final handler = _doseNotificationHandler;
    if (handler == null) {
      rememberPendingMedicineId(userId, medicineId);
      return;
    }
    try {
      await handler(userId, medicineId);
    } catch (error, stackTrace) {
      debugPrint(
        'Opening medicine from notification failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> init() async {
    if (!isSupported || _initialized) return;
    final initializing = _initializing;
    if (initializing != null) return initializing;

    final operation = _initialize();
    _initializing = operation;
    try {
      await operation;
    } finally {
      if (identical(_initializing, operation)) _initializing = null;
    }
  }

  Future<void> _initialize() async {
    try {
      tz.initializeTimeZones();
      final localTimezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(localTimezone.identifier));

      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );
      await _createChannels();
      _initialized = true;

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final response = launchDetails?.notificationResponse;
        if (response != null) _handleNotificationResponse(response);
      }
    } catch (error, stackTrace) {
      debugPrint('Notification initialization failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool> areNotificationsEnabled() async {
    if (!isSupported) return false;
    try {
      await init();
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        return await android?.areNotificationsEnabled() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.checkPermissions().then(
            (permissions) =>
                permissions?.isEnabled == true ||
                permissions?.isProvisionalEnabled == true,
          ) ??
          false;
    } catch (error, stackTrace) {
      debugPrint(
        'Checking notification permission failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<bool> requestPermissions() async {
    if (!isSupported) return false;
    try {
      await init();
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final notificationsGranted =
            await android?.requestNotificationsPermission() ?? false;
        if (!notificationsGranted) return false;
        try {
          final exactAlarmGranted = await android
              ?.requestExactAlarmsPermission();
          if (exactAlarmGranted == false) {
            debugPrint(
              'Exact alarms were not allowed; dose reminders will use '
              'inexact scheduling.',
            );
          }
        } catch (error, stackTrace) {
          debugPrint(
            'Exact alarm permission request failed: ${error.runtimeType}',
          );
          debugPrintStack(stackTrace: stackTrace);
        }
        return true;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          true;
    } catch (error, stackTrace) {
      debugPrint(
        'Notification permission request failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  @override
  Future<void> syncMedicine(
    Medicine medicine, {
    required bool enabled,
    required String userId,
  }) async {
    if (!isSupported || !_canScheduleForUser(userId)) return;
    await cancelMedicine(medicine.id);
    if (enabled && await areNotificationsEnabled()) {
      await scheduleMedicine(medicine, userId: userId);
    }
  }

  @override
  Future<DoseReminderSyncResult> reconcileDoseAction({
    required DoseLog doseLog,
    required int? slotIndex,
    required Medicine? medicine,
    required bool enabled,
    required String userId,
  }) async {
    if (!isSupported) return DoseReminderSyncResult.unsupported;
    if (!isAuthenticatedFor(userId)) {
      return DoseReminderSyncResult.accountChanged;
    }

    try {
      await init();
      if (!_initialized) throw StateError('Notification service is not ready.');
      if (!isAuthenticatedFor(userId)) {
        return DoseReminderSyncResult.accountChanged;
      }

      final snoozeId = snoozeNotificationId(doseLog.id);
      await _plugin.cancel(id: snoozeId);
      if (slotIndex != null) {
        if (!isAuthenticatedFor(userId)) {
          return DoseReminderSyncResult.accountChanged;
        }
        await _plugin.cancel(
          id: medicineReminderNotificationId(doseLog.medicineId, slotIndex),
        );
      }
      if (!isAuthenticatedFor(userId)) {
        return DoseReminderSyncResult.accountChanged;
      }
      if (!enabled) return DoseReminderSyncResult.disabled;
      if (!await areNotificationsEnabled()) {
        return DoseReminderSyncResult.permissionDenied;
      }
      if (!isAuthenticatedFor(userId)) {
        return DoseReminderSyncResult.accountChanged;
      }

      final reconciliation = planDoseReminderReconciliation(
        doseLog: doseLog,
        medicine: medicine,
        slotIndex: slotIndex,
        now: DateTime.now(),
        userId: userId,
      );
      final recurringReminder = reconciliation.recurringReminder;
      if (recurringReminder != null) {
        await _scheduleDosePlan(recurringReminder);
      }
      final snoozeAt = reconciliation.snoozeAt;
      if (snoozeAt != null) {
        final now = DateTime.now();
        final scheduledSnoozeAt = snoozeAt.isAfter(now)
            ? snoozeAt
            : now.add(const Duration(minutes: 1));
        await _scheduleSnoozeAt(
          doseLog,
          scheduledSnoozeAt,
          slotIndex: slotIndex!,
          userId: userId,
        );
      }
      return DoseReminderSyncResult.synchronized;
    } catch (error, stackTrace) {
      debugPrint('Dose reminder reconciliation failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      return DoseReminderSyncResult.failed;
    }
  }

  Future<void> syncDoseReminders(
    List<Medicine> medicines, {
    required bool enabled,
    required String userId,
  }) async {
    if (!isSupported || !_canScheduleForUser(userId)) return;
    if (!await _cancelNotificationsForUser(userId, const {'dose'})) return;
    if (enabled && await areNotificationsEnabled()) {
      await schedulePlannedDoseReminders(
        medicines,
        DateTime.now(),
        this,
        userId: userId,
      );
    }
  }

  @override
  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
    required String userId,
  }) async {
    if (!isSupported || !_canScheduleForUser(userId)) return;
    if (!await _cancelNotificationsForUser(userId, const {'dose'})) return;
    if (enabled && await areNotificationsEnabled()) {
      await schedulePlannedDoseReminders(
        medicines,
        DateTime.now(),
        this,
        userId: userId,
      );
    }
  }

  Future<void> scheduleMedicine(
    Medicine medicine, {
    required String userId,
  }) async {
    if (!isSupported || !_canScheduleForUser(userId)) return;
    await schedulePlannedDoseReminders(
      [medicine],
      DateTime.now(),
      this,
      userId: userId,
    );
  }

  @override
  Future<void> schedule(DoseReminderPlan reminder) async {
    if (!isSupported || !_canScheduleForUser(reminder.userId)) return;
    try {
      await _scheduleDosePlan(reminder);
    } catch (error, stackTrace) {
      debugPrint(
        'Medicine notification scheduling failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  Future<void> cancelMedicine(String medicineId) async {
    if (!isSupported || medicineId.isEmpty) return;
    try {
      await init();
      for (var index = 0; index < 24; index++) {
        await _plugin.cancel(id: medicineNotificationId(medicineId, index));
      }
    } catch (error, stackTrace) {
      debugPrint(
        'Medicine notification cancellation failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> cancelNotification(int notificationId) async {
    if (!isSupported) return;
    try {
      await init();
      await _plugin.cancel(id: notificationId);
    } catch (error, stackTrace) {
      debugPrint('Notification cancellation failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> cancelSnooze(String doseLogId) async {
    if (!isSupported) return;
    await cancelNotification(snoozeNotificationId(doseLogId));
  }

  @override
  Future<AppointmentReminderSyncResult> reconcileAppointmentReminders({
    required List<Appointment> appointments,
    required List<Appointment> removedAppointments,
    required bool enabled,
    required String userId,
  }) async {
    if (!isSupported) return AppointmentReminderSyncResult.unsupported;
    if (!isAuthenticatedFor(userId)) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    try {
      await init();
      if (!_initialized) return AppointmentReminderSyncResult.failed;
      if (!isAuthenticatedFor(userId)) {
        return AppointmentReminderSyncResult.accountChanged;
      }

      if (!await _cancelNotificationsForUser(userId, const {'appointment'})) {
        return AppointmentReminderSyncResult.failed;
      }
      for (final appointment in [...appointments, ...removedAppointments]) {
        for (var index = 0; index < 2; index++) {
          await _plugin.cancel(
            id: legacyAppointmentReminderNotificationId(appointment.id, index),
          );
        }
      }
      if (!isAuthenticatedFor(userId)) {
        return AppointmentReminderSyncResult.accountChanged;
      }
      if (!enabled) return AppointmentReminderSyncResult.disabled;
      if (!await areNotificationsEnabled()) {
        return AppointmentReminderSyncResult.permissionDenied;
      }

      final plans = planAppointmentReminders(
        appointments,
        DateTime.now(),
        userId: userId,
      );
      for (final plan in plans) {
        if (!isAuthenticatedFor(userId)) {
          return AppointmentReminderSyncResult.accountChanged;
        }
        final scheduleMode = await _androidScheduleMode();
        if (!isAuthenticatedFor(userId)) {
          return AppointmentReminderSyncResult.accountChanged;
        }
        await _plugin.zonedSchedule(
          id: plan.id,
          title: plan.title,
          body: plan.body,
          scheduledDate: tz.TZDateTime.from(plan.scheduledTime, tz.local),
          notificationDetails: _appointmentDetails(),
          androidScheduleMode: scheduleMode,
          payload: jsonEncode({
            'type': 'appointment',
            'userId': userId,
            'appointmentId': plan.appointmentId,
          }),
        );
      }
      return AppointmentReminderSyncResult.synchronized;
    } catch (error, stackTrace) {
      debugPrint(
        'Appointment notification scheduling failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      return AppointmentReminderSyncResult.failed;
    }
  }

  @override
  Future<void> cancelAppointmentRemindersForUser(
    Appointment appointment, {
    required String userId,
    bool includeLegacy = false,
  }) async {
    if (!isSupported) return;
    if (userId.trim().isEmpty || appointment.id.trim().isEmpty) return;
    try {
      await init();
      for (var index = 0; index < 2; index++) {
        await _plugin.cancel(
          id: appointmentReminderNotificationId(userId, appointment.id, index),
        );
        if (includeLegacy) {
          await _plugin.cancel(
            id: legacyAppointmentReminderNotificationId(appointment.id, index),
          );
        }
      }
    } catch (error, stackTrace) {
      debugPrint(
        'Appointment notification cancellation failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  @override
  Future<void> cancelUserReminders(String userId) async {
    if (!isSupported || userId.trim().isEmpty) return;
    await _cancelNotificationsForUser(userId, const {'dose', 'appointment'});
  }

  Future<void> scheduleSnooze(
    DoseLog doseLog,
    int minutes, {
    required int slotIndex,
    required String userId,
  }) async {
    if (!isSupported || !_canScheduleForUser(userId)) return;
    try {
      await init();
      await _scheduleSnoozeAt(
        doseLog,
        DateTime.now().add(Duration(minutes: minutes)),
        slotIndex: slotIndex,
        userId: userId,
      );
    } catch (error, stackTrace) {
      debugPrint('Snooze notification scheduling failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!isSupported) return;
    try {
      await init();
      await _plugin.cancelAll();
    } catch (error, stackTrace) {
      debugPrint('Notification cancellation failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool> showTestNotification() async {
    if (!isSupported) return false;
    try {
      await init();
      if (!_initialized || !await areNotificationsEnabled()) return false;
      await _plugin.show(
        id: 900001,
        title: 'MedicineMate test notification',
        body: 'Immediate local notification test.',
        notificationDetails: _doseDetails(false),
      );
      await _plugin.zonedSchedule(
        id: 900002,
        title: 'MedicineMate scheduled test',
        body: 'One-minute local notification test.',
        scheduledDate: tz.TZDateTime.now(tz.local)
            .add(const Duration(minutes: 1)),
        notificationDetails: _doseDetails(false),
        androidScheduleMode: await _androidScheduleMode(),
      );
      return true;
    } catch (error, stackTrace) {
      debugPrint('Test notification failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<List<PendingNotificationRequest>> pendingNotifications() async {
    if (!isSupported) return const [];
    try {
      await init();
      return await _plugin.pendingNotificationRequests();
    } catch (error, stackTrace) {
      debugPrint('Loading pending notifications failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<void> openNotificationSettings() async {
    if (!isSupported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await init();
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await android?.openAppNotificationSettings();
      } else {
        await _settingsChannel.invokeMethod<void>('openNotificationSettings');
      }
    } catch (error, stackTrace) {
      debugPrint('Opening notification settings failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> openAppSettings() async {
    if (!isSupported || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _settingsChannel.invokeMethod<void>('openAppSettings');
    } catch (error, stackTrace) {
      debugPrint('Opening app settings failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> showRemoteMessage(RemoteMessage message) async {
    if (!isSupported) return;
    final notification = message.notification;
    if (notification == null) return;

    try {
      await init();
      await _plugin.show(
        id: _stableHash(message.messageId ?? notification.hashCode.toString()),
        title: 'MedicineMate',
        body: 'Open the app to view your reminder.',
        notificationDetails: _doseDetails(false),
      );
    } catch (error, stackTrace) {
      debugPrint('Showing remote notification failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static int medicineNotificationId(String medicineId, int doseIndex) =>
      medicineReminderNotificationId(medicineId, doseIndex);

  static int snoozeNotificationId(String doseLogId) {
    return _stableHash('$doseLogId:snooze');
  }

  static int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final codeUnit in value.codeUnits) {
      hash = ((hash ^ codeUnit) * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  tz.TZDateTime _nextTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  Future<void> _scheduleDosePlan(DoseReminderPlan reminder) async {
    await init();
    if (!_initialized) throw StateError('Notification service is not ready.');
    if (!_canScheduleForUser(reminder.userId)) return;
    final firstReminderAt = reminder.firstReminderAt;
    final now = tz.TZDateTime.now(tz.local);
    final intendedDate = tz.TZDateTime.from(
      reminder.scheduledTime.toLocal(),
      tz.local,
    );
    final scheduledDate = firstReminderAt != null
        ? tz.TZDateTime.from(firstReminderAt.toLocal(), tz.local)
        : intendedDate.isAfter(now)
        ? intendedDate
        : _nextTime(reminder.scheduledTime.hour, reminder.scheduledTime.minute);
    final scheduleMode = await _androidScheduleMode();
    if (!_canScheduleForUser(reminder.userId)) return;
    await _plugin.zonedSchedule(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      scheduledDate: scheduledDate,
      notificationDetails: _doseDetails(reminder.isCritical),
      androidScheduleMode: scheduleMode,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: jsonEncode({
        'type': 'dose',
        'userId': reminder.userId,
        'medicineId': reminder.medicineId,
        'slotIndex': reminder.slotIndex,
        'scheduledTime': reminder.scheduledTime.toIso8601String(),
      }),
    );
  }

  Future<void> _scheduleSnoozeAt(
    DoseLog doseLog,
    DateTime scheduledTime, {
    required int slotIndex,
    required String userId,
  }) async {
    await init();
    if (!_initialized) throw StateError('Notification service is not ready.');
    if (!_canScheduleForUser(userId)) return;
    final scheduleMode = await _androidScheduleMode();
    if (!_canScheduleForUser(userId)) return;
    await _plugin.zonedSchedule(
      id: snoozeNotificationId(doseLog.id),
      title: 'Snoozed dose reminder',
      body: 'Your medicine reminder is waiting.',
      scheduledDate: tz.TZDateTime.from(scheduledTime.toLocal(), tz.local),
      notificationDetails: _doseDetails(false),
      androidScheduleMode: scheduleMode,
      payload: jsonEncode({
        'type': 'dose',
        'userId': userId,
        'medicineId': doseLog.medicineId,
        'slotIndex': slotIndex,
        'scheduledTime': doseLog.scheduledTime.toIso8601String(),
        'doseLogId': doseLog.id,
      }),
    );
  }

  Future<AndroidScheduleMode> _androidScheduleMode() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return AndroidScheduleMode.exactAllowWhileIdle;
    }
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final exactAllowed = await android?.canScheduleExactNotifications();
      if (exactAllowed == true) return AndroidScheduleMode.exactAllowWhileIdle;
      if (!_exactAlarmFallbackReported) {
        _exactAlarmFallbackReported = true;
        debugPrint(
          'Exact alarms are unavailable; using inexactAllowWhileIdle for '
          'scheduled reminders.',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        'Checking exact alarm permission failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  NotificationDetails _doseDetails(bool critical) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        critical ? criticalChannelId : doseChannelId,
        critical ? 'Critical dose alerts' : 'Dose reminders',
        channelDescription: critical
            ? 'Urgent alerts for missed critical medicines'
            : 'Daily medication reminders',
        importance: critical ? Importance.max : Importance.high,
        priority: critical ? Priority.max : Priority.high,
        playSound: true,
        actions: const [
          AndroidNotificationAction(
            doseTakenActionId,
            'Taken',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            doseSnoozeActionId,
            'Snooze 10 min',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            doseSkipActionId,
            'Skip',
            showsUserInterface: true,
          ),
        ],
      ),
      iOS: const DarwinNotificationDetails(presentSound: true),
    );
  }

  NotificationDetails _appointmentDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        appointmentChannelId,
        'Appointment reminders',
        channelDescription: 'Upcoming appointment reminders',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(presentSound: true),
    );
  }

  Future<void> _createChannels() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final channels = [
      const AndroidNotificationChannel(
        doseChannelId,
        'Dose reminders',
        description: 'Daily medication reminders',
        importance: Importance.high,
        playSound: true,
      ),
      const AndroidNotificationChannel(
        appointmentChannelId,
        'Appointment reminders',
        description: 'Upcoming appointment reminders',
        importance: Importance.high,
      ),
      const AndroidNotificationChannel(
        refillChannelId,
        'Refill alerts',
        description: 'Medicine stock refill alerts',
        importance: Importance.high,
      ),
      const AndroidNotificationChannel(
        criticalChannelId,
        'Critical dose alerts',
        description: 'Urgent alerts for missed critical medicines',
        importance: Importance.max,
        playSound: true,
      ),
    ];
    for (final channel in channels) {
      await android?.createNotificationChannel(channel);
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final actionId = response.actionId;
    if (actionId != null && actionId.isNotEmpty) {
      final action = parseDoseNotificationAction(
        actionId,
        response.payload,
        notificationId: response.id,
      );
      if (action == null) {
        debugPrint('Ignoring an invalid dose notification action.');
        return;
      }
      if (pendingDoseActions.enqueue(action)) {
        _pendingDoseActionListener?.call();
      }
      return;
    }
    _handlePayload(response.payload);
  }

  void _handlePayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      if (data is! Map ||
          data['type'] != 'dose' ||
          data['userId'] is! String ||
          data['medicineId'] is! String) {
        return;
      }
      final userId = (data['userId'] as String).trim();
      final medicineId = (data['medicineId'] as String).trim();
      if (userId.isEmpty || medicineId.isEmpty) return;
      unawaited(handleDoseNotification(userId, medicineId));
    } catch (error, stackTrace) {
      debugPrint('Invalid notification payload: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  bool _canScheduleForUser(String userId) =>
      userId.trim().isNotEmpty &&
      (!_authStateResolved || _authenticatedUserId == userId);

  Future<bool> _cancelNotificationsForUser(
    String userId,
    Set<String> types,
  ) async {
    if (!isSupported || userId.trim().isEmpty) return true;
    try {
      await init();
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        if (_payloadBelongsToUser(request.payload, userId, types)) {
          await _plugin.cancel(id: request.id);
        }
      }
      return true;
    } catch (error) {
      debugPrint('Account reminder cancellation failed: ${error.runtimeType}');
      return false;
    }
  }

  bool _payloadBelongsToUser(
    String? payload,
    String userId,
    Set<String> types,
  ) {
    if (payload == null || payload.isEmpty) return false;
    try {
      final data = jsonDecode(payload);
      return data is Map &&
          data['userId'] == userId &&
          types.contains(data['type']);
    } on FormatException {
      return false;
    }
  }
}
