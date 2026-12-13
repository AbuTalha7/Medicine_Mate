import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/screens/sos_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('SOS screen shows the dialer button and honest wording', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: SosScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Call emergency number'), findsOneWidget);
    expect(
      find.text("Use this button to open your phone's dialer."),
      findsOneWidget,
    );
    expect(find.textContaining('No alert will be sent.'), findsOneWidget);
  });
}
