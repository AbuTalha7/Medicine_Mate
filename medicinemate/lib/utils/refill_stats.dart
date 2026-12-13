import '../models/refill_record.dart';

class RefillMonthGroup {
  final DateTime month;
  final List<RefillRecord> records;

  const RefillMonthGroup({required this.month, required this.records});
}

class RefillSummary {
  final int refillsThisMonth;
  final DateTime? lastRefillDate;
  final int totalUnitsAdded;

  const RefillSummary({
    required this.refillsThisMonth,
    required this.lastRefillDate,
    required this.totalUnitsAdded,
  });
}

List<RefillMonthGroup> groupRefillsByMonth(List<RefillRecord> records) {
  final grouped = <DateTime, List<RefillRecord>>{};
  for (final record in records) {
    final date = record.date.toLocal();
    final month = DateTime(date.year, date.month);
    grouped.putIfAbsent(month, () => []).add(record);
  }
  final months = grouped.keys.toList()
    ..sort((first, second) => second.compareTo(first));
  return [
    for (final month in months)
      RefillMonthGroup(
        month: month,
        records: grouped[month]!
          ..sort((first, second) => second.date.compareTo(first.date)),
      ),
  ];
}

RefillSummary refillSummary(
  List<RefillRecord> records, {
  DateTime? now,
}) {
  final today = (now ?? DateTime.now()).toLocal();
  final thisMonth = records.where((record) {
    final date = record.date.toLocal();
    return date.year == today.year && date.month == today.month;
  }).length;
  final sorted = records.toList()
    ..sort((first, second) => second.date.compareTo(first.date));
  return RefillSummary(
    refillsThisMonth: thisMonth,
    lastRefillDate: sorted.isEmpty ? null : sorted.first.date.toLocal(),
    totalUnitsAdded: records.fold(
      0,
      (total, record) => total + record.quantityAdded,
    ),
  );
}

String refillMonthHeading(DateTime month) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${names[month.month - 1]} ${month.year}';
}
