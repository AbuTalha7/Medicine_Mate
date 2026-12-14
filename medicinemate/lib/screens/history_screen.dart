import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../utils/dose_stats.dart';
import '../widgets/dose_status_chip.dart';
import '../widgets/state_views.dart';
import 'health_report_export_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const _filterOptions = ['All', 'Taken', 'Missed', 'Skipped'];
  String _selectedFilter = 'All';
  String _selectedRange = '30 days';

  @override
  Widget build(BuildContext context) {
    final doseProvider = context.watch<DoseProvider>();
    final medicineProvider = context.watch<MedicineProvider>();
    final today = localDay(DateTime.now());
    final rangeStart = switch (_selectedRange) {
      'Today' => today,
      '7 days' => DateTime(today.year, today.month, today.day - 6),
      _ => DateTime(today.year, today.month, today.day - 29),
    };
    final rangeLogs = _selectedRange == 'All'
        ? doseProvider.history
        : logsForPeriod(doseProvider.history, rangeStart, today);
    final logs =
        rangeLogs.where((log) {
          return _selectedFilter == 'All' ||
              log.status.name == _selectedFilter.toLowerCase();
        }).toList()..sort(
          (first, second) =>
              second.scheduledTime.compareTo(first.scheduledTime),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Medication History'),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const HealthReportExportScreen(),
                ),
              );
            },
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Export report',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilters(),
          _buildRangeFilters(),
          Expanded(
            child: doseProvider.isLoading
                ? const LoadingView(message: 'Loading dose history')
                : doseProvider.error != null
                ? ErrorView(
                    message: 'Could not load dose history.',
                    onRetry: () => unawaited(doseProvider.load()),
                  )
                : logs.isEmpty
                ? _selectedRange == 'All' &&
                          doseProvider.historyPageError != null
                      ? ErrorView(
                          message: 'Could not load older history.',
                          onRetry: () =>
                              unawaited(doseProvider.loadMoreHistory()),
                        )
                      : EmptyView(
                          icon: Icons.history,
                          title: _selectedFilter == 'All'
                              ? 'No dose history yet'
                              : 'No $_selectedFilter doses',
                          message: _selectedFilter == 'All'
                              ? 'Your recorded doses will appear here.'
                              : 'Try another filter to see recorded doses.',
                          actionLabel:
                              _selectedRange == 'All' &&
                                  doseProvider.hasMoreHistory
                              ? doseProvider.isLoadingMoreHistory
                                    ? 'Loading older history'
                                    : 'Load older history'
                              : null,
                          onAction:
                              _selectedRange == 'All' &&
                                  doseProvider.hasMoreHistory &&
                                  !doseProvider.isLoadingMoreHistory
                              ? () => unawaited(doseProvider.loadMoreHistory())
                              : null,
                        )
                : _historyList(logs, doseProvider, medicineProvider),
          ),
        ],
      ),
    );
  }

  Widget _buildRangeFilters() {
    const options = ['Today', '7 days', '30 days', 'All'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: options
            .map(
              (label) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: label == _selectedRange,
                  onSelected: (_) => setState(() => _selectedRange = label),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: _filterOptions
            .map(
              (label) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(label),
                  selected: label == _selectedFilter,
                  onSelected: (_) => setState(() => _selectedFilter = label),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _historyList(
    List<DoseLog> logs,
    DoseProvider doseProvider,
    MedicineProvider medicineProvider,
  ) {
    final groups = <DateTime, List<DoseLog>>{};
    for (final log in logs) {
      final date = localDay(log.scheduledTime);
      groups.putIfAbsent(date, () => []).add(log);
    }
    final dates = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final date in dates) ...[
          _dateHeading(date),
          for (final log in groups[date]!)
            _HistoryItem(
              log: log,
              medicineName:
                  medicineProvider.findById(log.medicineId)?.name ?? 'Medicine',
            ),
        ],
        if (_selectedRange == 'All' && doseProvider.historyPageError != null)
          ErrorView(
            message: 'Could not load older history.',
            onRetry: () => unawaited(doseProvider.loadMoreHistory()),
          ),
        if (_selectedRange == 'All' && doseProvider.hasMoreHistory)
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton.icon(
              onPressed: doseProvider.isLoadingMoreHistory
                  ? null
                  : () => unawaited(doseProvider.loadMoreHistory()),
              icon: doseProvider.isLoadingMoreHistory
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.history),
              label: Text(
                doseProvider.isLoadingMoreHistory
                    ? 'Loading older history'
                    : 'Load older history',
              ),
            ),
          ),
      ],
    );
  }

  Widget _dateHeading(DateTime date) {
    final today = localDay(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final label = date == today
        ? 'Today'
        : date == yesterday
        ? 'Yesterday'
        : '${_weekday(date.weekday)}, ${_month(date.month)} ${date.day}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  static String _weekday(int weekday) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];

  static String _month(int month) => const [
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

class _HistoryItem extends StatelessWidget {
  final DoseLog log;
  final String medicineName;

  const _HistoryItem({required this.log, required this.medicineName});

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(log.scheduledTime.toLocal()));
    return Card(
      child: ListTile(
        title: Text(medicineName),
        subtitle: Text(time),
        trailing: DoseStatusChip(status: log.status),
      ),
    );
  }
}
