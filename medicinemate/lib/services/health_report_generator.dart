import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../utils/dose_stats.dart';

class HealthReportIncludeOptions {
  final bool medicineList;
  final bool dosageHistory;
  final bool adherence;
  final bool missedDoseTrends;
  final bool appointments;

  const HealthReportIncludeOptions({
    this.medicineList = true,
    this.dosageHistory = true,
    this.adherence = true,
    this.missedDoseTrends = true,
    this.appointments = true,
  });
}

class HealthReportData {
  final String patientName;
  final DateTime periodStart;
  final DateTime periodEnd;
  final List<Medicine> medicines;
  final List<DoseLog> doseLogs;
  final List<Appointment> appointments;
  final HealthReportIncludeOptions include;

  const HealthReportData({
    required this.patientName,
    required this.periodStart,
    required this.periodEnd,
    required this.medicines,
    required this.doseLogs,
    required this.appointments,
    required this.include,
  });
}

class HealthReportGenerator {
  const HealthReportGenerator();

  String buildReportText(HealthReportData data) {
    final lines = <String>[
      'MedicineMate Health Report',
      'Patient: ${data.patientName}',
      'Reporting period: ${_date(data.periodStart)} to ${_date(data.periodEnd)}',
      '',
    ];
    final periodLogs = logsForPeriod(
      data.doseLogs,
      data.periodStart,
      data.periodEnd,
    );
    final totals = totalsForPeriod(
      data.doseLogs,
      data.periodStart,
      data.periodEnd,
    );
    if (data.include.medicineList) {
      lines.add('Medicines');
      if (data.medicines.isEmpty) {
        lines.add('No medicines recorded.');
      } else {
        for (final medicine in data.medicines) {
          lines.add(
            '- ${medicine.name} ${medicine.dosage} (${medicine.frequency})',
          );
        }
      }
      lines.add('');
    }
    if (data.include.adherence) {
      lines.add('Dose adherence');
      lines.add(
        'Taken ${totals.taken}; missed ${totals.missed}; skipped ${totals.skipped}.',
      );
      lines.add(
        'Adherence: ${_percent(adherencePercent(data.doseLogs, data.periodStart, data.periodEnd))}',
      );
      lines.add('');
    }
    if (data.include.dosageHistory) {
      lines.add('Dose history');
      if (periodLogs.isEmpty) {
        lines.add('No dose records for this period.');
      } else {
        final ordered = [...periodLogs]
          ..sort(
            (first, second) =>
                first.scheduledTime.compareTo(second.scheduledTime),
          );
        for (final log in ordered) {
          lines.add('- ${_dateTime(log.scheduledTime)}: ${log.status.name}');
        }
      }
      lines.add('');
    }
    if (data.include.missedDoseTrends) {
      lines.add('Missed-dose trend');
      lines.add('Missed doses: ${totals.missed}.');
      lines.add('');
    }
    if (data.include.appointments) {
      lines.add('Appointments');
      final appointments =
          data.appointments.where((appointment) {
            final date = localDay(appointment.dateTime);
            return !date.isBefore(localDay(data.periodStart)) &&
                !date.isAfter(localDay(data.periodEnd));
          }).toList()..sort(
            (first, second) => first.dateTime.compareTo(second.dateTime),
          );
      if (appointments.isEmpty) {
        lines.add('No appointments for this period.');
      } else {
        for (final appointment in appointments) {
          lines.add(
            '- ${_dateTime(appointment.dateTime)}: ${appointment.doctorName} '
            '${appointment.reason}',
          );
        }
      }
      lines.add('');
    }
    lines.add(
      'This report contains recorded account data only and is not a diagnosis.',
    );
    return lines.join('\n');
  }

  Future<Uint8List> generate(HealthReportData data) async {
    final document = pw.Document();
    final text = buildReportText(data);
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              'MedicineMate Health Report',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
          ),
          ...text
              .split('\n')
              .map(
                (line) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(line),
                ),
              ),
        ],
      ),
    );
    return document.save();
  }

  String _percent(double value) => '${(value * 100).round()}%';

  String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _dateTime(DateTime date) =>
      '${_date(date)} ${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
}
