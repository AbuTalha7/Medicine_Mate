import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/appointment.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../providers/appointment_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/health_report_generator.dart';
import '../utils/dose_stats.dart';

class HealthReportExportScreen extends StatefulWidget {
  const HealthReportExportScreen({super.key});

  @override
  State<HealthReportExportScreen> createState() =>
      _HealthReportExportScreenState();
}

class _HealthReportExportScreenState extends State<HealthReportExportScreen> {
  String _period = 'Last 30 days';
  DateTime _customStart = DateTime.now().subtract(const Duration(days: 30));
  DateTime _customEnd = DateTime.now();
  final Map<String, bool> _include = {
    'Medicine list': true,
    'Dosage history': true,
    'Adherence percentage': true,
    'Missed-dose trends': true,
    'Appointments': true,
  };
  bool _isGenerating = false;
  final _generator = const HealthReportGenerator();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final medicines = context.watch<MedicineProvider>();
    final doses = context.watch<DoseProvider>();
    final appointments = context.watch<AppointmentProvider>();
    final data = _reportData(
      patientName: auth.currentUser?.name ?? 'Account holder',
      medicines: medicines.medicines,
      doseLogs: doses.history,
      appointments: appointments.appointments,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Health Report')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Report period',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children:
                  ['Last 7 days', 'Last 30 days', 'Last 90 days', 'Custom']
                      .map(
                        (period) => ChoiceChip(
                          label: Text(period),
                          selected: _period == period,
                          onSelected: (_) => setState(() => _period = period),
                        ),
                      )
                      .toList(),
            ),
            if (_period == 'Custom') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickCustomDate(isStart: true),
                      child: Text('From ${_formatDate(_customStart)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickCustomDate(isStart: false),
                      child: Text('To ${_formatDate(_customEnd)}'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            const Text(
              'Include in report',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            ..._include.keys.map(
              (item) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item),
                value: _include[item],
                onChanged: (value) =>
                    setState(() => _include[item] = value ?? false),
              ),
            ),
            const SizedBox(height: 12),
            _preview(context, data),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isGenerating ? null : _previewPdf,
                icon: _isGenerating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf),
                label: const Text('Preview / print / save PDF'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isGenerating ? null : _sharePdf,
                icon: const Icon(Icons.share),
                label: const Text('Share PDF'),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'The report includes only records from the signed-in account. Review it before sharing.',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCustomDate({required bool isStart}) async {
    final initial = isStart ? _customStart : _customEnd;
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isStart) {
        _customStart = selected;
        if (_customStart.isAfter(_customEnd)) _customEnd = _customStart;
      } else {
        _customEnd = selected;
        if (_customEnd.isBefore(_customStart)) _customStart = _customEnd;
      }
    });
  }

  Future<void> _previewPdf() async {
    setState(() => _isGenerating = true);
    try {
      await Printing.layoutPdf(
        name: 'medicine-mate-health-report.pdf',
        onLayout: (_) async => _generatePdf(),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not generate the report.')),
      );
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _sharePdf() async {
    setState(() => _isGenerating = true);
    try {
      final bytes = await _generatePdf();
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'medicine-mate-health-report.pdf',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share the report.')),
      );
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<Uint8List> _generatePdf() async {
    final range = _periodRange();
    final authProvider = context.read<AuthProvider>();
    final medicineProvider = context.read<MedicineProvider>();
    final doseProvider = context.read<DoseProvider>();
    final appointmentProvider = context.read<AppointmentProvider>();
    await doseProvider.ensureHistoryBefore(range.start);
    if (!mounted) throw StateError('The report screen is no longer available.');
    final data = _reportData(
      patientName: authProvider.currentUser?.name ?? 'Account holder',
      medicines: medicineProvider.medicines,
      doseLogs: doseProvider.history,
      appointments: appointmentProvider.appointments,
    );
    return _generator.generate(data);
  }

  HealthReportData _reportData({
    required String patientName,
    required List<Medicine> medicines,
    required List<DoseLog> doseLogs,
    required List<Appointment> appointments,
  }) {
    final range = _periodRange();
    return HealthReportData(
      patientName: patientName,
      periodStart: range.start,
      periodEnd: range.end,
      medicines: medicines,
      doseLogs: doseLogs,
      appointments: appointments,
      include: HealthReportIncludeOptions(
        medicineList: _include['Medicine list'] ?? false,
        dosageHistory: _include['Dosage history'] ?? false,
        adherence: _include['Adherence percentage'] ?? false,
        missedDoseTrends: _include['Missed-dose trends'] ?? false,
        appointments: _include['Appointments'] ?? false,
      ),
    );
  }

  ({DateTime start, DateTime end}) _periodRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_period == 'Custom') {
      return (start: localDay(_customStart), end: localDay(_customEnd));
    }
    final days = switch (_period) {
      'Last 7 days' => 7,
      'Last 90 days' => 90,
      _ => 30,
    };
    return (
      start: DateTime(today.year, today.month, today.day - days + 1),
      end: today,
    );
  }

  Widget _preview(BuildContext context, HealthReportData data) {
    final periodLogs = logsForPeriod(
      data.doseLogs,
      data.periodStart,
      data.periodEnd,
    );
    final adherence = adherencePercent(
      data.doseLogs,
      data.periodStart,
      data.periodEnd,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MedicineMate Health Report',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text('Patient: ${data.patientName}'),
          Text(
            'Period: ${_formatDate(data.periodStart)} – ${_formatDate(data.periodEnd)}',
          ),
          const Divider(height: 24),
          if (data.include.medicineList)
            ...data.medicines.map(
              (medicine) => Text('${medicine.name} • ${medicine.dosage}'),
            ),
          if (data.medicines.isEmpty && data.include.medicineList)
            const Text('No medicines recorded.'),
          if (data.include.adherence) ...[
            const SizedBox(height: 12),
            Text('Adherence: ${(adherence * 100).round()}%'),
            Text('Dose records: ${periodLogs.length}'),
          ],
          if (data.include.appointments) ...[
            const SizedBox(height: 12),
            Text('Appointments: ${data.appointments.length}'),
          ],
        ],
      ),
    );
  }

  String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
