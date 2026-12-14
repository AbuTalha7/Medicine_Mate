import 'package:flutter/material.dart';

import 'invite_caregiver_screen.dart';

class CaregiverManagementScreen extends StatelessWidget {
  const CaregiverManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Caregivers')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.security, size: 42),
                  const SizedBox(height: 12),
                  Text(
                    'Secure caregiver sharing is unavailable',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Caregiver relationships require trusted backend enforcement, UID-scoped rules, invitation expiry, explicit consent, and revocation. This app does not grant client-only access.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No caregiver, family, or adherence data is shown because no secure relationship is configured.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const InviteCaregiverScreen()),
          );
        },
        icon: const Icon(Icons.person_add),
        label: const Text('Invitation workflow'),
      ),
    );
  }
}
