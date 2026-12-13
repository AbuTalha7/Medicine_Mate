import 'package:flutter/material.dart';

import '../widgets/preview_feature_banner.dart';

class PrescriptionDetailScreen extends StatelessWidget {
  const PrescriptionDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Prescription Details')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PreviewFeatureBanner(sampleData: true),
            Container(
              height: 220,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.description,
                size: 100,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Dr. Ahmed Khan',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const Text('12 Nov 2026'),
            const SizedBox(height: 16),
            const Card(
              child: ListTile(
                leading: Icon(Icons.notes),
                title: Text('Notes'),
                subtitle: Text(
                  'Take medicines after meals and drink plenty of water.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Medicines on this prescription',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.medication),
                    title: Text('Panadol 500 mg'),
                    subtitle: Text('Twice daily'),
                  ),
                  ListTile(
                    leading: Icon(Icons.medication),
                    title: Text('Vitamin D 1000 IU'),
                    subtitle: Text('Once daily'),
                  ),
                  ListTile(
                    leading: Icon(Icons.medication),
                    title: Text('Metformin 500 mg'),
                    subtitle: Text('Twice daily'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showPreviewMessage(context),
                    icon: const Icon(Icons.share),
                    label: const Text('Share (coming soon)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showPreviewMessage(context),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete (coming soon)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showPreviewMessage(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Prescription actions are a preview; nothing changed.'),
      ),
    );
  }
}
