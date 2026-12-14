import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../models/prescription.dart';
import '../models/prescription_ocr_result.dart';
import '../providers/medicine_provider.dart';
import '../providers/prescription_provider.dart';
import '../services/photo_service.dart';
import '../widgets/preview_feature_banner.dart';
import 'add_medicine_screen.dart';
import 'add_prescription_screen.dart';
import 'scanner_screen.dart';

class ScanResultScreen extends StatelessWidget {
  final ScanMode mode;
  final PrescriptionOcrResult? ocrResult;
  final PrescriptionPhoto? prescriptionPhoto;
  final Future<void> Function()? onConfirm;

  const ScanResultScreen({
    super.key,
    required this.mode,
    this.ocrResult,
    this.prescriptionPhoto,
    this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final isMedicine = mode == ScanMode.medicine;
    return Scaffold(
      appBar: AppBar(title: const Text('Confirm Details')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: isMedicine
            ? _medicineReview(context)
            : _prescriptionReview(context),
      ),
    );
  }

  Widget _medicineReview(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const PreviewFeatureBanner(sampleData: true),
      Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: ListTile(
          leading: Icon(
            Icons.info_outline,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: const Text('Sample scan details. Review before use.'),
        ),
      ),
      const SizedBox(height: 16),
      const _EditableField(label: 'Medicine name', value: 'Panadol'),
      const _EditableField(label: 'Dosage', value: '500 mg'),
      const _EditableField(label: 'Frequency', value: 'Twice daily'),
      const _EditableField(label: 'Time', value: '8:00 AM'),
      const _EditableField(label: 'Food instruction', value: 'After food'),
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: () {
            final medicineProvider = context.read<MedicineProvider>();
            Navigator.push<Medicine>(
              context,
              MaterialPageRoute(
                builder: (_) => AddMedicineScreen(
                  initialMedicine: const Medicine(
                    name: 'Panadol',
                    dosage: '500 mg',
                    frequency: 'Twice daily',
                    time: '8:00 AM',
                    foodInstruction: 'After food',
                    remainingStock: 30,
                    totalStock: 30,
                  ),
                  onSave: medicineProvider.addMedicine,
                ),
              ),
            );
          },
          child: const Text('Use these details'),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Scan again'),
        ),
      ),
    ],
  );

  Widget _prescriptionReview(BuildContext context) {
    final result = ocrResult;
    if (result == null) {
      return const Column(
        children: [
          Icon(Icons.document_scanner_outlined, size: 56),
          SizedBox(height: 12),
          Text(
            'OCR is unavailable for this image. Enter the prescription details manually.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    final confidenceLabel = switch (result.confidence) {
      OcrConfidence.high => 'High',
      OcrConfidence.medium => 'Medium',
      OcrConfidence.low => 'Low',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Review extracted details'),
            subtitle: Text(
              'OCR confidence: $confidenceLabel. Uncertain fields are not applied automatically.',
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (result.candidates.isEmpty)
          const Text(
            'No reliable medicine fields were found. You can still save the prescription image and enter details manually.',
          )
        else
          ...result.candidates.map(
            (candidate) => Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      candidate.medicineName ?? 'Medicine name uncertain',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (candidate.strength != null)
                      Text('Strength: ${candidate.strength}'),
                    if (candidate.frequency != null)
                      Text('Frequency: ${candidate.frequency}'),
                    if (candidate.duration != null)
                      Text('Duration: ${candidate.duration}'),
                    if (candidate.instructions != null)
                      Text('Instructions: ${candidate.instructions}'),
                    if (candidate.uncertainFields.isNotEmpty)
                      Text(
                        'Uncertain: ${candidate.uncertainFields.join(', ')}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text('Recognized text', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          result.rawText.isEmpty ? 'No text was recognized.' : result.rawText,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        const Text(
          'OCR supports printed Latin text. Handwriting, blurry images, and unsupported languages may produce incomplete results.',
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => _confirmPrescription(context),
            child: const Text('Confirm and continue'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Scan again'),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmPrescription(BuildContext context) async {
    if (onConfirm != null) {
      await onConfirm!();
      return;
    }
    final result = ocrResult;
    final photo = prescriptionPhoto;
    if (result == null) return;
    final provider = context.read<PrescriptionProvider>();
    final initial = Prescription(
      id: '',
      title: 'Prescription',
      doctorName: '',
      date: DateTime.now(),
      notes: result.rawText,
      createdAt: DateTime.now(),
      thumbBase64: photo?.thumbBase64,
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AddPrescriptionScreen(
          prescription: initial,
          initialPhoto: photo,
          onSave: (record, selectedPhoto) => provider.add(
            record,
            fullImageBase64: selectedPhoto?.fullImageBase64,
            uploadBytes: selectedPhoto?.bytes,
            contentType: selectedPhoto?.contentType,
          ),
        ),
      ),
    );
  }
}

class _EditableField extends StatelessWidget {
  final String label;
  final String value;

  const _EditableField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        initialValue: value,
        readOnly: true,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
