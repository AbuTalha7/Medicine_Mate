import 'package:flutter/material.dart';

import 'main_navigation.dart';
import '../widgets/preview_feature_banner.dart';

class SosSentScreen extends StatelessWidget {
  const SosSentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Emergency SOS')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const PreviewFeatureBanner(sampleData: true),
            CircleAvatar(
              radius: 54,
              backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
              child: Icon(
                Icons.info_outline,
                color: Theme.of(context).colorScheme.secondary,
                size: 64,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'SOS preview — not sent',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'SOS alerts are coming soon. In an emergency call your local emergency number.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('No alert was sent'),
                subtitle: Text('Sample contact information is not connected.'),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Emergency assistance'),
                    content: const Text(
                      'Use your phone dialer to call your local emergency number.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
                icon: const Icon(Icons.phone),
                label: const Text('Emergency number guidance'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (_) => const MainNavigation()),
                    (route) => false,
                  );
                },
                child: const Text('Back to home'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
