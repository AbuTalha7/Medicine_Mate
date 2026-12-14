import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/screens/scan_result_screen.dart';
import 'package:medicinemate/screens/scanner_screen.dart';
import 'package:medicinemate/screens/sos_screen.dart';
import 'package:medicinemate/screens/sos_sent_screen.dart';

void main() {
  final previews = <(String, Widget Function())>[
    ('SOS', () => const SosScreen()),
    ('SOS Sent', () => const SosSentScreen()),
    ('Scanner', () => const ScannerScreen()),
    ('Scan Result', () => const ScanResultScreen(mode: ScanMode.medicine)),
  ];

  for (final (name, createScreen) in previews) {
    testWidgets('$name shows the preview banner', (tester) async {
      await tester.pumpWidget(MaterialApp(home: createScreen()));
      expect(find.text('Preview feature: coming soon'), findsOneWidget);
    });
  }
}
