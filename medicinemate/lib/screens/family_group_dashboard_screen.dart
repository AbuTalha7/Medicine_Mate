import 'package:flutter/material.dart';

class FamilyGroupDashboardScreen extends StatelessWidget {
  const FamilyGroupDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Family Dashboard')),
      body: const Padding(
        padding: EdgeInsets.all(16),
        child: Card(
          child: ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Family data unavailable'),
            subtitle: Text(
              'A secure caregiver relationship is required before any family member health data can be shown.',
            ),
          ),
        ),
      ),
    );
  }
}
