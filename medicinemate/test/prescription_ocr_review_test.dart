import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/prescription_ocr_result.dart';
import 'package:medicinemate/screens/scan_result_screen.dart';
import 'package:medicinemate/screens/scanner_screen.dart';

void main() {
  testWidgets('OCR review requires explicit confirmation', (tester) async {
    var confirmations = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ScanResultScreen(
          mode: ScanMode.prescription,
          ocrResult: const PrescriptionOcrResult(
            rawText: 'Panadol 500 mg',
            candidates: [
              PrescriptionOcrCandidate(
                medicineName: 'Panadol',
                strength: '500 mg',
                frequency: null,
                duration: null,
                instructions: null,
                uncertainFields: {'frequency', 'duration', 'instructions'},
              ),
            ],
            confidence: OcrConfidence.medium,
          ),
          onConfirm: () async {
            confirmations++;
          },
        ),
      ),
    );

    expect(confirmations, 0);
    expect(find.textContaining('Uncertain:'), findsOneWidget);
    expect(find.text('Confirm and continue'), findsOneWidget);

    await tester.tap(find.text('Confirm and continue'));
    await tester.pump();

    expect(confirmations, 1);
  });
}
