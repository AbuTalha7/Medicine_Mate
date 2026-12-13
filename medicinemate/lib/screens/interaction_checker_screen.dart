import 'package:flutter/material.dart';

import '../widgets/interaction_result_card.dart';
import '../widgets/preview_feature_banner.dart';
import 'ai_assistant_screen.dart';

class InteractionCheckerScreen extends StatefulWidget {
  const InteractionCheckerScreen({super.key});

  @override
  State<InteractionCheckerScreen> createState() =>
      _InteractionCheckerScreenState();
}

class _InteractionCheckerScreenState extends State<InteractionCheckerScreen> {
  final Set<String> _selectedMedicines = {};
  bool _showResults = false;

  @override
  Widget build(BuildContext context) {
    const medicines = [
      'Panadol',
      'Insulin',
      'Vitamin D',
      'Metformin',
      'Aspirin',
      'Cetirizine',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Interaction Checker')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PreviewFeatureBanner(sampleData: true),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                'Sample data only. Always ask your doctor or pharmacist.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const Card(
              child: ListTile(
                leading: Icon(Icons.shield_outlined, color: Colors.teal),
                title: Text('Check medicine interactions'),
                subtitle: Text('This is general information only.'),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select medicines to check',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: medicines
                  .map(
                    (medicine) => FilterChip(
                      label: Text(medicine),
                      selected: _selectedMedicines.contains(medicine),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedMedicines.add(medicine);
                          } else {
                            _selectedMedicines.remove(medicine);
                          }
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => setState(() => _showResults = true),
                child: const Text('Show sample interactions'),
              ),
            ),
            if (_showResults) ...[
              const SizedBox(height: 20),
              const Text(
                'Results',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const InteractionResultCard(
                title: 'Possible interaction',
                message: 'Cetirizine + Panadol may cause extra drowsiness when taken together. Ask your doctor if unsure.',
                severity: 'Mild',
                color: Colors.amber,
                icon: Icons.lightbulb_outline,
              ),
              const InteractionResultCard(
                title: 'No known interaction',
                message: 'No known interaction was found for the selected medicines.',
                severity: 'None',
                color: Colors.green,
                icon: Icons.info_outline,
              ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AiAssistantScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Ask the AI assistant to explain'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.orange),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This information does not replace professional medical advice. Always consult your doctor or pharmacist.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
