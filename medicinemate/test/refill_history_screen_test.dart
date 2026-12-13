import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/providers/medicine_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/screens/refill_history_screen.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('refill history shows its empty state with no records', (
    tester,
  ) async {
    final repository = InMemoryRepository();
    await repository.clearAllUserData();

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => MedicineProvider(repository),
        child: const MaterialApp(home: RefillHistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No refills yet'), findsOneWidget);
    expect(
      find.text('Refill a medicine from the Inventory tab'),
      findsOneWidget,
    );
  });
}
