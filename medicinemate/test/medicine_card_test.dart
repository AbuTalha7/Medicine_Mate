import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/widgets/medicine_card.dart';

void main() {
  testWidgets('medicine card uses its configured low-stock threshold', (
    tester,
  ) async {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: MedicineCard(
            name: 'Medicine',
            dosage: '1 tablet',
            frequency: 'Once daily',
            time: '8:00 AM',
            foodInstruction: '',
            remainingStock: 6,
            lowStockThreshold: 5,
          ),
        ),
      ),
    );

    final stockIcon = tester.widget<Icon>(find.byIcon(Icons.inventory_2));
    expect(stockIcon.color, isNot(theme.colorScheme.error));
  });

  testWidgets('medicine card treats the configured threshold as low stock', (
    tester,
  ) async {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: MedicineCard(
            name: 'Medicine',
            dosage: '1 tablet',
            frequency: 'Once daily',
            time: '8:00 AM',
            foodInstruction: '',
            remainingStock: 5,
            lowStockThreshold: 5,
          ),
        ),
      ),
    );

    final stockIcon = tester.widget<Icon>(find.byIcon(Icons.inventory_2));
    expect(stockIcon.color, theme.colorScheme.error);
  });
}
