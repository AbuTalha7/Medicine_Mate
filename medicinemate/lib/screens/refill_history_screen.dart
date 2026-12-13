import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/refill_record.dart';
import '../providers/medicine_provider.dart';
import '../utils/refill_stats.dart';
import '../widgets/state_views.dart';

class RefillHistoryScreen extends StatelessWidget {
  const RefillHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Refill History')),
      body: Consumer<MedicineProvider>(
        builder: (context, provider, _) {
          final records = provider.refillRecords;
          final summary = refillSummary(records, now: DateTime.now());
          final children = <Widget>[
            _SummaryCard(summary: summary),
          ];

          if (provider.isLoading) {
            children.add(
              const SizedBox(
                height: 300,
                child: LoadingView(message: 'Loading refill history'),
              ),
            );
          } else if (provider.error != null || provider.refillError != null) {
            children.add(
              SizedBox(
                height: 300,
                child: ErrorView(
                  message: provider.error != null
                      ? provider.friendlyError
                      : provider.friendlyRefillError,
                  onRetry: provider.load,
                ),
              ),
            );
          } else if (records.isEmpty) {
            children.add(
              const SizedBox(
                height: 300,
                child: EmptyView(
                  icon: Icons.receipt_long_outlined,
                  title: 'No refills yet',
                  message: 'Refill a medicine from the Inventory tab',
                ),
              ),
            );
          } else {
            for (final group in groupRefillsByMonth(records)) {
              children.add(_MonthHeading(title: refillMonthHeading(group.month)));
              children.addAll(
                group.records.map(
                  (record) => _RefillTile(
                    record: record,
                    medicineName:
                        provider.findById(record.medicineId)?.name ??
                        'Deleted medicine',
                  ),
                ),
              );
            }
          }

          return RefreshIndicator(
            onRefresh: provider.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 24),
              children: children,
            ),
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final RefillSummary summary;

  const _SummaryCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final lastRefill = summary.lastRefillDate == null
        ? '—'
        : MaterialLocalizations.of(
            context,
          ).formatMediumDate(summary.lastRefillDate!);
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Refill summary', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _SummaryValue(
                    label: 'This month',
                    value: '${summary.refillsThisMonth}',
                  ),
                ),
                Expanded(
                  child: _SummaryValue(
                    label: 'Last refill',
                    value: lastRefill,
                  ),
                ),
                Expanded(
                  child: _SummaryValue(
                    label: 'Tablets added',
                    value: '${summary.totalUnitsAdded}',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryValue({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _MonthHeading extends StatelessWidget {
  final String title;

  const _MonthHeading({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}

class _RefillTile extends StatelessWidget {
  final RefillRecord record;
  final String medicineName;

  const _RefillTile({required this.record, required this.medicineName});

  @override
  Widget build(BuildContext context) {
    final unitLabel = record.quantityAdded == 1 ? 'tablet' : 'tablets';
    final date = MaterialLocalizations.of(context).formatMediumDate(
      record.date.toLocal(),
    );
    final details = <String>[
      '+${record.quantityAdded} $unitLabel',
      date,
      if (record.pharmacy.trim().isNotEmpty) record.pharmacy.trim(),
    ];
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.inventory_2_outlined,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(medicineName),
        subtitle: Text(details.join(' • ')),
      ),
    );
  }
}
