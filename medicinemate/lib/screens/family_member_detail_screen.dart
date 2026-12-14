import 'package:flutter/material.dart';

class FamilyMemberDetailScreen extends StatelessWidget {
  final String name;

  const FamilyMemberDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: const Padding(
        padding: EdgeInsets.all(16),
        child: Card(
          child: ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Member health data unavailable'),
            subtitle: Text(
              'No member data is displayed without an accepted, UID-scoped caregiver relationship.',
            ),
          ),
        ),
      ),
    );
  }
}
