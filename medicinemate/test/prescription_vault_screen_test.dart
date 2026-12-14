import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/providers/prescription_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/screens/prescription_vault_screen.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('vault shows its empty state with no prescriptions', (
    tester,
  ) async {
    final repository = InMemoryRepository();
    await repository.clearAllUserData();
    final prescriptions = PrescriptionProvider(repository);
    await prescriptions.load();
    addTearDown(prescriptions.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<PrescriptionProvider>.value(
        value: prescriptions,
        child: const MaterialApp(home: PrescriptionVaultScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No prescriptions yet'), findsOneWidget);
    expect(find.text('Add your first one'), findsOneWidget);
    expect(find.text('Add Prescription'), findsOneWidget);
  });
}
