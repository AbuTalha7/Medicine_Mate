import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../utils/medicine_photo_utils.dart';
import '../widgets/dose_action_bar.dart';
import '../widgets/dose_status_chip.dart';
import '../widgets/medicine_photo.dart';
import 'add_medicine_screen.dart';

class MedicineDetailScreen extends StatefulWidget {
  final Medicine medicine;
  final String? doseLogId;

  const MedicineDetailScreen({
    super.key,
    required this.medicine,
    this.doseLogId,
  });

  @override
  State<MedicineDetailScreen> createState() => _MedicineDetailScreenState();
}

class _MedicineDetailScreenState extends State<MedicineDetailScreen> {
  late Medicine _medicine;

  @override
  void initState() {
    super.initState();
    _medicine = widget.medicine;
  }

  String get _heroTag =>
      'medicine-${_medicine.id.isEmpty ? _medicine.name : _medicine.id}';

  Future<void> _editMedicine() async {
    final updatedMedicine = await Navigator.push<Medicine>(
      context,
      MaterialPageRoute(
        builder: (_) => AddMedicineScreen(
          medicine: _medicine,
          onSave: (medicine) async {
            final medicineProvider = context.read<MedicineProvider>();
            final doseProvider = context.read<DoseProvider>();
            await medicineProvider.updateMedicine(medicine);
            if (medicine.time != _medicine.time ||
                medicine.frequency != _medicine.frequency) {
              await doseProvider.regenerateTodayDoses();
            }
          },
        ),
      ),
    );
    if (updatedMedicine == null || !mounted) return;

    setState(() => _medicine = updatedMedicine);
  }

  Future<void> _deleteMedicine() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${_medicine.name}?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final medicineProvider = context.read<MedicineProvider>();
      final doseProvider = context.read<DoseProvider>();
      await medicineProvider.deleteMedicine(_medicine.id);
      await doseProvider.load();
      if (!mounted) return;
      Navigator.pop(context, _medicine);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete the medicine. Try again.'),
        ),
      );
    }
  }

  // One row of detail: icon + label + value
  Widget _infoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: colorScheme.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medicineProvider = context.watch<MedicineProvider>();
    final doseProvider = context.watch<DoseProvider>();
    final currentMedicine =
        medicineProvider.findById(_medicine.id) ?? _medicine;
    if (!medicineProvider.isLoading && medicineProvider.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) unawaited(doseProvider.ensureTodayDoses());
      });
    }
    final medicineDoses = doseProvider.dosesForMedicineToday(
      currentMedicine.id,
    );
    final selectedDose =
        medicineDoses
            .where((dose) => dose.id == widget.doseLogId)
            .firstOrNull ??
        medicineDoses
            .where(
              (dose) =>
                  dose.status == DoseStatus.upcoming ||
                  dose.status == DoseStatus.snoozed,
            )
            .firstOrNull ??
        medicineDoses.firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Medicine Details'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') {
                _editMedicine();
              } else if (value == 'delete') {
                _deleteMedicine();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Medicine image
            Center(
              child: InkWell(
                onTap: _openPhotoViewer,
                borderRadius: BorderRadius.circular(20),
                child: Hero(
                  tag: _heroTag,
                  child: MedicinePhoto(
                    photoBase64: currentMedicine.photoBase64,
                    size: 140,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                '${currentMedicine.name} ${currentMedicine.dosage}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                currentMedicine.category,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Details card
            Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _infoRow(
                      context,
                      Icons.scale,
                      'Dosage',
                      currentMedicine.dosage,
                    ),
                    const Divider(),
                    _infoRow(
                      context,
                      Icons.repeat,
                      'Frequency',
                      currentMedicine.frequency,
                    ),
                    const Divider(),
                    _infoRow(
                      context,
                      Icons.access_time,
                      'Next dose',
                      selectedDose == null
                          ? currentMedicine.time
                          : MaterialLocalizations.of(context).formatTimeOfDay(
                              TimeOfDay.fromDateTime(
                                selectedDose.scheduledTime,
                              ),
                            ),
                    ),
                    const Divider(),
                    _infoRow(
                      context,
                      Icons.restaurant,
                      'Food',
                      currentMedicine.foodInstruction,
                    ),
                    const Divider(),
                    _infoRow(
                      context,
                      Icons.inventory_2,
                      'Remaining',
                      '${currentMedicine.remainingStock} units',
                    ),
                    const Divider(),
                    _infoRow(
                      context,
                      Icons.category,
                      'Category',
                      currentMedicine.category,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            if (currentMedicine.notes.trim().isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: Theme.of(context).colorScheme.tertiary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(currentMedicine.notes)),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],

            if (selectedDose != null) ...[
              DoseStatusChip(status: selectedDose.status),
              DoseActionBar(
                doseLog: selectedDose,
                onTaken: doseProvider.markTaken,
                onSkipped: doseProvider.markSkipped,
                onSnoozed: doseProvider.snooze,
                onUndo: doseProvider.undo,
              ),
            ] else
              const Text('No dose scheduled for this medicine today.'),
          ],
        ),
      ),
    );
  }

  void _openPhotoViewer() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _MedicinePhotoViewer(photoBase64: _medicine.photoBase64),
      ),
    );
  }
}

class _MedicinePhotoViewer extends StatelessWidget {
  final String? photoBase64;

  const _MedicinePhotoViewer({required this.photoBase64});

  @override
  Widget build(BuildContext context) {
    final photo = decodePhotoBase64(photoBase64);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          child: photo == null
              ? Image.asset('assets/images/medicine.png', fit: BoxFit.contain)
              : Image.memory(photo, fit: BoxFit.contain, gaplessPlayback: true),
        ),
      ),
    );
  }
}
