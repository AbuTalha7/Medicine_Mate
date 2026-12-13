import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/refill_record.dart';
import 'package:medicinemate/utils/refill_stats.dart';

void main() {
  test(
    'groups refills by month newest first and sorts records within month',
    () {
      final groups = groupRefillsByMonth([
        _refill('nov', DateTime(2026, 11, 30), 10),
        _refill('dec-early', DateTime(2026, 12, 2), 20),
        _refill('dec-late', DateTime(2026, 12, 10), 30),
      ]);

      expect(groups.map((group) => refillMonthHeading(group.month)), [
        'December 2026',
        'November 2026',
      ]);
      expect(groups.first.records.map((record) => record.id), [
        'dec-late',
        'dec-early',
      ]);
    },
  );

  test('summarizes this month, last refill and total quantity', () {
    final summary = refillSummary([
      _refill('nov', DateTime(2026, 11, 30), 10),
      _refill('dec-1', DateTime(2026, 12, 2), 20),
      _refill('dec-2', DateTime(2026, 12, 10), 30),
    ], now: DateTime(2026, 12, 13));

    expect(summary.refillsThisMonth, 2);
    expect(summary.lastRefillDate, DateTime(2026, 12, 10));
    expect(summary.totalUnitsAdded, 60);
  });

  test('empty refill summary is safe', () {
    final summary = refillSummary([], now: DateTime(2026, 12, 13));

    expect(summary.refillsThisMonth, 0);
    expect(summary.lastRefillDate, isNull);
    expect(summary.totalUnitsAdded, 0);
  });
}

RefillRecord _refill(String id, DateTime date, int quantity) => RefillRecord(
  id: id,
  medicineId: 'medicine',
  quantityAdded: quantity,
  date: date,
  pharmacy: '',
);
