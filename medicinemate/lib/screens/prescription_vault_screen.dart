import 'package:flutter/material.dart';

import '../widgets/prescription_card.dart';
import '../widgets/preview_feature_banner.dart';
import 'prescription_detail_screen.dart';
import 'scanner_screen.dart';

class PrescriptionVaultScreen extends StatelessWidget {
  const PrescriptionVaultScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const prescriptions = [
      ('Dr. Ahmed Khan', '12 Nov 2026', '3 medicines'),
      ('Dr. Sara Malik', '28 Oct 2026', '2 medicines'),
      ('Dr. Ahmed Khan', '10 Sep 2026', '4 medicines'),
      ('Dr. Omar Raza', '22 Aug 2026', '3 medicines'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Prescription Vault'),
        actions: [
          IconButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Prescription search is coming soon.'),
              ),
            ),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: Column(
        children: [
          const PreviewFeatureBanner(sampleData: true),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: prescriptions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (context, index) {
                final prescription = prescriptions[index];
                return PrescriptionCard(
                  doctor: prescription.$1,
                  date: prescription.$2,
                  medicineCount: prescription.$3,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrescriptionDetailScreen(),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  const ScannerScreen(initialMode: ScanMode.prescription),
            ),
          );
        },
        icon: const Icon(Icons.upload_file),
        label: const Text('Add Prescription'),
      ),
    );
  }
}
