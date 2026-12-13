import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/widgets/state_views.dart';

void main() {
  testWidgets('LoadingView shows its progress indicator and optional text', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LoadingView(message: 'Loading medicines')),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading medicines'), findsOneWidget);
  });

  testWidgets('ErrorView displays message and invokes Retry', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorView(
            message: 'Could not load data',
            onRetry: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.text('Could not load data'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });

  testWidgets('EmptyView displays text and invokes its optional action', (
    tester,
  ) async {
    var actionCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmptyView(
            icon: Icons.medication_outlined,
            title: 'No medicines yet',
            message: 'Add a medicine to get started.',
            actionLabel: 'Add medicine',
            onAction: () => actionCalled = true,
          ),
        ),
      ),
    );

    expect(find.text('No medicines yet'), findsOneWidget);
    expect(find.text('Add a medicine to get started.'), findsOneWidget);
    await tester.tap(find.text('Add medicine'));
    expect(actionCalled, isTrue);
  });
}
