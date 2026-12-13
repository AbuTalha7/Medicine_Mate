import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/appointment.dart';
import '../providers/appointment_provider.dart';
import '../services/notification_service.dart';
import '../utils/friendly_errors.dart';

class AddAppointmentScreen extends StatefulWidget {
  const AddAppointmentScreen({super.key});

  @override
  State<AddAppointmentScreen> createState() => _AddAppointmentScreenState();
}

class _AddAppointmentScreenState extends State<AddAppointmentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _doctorController = TextEditingController();
  final _reasonController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();
  DateTime? _dateTime;
  bool _remind24Hours = true;
  bool _remind2Hours = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _doctorController.dispose();
    _reasonController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _dateTime ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 10),
    );
    if (selected == null || !mounted) return;
    setState(() {
      final current = _dateTime ?? selected;
      _dateTime = DateTime(
        selected.year,
        selected.month,
        selected.day,
        current.hour,
        current.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _dateTime == null
          ? TimeOfDay.now()
          : TimeOfDay.fromDateTime(_dateTime!),
    );
    if (selected == null || !mounted) return;
    final date = _dateTime ?? DateTime.now();
    setState(() {
      _dateTime = DateTime(
        date.year,
        date.month,
        date.day,
        selected.hour,
        selected.minute,
      );
    });
  }

  Future<void> _saveAppointment() async {
    if (!_formKey.currentState!.validate()) return;
    final dateTime = _dateTime;
    if (dateTime == null || !dateTime.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a future date and time.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    final appointment = Appointment(
      id: 'appointment-${DateTime.now().microsecondsSinceEpoch}',
      doctorName: _doctorController.text.trim(),
      reason: _reasonController.text.trim(),
      dateTime: dateTime,
      location: _locationController.text.trim(),
      notes: _notesController.text.trim(),
    );
    try {
      await context
          .read<AppointmentProvider>()
          .add(appointment)
          .timeout(const Duration(seconds: 15));
      await NotificationService.instance.scheduleAppointment(
        appointment,
        remind24Hours: _remind24Hours,
        remind2Hours: _remind2Hours,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(savingErrorMessage(exception, itemName: 'appointment')),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateTime = _dateTime;
    return Scaffold(
      appBar: AppBar(title: const Text('Add Appointment')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _doctorController,
              decoration: const InputDecoration(
                labelText: 'Doctor name',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: _requiredValidator,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _reasonController,
              decoration: const InputDecoration(
                labelText: 'Reason or specialty',
                prefixIcon: Icon(Icons.medical_information_outlined),
              ),
              validator: _requiredValidator,
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today),
              title: const Text('Date'),
              subtitle: Text(
                dateTime == null
                    ? 'Select a date'
                    : MaterialLocalizations.of(context)
                          .formatMediumDate(dateTime),
              ),
              onTap: _pickDate,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.access_time),
              title: const Text('Time'),
              subtitle: Text(
                dateTime == null
                    ? 'Select a time'
                    : TimeOfDay.fromDateTime(dateTime).format(context),
              ),
              onTap: _pickTime,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _locationController,
              decoration: const InputDecoration(
                labelText: 'Location',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _notesController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Notes',
                prefixIcon: Icon(Icons.notes),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Remind me 24 hours before'),
              value: _remind24Hours,
              onChanged: (value) => setState(() => _remind24Hours = value),
            ),
            SwitchListTile(
              title: const Text('Remind me 2 hours before'),
              value: _remind2Hours,
              onChanged: (value) => setState(() => _remind2Hours = value),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveAppointment,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save),
                label: const Text('Save Appointment'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _requiredValidator(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;
}
