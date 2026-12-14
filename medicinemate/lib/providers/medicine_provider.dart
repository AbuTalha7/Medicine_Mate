import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/medicine.dart';
import '../models/refill_record.dart';
import '../repositories/medicine_repository.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import '../utils/friendly_errors.dart';

enum MedicineSortOption { nameAscending, nameDescending, lowestStock }

class MedicineProvider extends ChangeNotifier {
  final MedicineRepository repository;
  final MedicineReminderCoordinator _notifications;
  final PreferencesService _preferences;
  List<Medicine> _medicines = [];
  List<RefillRecord> _refillRecords = [];
  bool isLoading = true;
  String? error;
  String? refillError;
  String? _loadedUserId;
  int _loadGeneration = 0;

  MedicineProvider(
    this.repository, {
    MedicineReminderCoordinator? notifications,
    PreferencesService? preferences,
  }) : _notifications = notifications ?? NotificationService.instance,
       _preferences = preferences ?? PreferencesService() {
    unawaited(load());
  }

  List<Medicine> get medicines => List.unmodifiable(_medicines);
  List<RefillRecord> get refillRecords => List.unmodifiable(_refillRecords);

  List<Medicine> get lowStockMedicines => _medicines
      .where(
        (medicine) => medicine.remainingStock <= medicine.lowStockThreshold,
      )
      .toList();

  List<String> get categories =>
      _medicines
          .map((medicine) => medicine.category)
          .where((category) => category.trim().isNotEmpty)
          .toSet()
          .toList()
        ..sort(
          (first, second) =>
              first.toLowerCase().compareTo(second.toLowerCase()),
        );

