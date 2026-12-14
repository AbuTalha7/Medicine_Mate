import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/dose_log.dart';
import '../repositories/medicine_repository.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import '../utils/dose_reminder_planner.dart';
import '../utils/dose_schedule.dart';
import '../utils/dose_stats.dart' as dose_stats;
import 'medicine_provider.dart';

enum DoseActionResult {
  success,
  reminderSyncFailed,
  noStock,
  unavailable,
  alreadyHandled,
}

class DoseProvider extends ChangeNotifier {
  final MedicineRepository repository;
  final MedicineProvider medicineProvider;
  final DoseActionReminderCoordinator _reminderCoordinator;
  final PreferencesService _preferences;
  final DateTime Function() _clock;
  List<DoseLog> _logs = [];
  final Set<String> _busyIds = {};
  final Map<String, DoseLog> _undoLogs = {};
  Set<String> _knownMedicineIds = {};
  bool isLoading = false;
  String? error;
  String? reminderError;
  String? _loadedUserId;
  int _loadGeneration = 0;
  String? _generatedScheduleKey;
  Future<void>? _ensureInProgress;
  Future<void>? _loadInProgress;
  bool _hasLoadedLogs = false;
  String? _reminderReconciliationKey;
  DoseLogPageCursor? _historyCursor;
  bool _historyPaginationInitialized = false;
  Future<void>? _historyPageOperation;
  bool isLoadingMoreHistory = false;
  String? historyPageError;

  DoseProvider(
    this.repository,
    this.medicineProvider, {
    DateTime Function()? clock,
    DoseActionReminderCoordinator? reminderCoordinator,
    PreferencesService? preferences,
  }) : _clock = clock ?? DateTime.now,
       _reminderCoordinator =
           reminderCoordinator ?? NotificationService.instance,
       _preferences = preferences ?? PreferencesService() {
    _knownMedicineIds = medicineProvider.medicines
        .map((medicine) => medicine.id)
        .toSet();
    medicineProvider.addListener(_onMedicinesChanged);
    unawaited(load());
  }

  List<DoseLog> get history => List.unmodifiable(_logs);
  bool get hasMoreHistory =>
      _historyPaginationInitialized && _historyCursor != null;

  List<DoseLog> get todayDoses {
    final now = _clock();
    return _logs
        .where(
          (log) =>
              _isSameDay(log.scheduledTime, now) &&
              (!_isOpen(log) ||
                  medicineProvider.findById(log.medicineId) != null),
        )
        .toList()
      ..sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
  }

  List<DoseLog> dosesForMedicineToday(String medicineId) =>
      todayDoses.where((log) => log.medicineId == medicineId).toList();

  bool isActionInProgress(String logId) => _busyIds.contains(logId);

  Future<void> load() {
    final inProgress = _loadInProgress;
    if (inProgress != null) return inProgress;

    final generation = ++_loadGeneration;
    final operation = _loadDoseLogs(generation);
    _loadInProgress = operation;
    return operation.whenComplete(() {
      if (identical(_loadInProgress, operation)) _loadInProgress = null;
    });
  }

