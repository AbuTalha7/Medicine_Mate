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
import '../utils/dose_reminder_planner.dart';
import '../utils/dose_notification_action.dart';

typedef DoseNotificationHandler = Future<void> Function(String medicineId);

abstract interface class MedicineReminderCoordinator {
  bool get isSupported;

  Future<void> cancelAll();

  Future<void> cancelMedicine(String medicineId);

  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
  });

  Future<void> syncMedicine(Medicine medicine, {required bool enabled});
}

class NotificationService
    implements DoseReminderPlugin, MedicineReminderCoordinator {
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
  String? _pendingMedicineId;
  final PendingDoseActionHolder pendingDoseActions = PendingDoseActionHolder();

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

  String? takePendingMedicineId() {
    final medicineId = _pendingMedicineId;
    _pendingMedicineId = null;
    return medicineId;
  }

  void rememberPendingMedicineId(String medicineId) {
    _pendingMedicineId = medicineId;
  }

  Future<void> handleDoseNotification(String medicineId) async {
    final handler = _doseNotificationHandler;
    if (handler == null) {
      rememberPendingMedicineId(medicineId);
      return;
    }
    try {
      await handler(medicineId);
    } catch (error, stackTrace) {
      debugPrint('Opening medicine from notification failed: $error');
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
      debugPrint('Notification initialization failed: $error');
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
      return true;
    } catch (error, stackTrace) {
      debugPrint('Checking notification permission failed: $error');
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
          debugPrint('Exact alarm permission request failed: $error');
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
      debugPrint('Notification permission request failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  @override
  Future<void> syncMedicine(Medicine medicine, {required bool enabled}) async {
    if (!isSupported) return;
    await cancelMedicine(medicine.id);
    if (enabled && await areNotificationsEnabled()) {
      await scheduleMedicine(medicine);
    }
  }

  Future<void> syncDoseReminders(
    List<Medicine> medicines, {
    required bool enabled,
  }) async {
    if (!isSupported) return;
    await cancelDoseReminders();
    if (enabled && await areNotificationsEnabled()) {
      await schedulePlannedDoseReminders(medicines, DateTime.now(), this);
    }
  }

  @override
  Future<void> rescheduleAllAfterLogin(
    List<Medicine> medicines, {
    required bool enabled,
  }) async {
    if (!isSupported) return;
    await cancelAll();
    if (enabled && await areNotificationsEnabled()) {
      await schedulePlannedDoseReminders(medicines, DateTime.now(), this);
    }
  }

  Future<void> scheduleMedicine(Medicine medicine) async {
    if (!isSupported) return;
    await schedulePlannedDoseReminders([medicine], DateTime.now(), this);
  }

  @override
  Future<void> schedule(DoseReminderPlan reminder) async {
    if (!isSupported) return;
    try {
      await init();
      if (!_initialized) return;
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: _nextTime(
          reminder.scheduledTime.hour,
          reminder.scheduledTime.minute,
        ),
        notificationDetails: _doseDetails(reminder.isCritical),
        androidScheduleMode: await _androidScheduleMode(),
        matchDateTimeComponents: DateTimeComponents.time,
        payload: jsonEncode({
          'type': 'dose',
          'medicineId': reminder.medicineId,
          'slotIndex': reminder.slotIndex,
          'scheduledTime': reminder.scheduledTime.toIso8601String(),
        }),
      );
    } catch (error, stackTrace) {
      debugPrint('Medicine notification scheduling failed: $error');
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
      debugPrint('Medicine notification cancellation failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> cancelNotification(int notificationId) async {
    if (!isSupported) return;
    try {
      await init();
      await _plugin.cancel(id: notificationId);
    } catch (error, stackTrace) {
      debugPrint('Notification cancellation failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> cancelSnooze(String doseLogId) async {
    if (!isSupported) return;
    await cancelNotification(snoozeNotificationId(doseLogId));
  }

  Future<void> cancelDoseReminders() async {
    if (!isSupported) return;
    try {
      await init();
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        if (_isDosePayload(request.payload)) {
          await _plugin.cancel(id: request.id);
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Dose reminder cancellation failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> scheduleAppointment(
    Appointment appointment, {
    bool remind24Hours = true,
    bool remind2Hours = true,
  }) async {
    if (!isSupported) return;
    try {
      await init();
      final reminders = <(int, Duration, String)>[];
      if (remind24Hours) {
        reminders.add((0, const Duration(hours: 24), 'Appointment tomorrow'));
      }
      if (remind2Hours) {
        reminders.add((1, const Duration(hours: 2), 'Appointment in 2 hours'));
      }
      for (final (index, offset, title) in reminders) {
        final reminderTime = tz.TZDateTime.from(
          appointment.dateTime,
          tz.local,
        ).subtract(offset);
        if (!reminderTime.isAfter(tz.TZDateTime.now(tz.local))) continue;
        await _plugin.zonedSchedule(
          id: appointmentNotificationId(appointment.id, index),
          title: title,
          body: '${appointment.doctorName} • ${appointment.reason}',
          scheduledDate: reminderTime,
          notificationDetails: _appointmentDetails(),
          androidScheduleMode: await _androidScheduleMode(),
          payload: jsonEncode({
            'type': 'appointment',
            'appointmentId': appointment.id,
          }),
        );
      }
    } catch (error, stackTrace) {
      debugPrint('Appointment notification scheduling failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> cancelAppointment(String id) async {
    if (!isSupported) return;
    try {
      await _plugin.cancel(id: appointmentNotificationId(id, 0));
      await _plugin.cancel(id: appointmentNotificationId(id, 1));
    } catch (error, stackTrace) {
      debugPrint('Appointment notification cancellation failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> scheduleSnooze(
    DoseLog doseLog,
    int minutes, {
    required int slotIndex,
  }) async {
    if (!isSupported) return;
    try {
      await init();
      final scheduled = tz.TZDateTime.now(tz.local)
          .add(Duration(minutes: minutes));
      await _plugin.zonedSchedule(
        id: snoozeNotificationId(doseLog.id),
        title: 'Snoozed dose reminder',
        body: 'Your medicine reminder is waiting.',
        scheduledDate: scheduled,
        notificationDetails: _doseDetails(false),
        androidScheduleMode: await _androidScheduleMode(),
        payload: jsonEncode({
          'type': 'dose',
          'medicineId': doseLog.medicineId,
          'slotIndex': slotIndex,
          'scheduledTime': doseLog.scheduledTime.toIso8601String(),
        }),
      );
    } catch (error, stackTrace) {
      debugPrint('Snooze notification scheduling failed: $error');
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
      debugPrint('Notification cancellation failed: $error');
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
      debugPrint('Test notification failed: $error');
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
      debugPrint('Loading pending notifications failed: $error');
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
      debugPrint('Opening notification settings failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> openAppSettings() async {
    if (!isSupported || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _settingsChannel.invokeMethod<void>('openAppSettings');
    } catch (error, stackTrace) {
      debugPrint('Opening app settings failed: $error');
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
        title: notification.title,
        body: notification.body,
        notificationDetails: _doseDetails(false),
      );
    } catch (error, stackTrace) {
      debugPrint('Showing remote notification failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static int medicineNotificationId(String medicineId, int doseIndex) =>
      medicineReminderNotificationId(medicineId, doseIndex);

  static int appointmentNotificationId(
    String appointmentId,
    int reminderIndex,
  ) {
    return _stableHash('$appointmentId:appointment:$reminderIndex');
  }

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
      debugPrint('Checking exact alarm permission failed: $error');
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
          data['medicineId'] is! String) {
        return;
      }
      unawaited(handleDoseNotification(data['medicineId'] as String));
    } catch (error, stackTrace) {
      debugPrint('Invalid notification payload: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static bool _isDosePayload(String? payload) {
    if (payload == null || payload.isEmpty) return false;
    try {
      final data = jsonDecode(payload);
      return data is Map && data['type'] == 'dose';
    } catch (error) {
      debugPrint('Could not inspect notification payload: $error');
      return false;
    }
  }
}
