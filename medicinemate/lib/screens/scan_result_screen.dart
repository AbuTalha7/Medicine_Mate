import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../providers/medicine_provider.dart';
import 'add_medicine_screen.dart';
import 'scanner_screen.dart';
import '../widgets/preview_feature_banner.dart';

class ScanResultScreen extends StatelessWidget {
  final ScanMode mode;

  const ScanResultScreen({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    final isMedicine = mode == ScanMode.medicine;
    return Scaffold(
      appBar: AppBar(title: const Text('Confirm Details')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PreviewFeatureBanner(sampleData: true),
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                leading: Icon(
                  Icons.info_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text('Sample scan details. Review before use.'),
              ),
            ),
            const SizedBox(height: 16),
            if (isMedicine) ...[
              const _EditableField(label: 'Medicine name', value: 'Panadol'),
              const _EditableField(label: 'Dosage', value: '500 mg'),
              const _EditableField(label: 'Frequency', value: 'Twice daily'),
              const _EditableField(label: 'Time', value: '8:00 AM'),
              const _EditableField(
                label: 'Food instruction',
                value: 'After food',
              ),
            ] else ...[
              const _EditableField(
                label: 'Doctor name',
                value: 'Dr. Ahmed Khan',
              ),
              const _EditableField(label: 'Date', value: '12 Nov 2026'),
              const Text(
                'Medicines found',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Wrap(
                spacing: 8,
                children: [
                  Chip(label: Text('Panadol')),
                  Chip(label: Text('Vitamin D')),
                  Chip(label: Text('Metformin')),
                ],
              ),
              const _EditableField(
                label: 'Notes',
                value: 'Take medicines after meals.',
              ),
            ],
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'These are sample details, not values read from a real scan.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onTertiaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: isMedicine
                    ? () {
                        final medicineProvider = context
                            .read<MedicineProvider>();
                        Navigator.push<Medicine>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AddMedicineScreen(
                              initialMedicine: const Medicine(
                                name: 'Panadol',
                                dosage: '500 mg',
                                frequency: 'Twice daily',
                                time: '8:00 AM',
                                foodInstruction: 'After food',
                                remainingStock: 30,
                                totalStock: 30,
                              ),
                              onSave: medicineProvider.addMedicine,
                            ),
                          ),
                        );
                      }
                    : () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Prescription import is a preview feature; no prescription was saved.',
                          ),
                        ),
                      ),
                child: Text(
                  isMedicine
                      ? 'Use these details'
                      : 'Prescription import coming soon',
                ),
              ),
            ),
            if (!isMedicine)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Prescription import is a preview feature; no prescription was saved.',
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Scan again'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableField extends StatelessWidget {
  final String label;
  final String value;

  const _EditableField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        initialValue: value,
        readOnly: true,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
