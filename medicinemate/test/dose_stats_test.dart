import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/utils/dose_stats.dart';

void main() {
  group('dose statistics', () {
    final now = DateTime(2026, 12, 13, 12);

    test('empty logs produce safe empty statistics', () {
      expect(logsForDay([], now), isEmpty);
      expect(statusCountsForDay([], now).completed, 0);
      expect(adherencePercent([], now, now, now: now), 0);
      expect(weeklyAdherence([], now: now), everyElement(isNull));
      expect(
        monthSummary([], 2026, 12).values,
        everyElement(DoseDayStatus.none),
      );
      expect(bestAndWorstDay([], now, now, now: now).best, isNull);
      expect(longestStreak([], now: now), 0);
    });

    test('upcoming-only logs are not counted as adherence', () {
      final logs = [
        _log('future', DateTime(2026, 12, 13, 18), DoseStatus.upcoming),
        _log('snoozed', DateTime(2026, 12, 13, 19), DoseStatus.snoozed),
      ];

      expect(statusCountsForDay(logs, now).upcoming, 2);
      expect(adherencePercent(logs, now, now, now: now), 0);
      expect(weeklyAdherence(logs, now: now).last, 0);
      expect(weeklyAdherence(logs, now: now).first, isNull);
      expect(
        monthSummary(logs, 2026, 12)[DateTime(2026, 12, 13)],
        DoseDayStatus.upcoming,
      );
    });

    test('mixed statuses count only taken, missed, and skipped doses', () {
      final logs = [
        _log('taken', DateTime(2026, 12, 13, 8), DoseStatus.taken),
        _log('missed', DateTime(2026, 12, 13, 9), DoseStatus.missed),
        _log('skipped', DateTime(2026, 12, 13, 10), DoseStatus.skipped),
        _log('future', DateTime(2026, 12, 13, 18), DoseStatus.upcoming),
      ];

      final counts = statusCountsForDay(logs, now);
      expect(logsForDay(logs, now), hasLength(4));
      expect(
        (counts.taken, counts.missed, counts.skipped, counts.upcoming),
        (1, 1, 1, 1),
      );
      expect(adherencePercent(logs, now, now, now: now), closeTo(1 / 3, 0.001));
      expect(totalsTaken(logs, now, now, now: now), 1);
      expect(totalsMissed(logs, now, now, now: now), 1);
      expect(totalsSkipped(logs, now, now, now: now), 1);
      expect(
        monthSummary(logs, 2026, 12)[DateTime(2026, 12, 13)],
        DoseDayStatus.someMissed,
      );
    });

    test('month summary respects month boundaries', () {
      final logs = [
        _log('december', DateTime(2026, 12, 31, 8), DoseStatus.taken),
        _log('january', DateTime(2027, 1, 1, 8), DoseStatus.missed),
      ];
      final december = monthSummary(logs, 2026, 12);
      final january = monthSummary(logs, 2027, 1);

      expect(december, hasLength(31));
      expect(december[DateTime(2026, 12, 31)], DoseDayStatus.allTaken);
      expect(december[DateTime(2027, 1, 1)], isNull);
      expect(january, hasLength(31));
      expect(january[DateTime(2027, 1, 1)], DoseDayStatus.someMissed);
    });

    test('month summary supports leap-year February', () {
      final february = monthSummary(
        [_log('leap-day', DateTime(2024, 2, 29, 8), DoseStatus.taken)],
        2024,
        2,
      );

      expect(february, hasLength(29));
      expect(february[DateTime(2024, 2, 29)], DoseDayStatus.allTaken);
      expect(february[DateTime(2024, 3, 1)], isNull);
    });

    test('weekly adherence includes the Monday-to-Sunday week boundary', () {
      final logs = [
        _log('monday', DateTime(2026, 12, 7, 8), DoseStatus.taken),
        _log('sunday', DateTime(2026, 12, 13, 8), DoseStatus.missed),
      ];

      expect(weeklyAdherence(logs, now: now), [
        1.0,
        null,
        null,
        null,
        null,
        null,
        0.0,
      ]);
    });

    test('adherence excludes future scheduled upcoming doses', () {
      final logs = [
        _log('done', DateTime(2026, 12, 13, 8), DoseStatus.taken),
        _log('future', DateTime(2026, 12, 13, 18), DoseStatus.upcoming),
      ];

      expect(adherencePercent(logs, now, now, now: now), 1);
    });

    test('best and worst days use completed doses only', () {
      final logs = [
        _log('best-1', DateTime(2026, 12, 11, 8), DoseStatus.taken),
        _log('best-2', DateTime(2026, 12, 11, 20), DoseStatus.taken),
        _log('worst-1', DateTime(2026, 12, 12, 8), DoseStatus.missed),
        _log('worst-2', DateTime(2026, 12, 12, 20), DoseStatus.skipped),
        _log('future', DateTime(2026, 12, 13, 18), DoseStatus.upcoming),
      ];
      final result = bestAndWorstDay(
        logs,
        DateTime(2026, 12, 11),
        DateTime(2026, 12, 13),
        now: now,
      );

      expect(result.best?.day, DateTime(2026, 12, 11));
      expect(result.best?.percent, 1);
      expect(result.worst?.day, DateTime(2026, 12, 12));
      expect(result.worst?.percent, 0);
    });

    test('longest and current streaks skip days with no scheduled doses', () {
      final logs = [
        _log('first', DateTime(2026, 12, 7, 8), DoseStatus.taken),
        _log('second', DateTime(2026, 12, 9, 8), DoseStatus.taken),
        _log('third', DateTime(2026, 12, 10, 8), DoseStatus.taken),
        _log('missed', DateTime(2026, 12, 11, 8), DoseStatus.missed),
        _log('today', DateTime(2026, 12, 13, 8), DoseStatus.taken),
        _log('today-future', DateTime(2026, 12, 13, 18), DoseStatus.upcoming),
      ];

      expect(longestStreak(logs, now: now), 3);
      expect(currentStreak(logs, now: now), 0);
    });
  });
}

DoseLog _log(String id, DateTime scheduledTime, DoseStatus status) => DoseLog(
  id: id,
  medicineId: 'medicine',
  scheduledTime: scheduledTime,
  status: status,
);
