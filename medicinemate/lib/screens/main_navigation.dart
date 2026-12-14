import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'inventory_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import '../models/dose_log.dart';
import '../models/appointment.dart';
import '../providers/auth_provider.dart';
import '../providers/appointment_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/notification_service.dart';
import '../services/firebase_messaging_service.dart';
import '../utils/dose_notification_action.dart';
import '../utils/fcm_notification_route.dart';
import 'appointment_detail_screen.dart';
import 'medicine_detail_screen.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;
  AuthProvider? _authProvider;
  MedicineProvider? _medicineProvider;
  DoseProvider? _doseProvider;
  bool _loginRedirectScheduled = false;
  bool _actionCheckScheduled = false;
  bool _processingDoseActions = false;

  final List<Widget> _screens = const [
    DashboardScreen(),
    CalendarScreen(),
    InventoryScreen(),
    ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    NotificationService.instance.setPendingDoseActionListener(
      _schedulePendingDoseActions,
    );
    FirebaseMessagingService.instance.setRouteHandler(_handleFcmRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      final userId = auth.currentUserId;
      final medicineId = NotificationService.instance.takePendingMedicineId(
        userId,
      );
      if (mounted && userId != null && medicineId != null) {
        unawaited(
          NotificationService.instance.handleDoseNotification(
            userId,
            medicineId,
          ),
        );
      }
      _schedulePendingDoseActions();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    final medicines = context.read<MedicineProvider>();
    final doses = context.read<DoseProvider>();
    if (!identical(auth, _authProvider)) {
      _authProvider?.removeListener(_handleProviderChanged);
      _authProvider = auth;
      auth.addListener(_handleProviderChanged);
    }
    if (!identical(medicines, _medicineProvider)) {
      _medicineProvider?.removeListener(_handleProviderChanged);
      _medicineProvider = medicines;
      medicines.addListener(_handleProviderChanged);
    }
    if (!identical(doses, _doseProvider)) {
      _doseProvider?.removeListener(_handleProviderChanged);
      _doseProvider = doses;
      doses.addListener(_handleProviderChanged);
    }
    _handleAuthChanged();
    _schedulePendingDoseActions();
  }

  void _handleProviderChanged() {
    _handleAuthChanged();
    _schedulePendingDoseActions();
  }

  void _handleAuthChanged() {
    if (_authProvider?.currentUserId != null || _loginRedirectScheduled) return;
    _loginRedirectScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_authProvider?.currentUserId == null) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      } else {
        _loginRedirectScheduled = false;
      }
    });
  }

  void _schedulePendingDoseActions() {
    if (!mounted || _actionCheckScheduled) return;
    _actionCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _actionCheckScheduled = false;
      if (mounted) unawaited(_processPendingDoseActions());
    });
  }

  Future<void> _processPendingDoseActions() async {
    if (_processingDoseActions) return;
    final service = NotificationService.instance;
    final auth = _authProvider;
    final medicines = _medicineProvider;
    final doses = _doseProvider;
    if (auth == null) return;
    final userId = auth.currentUserId;
    if (!service.pendingDoseActions.hasPending ||
        userId == null ||
        auth.isLoading ||
        !auth.profileLoaded ||
        medicines == null ||
        medicines.isLoading ||
        medicines.error != null ||
        doses == null ||
        doses.isLoading ||
        doses.error != null ||
        !service.pendingDoseActions.hasPendingForUser(userId)) {
      return;
    }

    _processingDoseActions = true;
    try {
      await doses.ensureTodayDoses();
      if (!mounted ||
          auth.currentUserId != userId ||
          auth.isLoading ||
          doses.error != null) {
        return;
      }
      while (mounted &&
          auth.currentUserId == userId &&
          !auth.isLoading &&
          service.pendingDoseActions.hasPendingForUser(userId)) {
        await service.pendingDoseActions.runNextForUser(
          userId,
          (action) => _applyDoseNotificationAction(action, doses),
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        'Processing a dose notification action failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update this dose. Try again.'),
          ),
        );
      }
    } finally {
      _processingDoseActions = false;
      if (mounted && service.pendingDoseActions.hasPending) {
        _schedulePendingDoseActions();
      }
    }
  }

  Future<void> _applyDoseNotificationAction(
    DoseNotificationActionRequest action,
    DoseProvider doses,
  ) async {
    final auth = _authProvider;
    if (auth == null || auth.currentUserId != action.userId || auth.isLoading) {
      return;
    }

    DoseLog? dose;
    for (final item in doses.history) {
      if (item.id == action.doseLogId) {
        dose = item;
        break;
      }
    }
    if (dose == null || !matchesDoseNotificationActionDose(action, dose)) {
      await _finishNotificationAction(
        action,
        doses,
        message: 'This dose reminder is no longer available.',
      );
      return;
    }

    final result = switch (action.action) {
      DoseNotificationAction.taken => await doses.markTaken(
        action.doseLogId,
        expectedUserId: action.userId,
      ),
      DoseNotificationAction.snooze => await doses.snooze(
        action.doseLogId,
        expectedUserId: action.userId,
      ),
      DoseNotificationAction.skip => await doses.markSkipped(
        action.doseLogId,
        expectedUserId: action.userId,
      ),
    };

    final message = switch (result) {
      DoseActionResult.success => switch (action.action) {
        DoseNotificationAction.taken => 'Dose marked as taken.',
        DoseNotificationAction.snooze => 'Dose snoozed for 10 minutes.',
        DoseNotificationAction.skip => 'Dose skipped.',
      },
      DoseActionResult.reminderSyncFailed =>
        'Dose was saved, but its reminder could not be updated.',
      DoseActionResult.noStock => 'No stock left for this medicine.',
      DoseActionResult.unavailable =>
        'This dose is no longer available. Refresh and retry.',
      DoseActionResult.alreadyHandled => 'Already recorded.',
    };
    if (!mounted || auth.currentUserId != action.userId || auth.isLoading) {
      return;
    }
    final undoable =
        (result == DoseActionResult.success ||
            result == DoseActionResult.reminderSyncFailed) &&
        action.action != DoseNotificationAction.snooze;
    if (!mounted || auth.currentUserId != action.userId) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 8),
        action: undoable
            ? SnackBarAction(
                label: 'UNDO',
                onPressed: () => unawaited(
                  _undoDose(action.doseLogId, expectedUserId: action.userId),
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _finishNotificationAction(
    DoseNotificationActionRequest action,
    DoseProvider doses, {
    required String message,
  }) async {
    final auth = _authProvider;
    if (auth == null || auth.currentUserId != action.userId || auth.isLoading) {
      return;
    }
    final doseExists = doses.history.any((dose) => dose.id == action.doseLogId);
    if (doseExists) {
      await doses.reconcileReminderForDose(
        action.doseLogId,
        expectedUserId: action.userId,
      );
    } else if (action.notificationId != null) {
      await NotificationService.instance.cancelNotification(
        action.notificationId!,
      );
    }
    if (mounted && auth.currentUserId == action.userId) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _undoDose(
    String doseLogId, {
    required String expectedUserId,
  }) async {
    if (_authProvider?.currentUserId != expectedUserId ||
        _authProvider?.isLoading != false) {
      return;
    }

    try {
      final result = await _doseProvider?.undo(
        doseLogId,
        expectedUserId: expectedUserId,
      );
      if (!mounted || result == DoseActionResult.success) return;
      if (result == DoseActionResult.reminderSyncFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Dose restored, but its reminder could not be updated.',
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This dose can no longer be undone.')),
      );
    } catch (error, stackTrace) {
      debugPrint(
        'Undoing a notification dose action failed: ${error.runtimeType}',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not undo this dose. Try again.')),
      );
    }
  }

  Future<void> _handleFcmRoute(FcmNotificationRoute route) async {
    final auth = _authProvider;
    if (!mounted ||
        auth == null ||
        auth.currentUserId != route.uid ||
        auth.isLoading) {
      return;
    }
    if (route.type == FcmNotificationRouteType.appointment) {
      final provider = context.read<AppointmentProvider>();
      Appointment? appointment;
      for (final item in provider.appointments) {
        if (item.id == route.recordId) {
          appointment = item;
          break;
        }
      }
      if (!mounted || auth.currentUserId != route.uid) return;
      if (appointment == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This appointment is no longer available.'),
          ),
        );
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AppointmentDetailScreen(appointment: appointment!),
        ),
      );
      return;
    }

    final medicineProvider = context.read<MedicineProvider>();
    final medicineId = route.type == FcmNotificationRouteType.dose
        ? route.medicineId
        : route.recordId;
    final medicine = medicineId == null
        ? null
        : medicineProvider.findById(medicineId);
    if (!mounted || auth.currentUserId != route.uid) return;
    if (medicine == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This medicine is no longer available.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MedicineDetailScreen(
          medicine: medicine,
          doseLogId: route.type == FcmNotificationRouteType.dose
              ? route.recordId
              : null,
        ),
      ),
    );
  }

  @override
  void dispose() {
    FirebaseMessagingService.instance.setRouteHandler(null);
    NotificationService.instance.setPendingDoseActionListener(null);
    _authProvider?.removeListener(_handleProviderChanged);
    _medicineProvider?.removeListener(_handleProviderChanged);
    _doseProvider?.removeListener(_handleProviderChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        indicatorColor: Theme.of(context).colorScheme.primaryContainer,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Inventory',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
