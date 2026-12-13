import '../models/dose_log.dart';

enum DoseDayStatus { allTaken, someMissed, someSkipped, upcoming, none }

class DoseStatusCounts {
  final int taken;
  final int missed;
  final int skipped;
  final int upcoming;

  const DoseStatusCounts({
    this.taken = 0,
    this.missed = 0,
    this.skipped = 0,
    this.upcoming = 0,
  });

  int get completed => taken + missed + skipped;

  double get adherence => completed == 0 ? 0 : taken / completed;
}

class DoseTotals {
  final int taken;
  final int missed;
  final int skipped;

  const DoseTotals({
    required this.taken,
    required this.missed,
    required this.skipped,
  });

  int get total => taken + missed + skipped;
}

class DailyAdherence {
  final DateTime day;
  final int taken;
  final int missed;
  final int skipped;

  const DailyAdherence({
    required this.day,
    required this.taken,
    required this.missed,
    required this.skipped,
  });

  int get total => taken + missed + skipped;

  double get percent => total == 0 ? 0 : taken / total;
}

class BestWorstDay {
  final DailyAdherence? best;
  final DailyAdherence? worst;

  const BestWorstDay({required this.best, required this.worst});
}

DateTime localDay(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

List<DoseLog> logsForDay(List<DoseLog> logs, DateTime day) {
  final target = localDay(day);
  return logs.where((log) => _sameDay(log.scheduledTime, target)).toList();
}

List<DoseLog> logsForPeriod(List<DoseLog> logs, DateTime from, DateTime to) {
  final start = localDay(from);
  final end = localDay(to);
  if (end.isBefore(start)) return const [];
  return logs.where((log) {
    final day = localDay(log.scheduledTime);
    return !day.isBefore(start) && !day.isAfter(end);
  }).toList();
}

DoseStatusCounts statusCountsForDay(List<DoseLog> logs, DateTime day) {
  var taken = 0;
  var missed = 0;
  var skipped = 0;
  var upcoming = 0;
  for (final log in logsForDay(logs, day)) {
    switch (log.status) {
      case DoseStatus.taken:
        taken++;
      case DoseStatus.missed:
        missed++;
      case DoseStatus.skipped:
        skipped++;
      case DoseStatus.upcoming || DoseStatus.snoozed:
        upcoming++;
    }
  }
  return DoseStatusCounts(
    taken: taken,
    missed: missed,
    skipped: skipped,
    upcoming: upcoming,
  );
}

double adherencePercent(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) {
  final currentTime = now ?? DateTime.now();
  final counts = _countsForPeriod(logs, from, to, currentTime);
  return counts.adherence;
}

List<double?> weeklyAdherence(List<DoseLog> logs, {DateTime? now}) {
  final today = localDay(now ?? DateTime.now());
  return List.generate(7, (index) {
    final day = DateTime(today.year, today.month, today.day - 6 + index);
    if (logsForDay(logs, day).isEmpty) return null;
    final counts = statusCountsForDay(logs, day);
    return counts.adherence;
  });
}

Map<DateTime, DoseDayStatus> monthSummary(
  List<DoseLog> logs,
  int year,
  int month,
) {
  final daysInMonth = DateTime(year, month + 1, 0).day;
  return {
    for (var dayNumber = 1; dayNumber <= daysInMonth; dayNumber++)
      DateTime(year, month, dayNumber): _dayStatus(
        statusCountsForDay(logs, DateTime(year, month, dayNumber)),
      ),
  };
}

BestWorstDay bestAndWorstDay(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) {
  final currentTime = now ?? DateTime.now();
  final periodLogs = logsForPeriod(logs, from, to);
  final days = <DateTime>{};
  for (final log in periodLogs) {
    if (_isCompleted(log.status)) days.add(localDay(log.scheduledTime));
  }

  DailyAdherence? best;
  DailyAdherence? worst;
  for (final day in days.toList()..sort()) {
    final counts = _countsForPeriod(logs, day, day, currentTime);
    if (counts.completed == 0) continue;
    final summary = DailyAdherence(
      day: day,
      taken: counts.taken,
      missed: counts.missed,
      skipped: counts.skipped,
    );
    if (best == null || summary.percent > best.percent) best = summary;
    if (worst == null || summary.percent < worst.percent) worst = summary;
  }
  return BestWorstDay(best: best, worst: worst);
}

DoseTotals totalsForPeriod(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) {
  final counts = _countsForPeriod(logs, from, to, now ?? DateTime.now());
  return DoseTotals(
    taken: counts.taken,
    missed: counts.missed,
    skipped: counts.skipped,
  );
}

int totalsTaken(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) => totalsForPeriod(logs, from, to, now: now).taken;

int totalsMissed(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) => totalsForPeriod(logs, from, to, now: now).missed;

int totalsSkipped(
  List<DoseLog> logs,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) => totalsForPeriod(logs, from, to, now: now).skipped;

int currentStreak(List<DoseLog> logs, {DateTime? now}) {
  final today = localDay(now ?? DateTime.now());
  final grouped = _logsGroupedByDay(logs, today);
  if (grouped.isEmpty) return 0;

  final todayLogs = grouped[today] ?? const <DoseLog>[];
  var day = todayLogs.isNotEmpty && _allTaken(todayLogs)
      ? today
      : DateTime(today.year, today.month, today.day - 1);
  final earliest = grouped.keys.reduce(
    (first, second) => first.isBefore(second) ? first : second,
  );
  var streak = 0;
  while (!day.isBefore(earliest)) {
    final dayLogs = grouped[day];
    if (dayLogs != null && dayLogs.isNotEmpty) {
      if (!_allTaken(dayLogs)) break;
      streak++;
    }
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return streak;
}

int longestStreak(List<DoseLog> logs, {DateTime? now}) {
  final grouped = _logsGroupedByDay(logs, localDay(now ?? DateTime.now()));
  var longest = 0;
  var current = 0;
  for (final day in grouped.keys.toList()..sort()) {
    if (_allTaken(grouped[day]!)) {
      current++;
      if (current > longest) longest = current;
    } else {
      current = 0;
    }
  }
  return longest;
}

DoseStatusCounts _countsForPeriod(
  List<DoseLog> logs,
  DateTime from,
  DateTime to,
  DateTime now,
) {
  var taken = 0;
  var missed = 0;
  var skipped = 0;
  for (final log in logsForPeriod(logs, from, to)) {
    switch (log.status) {
      case DoseStatus.taken:
        taken++;
      case DoseStatus.missed:
        missed++;
      case DoseStatus.skipped:
        skipped++;
      case DoseStatus.upcoming || DoseStatus.snoozed:
        if (log.scheduledTime.toLocal().isAfter(now.toLocal())) continue;
    }
  }
  return DoseStatusCounts(taken: taken, missed: missed, skipped: skipped);
}

Map<DateTime, List<DoseLog>> _logsGroupedByDay(
  List<DoseLog> logs,
  DateTime to,
) {
  final grouped = <DateTime, List<DoseLog>>{};
  for (final log in logs) {
    final day = localDay(log.scheduledTime);
    if (day.isAfter(to)) continue;
    grouped.putIfAbsent(day, () => []).add(log);
  }
  return grouped;
}

DoseDayStatus _dayStatus(DoseStatusCounts counts) {
  if (counts.completed == 0 && counts.upcoming == 0) {
    return DoseDayStatus.none;
  }
  if (counts.missed > 0) return DoseDayStatus.someMissed;
  if (counts.skipped > 0) return DoseDayStatus.someSkipped;
  if (counts.upcoming > 0) return DoseDayStatus.upcoming;
  if (counts.completed > 0 && counts.taken == counts.completed) {
    return DoseDayStatus.allTaken;
  }
  return DoseDayStatus.upcoming;
}

bool _isCompleted(DoseStatus status) =>
    status == DoseStatus.taken ||
    status == DoseStatus.missed ||
    status == DoseStatus.skipped;

bool _allTaken(List<DoseLog> logs) =>
    logs.isNotEmpty && logs.every((log) => log.status == DoseStatus.taken);

bool _sameDay(DateTime first, DateTime second) =>
    first.toLocal().year == second.year &&
    first.toLocal().month == second.month &&
    first.toLocal().day == second.day;
