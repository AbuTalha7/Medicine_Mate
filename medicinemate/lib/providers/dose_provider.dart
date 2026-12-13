import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/dose_log.dart';
import '../repositories/medicine_repository.dart';
import '../utils/dose_schedule.dart';
import '../utils/dose_stats.dart' as dose_stats;
import 'medicine_provider.dart';

enum DoseActionResult { success, noStock, unavailable, alreadyHandled }

class DoseProvider extends ChangeNotifier {
  final MedicineRepository repository;
  final MedicineProvider medicineProvider;
  final DateTime Function() _clock;
  List<DoseLog> _logs = [];
  final Set<String> _busyIds = {};
  final Map<String, DoseLog> _undoLogs = {};
  bool isLoading = false;
  String? error;
  String? _loadedUserId;
  int _loadGeneration = 0;
  String? _generatedScheduleKey;
  Future<void>? _ensureInProgress;
  Future<void>? _loadInProgress;
  bool _hasLoadedLogs = false;

  DoseProvider(
    this.repository,
    this.medicineProvider, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    unawaited(load());
  }

  List<DoseLog> get history => List.unmodifiable(_logs);

  List<DoseLog> get todayDoses {
    final now = _clock();
    return _logs.where((log) => _isSameDay(log.scheduledTime, now)).toList()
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
      _logs = loadedLogs.toList();
      _hasLoadedLogs = true;
      error = null;
    } catch (exception) {
      if (generation != _loadGeneration) return;
      error = exception.toString();
      debugPrint('Loading dose logs failed: $exception');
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
    _hasLoadedLogs = false;
    _generatedScheduleKey = null;
    _undoLogs.clear();
    scheduleMicrotask(() => unawaited(load()));
  }

  Future<void> ensureTodayDoses() => _ensureForCurrentSchedule();

  Future<void> _ensureForCurrentSchedule({bool resetSnoozed = false}) {
    final now = _clock();
    final scheduleKey = _scheduleKey(now);
    final inProgress = _ensureInProgress;
    if (inProgress != null) return inProgress;
    if (!resetSnoozed && _generatedScheduleKey == scheduleKey) {
      return _markLateDoses(now);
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
            await repository.logDose(updated);
            _logs[index] = updated;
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
        await repository.deleteDoseLog(log.id);
        _logs.removeWhere((item) => item.id == log.id);
      }

      _generatedScheduleKey = scheduleKey;
      await _markLateDoses(now);
      error = null;
      notifyListeners();
    } catch (exception) {
      error = exception.toString();
      debugPrint('Generating today\'s doses failed: $exception');
      notifyListeners();
    }
  }

  Future<void> markLateDoses() => _markLateDoses(_clock());

  Future<void> _markLateDoses(DateTime now) async {
    var changed = false;
    for (final log in todayDoses) {
      final isOpen =
          log.status == DoseStatus.upcoming || log.status == DoseStatus.snoozed;
      if (isOpen &&
          now.isAfter(log.scheduledTime.add(const Duration(minutes: 60)))) {
        final missed = log.copyWith(status: DoseStatus.missed);
        await repository.logDose(missed);
        _replaceLocalLog(missed);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  Future<DoseActionResult> markTaken(String logId) async {
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    try {
      final log = _findLog(logId);
      final medicine = log == null
          ? null
          : medicineProvider.findById(log.medicineId);
      if (log == null || medicine == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) return DoseActionResult.alreadyHandled;
      if (medicine.remainingStock <= 0) return DoseActionResult.noStock;

      final previous = log;
      final taken = log.copyWith(
        status: DoseStatus.taken,
        actualTime: _clock(),
        clearActualTime: false,
      );
      final updated = await repository.batchUpdateDoseAndStock(
        taken,
        stockDelta: -1,
        allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
      );
      if (!updated) {
        await medicineProvider.load();
        await load();
        final currentMedicine = medicineProvider.findById(log.medicineId);
        return currentMedicine == null
            ? DoseActionResult.unavailable
            : currentMedicine.remainingStock <= 0
            ? DoseActionResult.noStock
            : DoseActionResult.alreadyHandled;
      }
      _undoLogs[logId] = previous;
      _replaceLocalLog(taken);
      await medicineProvider.load();
      await _refresh();
      return DoseActionResult.success;
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> markSkipped(String logId) async {
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    try {
      final log = _findLog(logId);
      if (log == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) return DoseActionResult.alreadyHandled;
      final skipped = log.copyWith(
        status: DoseStatus.skipped,
        clearActualTime: true,
      );
      await repository.logDose(skipped);
      _undoLogs[logId] = log;
      _replaceLocalLog(skipped);
      await _refresh();
      return DoseActionResult.success;
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> snooze(String logId) async {
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    try {
      final log = _findLog(logId);
      if (log == null) return DoseActionResult.unavailable;
      if (!_isActionable(log)) return DoseActionResult.alreadyHandled;
      final snoozed = log.copyWith(
        status: DoseStatus.snoozed,
        scheduledTime: log.scheduledTime.add(const Duration(minutes: 10)),
        clearActualTime: true,
      );
      await repository.logDose(snoozed);
      _replaceLocalLog(snoozed);
      _undoLogs.remove(logId);
      await _refresh();
      return DoseActionResult.success;
    } finally {
      _finishAction(logId);
    }
  }

  Future<DoseActionResult> undo(String logId) async {
    if (!_startAction(logId)) return DoseActionResult.alreadyHandled;
    try {
      final previous = _undoLogs[logId];
      final current = _findLog(logId);
      if (previous == null || current == null) {
        return DoseActionResult.alreadyHandled;
      }

      if (current.status == DoseStatus.taken) {
        final restored = await repository.batchUpdateDoseAndStock(
          previous,
          stockDelta: 1,
          allowedStatuses: const {DoseStatus.taken},
        );
        if (!restored) return DoseActionResult.alreadyHandled;
        _replaceLocalLog(previous);
        await medicineProvider.load();
      } else if (current.status == DoseStatus.skipped) {
        await repository.logDose(previous);
        _replaceLocalLog(previous);
      } else {
        return DoseActionResult.alreadyHandled;
      }
      _undoLogs.remove(logId);
      await _refresh();
      return DoseActionResult.success;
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
    return dose_stats.adherencePercent(_logs, from, today, now: _clock());
  }

  int get currentStreak => dose_stats.currentStreak(_logs, now: _clock());

  int get longestStreak => dose_stats.longestStreak(_logs, now: _clock());

  List<double?> get weeklyAdherence =>
      dose_stats.weeklyAdherence(_logs, now: _clock());

  int get points =>
      _logs.where((log) => log.status == DoseStatus.taken).length * 10;

  bool get firstDoseUnlocked => points >= 10;
  bool get threeDayUnlocked => currentStreak >= 3;
  bool get sevenDayUnlocked => currentStreak >= 7;
  bool get thirtyDayUnlocked => currentStreak >= 30;
  bool get ninetyDayUnlocked => currentStreak >= 90;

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

  static bool _isSameDay(DateTime first, DateTime second) {
    final localFirst = first.toLocal();
    final localSecond = second.toLocal();
    return localFirst.year == localSecond.year &&
        localFirst.month == localSecond.month &&
        localFirst.day == localSecond.day;
  }
}
