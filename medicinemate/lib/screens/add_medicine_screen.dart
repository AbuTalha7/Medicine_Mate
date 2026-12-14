import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../providers/auth_provider.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import '../utils/friendly_errors.dart';
import '../services/photo_service.dart';
import '../utils/medicine_validators.dart';
import '../widgets/medicine_photo.dart';
import 'interaction_checker_screen.dart';
import 'scanner_screen.dart';

class AddMedicineScreen extends StatefulWidget {
  final Medicine? medicine;
  final Medicine? initialMedicine;
  final Future<void> Function(Medicine medicine)? onSave;

  const AddMedicineScreen({
    super.key,
    this.medicine,
    this.initialMedicine,
    this.onSave,
  });

  @override
  State<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends State<AddMedicineScreen> {
  static const _frequencies = [
    'Once daily',
    'Twice daily',
    'Three times daily',
    'Custom',
  ];

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _dosageController = TextEditingController();
  final _stockController = TextEditingController();
  final _timeController = TextEditingController();
  final _foodInstructionController = TextEditingController();
  String? _frequency;
  TimeOfDay? _selectedTime;
  String? _photoBase64;
  bool _isPickingPhoto = false;
  bool _isSaving = false;
  bool _cameraUnavailable = false;
  final _photoService = PhotoService();

  bool get _isEditing => widget.medicine != null;

  @override
  void initState() {
    super.initState();
    final medicine = widget.medicine ?? widget.initialMedicine;
    if (medicine == null) return;

    _nameController.text = medicine.name;
    _dosageController.text = medicine.dosage;
    _stockController.text = medicine.remainingStock.toString();
    _frequency = _frequencies.contains(medicine.frequency)
        ? medicine.frequency
        : 'Custom';
    _selectedTime = _parseTime(medicine.time);
    _timeController.text = _selectedTime?.format(context) ?? medicine.time;
    _foodInstructionController.text = medicine.foodInstruction;
    _photoBase64 = medicine.photoBase64;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _dosageController.dispose();
    _stockController.dispose();
    _timeController.dispose();
    _foodInstructionController.dispose();
    super.dispose();
  }

  Future<void> _saveMedicine() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) return;