  // Firestore data is loaded first, then this personal list is filtered locally
  // so search and filter updates remain fast without extra database reads.
  List<Medicine> filtered({
    String query = '',
    String filter = 'All',
    MedicineSortOption sort = MedicineSortOption.nameAscending,
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    final results = _medicines.where((medicine) {
      final matchesQuery =
          normalizedQuery.isEmpty ||
          medicine.name.toLowerCase().contains(normalizedQuery) ||
          medicine.dosage.toLowerCase().contains(normalizedQuery) ||
          medicine.category.toLowerCase().contains(normalizedQuery);
      final matchesFilter =
          filter == 'All' ||
          (filter == 'Low stock'
              ? medicine.remainingStock <= medicine.lowStockThreshold
              : medicine.category.toLowerCase() == filter.toLowerCase());
      return matchesQuery && matchesFilter;
    }).toList();

    switch (sort) {
      case MedicineSortOption.nameAscending:
        results.sort(_compareNamesAscending);
      case MedicineSortOption.nameDescending:
        results.sort(_compareNamesDescending);
      case MedicineSortOption.lowestStock:
        results.sort((first, second) {
          final stockComparison = first.remainingStock.compareTo(
            second.remainingStock,
          );
          return stockComparison != 0
              ? stockComparison
              : _compareNamesAscending(first, second);
        });
    }
    return results;
  }

  static int _compareNamesAscending(Medicine first, Medicine second) {
    final comparison = first.name.toLowerCase().compareTo(
      second.name.toLowerCase(),
    );
    return comparison != 0 ? comparison : first.name.compareTo(second.name);
  }

  static int _compareNamesDescending(Medicine first, Medicine second) =>
      -_compareNamesAscending(first, second);

  Medicine? findById(String id) {
    for (final medicine in _medicines) {
      if (medicine.id == id) return medicine;
    }
    return null;
  }

  Future<void> load() async {
    final generation = ++_loadGeneration;
    isLoading = true;
    notifyListeners();
    try {
      final loadedMedicines = List<Medicine>.from(
        await repository.getMedicines(),
      );
      if (generation != _loadGeneration) return;
      loadedMedicines.sort((first, second) {
        final nameComparison = first.name.toLowerCase().compareTo(
          second.name.toLowerCase(),
        );
        if (nameComparison != 0) return nameComparison;
        return first.name.compareTo(second.name);
      });
      _medicines = loadedMedicines;
      error = null;
      try {
        _refillRecords = await repository.getRefillRecords();
        if (generation != _loadGeneration) return;
        refillError = null;
      } catch (exception) {
        if (generation != _loadGeneration) return;
        refillError = exception.toString();
        debugPrint('Loading refill records failed: ${exception.runtimeType}');
      }
    } catch (exception) {
      if (generation != _loadGeneration) return;
      debugPrint('Loading medicines failed: ${exception.runtimeType}');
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
    final previousUserId = _loadedUserId;
    _loadedUserId = userId;
    _loadGeneration++;
    _medicines = [];
    _refillRecords = [];
    refillError = null;
    isLoading = true;
    notifyListeners();
    if (userId == null) {
      if (previousUserId != null) {
        unawaited(_notifications.cancelUserReminders(previousUserId));
      }
    } else {
      scheduleMicrotask(() => unawaited(_loadAndRescheduleReminders()));
    }
  }

  String get friendlyError => loadingErrorMessage(error, itemName: 'medicines');
  String get friendlyRefillError =>
      loadingErrorMessage(refillError, itemName: 'refill history');

  Future<void> addMedicine(Medicine medicine) async {
    final storedMedicine = medicine.id.isEmpty
        ? medicine.copyWith(id: _newId('medicine'))
        : medicine;
    await repository.addMedicine(storedMedicine);
    await load();
    if (error == null) await _syncMedicineReminder(storedMedicine.id);
  }

  Future<void> updateMedicine(Medicine medicine) async {
    await repository.updateMedicine(medicine);
    await load();
    if (error == null) await _syncMedicineReminder(medicine.id);
  }

  Future<void> deleteMedicine(String medicineId) async {
    try {
      await repository.deleteMedicine(medicineId);
    } catch (_) {
      await load();
      rethrow;
    }

    final refreshAfterDelete = isLoading;
    if (refreshAfterDelete) _loadGeneration++;
    _medicines.removeWhere((medicine) => medicine.id == medicineId);
    error = null;
    notifyListeners();
    try {
      await _notifications.cancelMedicine(medicineId);
    } finally {
      if (refreshAfterDelete) await load();
    }
  }

  Future<void> _loadAndRescheduleReminders() async {
    final userId = _loadedUserId;
    if (userId == null) return;
    await load();
    if (_loadedUserId != userId ||
        error != null ||
        !_notifications.isSupported) {
      return;
    }
    final enabled = await _preferences.loadDoseRemindersEnabled(userId: userId);
    if (_loadedUserId != userId) return;
    await _notifications.rescheduleAllAfterLogin(
      medicines,
      enabled: enabled,
      userId: userId,
    );
  }

  Future<void> _syncMedicineReminder(String medicineId) async {
    if (!_notifications.isSupported) return;
    final userId = _loadedUserId;
    if (userId == null) return;
    final medicine = findById(medicineId);
    if (medicine == null) return;
    final enabled = await _preferences.loadDoseRemindersEnabled(userId: userId);
    if (_loadedUserId != userId) return;
    await _notifications.syncMedicine(
      medicine,
      enabled: enabled,
      userId: userId,
    );
  }

  Future<void> refill({
    required String medicineId,
    required int quantity,
    String pharmacy = '',
    required String refillId,
  }) async {
    if (medicineId.trim().isEmpty) {
      throw ArgumentError.value(
        medicineId,
        'medicineId',
        'A medicine ID is required.',
      );
    }
    if (quantity <= 0) {
      throw ArgumentError.value(
        quantity,
        'quantity',
        'The refill quantity must be greater than zero.',
      );
    }
    if (refillId.trim().isEmpty) {
      throw ArgumentError.value(
        refillId,
        'refillId',
        'A refill ID is required.',
      );
    }

    await repository.applyRefill(
      RefillRecord(
        id: refillId,
        medicineId: medicineId,
        quantityAdded: quantity,
        date: DateTime.now(),
        pharmacy: pharmacy,
      ),
    );
    await load();
  }

  Future<void> adjustStock(String medicineId, int amount) async {
    await repository.adjustStock(medicineId, amount);
    await load();
  }

  static String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  String newRefillId() => _newId('refill');
}
