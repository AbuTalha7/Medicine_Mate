import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/appointment.dart';
import '../repositories/medicine_repository.dart';

class AppointmentProvider extends ChangeNotifier {
  final MedicineRepository repository;
  List<Appointment> _appointments = [];
  bool isLoading = true;
  String? error;
  String? _loadedUserId;
  int _loadGeneration = 0;

  AppointmentProvider(this.repository) {
    unawaited(load());
  }

  List<Appointment> get appointments => List.unmodifiable(_appointments);

  List<Appointment> get upcoming => _sorted(
    _appointments.where((item) => !item.dateTime.isBefore(DateTime.now())),
  );

  List<Appointment> get past => _sorted(
    _appointments.where((item) => item.dateTime.isBefore(DateTime.now())),
  );

  Future<void> load() async {
    final generation = ++_loadGeneration;
    isLoading = true;
    notifyListeners();
    try {
      final loadedAppointments = await repository.getAppointments();
      if (generation != _loadGeneration) return;
      _appointments = loadedAppointments;
      error = null;
    } catch (exception) {
      if (generation != _loadGeneration) return;
      debugPrint('Loading appointments failed: $exception');
      error = exception.toString();
    } finally {
      if (generation == _loadGeneration) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  void reloadForUser(String? userId) {
    if (_loadedUserId == userId) return;
    _loadedUserId = userId;
    _loadGeneration++;
    _appointments = [];
    isLoading = true;
    notifyListeners();
    scheduleMicrotask(() => unawaited(load()));
  }

  Future<void> add(Appointment appointment) async {
    await repository.addAppointment(appointment);
    await load();
  }

  Future<void> update(Appointment appointment) async {
    await repository.updateAppointment(appointment);
    await load();
  }

  Future<void> delete(String id) async {
    await repository.deleteAppointment(id);
    await load();
  }

  List<Appointment> _sorted(Iterable<Appointment> items) {
    final result = items.toList();
    result.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return result;
  }
}
