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
        debugPrint('Loading refill records failed: $exception');
      }
    } catch (exception) {
      if (generation != _loadGeneration) return;
      debugPrint('Loading medicines failed: $exception');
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
    _medicines = [];
    _refillRecords = [];
    refillError = null;
    isLoading = true;
    notifyListeners();
    if (userId == null) {
      unawaited(_notifications.cancelAll());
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
    await repository.deleteMedicine(medicineId);
    await _notifications.cancelMedicine(medicineId);
    await load();
  }

  Future<void> _loadAndRescheduleReminders() async {
    await load();
    if (error != null || !_notifications.isSupported) return;
    final enabled = await _preferences.loadDoseRemindersEnabled();
    await _notifications.rescheduleAllAfterLogin(medicines, enabled: enabled);
  }

  Future<void> _syncMedicineReminder(String medicineId) async {
    if (!_notifications.isSupported) return;
    final medicine = findById(medicineId);
    if (medicine == null) return;
    final enabled = await _preferences.loadDoseRemindersEnabled();
    await _notifications.syncMedicine(medicine, enabled: enabled);
  }

  Future<void> refill({
    required String medicineId,
    required int quantity,
    String pharmacy = '',
  }) async {
    final medicine = findById(medicineId);
    if (medicine == null || quantity <= 0) return;

    await repository.updateMedicine(
      medicine.copyWith(
        totalStock: medicine.totalStock + quantity,
        remainingStock: medicine.remainingStock + quantity,
      ),
    );
    await repository.addRefill(
      RefillRecord(
        id: _newId('refill'),
        medicineId: medicineId,
        quantityAdded: quantity,
        date: DateTime.now(),
        pharmacy: pharmacy,
      ),
    );
    await load();
  }

  Future<void> adjustStock(String medicineId, int amount) async {
    final medicine = findById(medicineId);
    if (medicine == null) return;
    final updatedStock = medicine.remainingStock + amount;
    if (updatedStock < 0) return;
    await updateMedicine(medicine.copyWith(remainingStock: updatedStock));
  }

  static String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';
}
