import 'package:flutter/material.dart';

import '../widgets/family_member_card.dart';
import '../widgets/preview_feature_banner.dart';
import 'family_member_detail_screen.dart';

class FamilyGroupDashboardScreen extends StatelessWidget {
  const FamilyGroupDashboardScreen({super.key});

  void _openMember(BuildContext context, String name) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => FamilyMemberDetailScreen(name: name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family Dashboard'),
        actions: [
          IconButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Family notifications are coming soon.'),
              ),
            ),
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PreviewFeatureBanner(sampleData: true),
          const Row(
            children: [
              Expanded(
                child: _Summary(value: '3', label: 'Members'),
              ),
              Expanded(
                child: _Summary(value: '2', label: 'On track'),
              ),
              Expanded(
                child: _Summary(value: '1', label: 'Needs attention'),
              ),
            ],
          ),
          FamilyMemberCard(
            name: 'Mother',
            relation: 'Caregiver',
            status: 'On track',
            statusColor: Colors.green,
            statusIcon: Icons.check_circle,
            nextDose: 'Metformin 500 mg at 8:00 PM',
            adherence: 0.92,
            lowStock: null,
            onTap: () => _openMember(context, 'Mother'),
          ),
          FamilyMemberCard(
            name: 'Father',
            relation: 'Family member',
            status: 'Missed 2 PM dose',
            statusColor: Colors.red,
            statusIcon: Icons.warning,
            nextDose: 'Metformin 500 mg at 8:00 PM',
            adherence: 0.68,
            lowStock: 'Insulin stock low: 3 left',
            onTap: () => _openMember(context, 'Father'),
          ),
          FamilyMemberCard(
            name: 'Abu Talha (me)',
            relation: 'You',
            status: 'On track',
            statusColor: Colors.green,
            statusIcon: Icons.check_circle,
            nextDose: 'Metformin 500 mg at 8:00 PM',
            adherence: 0.92,
            lowStock: null,
            onTap: () => _openMember(context, 'Abu Talha'),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _Legend(color: Colors.green, label: 'On track'),
                _Legend(color: Colors.red, label: 'Missed'),
                _Legend(color: Colors.orange, label: 'Low stock'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final String value;
  final String label;

  const _Summary({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 3),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;

  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.circle, size: 10, color: color),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