    final stock = int.parse(_stockController.text.trim());
    final existing = widget.medicine;
    final initial = widget.initialMedicine;
    final medicine = Medicine(
      id: existing?.id ?? '',
      name: _nameController.text.trim(),
      dosage: _dosageController.text.trim(),
      frequency: _frequency!,
      time: _timeController.text.trim(),
      foodInstruction: _foodInstructionController.text.trim(),
      remainingStock: existing?.remainingStock ?? stock,
      totalStock: existing?.totalStock ?? stock,
      category: existing?.category ?? initial?.category ?? 'Tablet',
      startDate: existing?.startDate ?? initial?.startDate,
      doseTimes: existing?.doseTimes ?? initial?.doseTimes ?? const [],
      lowStockThreshold:
          existing?.lowStockThreshold ?? initial?.lowStockThreshold ?? 10,
      isCritical: existing?.isCritical ?? initial?.isCritical ?? false,
      notes: existing?.notes ?? initial?.notes ?? '',
      photoBase64: _photoBase64,
    );
    if (widget.onSave == null) {
      Navigator.pop(context, medicine);
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _requestDoseReminderPermissionIfNeeded();
      if (!mounted) return;
      await widget.onSave!(medicine).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEditing ? 'Medicine updated' : 'Medicine added'),
        ),
      );
      Navigator.pop(context, medicine);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(savingErrorMessage(error, itemName: 'medicine')),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _requestDoseReminderPermissionIfNeeded() async {
    final service = NotificationService.instance;
    final preferences = PreferencesService();
    final userId = context.read<AuthProvider>().currentUserId;
    if (userId == null) return;
    if (!service.isSupported ||
        !await preferences.loadDoseRemindersEnabled(userId: userId) ||
        await preferences.loadDoseReminderPermissionExplained(userId: userId)) {
      return;
    }
    if (await service.areNotificationsEnabled()) {
      if (!mounted || context.read<AuthProvider>().currentUserId != userId) {
        return;
      }
      await preferences.saveDoseReminderPermissionExplained(userId: userId);
      return;
    }
    if (!mounted) return;

    final continueToPermission = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dose reminders'),
        content: const Text(
          'MedicineMate needs permission to send dose reminders',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted || context.read<AuthProvider>().currentUserId != userId) {
      return;
    }
    await preferences.saveDoseReminderPermissionExplained(userId: userId);
    if (continueToPermission == true) {
      await service.requestPermissions();
    }
  }

  Future<void> _showPhotoOptions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            if (!kIsWeb)
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: Text(
                  _cameraUnavailable ? 'Camera unavailable' : 'Take photo',
                ),
                enabled: !_cameraUnavailable,
                onTap: _cameraUnavailable
                    ? null
                    : () => Navigator.pop(context, 'camera'),
              ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            if (_photoBase64 != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove photo'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;

    if (action == 'remove') {
      setState(() => _photoBase64 = null);
      return;
    }

    setState(() => _isPickingPhoto = true);
    try {
      final photo = await _photoService.pickPhoto(
        action == 'camera' ? ImageSource.camera : ImageSource.gallery,
      );
      if (!mounted) return;
      if (photo != null) setState(() => _photoBase64 = photo);
    } on PhotoPickException catch (error) {
      if (!mounted) return;
      if (error.message.contains('not supported')) {
        setState(() => _cameraUnavailable = action == 'camera');
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? TimeOfDay.now(),
    );
    if (time == null || !mounted) return;

    setState(() {
      _selectedTime = time;
      _timeController.text = time.format(context);
    });
  }

  TimeOfDay? _parseTime(String value) {
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (match == null) return null;

    final hourPart = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hourPart == null ||
        minute == null ||
        hourPart < 1 ||
        hourPart > 12 ||
        minute > 59) {
      return null;
    }

    final isPm = match.group(3)!.toUpperCase() == 'PM';
    return TimeOfDay(hour: (hourPart % 12) + (isPm ? 12 : 0), minute: minute);
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    TextInputType? keyboardType,
    bool readOnly = false,
    VoidCallback? onTap,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      readOnly: readOnly,
      onTap: onTap,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        border: const OutlineInputBorder(),
      ),
      validator:
          validator ??
          (value) => value == null || value.trim().isEmpty
              ? 'Enter ${label.toLowerCase()}.'
              : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Medicine' : 'Add Medicine'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: InkWell(
                onTap: _isPickingPhoto ? null : _showPhotoOptions,
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    MedicinePhoto(
                      photoBase64: _photoBase64,
                      size: 120,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    if (_isPickingPhoto)
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Center(child: CircularProgressIndicator()),
                      )
                    else
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: CircleAvatar(
                          radius: 17,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surface,
                          child: Icon(
                            kIsWeb
                                ? Icons.photo_library_outlined
                                : Icons.photo_camera,
                            size: 19,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (kIsWeb)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Camera capture is available in the Android app.'),
              ),
            const Text(
              'Medicine Information',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ScannerScreen()),
                );
              },
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan medicine box'),
            ),
            const SizedBox(height: 16),
            _field(
              controller: _nameController,
              label: 'Medicine name',
              hint: 'e.g. Panadol',
              icon: Icons.medication,
              validator: validateMedicineName,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _field(
                    controller: _dosageController,
                    label: 'Dosage',
                    hint: '500 mg',
                    icon: Icons.scale,
                    validator: validateMedicineDosage,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _field(
                    controller: _stockController,
                    label: _isEditing ? 'Current stock' : 'Starting stock',
                    hint: '30',
                    icon: Icons.inventory_2,
                    keyboardType: TextInputType.number,
                    readOnly: _isEditing,
                    validator: _isEditing ? null : validateMedicineStock,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _frequency,
              decoration: const InputDecoration(
                labelText: 'Frequency',
                prefixIcon: Icon(Icons.repeat),
                border: OutlineInputBorder(),
              ),
              items: _frequencies
                  .map(
                    (frequency) => DropdownMenuItem(
                      value: frequency,
                      child: Text(frequency),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _frequency = value),
              validator: validateMedicineFrequency,
            ),
            const SizedBox(height: 14),
            _field(
              controller: _timeController,
              label: 'Time',
              hint: '8:00 AM',
              icon: Icons.access_time,
              readOnly: true,
              onTap: _pickTime,
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Choose a time.'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _foodInstructionController,
              decoration: const InputDecoration(
                labelText: 'Food instruction',
                hintText: 'After food',
                prefixIcon: Icon(Icons.restaurant),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveMedicine,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save),
                label: const Text('Save Medicine'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1F7A8C),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const InteractionCheckerScreen(),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.orange),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Check this medicine for interactions'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
