import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/appointment.dart';
import '../providers/appointment_provider.dart';
import '../utils/friendly_errors.dart';

class AddAppointmentScreen extends StatefulWidget {
  final Appointment? appointment;

  const AddAppointmentScreen({super.key, this.appointment});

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

  bool get _isEditing => widget.appointment != null;

  bool get _isPastAppointment {
    final appointment = widget.appointment;
    return appointment != null && !appointment.dateTime.isAfter(DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    final appointment = widget.appointment;
    if (appointment == null) return;
    _doctorController.text = appointment.doctorName;
    _reasonController.text = appointment.reason;
    _locationController.text = appointment.location;
    _notesController.text = appointment.notes;
    _dateTime = appointment.dateTime;
    _remind24Hours = appointment.remind24Hours;
    _remind2Hours = appointment.remind2Hours;
  }

  @override
  void dispose() {
    _doctorController.dispose();
    _reasonController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    if (_isPastAppointment) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final currentDate = _dateTime;
    final selected = await showDatePicker(
      context: context,
      initialDate: currentDate == null || currentDate.isBefore(today)
          ? today
          : currentDate,
      firstDate: today,
      lastDate: DateTime(
        (currentDate?.year ?? now.year) > now.year + 10
            ? currentDate!.year
            : now.year + 10,
        12,
        31,
      ),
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
    if (_isPastAppointment) return;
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
    final existing = widget.appointment;
    final unchangedPastTime =
        existing != null &&
        existing.dateTime.isAtSameMomentAs(dateTime ?? DateTime.now());
    if (dateTime == null ||
        (!dateTime.isAfter(DateTime.now()) && !unchangedPastTime)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a future date and time.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    final appointment = Appointment(
      id:
          existing?.id ??
          'appointment-${DateTime.now().microsecondsSinceEpoch}',
      doctorName: _doctorController.text.trim(),
      reason: _reasonController.text.trim(),
      dateTime: dateTime,
      location: _locationController.text.trim(),
      notes: _notesController.text.trim(),
      remind24Hours: _remind24Hours,
      remind2Hours: _remind2Hours,
    );
    try {
      final provider = context.read<AppointmentProvider>();
      final result = existing == null
          ? await provider.add(appointment)
          : await provider.update(appointment);
      if (mounted) Navigator.pop(context, result);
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
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Appointment' : 'Add Appointment'),
      ),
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
              onTap: _isPastAppointment ? null : _pickDate,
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
              onTap: _isPastAppointment ? null : _pickTime,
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
                label: Text(_isEditing ? 'Save Changes' : 'Save Appointment'),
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
