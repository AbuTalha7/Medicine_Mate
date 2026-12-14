import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/providers/dose_provider.dart';
import 'package:medicinemate/widgets/dose_action_bar.dart';

void main() {
  testWidgets('Taken and Undo call their provider actions', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var taken = false;
    var undone = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DoseActionBar(
            doseLog: _dose(),
            onTaken: (_) async {
              taken = true;
              return DoseActionResult.success;
            },
            onSkipped: (_) async => DoseActionResult.success,
            onSnoozed: (_) async => DoseActionResult.success,
            onUndo: (_) async {
              undone = true;
              return DoseActionResult.success;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Taken'));
    await tester.pumpAndSettle();
    expect(taken, isTrue);
    expect(find.text('UNDO'), findsOneWidget);

    await tester.ensureVisible(find.text('UNDO'));
    await tester.tap(find.text('UNDO'));
    await tester.pump();
    expect(undone, isTrue);
  });

  testWidgets('scheduling failure is surfaced while keeping Undo available', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DoseActionBar(
            doseLog: _dose(),
            onTaken: (_) async => DoseActionResult.reminderSyncFailed,
            onSkipped: (_) async => DoseActionResult.success,
            onSnoozed: (_) async => DoseActionResult.success,
            onUndo: (_) async => DoseActionResult.reminderSyncFailed,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Taken'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Reminder could not be updated.'),
      findsOneWidget,
    );
    expect(find.text('UNDO'), findsOneWidget);
  });

  testWidgets('unexpected action errors show friendly text only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DoseActionBar(
            doseLog: _dose(),
            onTaken: (_) async => throw Exception('private backend detail'),
            onSkipped: (_) async => DoseActionResult.success,
            onSnoozed: (_) async => DoseActionResult.success,
            onUndo: (_) async => DoseActionResult.success,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Taken'));
    await tester.pumpAndSettle();

    expect(find.text('Could not update this dose. Try again.'), findsOneWidget);
    expect(find.textContaining('private backend detail'), findsNothing);
  });
}

DoseLog _dose() => DoseLog(
  id: 'medicine_2026-12-12_0',
  medicineId: 'medicine',
  scheduledTime: DateTime(2026, 12, 12, 8),
  status: DoseStatus.upcoming,
);
