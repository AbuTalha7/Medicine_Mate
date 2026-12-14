import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../models/prescription.dart';
import '../providers/medicine_provider.dart';
import '../providers/prescription_provider.dart';
import '../services/photo_service.dart';
import '../utils/friendly_errors.dart';
import '../utils/medicine_photo_utils.dart';
import '../widgets/state_views.dart';

class AddPrescriptionScreen extends StatefulWidget {
  final Prescription? prescription;
  final PrescriptionPhoto? initialPhoto;
  final Future<void> Function(Prescription, PrescriptionPhoto?) onSave;

  const AddPrescriptionScreen({
    super.key,
    this.prescription,
    this.initialPhoto,
    required this.onSave,
  });

  @override
  State<AddPrescriptionScreen> createState() => _AddPrescriptionScreenState();
}

class _AddPrescriptionScreenState extends State<AddPrescriptionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _doctorController = TextEditingController();
  final _notesController = TextEditingController();
  final _photoService = PhotoService();
  late DateTime _date;
  late Set<String> _medicineIds;
  PrescriptionPhoto? _selectedPhoto;
  String? _thumbnailBase64;
  bool _isPickingPhoto = false;
  bool _isSaving = false;

  bool get _isEditing => widget.prescription != null;

  @override
  void initState() {
    super.initState();
    final prescription = widget.prescription;
    _titleController.text = prescription?.title ?? '';
    _doctorController.text = prescription?.doctorName ?? '';
    _notesController.text = prescription?.notes ?? '';
    _date = prescription?.date.toLocal() ?? DateTime.now();
    _medicineIds = {...?prescription?.medicineIds};
    _selectedPhoto = widget.initialPhoto;
    _thumbnailBase64 =
        widget.initialPhoto?.thumbBase64 ?? prescription?.thumbBase64;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _doctorController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: DateTime(1900),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (selected != null && mounted) setState(() => _date = selected);
  }

  Future<void> _selectMedicines(List<Medicine> medicines) async {
    final selection = {..._medicineIds};
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Link medicines'),
          content: SizedBox(
            width: double.maxFinite,
            child: medicines.isEmpty
                ? const EmptyView(
                    icon: Icons.medication_outlined,
                    title: 'No medicines yet',
                    message: 'Add medicines first to link them here.',
                  )
                : ListView(
                    shrinkWrap: true,
                    children: medicines
                        .map(
                          (medicine) => CheckboxListTile(
                            value: selection.contains(medicine.id),
                            title: Text(medicine.name),
                            subtitle: Text(medicine.dosage),
                            onChanged: (selected) {
                              setDialogState(() {
                                if (selected == true) {
                                  selection.add(medicine.id);
                                } else {
                                  selection.remove(medicine.id);
                                }
                              });
                            },
                          ),
                        )
                        .toList(),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selection),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) setState(() => _medicineIds = result);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_isPickingPhoto) return;
    setState(() => _isPickingPhoto = true);
    try {
      final photo = await _photoService.pickPrescriptionPhoto(source);
      if (!mounted || photo == null) return;
      setState(() {
        _selectedPhoto = photo;
        _thumbnailBase64 = photo.thumbBase64;
      });
    } on PhotoPickException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _showPhotoOptions() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            if (!kIsWeb)
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Take photo'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null && mounted) await _pickPhoto(source);
  }

  Future<void> _save() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) return;
    final today = DateTime.now();
    if (DateTime(
      _date.year,
      _date.month,
      _date.day,
    ).isAfter(DateTime(today.year, today.month, today.day))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Prescription date cannot be in the future.'),
        ),
      );
      return;
    }

    final prescription = Prescription(
      id: widget.prescription?.id ?? '',
      title: _titleController.text.trim(),
      doctorName: _doctorController.text.trim(),
      date: _date,
      notes: _notesController.text.trim(),
      medicineIds: _medicineIds.toList()..sort(),
      createdAt: widget.prescription?.createdAt ?? DateTime.now(),
      thumbBase64: _thumbnailBase64,
      storagePath: widget.prescription?.storagePath,
      storageContentType: widget.prescription?.storageContentType,
    );

    setState(() => _isSaving = true);
    try {
      await widget
          .onSave(prescription, _selectedPhoto)
          .timeout(const Duration(seconds: 15));
      if (mounted) Navigator.pop(context, prescription);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is PhotoPickException
                ? error.message
                : savingErrorMessage(error, itemName: 'prescription'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final medicines = context.watch<MedicineProvider>();
    final prescriptionProvider = context.watch<PrescriptionProvider>();
    final selectedMedicines = medicines.medicines
        .where((medicine) => _medicineIds.contains(medicine.id))
        .toList();
    final thumbnail = decodePhotoBase64(_thumbnailBase64);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Prescription' : 'Add Prescription'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _titleController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Title',
                prefixIcon: Icon(Icons.description_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a prescription title.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _doctorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Doctor name (optional)',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Prescription date'),
                subtitle: Text(
                  MaterialLocalizations.of(context).formatMediumDate(_date),
                ),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _selectDate,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesController,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(Icons.medication_outlined),
                title: const Text('Link medicines (optional)'),
                subtitle: Text(
                  selectedMedicines.isEmpty
                      ? 'None selected'
                      : selectedMedicines.map((item) => item.name).join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: medicines.isLoading
                    ? null
                    : () => _selectMedicines(medicines.medicines),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Prescription photo',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text('JPEG or PNG photos only. PDFs are not supported yet.'),
            const SizedBox(height: 10),
            InkWell(
              onTap: _isPickingPhoto ? null : _showPhotoOptions,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 190,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: _isPickingPhoto
                    ? const Center(child: CircularProgressIndicator())
                    : thumbnail == null
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_a_photo_outlined, size: 40),
                            SizedBox(height: 8),
                            Text('Add a photo'),
                          ],
                        ),
                      )
                    : Image.memory(thumbnail, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 20),
            if (prescriptionProvider.uploadProgress != null) ...[
              LinearProgressIndicator(
                value: prescriptionProvider.uploadProgress,
              ),
              const SizedBox(height: 8),
              Text(
                'Uploading prescription photo '
                '${(prescriptionProvider.uploadProgress! * 100).round()}%',
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isEditing ? 'Save changes' : 'Save prescription'),
            ),
          ],
        ),
      ),
    );
  }
}
