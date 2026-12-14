import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/appointment.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/services/health_report_generator.dart';

void main() {
  const generator = HealthReportGenerator();

  test('report text uses only authorized account records and date range', () {
    final data = _reportData();
    final text = generator.buildReportText(data);

    expect(text, contains('Patient: Account A'));
    expect(text, contains('Reporting period: 2026-12-01 to 2026-12-10'));
    expect(text, contains('Panadol 500 mg (Twice daily)'));
    expect(text, contains('Taken 1; missed 1; skipped 0.'));
    expect(text, contains('Dr. Example'));
    expect(text, isNot(contains('Outside period')));
    expect(text, isNot(contains('Account B')));
  });

  test('empty report identifies missing records without inventing data', () {
    final text = generator.buildReportText(
      HealthReportData(
        patientName: 'Account A',
        periodStart: DateTime(2026, 12, 1),
        periodEnd: DateTime(2026, 12, 10),
        medicines: const [],
        doseLogs: const [],
        appointments: const [],
        include: const HealthReportIncludeOptions(),
      ),
    );

    expect(text, contains('No medicines recorded.'));
    expect(text, contains('No dose records for this period.'));
    expect(text, contains('No appointments for this period.'));
    expect(text, contains('Taken 0; missed 0; skipped 0.'));
  });

  test('generated PDF bytes are a valid PDF document', () async {
    final bytes = await generator.generate(_reportData());

    expect(bytes, isNotEmpty);
    expect(bytes.take(4), [0x25, 0x50, 0x44, 0x46]);
  });
}

HealthReportData _reportData() => HealthReportData(
  patientName: 'Account A',
  periodStart: DateTime(2026, 12, 1),
  periodEnd: DateTime(2026, 12, 10),
  medicines: const [
    Medicine(
      id: 'medicine-a',
      name: 'Panadol',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:00 AM',
      foodInstruction: '',
      remainingStock: 10,
    ),
  ],
  doseLogs: [
    DoseLog(
      id: 'inside-taken',
      medicineId: 'medicine-a',
      scheduledTime: DateTime(2026, 12, 2, 8),
      actualTime: DateTime(2026, 12, 2, 8, 5),
      status: DoseStatus.taken,
    ),
    DoseLog(
      id: 'inside-missed',
      medicineId: 'medicine-a',
      scheduledTime: DateTime(2026, 12, 3, 8),
      status: DoseStatus.missed,
    ),
    DoseLog(
      id: 'outside',
      medicineId: 'medicine-a',
      scheduledTime: DateTime(2026, 11, 30, 8),
      status: DoseStatus.taken,
    ),
  ],
  appointments: [
    Appointment(
      id: 'inside',
      doctorName: 'Dr. Example',
      reason: 'Review',
      dateTime: DateTime(2026, 12, 5, 10),
      location: '',
      notes: '',
    ),
    Appointment(
      id: 'outside',
      doctorName: 'Outside period',
      reason: 'Review',
      dateTime: DateTime(2026, 12, 20, 10),
      location: '',
      notes: '',
    ),
  ],
  include: const HealthReportIncludeOptions(),
);
