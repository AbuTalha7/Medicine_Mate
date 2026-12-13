import 'package:flutter/material.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _tips = [
    'Add each medicine from the Home or Inventory tab.',
    'Set the frequency and time from the medicine schedule.',
    'Tap Taken, Skip or Snooze on a dose card to record your choice.',
    'Use Inventory to check stock and record a refill.',
    'Review Calendar, History and Analytics to follow your dose activity.',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help & Support')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (var index = 0; index < _tips.length; index++)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${index + 1}')),
                title: Text(_tips[index]),
              ),
            ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('MedicineMate 1.0.0'),
              subtitle: Text(
                'Contact: team@example.com (team email placeholder)',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
