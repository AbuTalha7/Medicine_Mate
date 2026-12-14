import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';

import '../providers/appointment_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../providers/prescription_provider.dart';
import '../repositories/medicine_repository.dart';
import '../services/firebase_messaging_service.dart';
import '../services/notification_service.dart';
import '../services/prescription_storage_service.dart';
import '../services/preferences_service.dart';
import '../theme/theme_controller.dart';
import '../utils/demo_data.dart';
import '../services/photo_service.dart';
import '../utils/emergency_number.dart';
import 'onboarding_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _preferences = PreferencesService();
  bool _doseReminders = true;
  bool _refillAlerts = true;
  bool _appointmentReminders = false;
  bool _pushNotifications = false;
  bool _doseRemindersLoading = true;
  bool _demoOperationInProgress = false;
  bool _accountDeletionInProgress = false;
  bool _emergencySettingsLoading = true;
  bool _savingEmergencySettings = false;
  bool _preferencesInitialized = false;
  String? _preferenceUserId;
  int _settingsLoadGeneration = 0;
  int _emergencyLoadGeneration = 0;
  final _emergencySettingsFormKey = GlobalKey<FormState>();
  final _emergencyNumberController = TextEditingController();
  final _emergencyContactController = TextEditingController();
  final List<Color> _themeColors = const [
    Color(0xFF1F7A8C),
    Colors.blue,
    Colors.green,
    Colors.purple,
  ];

  @override
  void initState() {
    super.initState();
    _pushNotifications = FirebaseMessagingService.instance.isRegistered;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.watch<AuthProvider>().currentUserId;
    if (_preferencesInitialized && _preferenceUserId == userId) return;
    _preferencesInitialized = true;
    _preferenceUserId = userId;
    _doseRemindersLoading = true;
    _emergencySettingsLoading = true;
    _doseReminders = PreferencesService.defaultDoseRemindersEnabled;
    _refillAlerts = PreferencesService.defaultRefillAlertsEnabled;
    _appointmentReminders =
        PreferencesService.defaultAppointmentRemindersEnabled;
    _emergencyNumberController.text = PreferencesService.defaultEmergencyNumber;
    _emergencyContactController.clear();
    unawaited(_loadDoseReminderPreference(userId));
    unawaited(_loadEmergencySettings(userId));
  }

  Future<void> _loadEmergencySettings(String? userId) async {
    final generation = ++_emergencyLoadGeneration;
    final values = await Future.wait([
      _preferences.loadEmergencyNumber(),
      _preferences.loadEmergencyContactNumber(userId: userId),
    ]);
    if (!mounted ||
        generation != _emergencyLoadGeneration ||
        _preferenceUserId != userId) {
      return;
    }
    _emergencyNumberController.text = values[0];
    _emergencyContactController.text = values[1];
    setState(() => _emergencySettingsLoading = false);
  }

  Future<void> _saveEmergencySettings() async {
    if (_savingEmergencySettings ||
        !(_emergencySettingsFormKey.currentState?.validate() ?? false)) {
      return;
    }
    final userId = context.read<AuthProvider>().currentUserId;
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to save emergency contacts.')),
      );
      return;
    }
    setState(() => _savingEmergencySettings = true);
    try {
      await Future.wait([
        _preferences.saveEmergencyNumber(_emergencyNumberController.text),
        _preferences.saveEmergencyContactNumber(
          _emergencyContactController.text,
          userId: userId,
        ),
      ]);
      if (!mounted) return;
      if (context.read<AuthProvider>().currentUserId != userId) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Emergency contact settings saved.')),
      );
    } catch (error, stackTrace) {
      debugPrint(
        'Saving emergency contact settings failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save emergency contact settings.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingEmergencySettings = false);
    }
  }

  Future<void> _loadDoseReminderPreference(String? userId) async {
    final generation = ++_settingsLoadGeneration;
    final enabled = await _preferences.loadDoseRemindersEnabled(userId: userId);
    final refillAlerts = await _preferences.loadRefillAlertsEnabled(
      userId: userId,
    );
    final appointmentReminders = await _preferences
        .loadAppointmentRemindersEnabled(userId: userId);
    if (!mounted ||
        generation != _settingsLoadGeneration ||
        _preferenceUserId != userId) {
      return;
    }
    setState(() {
      _doseReminders = enabled;
      _refillAlerts = refillAlerts;
      _appointmentReminders = appointmentReminders;
      _doseRemindersLoading = false;
    });
  }

  Future<void> _setDoseReminders(bool enabled) async {
    final userId = context.read<AuthProvider>().currentUserId;
    if (userId == null) return;
    try {
      await _preferences.saveDoseRemindersEnabled(enabled, userId: userId);
      if (!mounted || context.read<AuthProvider>().currentUserId != userId) {
        return;
      }
      setState(() => _doseReminders = enabled);
      final service = NotificationService.instance;
      await service.syncDoseReminders(
        context.read<MedicineProvider>().medicines,
        enabled: enabled,
        userId: userId,
      );
      if (enabled &&
          service.isSupported &&
          !await service.areNotificationsEnabled() &&
          mounted &&
          context.read<AuthProvider>().currentUserId == userId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Turn on notifications to receive dose reminders.'),
          ),
        );
      }
    } catch (error) {
      debugPrint(
        'Could not update dose reminder setting: ${error.runtimeType}',
      );
      if (!mounted || context.read<AuthProvider>().currentUserId != userId) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save dose reminder setting.')),
      );
    }
  }

  Future<void> _setRefillAlerts(bool enabled) async {
    try {
      final userId = context.read<AuthProvider>().currentUserId;
      if (userId == null) return;
      await _preferences.saveRefillAlertsEnabled(enabled, userId: userId);
      if (mounted && context.read<AuthProvider>().currentUserId == userId) {
        setState(() => _refillAlerts = enabled);
      }
    } catch (error) {
      debugPrint('Could not save refill alert setting: ${error.runtimeType}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save refill alert setting.')),
      );
    }
  }

  Future<void> _setAppointmentReminders(bool enabled) async {
    try {
      final userId = context.read<AuthProvider>().currentUserId;
      if (userId == null) return;
      await _preferences.saveAppointmentRemindersEnabled(
        enabled,
        userId: userId,
      );
      if (!mounted) return;
      if (context.read<AuthProvider>().currentUserId != userId) return;
      setState(() => _appointmentReminders = enabled);
      final appointmentProvider = context.read<AppointmentProvider>();
      final result = await appointmentProvider.reconcileReminders(
        enabled: enabled,
      );
      if (!mounted || !enabled) return;
      final message = switch (result) {
        AppointmentReminderSyncResult.synchronized ||
        AppointmentReminderSyncResult.disabled => null,
        AppointmentReminderSyncResult.permissionDenied =>
          'Appointment reminders are enabled, but notifications are blocked.',
        AppointmentReminderSyncResult.unsupported =>
          'Appointment reminders are not supported on this device.',
        AppointmentReminderSyncResult.accountChanged =>
          'Appointment reminders were not updated because the account changed.',
        AppointmentReminderSyncResult.failed =>
          'Appointment reminders could not be updated. Try again.',
      };
      if (message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            action:
                result == AppointmentReminderSyncResult.failed ||
                    result == AppointmentReminderSyncResult.permissionDenied
                ? SnackBarAction(
                    label: 'RETRY',
                    onPressed: () async {
                      final retryResult = await appointmentProvider
                          .retryReminderSync();
                      if (!mounted) return;
                      if (retryResult ==
                              AppointmentReminderSyncResult.synchronized ||
                          retryResult ==
                              AppointmentReminderSyncResult.disabled) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Appointment reminders updated.'),
                          ),
                        );
                      }
                    },
                  )
                : null,
          ),
        );
      }
    } catch (error) {
      debugPrint(
        'Could not save appointment reminder setting: ${error.runtimeType}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save appointment reminder setting.'),
        ),
      );
    }
  }

  Future<void> _sendTestNotification() async {
    final service = NotificationService.instance;
    if (!service.isSupported) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dose reminders are not supported on this device.'),
        ),
      );
      return;
    }
    if (!await service.areNotificationsEnabled()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Turn on notifications to send a test reminder.'),
        ),
      );
      return;
    }
    final sent = await service.showTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sent
              ? 'Sent a test notification and scheduled one for 1 minute.'
              : 'Could not schedule the test notifications.',
        ),
      ),
    );
  }

  Future<void> _showScheduledReminders() async {
    List<PendingNotificationRequest> pending;
    try {
      pending = await NotificationService.instance.pendingNotifications();
    } catch (error) {
      debugPrint('Loading scheduled reminders failed (${error.runtimeType}).');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load scheduled reminders.')),
      );
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Scheduled reminders'),
        content: SizedBox(
          width: double.maxFinite,
          child: pending.isEmpty
              ? const Text('No pending notifications.')
              : ListView(
                  shrinkWrap: true,
                  children: pending
                      .map(
                        (request) => ListTile(
                          dense: true,
                          title: Text(
                            request.title ?? 'Notification ${request.id}',
                          ),
                          subtitle: Text(request.body ?? request.payload ?? ''),
                          trailing: Text('${request.id}'),
                        ),
                      )
                      .toList(),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeading(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _emergencyNumberController.dispose();
    _emergencyContactController.dispose();
    super.dispose();
  }

  Widget _switchTile({
    required String title,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return SwitchListTile(
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }

  Future<void> _setPushNotifications(bool enabled) async {
    try {
      if (enabled) {
        const vapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');
        final installationId = await FirebaseMessagingService.instance
            .requestPermissionAndRegister(
              vapidKey: vapidKey.isEmpty ? null : vapidKey,
            );
        if (!mounted) return;
        if (installationId == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Notification permission was denied.'),
            ),
          );
          return;
        }
      } else {
        await FirebaseMessagingService.instance.disable();
      }

      if (mounted) setState(() => _pushNotifications = enabled);
    } on FirebaseException catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(exception.message ?? 'Could not update notifications.'),
        ),
      );
    } on ArgumentError catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(exception.message ?? 'Invalid push settings.')),
      );
    } on UnsupportedError catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            exception.message ?? 'Firebase Messaging is unavailable.',
          ),
        ),
      );
    }
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    await _preferences.saveThemeMode(mode);
  }

  Future<void> _setSeedColor(Color color) async {
    themeSeedColorNotifier.value = color;
    await _preferences.saveSeedColor(color);
  }

  Future<void> _resetAppearance() async {
    themeModeNotifier.value = ThemeMode.light;
    themeSeedColorNotifier.value = const Color(
      PreferencesService.defaultSeedColor,
    );
    await _preferences.saveThemeMode(ThemeMode.light);
    await _preferences.saveSeedColor(
      const Color(PreferencesService.defaultSeedColor),
    );
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      )
                    : null,
                onPressed: () => Navigator.pop(context, true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _loadDemoData() async {
    if (_demoOperationInProgress) return;
    final medicineProvider = context.read<MedicineProvider>();
    final doseProvider = context.read<DoseProvider>();
    final appointmentProvider = context.read<AppointmentProvider>();
    final userId = context.read<AuthProvider>().currentUserId;
    final confirmed = await _confirmAction(
      title: 'Load demo data?',
      message: 'Add six sample medicines, 14 days of dose history, two appointments and three refill records to this account. Existing records will remain.',
      confirmLabel: 'Load demo data',
    );
    if (!confirmed || !mounted) return;

    final prescriptionProvider = context.read<PrescriptionProvider>();
    setState(() => _demoOperationInProgress = true);
    try {
      final image = await rootBundle.load('assets/images/medicine.png');
      final photoBase64 = base64Encode(
        image.buffer.asUint8List(image.offsetInBytes, image.lengthInBytes),
      );
      if (!PhotoService.isPrescriptionImageWithinLimit(photoBase64)) {
        throw StateError('The bundled demo image is too large.');
      }
      final thumbnailBase64 = await PhotoService.createPrescriptionThumbnail(
        photoBase64,
      );
      final bundle = generateDemoData(
        photoBase64: photoBase64,
        prescriptionThumbnailBase64: thumbnailBase64,
      );
      final repository = medicineProvider.repository;
      await repository.saveDemoData(
        medicines: bundle.medicines,
        doseLogs: bundle.doseLogs,
        appointments: bundle.appointments,
        refills: bundle.refills,
        prescriptions: bundle.prescriptions,
        prescriptionImages: bundle.prescriptionImages,
      );
      await Future.wait([
        medicineProvider.load(),
        doseProvider.load(),
        appointmentProvider.load(),
        prescriptionProvider.load(),
      ]);
      if (userId != null) {
        await NotificationService.instance.syncDoseReminders(
          medicineProvider.medicines,
          enabled: await _preferences.loadDoseRemindersEnabled(userId: userId),
          userId: userId,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Demo data loaded for this account.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load demo data. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _demoOperationInProgress = false);
    }
  }

  Future<void> _clearAllData() async {
    if (_demoOperationInProgress) return;
    final medicineProvider = context.read<MedicineProvider>();
    final doseProvider = context.read<DoseProvider>();
    final appointmentProvider = context.read<AppointmentProvider>();
    final userId = context.read<AuthProvider>().currentUserId;
    final activeAppointments = appointmentProvider.appointments;
    final confirmed = await _confirmAction(
      title: 'Clear health data?',
      message: 'This permanently deletes medicines, dose logs, appointments, refills, prescriptions and prescription photos. Your sign-in account and profile will remain.',
      confirmLabel: 'CLEAR HEALTH DATA',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    final prescriptionProvider = context.read<PrescriptionProvider>();
    setState(() => _demoOperationInProgress = true);
    try {
      final MedicineRepository repository = medicineProvider.repository;
      await PrescriptionStorageService().deleteAllForCurrentUser();
      await repository.clearAllUserData();
      if (userId != null) {
        final notifications = NotificationService.instance;
        await notifications.cancelUserReminders(userId);
        for (final appointment in activeAppointments) {
          await notifications.cancelAppointmentRemindersForUser(
            appointment,
            userId: userId,
            includeLegacy: true,
          );
        }
      }
      await Future.wait([
        medicineProvider.load(),
        doseProvider.load(),
        appointmentProvider.load(),
        prescriptionProvider.load(),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Health data cleared; account retained.')),
      );
    } catch (error) {
      debugPrint('Clearing health data failed (${error.runtimeType}).');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not clear health data. Try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _demoOperationInProgress = false);
    }
  }

  Future<String?> _confirmAccountDeletion() async {
    final passwordController = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete your account?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This permanently deletes your account, profile, health data, '
                'prescription files and registered devices. This cannot be undone.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: passwordController,
                autofocus: true,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm your password',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () =>
                  Navigator.pop(dialogContext, passwordController.text),
              child: const Text('Delete account'),
            ),
          ],
        ),
      );
    } finally {
      passwordController.dispose();
    }
  }

  Future<void> _deleteAccount() async {
    if (_accountDeletionInProgress || _demoOperationInProgress) return;
    final password = await _confirmAccountDeletion();
    if (password == null || !mounted) return;

    setState(() => _accountDeletionInProgress = true);
    try {
      final auth = context.read<AuthProvider>();
      final repository = context.read<MedicineProvider>().repository;
      final activeAppointments = context
          .read<AppointmentProvider>()
          .appointments;
      final deleted = await auth.deleteAccount(
        password: password,
        deleteAccountData: () async {
          final userId = auth.currentUserId;
          if (userId != null) {
            final notifications = NotificationService.instance;
            await notifications.cancelUserReminders(userId);
            for (final appointment in activeAppointments) {
              await notifications.cancelAppointmentRemindersForUser(
                appointment,
                userId: userId,
                includeLegacy: true,
              );
            }
          }
          final messaging = FirebaseMessagingService.instance;
          if (messaging.isRegistered) await messaging.disable();
          await PrescriptionStorageService().deleteAllForCurrentUser();
          await repository.deleteAccountData();
        },
      );
      if (!mounted) return;
      if (!deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              auth.accountDeletionError ?? 'Could not delete the account.',
            ),
          ),
        );
        return;
      }
      final cleanupWarning = auth.accountDeletionError;
      if (cleanupWarning != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(cleanupWarning)));
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
    } finally {
      if (mounted) setState(() => _accountDeletionInProgress = false);
    }
  }

  Future<void> _replayIntro() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const OnboardingScreen(replay: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _sectionHeading('Appearance'),
          Card(
            child: Column(
              children: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeModeNotifier,
                  builder: (context, mode, _) => _switchTile(
                    title: 'Dark Mode',
                    value: mode == ThemeMode.dark,
                    onChanged: (value) =>
                        _setThemeMode(value ? ThemeMode.dark : ThemeMode.light),
                  ),
                ),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeModeNotifier,
                  builder: (context, mode, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Dark'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('System'),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (selection) {
                        _setThemeMode(selection.first);
                      },
                    ),
                  ),
                ),
                ValueListenableBuilder<Color>(
                  valueListenable: themeSeedColorNotifier,
                  builder: (context, selectedColor, _) => ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('Theme color'),
                    subtitle: Row(
                      children: List.generate(
                        _themeColors.length,
                        (index) => Semantics(
                          button: true,
                          label: 'Select theme color ${index + 1}',
                          child: GestureDetector(
                            onTap: () => _setSeedColor(_themeColors[index]),
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.only(right: 12, top: 8),
                              decoration: BoxDecoration(
                                color: _themeColors[index],
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _themeColors[index] == selectedColor
                                      ? Theme.of(context).colorScheme.onSurface
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: _themeColors[index] == selectedColor
                                  ? Icon(
                                      Icons.check,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surface,
                                      size: 18,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.restart_alt),
                  title: const Text('Reset appearance'),
                  onTap: _resetAppearance,
                ),
              ],
            ),
          ),
          _sectionHeading('Reminders'),
          Card(
            child: Column(
              children: [
                if (kIsWeb)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Reminders and push notifications are available in the Android app.',
                    ),
                  )
                else ...[
                  _switchTile(
                    title: 'Dose reminders',
                    value: _doseReminders,
                    onChanged: _doseRemindersLoading ? null : _setDoseReminders,
                  ),
                  ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('Send test notification'),
                    onTap: _sendTestNotification,
                  ),
                  ListTile(
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('Show scheduled reminders'),
                    onTap: _showScheduledReminders,
                  ),
                  Card(
                    margin: const EdgeInsets.all(12),
                    child: ListTile(
                      leading: const Icon(Icons.tips_and_updates_outlined),
                      title: const Text(
                        'If reminders arrive late, allow MedicineMate to run in the background',
                      ),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: NotificationService.instance.openAppSettings,
                    ),
                  ),
                ],
                _switchTile(
                  title: 'Refill alerts',
                  value: _refillAlerts,
                  onChanged: _setRefillAlerts,
                ),
                _switchTile(
                  title: 'Appointment reminders',
                  value: _appointmentReminders,
                  onChanged: _setAppointmentReminders,
                ),
                if (!kIsWeb)
                  _switchTile(
                    title: 'Firebase push notifications',
                    value: _pushNotifications,
                    onChanged: _setPushNotifications,
                  ),
              ],
            ),
          ),
          _sectionHeading('Account'),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.language),
                  title: Text('Language'),
                  subtitle: Text('Coming soon'),
                  enabled: false,
                ),
                const ListTile(
                  leading: Icon(Icons.fingerprint),
                  title: Text('Biometric login'),
                  subtitle: Text('Coming soon'),
                  enabled: false,
                ),
                if (_emergencySettingsLoading)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  )
                else
                  Form(
                    key: _emergencySettingsFormKey,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _emergencyNumberController,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9+]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Emergency number',
                              helperText: 'Default for Pakistan: 1122',
                            ),
                            validator: validateEmergencyNumber,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _emergencyContactController,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9+]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Emergency contact number (optional)',
                            ),
                            validator: validateOptionalEmergencyContact,
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(
                              onPressed: _savingEmergencySettings
                                  ? null
                                  : _saveEmergencySettings,
                              child: _savingEmergencySettings
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Save emergency settings'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.person_remove_outlined),
                  title: const Text('Delete account'),
                  subtitle: const Text(
                    'Permanently delete your account and its data.',
                  ),
                  enabled:
                      !_accountDeletionInProgress && !_demoOperationInProgress,
                  onTap: _deleteAccount,
                ),
              ],
            ),
          ),
          _sectionHeading('Data management'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear health data'),
              subtitle: const Text(
                'Remove health records; keep your sign-in account and profile.',
              ),
              enabled: !_demoOperationInProgress,
              onTap: _clearAllData,
            ),
          ),
          if (kDebugMode) ...[
            _sectionHeading('Development tools'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.science_outlined),
                    title: const Text('Load demo data'),
                    subtitle: const Text(
                      'Add sample medicines, dose history, appointments and refills.',
                    ),
                    enabled: !_demoOperationInProgress,
                    onTap: _loadDemoData,
                  ),
                  ListTile(
                    leading: const Icon(Icons.replay),
                    title: const Text('Replay intro'),
                    onTap: _replayIntro,
                  ),
                ],
              ),
            ),
          ],
          _sectionHeading('About'),
          const Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.medication_outlined),
                  title: Text('MedicineMate'),
                  subtitle: Text('Version 1.0.0'),
                ),
                ListTile(
                  leading: Icon(Icons.groups_outlined),
                  title: Text('Team'),
                  subtitle: Text('Abu Talha and Ibadat Ullah'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
