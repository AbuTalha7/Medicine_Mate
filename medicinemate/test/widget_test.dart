import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:medicinemate/screens/splash_screen.dart';

void main() {
  testWidgets('shows the MedicineMate splash screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

    expect(find.text('MedicineMate'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('Never miss a dose'), findsOneWidget);
  });
}
