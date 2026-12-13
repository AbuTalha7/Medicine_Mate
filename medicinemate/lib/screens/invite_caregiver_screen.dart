import 'package:flutter/material.dart';

import '../widgets/preview_feature_banner.dart';

class InviteCaregiverScreen extends StatefulWidget {
  const InviteCaregiverScreen({super.key});

  @override
  State<InviteCaregiverScreen> createState() => _InviteCaregiverScreenState();
}

class _InviteCaregiverScreenState extends State<InviteCaregiverScreen> {
  String _relation = 'Mother';
  bool _schedule = true;
  bool _missedDose = true;
  bool _lowStock = true;
  bool _appointments = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Invite Caregiver')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const PreviewFeatureBanner(sampleData: true),
            const TextField(
              decoration: InputDecoration(
                labelText: 'Name',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 14),
            const TextField(
              decoration: InputDecoration(
                labelText: 'Email or phone',
                prefixIcon: Icon(Icons.contact_mail_outlined),
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _relation,
              decoration: const InputDecoration(
                labelText: 'Relation',
                prefixIcon: Icon(Icons.people_outline),
              ),
              items:
                  const [
                        'Mother',
                        'Father',
                        'Spouse',
                        'Sibling',
                        'Friend',
                        'Other',
                      ]
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _relation = value);
              },
            ),
            const SizedBox(height: 20),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'What can they see?',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            SwitchListTile(
              title: const Text('Medication schedule'),
              value: _schedule,
              onChanged: (value) => setState(() => _schedule = value),
            ),
            SwitchListTile(
              title: const Text('Missed dose alerts'),
              value: _missedDose,
              onChanged: (value) => setState(() => _missedDose = value),
            ),
            SwitchListTile(
              title: const Text('Low stock alerts'),
              value: _lowStock,
              onChanged: (value) => setState(() => _lowStock = value),
            ),
            SwitchListTile(
              title: const Text('Appointments'),
              value: _appointments,
              onChanged: (value) => setState(() => _appointments = value),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Invitations are a preview feature; no invitation was sent.',
                    ),
                  ),
                ),
                child: const Text('Preview invitation'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
