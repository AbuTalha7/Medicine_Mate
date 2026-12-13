import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'inventory_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import '../models/dose_log.dart';
import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import '../utils/dose_notification_action.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final medicineId = NotificationService.instance.takePendingMedicineId();
      if (mounted && medicineId != null) {
        unawaited(
          NotificationService.instance.handleDoseNotification(medicineId),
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
    if (!service.pendingDoseActions.hasPending ||
        auth?.currentUserId == null ||
        auth?.profileLoaded != true ||
        medicines == null ||
        medicines.isLoading ||
        medicines.error != null ||
        doses == null ||
        doses.isLoading ||
        doses.error != null) {
      return;
    }

    _processingDoseActions = true;
    try {
      await doses.ensureTodayDoses();
      if (!mounted || doses.error != null) return;
      while (mounted && service.pendingDoseActions.hasPending) {
        await service.pendingDoseActions.runNext(
          (action) => _applyDoseNotificationAction(action, medicines, doses),
        );
      }
    } catch (error, stackTrace) {
      debugPrint('Processing a dose notification action failed: $error');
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
    MedicineProvider medicines,
    DoseProvider doses,
  ) async {
    DoseLog? dose;
    for (final item in doses.history) {
      if (item.id == action.doseLogId) {
        dose = item;
        break;
      }
    }
    if (dose == null) {
      await _finishNotificationAction(
        action,
        medicines,
        message: 'This dose reminder is no longer available.',
      );
      return;
    }

    final result = switch (action.action) {
      DoseNotificationAction.taken => await doses.markTaken(action.doseLogId),
      DoseNotificationAction.snooze => await doses.snooze(action.doseLogId),
      DoseNotificationAction.skip => await doses.markSkipped(action.doseLogId),
    };

    final message = switch (result) {
      DoseActionResult.success => switch (action.action) {
        DoseNotificationAction.taken => 'Dose marked as taken.',
        DoseNotificationAction.snooze => 'Dose snoozed for 10 minutes.',
        DoseNotificationAction.skip => 'Dose skipped.',
      },
      DoseActionResult.noStock => 'No stock left for this medicine.',
      DoseActionResult.unavailable =>
        'This dose is no longer available. Refresh and retry.',
      DoseActionResult.alreadyHandled => 'Already recorded.',
    };
    final undoable =
        result == DoseActionResult.success &&
        action.action != DoseNotificationAction.snooze;

    final notificationId = action.notificationId;
    if (notificationId != null) {
      await NotificationService.instance.cancelNotification(notificationId);
    }
    if (result == DoseActionResult.success &&
        action.action == DoseNotificationAction.snooze) {
      DoseLog? snoozedDose;
      for (final item in doses.history) {
        if (item.id == action.doseLogId) {
          snoozedDose = item;
          break;
        }
      }
      if (snoozedDose != null &&
          await PreferencesService().loadDoseRemindersEnabled()) {
        await NotificationService.instance.scheduleSnooze(
          snoozedDose,
          10,
          slotIndex: action.slot,
        );
      }
    } else {
      await NotificationService.instance.cancelSnooze(action.doseLogId);
    }

    final medicine = medicines.findById(action.medicineId);
    if (medicine != null) {
      final enabled = await PreferencesService().loadDoseRemindersEnabled();
      await NotificationService.instance.syncMedicine(
        medicine,
        enabled: enabled,
      );
    }
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 8),
        action: undoable
            ? SnackBarAction(
                label: 'UNDO',
                onPressed: () => unawaited(_undoDose(action.doseLogId)),
              )
            : null,
      ),
    );
  }

  Future<void> _finishNotificationAction(
    DoseNotificationActionRequest action,
    MedicineProvider medicines, {
    required String message,
  }) async {
    final notificationId = action.notificationId;
    if (notificationId != null) {
      await NotificationService.instance.cancelNotification(notificationId);
    }
    final medicine = medicines.findById(action.medicineId);
    if (medicine != null) {
      final enabled = await PreferencesService().loadDoseRemindersEnabled();
      await NotificationService.instance.syncMedicine(
        medicine,
        enabled: enabled,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _undoDose(String doseLogId) async {
    try {
      final result = await _doseProvider?.undo(doseLogId);
      if (!mounted || result == DoseActionResult.success) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This dose can no longer be undone.')),
      );
    } catch (error, stackTrace) {
      debugPrint('Undoing a notification dose action failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not undo this dose. Try again.')),
      );
    }
  }

  @override
  void dispose() {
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
