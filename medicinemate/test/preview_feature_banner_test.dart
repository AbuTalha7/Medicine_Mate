import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/screens/ai_assistant_screen.dart';
import 'package:medicinemate/screens/caregiver_management_screen.dart';
import 'package:medicinemate/screens/family_group_dashboard_screen.dart';
import 'package:medicinemate/screens/family_member_detail_screen.dart';
import 'package:medicinemate/screens/health_report_export_screen.dart';
import 'package:medicinemate/screens/interaction_checker_screen.dart';
import 'package:medicinemate/screens/invite_caregiver_screen.dart';
import 'package:medicinemate/screens/prescription_detail_screen.dart';
import 'package:medicinemate/screens/prescription_vault_screen.dart';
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
    ('AI Assistant', () => const AiAssistantScreen()),
    ('Interaction Checker', () => const InteractionCheckerScreen()),
    ('Health Report', () => const HealthReportExportScreen()),
    ('Caregiver Management', () => const CaregiverManagementScreen()),
    ('Invite Caregiver', () => const InviteCaregiverScreen()),
    ('Family Dashboard', () => const FamilyGroupDashboardScreen()),
    (
      'Family Member Detail',
      () => const FamilyMemberDetailScreen(name: 'Mother'),
    ),
    ('Prescription Vault', () => const PrescriptionVaultScreen()),
    ('Prescription Detail', () => const PrescriptionDetailScreen()),
  ];

  for (final (name, createScreen) in previews) {
    testWidgets('$name shows the preview banner', (tester) async {
      await tester.pumpWidget(MaterialApp(home: createScreen()));
      expect(find.text('Preview feature: coming soon'), findsOneWidget);
    });
  }
}
