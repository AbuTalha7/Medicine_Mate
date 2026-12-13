import 'package:flutter/material.dart';

import 'status_chip.dart';

class CaregiverCard extends StatelessWidget {
  final String initials;
  final String name;
  final String relation;
  final bool pending;
  final VoidCallback onManage;
  final VoidCallback onRemove;

  const CaregiverCard({
    super.key,
    required this.initials,
    required this.name,
    required this.relation,
    required this.pending,
    required this.onManage,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(child: Text(initials)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(relation),
                    ],
                  ),
                ),
                StatusChip(
                  label: pending ? 'Pending' : 'Active',
                  color: pending ? Colors.orange : Colors.green,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Chip(
                  avatar: Icon(Icons.schedule, size: 14),
                  label: Text('Schedule'),
                ),
                Chip(
                  avatar: Icon(Icons.warning_amber, size: 14),
                  label: Text('Missed doses'),
                ),
                Chip(
                  avatar: Icon(Icons.inventory_2, size: 14),
                  label: Text('Low stock'),
                ),
                Chip(
                  avatar: Icon(Icons.event, size: 14),
                  label: Text('Appointments'),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: onManage,
                  child: const Text('Manage'),
                ),
                TextButton(
                  onPressed: onRemove,
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
