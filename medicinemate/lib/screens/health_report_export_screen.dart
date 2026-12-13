import 'package:flutter/material.dart';

import '../widgets/preview_feature_banner.dart';

class HealthReportExportScreen extends StatefulWidget {
  const HealthReportExportScreen({super.key});

  @override
  State<HealthReportExportScreen> createState() =>
      _HealthReportExportScreenState();
}

class _HealthReportExportScreenState extends State<HealthReportExportScreen> {
  String _period = 'Last 30 days';
  final Map<String, bool> _include = {
    'Medicine list': true,
    'Dosage history': true,
    'Adherence percentage': true,
    'Missed-dose trends': true,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Health Report')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PreviewFeatureBanner(sampleData: true),
            const Text(
              'Report period',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children:
                  ['Last 7 days', 'Last 30 days', 'Last 90 days', 'Custom']
                      .map(
                        (period) => ChoiceChip(
                          label: Text(period),
                          selected: _period == period,
                          onSelected: (_) => setState(() => _period = period),
                        ),
                      )
                      .toList(),
            ),
            const SizedBox(height: 20),
            const Text(
              'Include in report',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            ..._include.keys.map(
              (item) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item),
                value: _include[item],
                onChanged: (value) =>
                    setState(() => _include[item] = value ?? false),
              ),
            ),
            const SizedBox(height: 12),
            _preview(context),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('PDF export coming soon')),
                  );
                },
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('PDF export coming soon'),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showSharingPreview(context),
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Email (coming soon)'),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showSharingPreview(context),
                    icon: const Icon(Icons.chat),
                    label: const Text('WhatsApp (coming soon)'),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showSharingPreview(context),
                    icon: const Icon(Icons.share),
                    label: const Text('Other (coming soon)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Share this report with your doctor before a check-up.'),
          ],
        ),
      ),
    );
  }

  void _showSharingPreview(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Report sharing is a preview feature; nothing was sent.'),
      ),
    );
  }

  Widget _preview(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.12),
            blurRadius: 6,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MedicineMate Health Report',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const Text('Patient: Abu Talha'),
          Text('Period: $_period'),
          const Divider(height: 24),
          const _ReportRow(
            medicine: 'Panadol',
            dosage: '500 mg',
            adherence: '96%',
          ),
          const _ReportRow(
            medicine: 'Vitamin D',
            dosage: '1000 IU',
            adherence: '90%',
          ),
          const _ReportRow(
            medicine: 'Metformin',
            dosage: '500 mg',
            adherence: '91%',
          ),
          const Divider(height: 24),
          Text(
            '92% overall adherence',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  final String medicine;
  final String dosage;
  final String adherence;

  const _ReportRow({
    required this.medicine,
    required this.dosage,
    required this.adherence,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(medicine)),
          Expanded(child: Text(dosage)),
          Text(adherence),
        ],
      ),
    );
  }
}
