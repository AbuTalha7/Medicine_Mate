import 'package:flutter/material.dart';

import '../widgets/preview_feature_banner.dart';

class FamilyMemberDetailScreen extends StatelessWidget {
  final String name;

  const FamilyMemberDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const PreviewFeatureBanner(sampleData: true),
          const Row(
            children: [
              CircleAvatar(radius: 34, child: Icon(Icons.person)),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mother',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  Text('On track • 92% adherence'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            "Today's schedule",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const _ScheduleTile(
            time: '8:00 AM',
            medicine: 'Panadol 500 mg',
            icon: Icons.check_circle,
            color: Colors.green,
          ),
          const _ScheduleTile(
            time: '2:00 PM',
            medicine: 'Vitamin D 1000 IU',
            icon: Icons.cancel,
            color: Colors.red,
          ),
          const _ScheduleTile(
            time: '8:00 PM',
            medicine: 'Metformin 500 mg',
            icon: Icons.access_time,
            color: Colors.grey,
          ),
          const SizedBox(height: 18),
          const Text(
            'Adherence this week',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              7,
              (index) => Icon(
                Icons.circle,
                size: 18,
                color: index == 2 ? Colors.red : Colors.green,
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Card(
            child: ListTile(
              leading: Icon(Icons.inventory_2, color: Colors.orange),
              title: Text('Low stock'),
              subtitle: Text('Insulin stock low: 3 left'),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Family reminders are a preview feature; no reminder was sent.',
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('Send reminder'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Calling family members is coming soon.'),
                    ),
                  ),
                  icon: const Icon(Icons.phone),
                  label: const Text('Call (coming soon)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  final String time;
  final String medicine;
  final IconData icon;
  final Color color;

  const _ScheduleTile({
    required this.time,
    required this.medicine,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Text(
          time,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        title: Text(medicine),
        trailing: Icon(icon, color: color),
      ),
    );
  }
}
