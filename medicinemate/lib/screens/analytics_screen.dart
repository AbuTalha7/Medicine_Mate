import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../providers/dose_provider.dart';
import '../utils/dose_stats.dart';
import '../widgets/state_views.dart';
import 'health_report_export_screen.dart';

enum _AnalyticsPeriod { week, month, year }

class _ChartBar {
  final String label;
  final double? value;

  const _ChartBar(this.label, this.value);
}

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  _AnalyticsPeriod _period = _AnalyticsPeriod.week;

  @override
  Widget build(BuildContext context) {
    final doses = context.watch<DoseProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Adherence Analytics')),
      body: doses.isLoading
          ? const LoadingView(message: 'Loading dose analytics')
          : doses.error != null
          ? ErrorView(
              message: 'Could not load dose analytics.',
              onRetry: () => doses.load(),
            )
          : _analyticsBody(context, doses.history),
    );
  }

  Widget _analyticsBody(BuildContext context, List<DoseLog> logs) {
    final clockNow = DateTime.now();
    final now = localDay(clockNow);
    final range = _periodRange(now);
    final totals = totalsForPeriod(logs, range.$1, range.$2, now: clockNow);
    final adherence = adherencePercent(logs, range.$1, range.$2, now: clockNow);
    final bestWorst = bestAndWorstDay(logs, range.$1, range.$2, now: clockNow);
    final bars = _chartBars(logs, now, clockNow);
    final hasData = totals.total > 0;
    final insight = _insight(logs, totals, adherence, range.$1, range.$2);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _periodSelector(context),
          const SizedBox(height: 24),
          if (!hasData)
            Card(
              child: ListTile(
                leading: const Icon(Icons.insights_outlined),
                title: Text(
                  logs.isEmpty
                      ? 'No data yet. Take your first dose to see your stats'
                      : 'No completed doses in this period yet.',
                ),
              ),
            ),
          _percentageIndicator(context, adherence),
          const SizedBox(height: 24),
          _barChart(context, bars),
          const SizedBox(height: 20),
          _statsRow(context, totals),
          const SizedBox(height: 16),
          _bestWorstCard(context, bestWorst),
          const SizedBox(height: 16),
          _insightsCard(context, insight),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const HealthReportExportScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.download_outlined),
              label: const Text('Export Report'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodSelector(BuildContext context) {
    return SegmentedButton<_AnalyticsPeriod>(
      segments: const [
        ButtonSegment(value: _AnalyticsPeriod.week, label: Text('Week')),
        ButtonSegment(value: _AnalyticsPeriod.month, label: Text('Month')),
        ButtonSegment(value: _AnalyticsPeriod.year, label: Text('Year')),
      ],
      selected: {_period},
      onSelectionChanged: (selection) =>
          setState(() => _period = selection.first),
    );
  }

  Widget _percentageIndicator(BuildContext context, double adherence) {
    final primary = Theme.of(context).colorScheme.primary;
    final percentage = (adherence * 100).round();
    return SizedBox(
      width: 160,
      height: 160,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 160,
            height: 160,
            child: CircularProgressIndicator(
              value: adherence,
              strokeWidth: 14,
              backgroundColor: primary.withValues(alpha: 0.15),
              color: primary,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$percentage%',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text('Adherence'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _barChart(BuildContext context, List<_ChartBar> bars) {
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 175,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: bars
            .map(
              (bar) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        height: 125,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 22,
                            height: bar.value == null
                                ? 0
                                : (bar.value! * 120).clamp(3, 120),
                            decoration: BoxDecoration(
                              color: bar.value == null
                                  ? Colors.transparent
                                  : primary,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        bar.label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _statsRow(BuildContext context, DoseTotals totals) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _AnalyticsStat(
          value: '${totals.taken}',
          label: 'Taken',
          color: Colors.green,
        ),
        _AnalyticsStat(
          value: '${totals.missed}',
          label: 'Missed',
          color: Colors.red,
        ),
        _AnalyticsStat(
          value: '${totals.skipped}',
          label: 'Skipped',
          color: Colors.orange,
        ),
      ],
    );
  }

  Widget _bestWorstCard(BuildContext context, BestWorstDay result) {
    return Card(
      child: Column(
        children: [
          _dayStatTile('Best day', result.best),
          const Divider(height: 1),
          _dayStatTile('Worst day', result.worst),
        ],
      ),
    );
  }

  Widget _dayStatTile(String label, DailyAdherence? day) {
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(
        day == null
            ? '—'
            : '${_shortDate(day.day)} · ${(day.percent * 100).round()}%',
      ),
    );
  }

  Widget _insightsCard(BuildContext context, String insight) {
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.lightbulb_outline,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Insights'),
        subtitle: Text(insight),
      ),
    );
  }

  (DateTime, DateTime) _periodRange(DateTime today) => switch (_period) {
    _AnalyticsPeriod.week => (
      DateTime(today.year, today.month, today.day - 6),
      today,
    ),
    _AnalyticsPeriod.month => (DateTime(today.year, today.month), today),
    _AnalyticsPeriod.year => (DateTime(today.year), today),
  };

  List<_ChartBar> _chartBars(
    List<DoseLog> logs,
    DateTime today,
    DateTime clockNow,
  ) {
    switch (_period) {
      case _AnalyticsPeriod.week:
        final adherenceByDay = weeklyAdherence(logs, now: today);
        return List.generate(7, (index) {
          final day = DateTime(today.year, today.month, today.day - 6 + index);
          return _ChartBar(_weekday(day.weekday), adherenceByDay[index]);
        });
      case _AnalyticsPeriod.month:
        final firstDay = DateTime(today.year, today.month);
        final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
        final offset = firstDay.weekday - DateTime.monday;
        final weekCount = (offset + daysInMonth + 6) ~/ 7;
        return List.generate(weekCount, (index) {
          final first = DateTime(
            today.year,
            today.month,
            index * 7 + 1 - offset,
          );
          final last = DateTime(first.year, first.month, first.day + 6);
          final start = first.isBefore(firstDay) ? firstDay : first;
          final monthEnd = DateTime(today.year, today.month, daysInMonth);
          final end = last.isAfter(monthEnd) ? monthEnd : last;
          return _ChartBar(
            'W${index + 1}',
            _nullableAdherence(logs, start, end, clockNow),
          );
        });
      case _AnalyticsPeriod.year:
        return List.generate(12, (index) {
          final month = index + 1;
          return _ChartBar(
            _monthAbbreviation(month),
            _nullableAdherence(
              logs,
              DateTime(today.year, month),
              DateTime(today.year, month + 1, 0),
              clockNow,
            ),
          );
        });
    }
  }

  double? _nullableAdherence(
    List<DoseLog> logs,
    DateTime from,
    DateTime to,
    DateTime now,
  ) {
    if (totalsForPeriod(logs, from, to, now: now).total == 0) return null;
    return adherencePercent(logs, from, to, now: now);
  }

  String _insight(
    List<DoseLog> logs,
    DoseTotals totals,
    double adherence,
    DateTime from,
    DateTime to,
  ) {
    final periodName = switch (_period) {
      _AnalyticsPeriod.week => 'this week',
      _AnalyticsPeriod.month => 'this month',
      _AnalyticsPeriod.year => 'this year',
    };
    if (totals.total == 0) {
      return logs.isEmpty
          ? 'No data yet. Take your first dose to see your stats'
          : 'No completed doses in this period yet.';
    }
    if (adherence == 1) return 'Great job: 100% $periodName.';
    if (totals.missed > 0) {
      final missedByTime = <String, int>{};
      for (final log in logsForPeriod(logs, from, to)) {
        if (log.status != DoseStatus.missed) continue;
        final hour = log.scheduledTime.toLocal().hour;
        final part = hour < 12
            ? 'morning'
            : hour < 17
            ? 'afternoon'
            : 'evening';
        missedByTime.update(part, (count) => count + 1, ifAbsent: () => 1);
      }
      final mostMissed = missedByTime.entries.toList()
        ..sort((first, second) => second.value.compareTo(first.value));
      if (mostMissed.isNotEmpty) {
        return 'You missed the most ${mostMissed.first.key} doses $periodName.';
      }
    }
    if (totals.skipped > 0) {
      return 'You skipped ${totals.skipped} '
          '${totals.skipped == 1 ? 'dose' : 'doses'} $periodName.';
    }
    return 'Your adherence is ${(adherence * 100).round()}% $periodName.';
  }

  static String _shortDate(DateTime date) =>
      '${_monthAbbreviation(date.month)} ${date.day}';

  static String _weekday(int weekday) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];

  static String _monthAbbreviation(int month) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][month - 1];
}

class _AnalyticsStat extends StatelessWidget {
  final String value;
  final String label;
  final Color color;

  const _AnalyticsStat({
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(label),
      ],
    );
  }
}