  Future<void> _loadDoseLogs(int generation) async {
    isLoading = true;
    notifyListeners();
    try {
      final now = _clock();
      final from = DateTime(now.year, now.month, now.day - 400);
      final loadedLogs = await repository.getDoseLogsSince(from);
      if (generation != _loadGeneration) return;
      final previousReminderState = _reminderStateKey(_logs, now);
      final nextReminderState = _reminderStateKey(loadedLogs, now);
      if (previousReminderState != nextReminderState) {
        _reminderReconciliationKey = null;
      }
      final olderLogs = _logs.where(
        (log) => log.scheduledTime.toLocal().isBefore(from.toLocal()),
      );
      _logs = _mergeDoseLogs(olderLogs, loadedLogs);
      if (!_historyPaginationInitialized) {
        _historyCursor = DoseLogPageCursor(olderThan: from);
        _historyPaginationInitialized = true;
      }
      if (!medicineProvider.isLoading && medicineProvider.error == null) {
        _pruneOrphanedActiveLogs(_clock());
      }
      _hasLoadedLogs = true;
      error = null;
    } catch (exception) {
      if (generation != _loadGeneration) return;
      error = exception.toString();
      debugPrint('Loading dose logs failed: ${exception.runtimeType}');
    } finally {
      if (generation == _loadGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  void reloadForUser(String? userId) {
    if (_loadedUserId == userId) return;
    _loadedUserId = userId;
    _loadGeneration++;
    _loadInProgress = null;
    _logs = [];
    _historyCursor = null;
    _historyPaginationInitialized = false;
    _historyPageOperation = null;
    isLoadingMoreHistory = false;
    historyPageError = null;
    _hasLoadedLogs = false;
    _generatedScheduleKey = null;
    _reminderReconciliationKey = null;
    _undoLogs.clear();
    scheduleMicrotask(() => unawaited(load()));
  }

  Future<void> loadMoreHistory({int pageSize = 50}) {
    final running = _historyPageOperation;
    if (running != null) return running;
    final cursor = _historyCursor;
    if (!_historyPaginationInitialized || cursor == null) {
      return Future<void>.value();
    }

    final generation = _loadGeneration;
    final operation = _loadHistoryPage(cursor, pageSize, generation);
    _historyPageOperation = operation;
    return operation.whenComplete(() {
      if (identical(_historyPageOperation, operation)) {
        _historyPageOperation = null;
        isLoadingMoreHistory = false;
        notifyListeners();
      }
    });
  }

  Future<void> ensureHistoryBefore(DateTime date) async {
    final target = date.toLocal();
    while (hasMoreHistory) {
      final oldest = _logs.isEmpty
          ? null
          : _logs
                .map((log) => log.scheduledTime.toLocal())
                .reduce(
                  (first, second) => first.isBefore(second) ? first : second,
                );
      if (oldest != null && !oldest.isAfter(target)) return;
      await loadMoreHistory();
      if (historyPageError != null) return;
    }
  }

  Future<void> _loadHistoryPage(
    DoseLogPageCursor cursor,
    int pageSize,
    int generation,
  ) async {
    isLoadingMoreHistory = true;
    historyPageError = null;
    notifyListeners();
    try {
      final page = await repository.getDoseLogsPage(
        pageSize: pageSize,
        cursor: cursor,
      );
      if (generation != _loadGeneration) return;
      _logs = _mergeDoseLogs(_logs, page.logs);
      _historyCursor = page.nextCursor;
      if (!medicineProvider.isLoading && medicineProvider.error == null) {
        _pruneOrphanedActiveLogs(_clock());
      }
    } catch (exception) {
      if (generation != _loadGeneration) return;
      historyPageError = exception.toString();
      debugPrint('Loading older dose history failed: ${exception.runtimeType}');
    }
    notifyListeners();
  }

  List<DoseLog> _mergeDoseLogs(
    Iterable<DoseLog> existing,
    Iterable<DoseLog> incoming,
  ) {
    final byId = <String, DoseLog>{for (final log in existing) log.id: log};
    for (final log in incoming) {
      byId[log.id] = log;
    }
    final result = byId.values.toList()
      ..sort((first, second) {
        final dateOrder = first.scheduledTime.compareTo(second.scheduledTime);
        return dateOrder != 0 ? dateOrder : first.id.compareTo(second.id);
      });
    return result;
  }

  Future<void> ensureTodayDoses() => _ensureForCurrentSchedule();

  Future<void> _ensureForCurrentSchedule({bool resetSnoozed = false}) {
    final now = _clock();
    final scheduleKey = _scheduleKey(now);
    final inProgress = _ensureInProgress;
    if (inProgress != null) return inProgress;
    if (!resetSnoozed && _generatedScheduleKey == scheduleKey) {
      return _markLateDoses(now)
          .then((_) => _reconcileTodayReminders(scheduleKey));
    }

    final operation = _ensureTodayDoses(
      now,
      scheduleKey,
      resetSnoozed: resetSnoozed,
    );
    _ensureInProgress = operation;
    return operation.whenComplete(() {
      if (identical(_ensureInProgress, operation)) {
        _ensureInProgress = null;
      }
    });
  }

  Future<void> generateTodayDoses() => ensureTodayDoses();

  Future<void> regenerateTodayDoses() =>
      _ensureForCurrentSchedule(resetSnoozed: true);

  Future<void> _ensureTodayDoses(
    DateTime now,
    String scheduleKey, {
    required bool resetSnoozed,
  }) async {
    try {
      if (!_hasLoadedLogs) {
        await load();
        if (!_hasLoadedLogs) return;
      }
      final expectedByMedicine = <String, List<DoseLog>>{};
      for (final medicine in medicineProvider.medicines) {
        expectedByMedicine[medicine.id] = generateDailyDoses(medicine, now);
      }

      final expectedIds = <String>{};
      for (final entry in expectedByMedicine.entries) {
        for (final expected in entry.value) {
          expectedIds.add(expected.id);
          final index = _logs.indexWhere((log) => log.id == expected.id);
          if (index < 0) {
            _logs.add(await repository.createDoseLogIfMissing(expected));
            continue;
          }

          final existing = _logs[index];
          final hasOpenStatus =
              existing.status == DoseStatus.upcoming ||
              (resetSnoozed && existing.status == DoseStatus.snoozed);
          if (hasOpenStatus &&
              existing.scheduledTime != expected.scheduledTime) {
            final updated = existing.copyWith(
              scheduledTime: expected.scheduledTime,
              status: DoseStatus.upcoming,
              clearActualTime: true,
            );
            final changed = await _transitionDose(
              updated,
              stockDelta: 0,
              allowedStatuses: {existing.status},
            );
            if (changed) {
              _logs[index] = updated;
              await _syncReminderForDose(updated);
            } else {
              await _reloadActionState();
            }
          }
        }
      }

      final obsoleteOpenLogs = _logs.where((log) {
        final hasOpenStatus =
            log.status == DoseStatus.upcoming ||
            log.status == DoseStatus.snoozed;
        return hasOpenStatus &&
            _isSameDay(log.scheduledTime, now) &&
            expectedByMedicine.containsKey(log.medicineId) &&
            !expectedIds.contains(log.id);
      }).toList();
      for (final log in obsoleteOpenLogs) {
        final deleted = await repository.deleteDoseLogIfStatus(log.id, const {
          DoseStatus.upcoming,
          DoseStatus.snoozed,
        });
        if (deleted) {
          await _cancelReminderForDose(log);
          _logs.removeWhere((item) => item.id == log.id);
        } else {
          await _reloadActionState();
        }
      }

      _generatedScheduleKey = scheduleKey;
      await _markLateDoses(now);
      await _reconcileTodayReminders(scheduleKey);
      error = null;
      notifyListeners();
    } catch (exception) {
      await _reloadActionState();
      error = exception.toString();
      debugPrint(
        'Generating today\'s doses failed (${exception.runtimeType}).',
      );
      notifyListeners();
    }
  }

  Future<void> markLateDoses() async {
    final now = _clock();
    await _markLateDoses(now);
    await _reconcileTodayReminders(_scheduleKey(now));
  }

  Future<void> reconcileReminderForDose(
    String logId, {
    required String expectedUserId,
  }) async {
    if (expectedUserId.trim().isEmpty ||
        !_isCurrentActionUser(expectedUserId)) {
      return;
    }
    final dose = _findLog(logId);
    if (dose != null) {
      await _syncReminderForDose(dose, expectedUserId: expectedUserId);
    }
  }

  Future<void> _markLateDoses(DateTime now) async {
    var changed = false;
    for (final log in todayDoses) {
      final isOpen =
          log.status == DoseStatus.upcoming || log.status == DoseStatus.snoozed;
      if (isOpen &&
          now.isAfter(log.scheduledTime.add(const Duration(minutes: 60)))) {
        final missed = log.copyWith(status: DoseStatus.missed);
        final updated = await _transitionDose(
          missed,
          stockDelta: 0,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
        );
        if (updated) {
          _replaceLocalLog(missed);
          changed = true;
        } else {
          await _reloadActionState();
        }
      }
    }
    if (changed) {
      _reminderReconciliationKey = null;
      notifyListeners();
    }
  }

  Future<void> _reconcileTodayReminders(String scheduleKey) async {
    if (_reminderReconciliationKey == scheduleKey) return;
    final userId = _resolveActionUser(null);
    if (userId == null || !_isCurrentActionUser(userId)) return;
    for (final dose in todayDoses) {
      if (!await _syncReminderForDose(dose, expectedUserId: userId)) return;
      if (!_isCurrentActionUser(userId)) return;
    }
    _reminderReconciliationKey = scheduleKey;
  }

  Future<DoseActionResult> markTaken(
    String logId, {
    String? expectedUserId,
  }) async {
    if (expectedUserId != null && expectedUserId.trim().isEmpty) {
      return DoseActionResult.unavailable;
    }
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    final actionUserId = _resolveActionUser(expectedUserId);
    try {
      final log = _findLog(logId);
      if (log == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) {
        return await _resolveRejectedTransition(logId, log.medicineId);
      }

      final previous = log;
      final taken = log.copyWith(
        status: DoseStatus.taken,
        actualTime: _clock(),
        clearActualTime: false,
      );
      bool updated;
      try {
        updated = await _transitionDose(
          taken,
          stockDelta: -1,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
          expectedUserId: actionUserId,
        );
      } catch (_) {
        if (_matchesDoseState(_findLog(logId), taken)) {
          return await _completeCommittedAction(
            taken,
            undoLog: previous,
            actionUserId: actionUserId,
            refreshMedicine: true,
          );
        }
        rethrow;
      }
      if (!updated) {
        return await _resolveRejectedTransition(
          logId,
          log.medicineId,
          checkStock: true,
        );
      }
      return await _completeCommittedAction(
        taken,
        undoLog: previous,
        actionUserId: actionUserId,
        refreshMedicine: true,
      );
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> markSkipped(
    String logId, {
    String? expectedUserId,
  }) async {
    if (expectedUserId != null && expectedUserId.trim().isEmpty) {
      return DoseActionResult.unavailable;
    }
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    final actionUserId = _resolveActionUser(expectedUserId);
    try {
      final log = _findLog(logId);
      if (log == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) {
        return await _resolveRejectedTransition(logId, log.medicineId);
      }
      final skipped = log.copyWith(
        status: DoseStatus.skipped,
        clearActualTime: true,
      );
      bool updated;
      try {
        updated = await _transitionDose(
          skipped,
          stockDelta: 0,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
          expectedUserId: actionUserId,
        );
      } catch (_) {
        if (_matchesDoseState(_findLog(logId), skipped)) {
          return await _completeCommittedAction(
            skipped,
            undoLog: log,
            actionUserId: actionUserId,
          );
        }
        rethrow;
      }
      if (!updated) {
        return await _resolveRejectedTransition(logId, log.medicineId);
      }
      return await _completeCommittedAction(
        skipped,
        undoLog: log,
        actionUserId: actionUserId,
      );
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> snooze(
    String logId, {
    String? expectedUserId,
  }) async {
    if (expectedUserId != null && expectedUserId.trim().isEmpty) {
      return DoseActionResult.unavailable;
    }
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    final actionUserId = _resolveActionUser(expectedUserId);
    try {
      final log = _findLog(logId);
      if (log == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) {
        return await _resolveRejectedTransition(logId, log.medicineId);
      }
      final snoozed = log.copyWith(
        status: DoseStatus.snoozed,
        scheduledTime: _clock().add(const Duration(minutes: 10)),
        clearActualTime: true,
      );
      bool updated;
      try {
        updated = await _transitionDose(
          snoozed,
          stockDelta: 0,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
          expectedUserId: actionUserId,
        );
      } catch (_) {
        if (_matchesDoseState(_findLog(logId), snoozed)) {
          return await _completeCommittedAction(
            snoozed,
            actionUserId: actionUserId,
          );
        }
        rethrow;
      }
      if (!updated) {
        return await _resolveRejectedTransition(logId, log.medicineId);
      }
      _undoLogs.remove(logId);
      return await _completeCommittedAction(
        snoozed,
        actionUserId: actionUserId,
      );
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> undo(String logId, {String? expectedUserId}) async {
    if (expectedUserId != null && expectedUserId.trim().isEmpty) {
      return DoseActionResult.unavailable;
    }
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    final actionUserId = _resolveActionUser(expectedUserId);
    try {
      final previous = _undoLogs[logId];
      final current = _findLog(logId);
      if (previous == null || current == null) {
        return DoseActionResult.alreadyHandled;
      }

      if (current.status == DoseStatus.taken) {
        bool restored;
        try {
          restored = await _transitionDose(
            previous,
            stockDelta: 1,
            allowedStatuses: const {DoseStatus.taken},
            expectedUserId: actionUserId,
          );
        } catch (_) {
          if (_matchesDoseState(_findLog(logId), previous)) {
            _undoLogs.remove(logId);
            return await _completeCommittedAction(
              previous,
              actionUserId: actionUserId,
              refreshMedicine: true,
            );
          }
          rethrow;
        }
        if (!restored) {
          _undoLogs.remove(logId);
          return await _resolveRejectedTransition(logId, current.medicineId);
        }
      } else if (current.status == DoseStatus.skipped) {
        bool restored;
        try {
          restored = await _transitionDose(
            previous,
            stockDelta: 0,
            allowedStatuses: const {DoseStatus.skipped},
            expectedUserId: actionUserId,
          );
        } catch (_) {
          if (_matchesDoseState(_findLog(logId), previous)) {
            _undoLogs.remove(logId);
            return await _completeCommittedAction(
              previous,
              actionUserId: actionUserId,
            );
          }
          rethrow;
        }
        if (!restored) {
          _undoLogs.remove(logId);
          return await _resolveRejectedTransition(logId, current.medicineId);
        }
      } else {
        return DoseActionResult.alreadyHandled;
      }
      _undoLogs.remove(logId);
      return await _completeCommittedAction(
        previous,
        actionUserId: actionUserId,
        refreshMedicine: current.status == DoseStatus.taken,
      );
    } finally {
      _finishAction(logId);
    }
  }

  int get todayTakenCount =>
      todayDoses.where((log) => log.status == DoseStatus.taken).length;

  int get todayTotalCount => todayDoses.length;

  DoseLog? get nextUpcomingDose {
    final now = _clock();
    final candidates = todayDoses.where((log) {
      final isOpen =
          log.status == DoseStatus.upcoming || log.status == DoseStatus.snoozed;
      return isOpen &&
          !now.isAfter(log.scheduledTime.add(const Duration(minutes: 60)));
    }).toList()..sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    return candidates.isEmpty ? null : candidates.first;
  }

  double adherenceForDays(int days) {
    final today = dose_stats.localDay(_clock());
    final from = DateTime(today.year, today.month, today.day - days + 1);
    return dose_stats.adherencePercent(
      _logsForStats,
      from,
      today,
      now: _clock(),
    );
  }

  int get currentStreak =>
      dose_stats.currentStreak(_logsForStats, now: _clock());

  int get longestStreak =>
      dose_stats.longestStreak(_logsForStats, now: _clock());

  List<double?> get weeklyAdherence =>
      dose_stats.weeklyAdherence(_logsForStats, now: _clock());

  int get points =>
      _logs.where((log) => log.status == DoseStatus.taken).length * 10;

  bool get firstDoseUnlocked => points >= 10;
  bool get threeDayUnlocked => currentStreak >= 3;
  bool get sevenDayUnlocked => currentStreak >= 7;
  bool get thirtyDayUnlocked => currentStreak >= 30;
  bool get ninetyDayUnlocked => currentStreak >= 90;

  List<DoseLog> get _logsForStats => _logs
      .where(
        (log) =>
            !_isOpen(log) || medicineProvider.findById(log.medicineId) != null,
      )
      .toList();

  Future<void> _refresh() async {
    notifyListeners();
  }

  bool _startAction(String id) {
    if (!_busyIds.add(id)) return false;
    notifyListeners();
    return true;
  }

  void _finishAction(String id) {
    _busyIds.remove(id);
    notifyListeners();
  }

  bool _isActionable(DoseLog log) =>
      log.status == DoseStatus.upcoming || log.status == DoseStatus.snoozed;

  bool _isOpen(DoseLog log) => _isActionable(log);

  void _onMedicinesChanged() {
    if (medicineProvider.isLoading || medicineProvider.error != null) return;

    final currentIds = medicineProvider.medicines
        .map((medicine) => medicine.id)
        .toSet();
    final removedIds = _knownMedicineIds.difference(currentIds);
    final removedOpenLogs = _logs
        .where((log) => removedIds.contains(log.medicineId) && _isOpen(log))
        .toList();
    _knownMedicineIds = currentIds;
    final previousLogCount = _logs.length;
    _pruneOrphanedActiveLogs(_clock());
    final previousUndoCount = _undoLogs.length;
    _undoLogs.removeWhere((_, log) => !currentIds.contains(log.medicineId));
    for (final log in removedOpenLogs) {
      unawaited(_cancelReminderForDose(log));
    }
    if (removedIds.isNotEmpty) _generatedScheduleKey = null;
    if (removedIds.isNotEmpty ||
        _logs.length != previousLogCount ||
        _undoLogs.length != previousUndoCount) {
      notifyListeners();
    }
  }

  void _pruneOrphanedActiveLogs(DateTime now) {
    final medicineIds = medicineProvider.medicines
        .map((medicine) => medicine.id)
        .toSet();
    _logs.removeWhere(
      (log) =>
          _isOpen(log) &&
          log.scheduledTime.isAfter(now) &&
          !medicineIds.contains(log.medicineId),
    );
  }

  Future<bool> _transitionDose(
    DoseLog updated, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    try {
      return await repository.batchUpdateDoseAndStock(
        updated,
        stockDelta: stockDelta,
        allowedStatuses: allowedStatuses,
        expectedUserId:
            expectedUserId ??
            _loadedUserId ??
            _reminderCoordinator.authenticatedUserId,
      );
    } catch (_) {
      await _reloadActionState();
      rethrow;
    }
  }

  Future<DoseActionResult> _resolveRejectedTransition(
    String logId,
    String medicineId, {
    bool checkStock = false,
  }) async {
    await _reloadActionState();
    final log = _findLog(logId);
    if (log != null) await _syncReminderForDose(log);
    final medicine = medicineProvider.findById(medicineId);
    if (log == null || medicine == null) return DoseActionResult.unavailable;
    if (checkStock && _isActionable(log) && medicine.remainingStock <= 0) {
      return DoseActionResult.noStock;
    }
    return DoseActionResult.alreadyHandled;
  }

  Future<DoseActionResult> _completeCommittedAction(
    DoseLog updated, {
    DoseLog? undoLog,
    required String? actionUserId,
    bool refreshMedicine = false,
  }) async {
    if (!_isCurrentActionUser(actionUserId)) return DoseActionResult.success;

    if (undoLog != null &&
        medicineProvider.findById(updated.medicineId) != null) {
      _undoLogs[updated.id] = undoLog;
    }
    _replaceLocalLog(updated);
    if (refreshMedicine) await medicineProvider.load();
    if (!_isCurrentActionUser(actionUserId)) return DoseActionResult.success;

    final reminderSynced = await _syncReminderForDose(
      updated,
      expectedUserId: actionUserId,
    );
    if (!_isCurrentActionUser(actionUserId)) return DoseActionResult.success;
    await _refresh();
    return reminderSynced
        ? DoseActionResult.success
        : DoseActionResult.reminderSyncFailed;
  }

  Future<bool> _syncReminderForDose(
    DoseLog doseLog, {
    String? expectedUserId,
  }) async {
    final userId =
        expectedUserId ??
        _loadedUserId ??
        _reminderCoordinator.authenticatedUserId;
    if (userId == null || !_isCurrentActionUser(userId)) return true;

    try {
      final enabled = await _preferences.loadDoseRemindersEnabled(
        userId: userId,
      );
      if (!_isCurrentActionUser(userId)) return true;
      final result = await _reminderCoordinator.reconcileDoseAction(
        doseLog: doseLog,
        slotIndex: doseSlotIndexFromLog(doseLog),
        medicine: medicineProvider.findById(doseLog.medicineId),
        enabled: enabled,
        userId: userId,
      );
      if (!_isCurrentActionUser(userId) ||
          result == DoseReminderSyncResult.accountChanged) {
        return true;
      }

      if (result == DoseReminderSyncResult.failed ||
          result == DoseReminderSyncResult.permissionDenied) {
        reminderError = result == DoseReminderSyncResult.permissionDenied
            ? 'Dose saved, but notifications are disabled.'
            : 'Dose saved, but its reminder could not be updated.';
        debugPrint(reminderError);
        return false;
      }

      reminderError = null;
      return true;
    } catch (exception, stackTrace) {
      reminderError = 'Dose saved, but its reminder could not be updated.';
      debugPrint('$reminderError ${exception.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> _cancelReminderForDose(DoseLog doseLog) async {
    final userId = _resolveActionUser(null);
    if (userId == null || !_isCurrentActionUser(userId)) return;
    try {
      final result = await _reminderCoordinator.reconcileDoseAction(
        doseLog: doseLog,
        slotIndex: doseSlotIndexFromLog(doseLog),
        medicine: null,
        enabled: false,
        userId: userId,
      );
      if (result == DoseReminderSyncResult.failed) {
        reminderError = 'A stale dose reminder could not be canceled.';
        debugPrint(reminderError);
      }
    } catch (exception, stackTrace) {
      reminderError = 'A stale dose reminder could not be canceled.';
      debugPrint('$reminderError ${exception.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String? _resolveActionUser(String? expectedUserId) =>
      expectedUserId ??
      _loadedUserId ??
      _reminderCoordinator.authenticatedUserId;

  bool _isCurrentActionUser(String? userId) {
    if (userId == null) return true;
    return (_loadedUserId == null || _loadedUserId == userId) &&
        _reminderCoordinator.isAuthenticatedFor(userId);
  }

  Future<void> _reloadActionState() async {
    await Future.wait([load(), medicineProvider.load()]);
  }

  bool _matchesDoseState(DoseLog? current, DoseLog expected) =>
      current != null &&
      current.id == expected.id &&
      current.medicineId == expected.medicineId &&
      current.status == expected.status &&
      current.scheduledTime == expected.scheduledTime &&
      current.actualTime == expected.actualTime;

  void _replaceLocalLog(DoseLog log) {
    final index = _logs.indexWhere((item) => item.id == log.id);
    if (index < 0) {
      _logs.add(log);
    } else {
      _logs[index] = log;
    }
  }

  DoseLog? _findLog(String id) {
    for (final log in _logs) {
      if (log.id == id) return log;
    }
    return null;
  }

  String _scheduleKey(DateTime now) {
    final medicines = medicineProvider.medicines.toList()
      ..sort((first, second) => first.id.compareTo(second.id));
    final date =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    return '$date|${medicines.map((item) => '${item.id}:${item.frequency}:${item.time}').join('|')}';
  }

  String _reminderStateKey(Iterable<DoseLog> logs, DateTime now) {
    final today =
        logs.where((log) => _isSameDay(log.scheduledTime, now)).toList()
          ..sort((first, second) => first.id.compareTo(second.id));
    return today
        .map(
          (log) =>
              '${log.id}:${log.status.name}:${log.scheduledTime.toIso8601String()}',
        )
        .join('|');
  }

  static bool _isSameDay(DateTime first, DateTime second) {
    final localFirst = first.toLocal();
    final localSecond = second.toLocal();
    return localFirst.year == localSecond.year &&
        localFirst.month == localSecond.month &&
        localFirst.day == localSecond.day;
  }

  @override
  void dispose() {
    medicineProvider.removeListener(_onMedicinesChanged);
    super.dispose();
  }
}
