import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/providers/medicine_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';

import 'support/noop_medicine_reminder_coordinator.dart';

void main() {
  late MedicineProvider provider;

  setUp(() async {
    provider = MedicineProvider(
      InMemoryRepository(),
      notifications: NoopMedicineReminderCoordinator(),
    );
    await provider.load();
  });

  tearDown(() {
    provider.dispose();
  });

  test('add, update, and delete change the medicine list', () async {
    const added = Medicine(
      id: 'added',
      name: 'Aspirin',
      dosage: '100 mg',
      frequency: 'Once daily',
      time: '8:00 AM',
      foodInstruction: 'After food',
      remainingStock: 20,
    );

    await provider.addMedicine(added);
    expect(provider.findById('added'), added);

    final updated = added.copyWith(name: 'Acetaminophen');
    await provider.updateMedicine(updated);
    expect(provider.findById('added')?.name, 'Acetaminophen');

    await provider.deleteMedicine('added');
    expect(provider.findById('added'), isNull);
  });

  test('list stays sorted by name case-insensitively', () async {
    await provider.addMedicine(
      const Medicine(
        id: 'aspirin',
        name: 'aspirin',
        dosage: '100 mg',
        frequency: 'Once daily',
        time: '8:00 AM',
        foodInstruction: 'After food',
        remainingStock: 10,
      ),
    );
    await provider.addMedicine(
      const Medicine(
        id: 'banana',
        name: 'Banana',
        dosage: '1 tablet',
        frequency: 'Once daily',
        time: '9:00 AM',
        foodInstruction: 'With food',
        remainingStock: 10,
      ),
    );

    final names = provider.medicines.map((medicine) => medicine.name).toList();
    expect(names, [
      'aspirin',
      'Banana',
      'Insulin',
      'Metformin',
      'Panadol',
      'Vitamin D',
    ]);
  });

  test('lowStockMedicines includes values at or below their threshold', () {
    expect(provider.lowStockMedicines.map((medicine) => medicine.id).toSet(), {
      'insulin',
    });
  });

  group('filtered', () {
    test('searches name, dosage, and category case-insensitively', () {
      expect(provider.filtered(query: 'PAN').map((medicine) => medicine.id), {
        'panadol',
      });
      expect(
        provider.filtered(query: '1000 iu').map((medicine) => medicine.id),
        {'vitamin-d'},
      );
      expect(
        provider.filtered(query: 'INJECTION').map((medicine) => medicine.id),
        {'insulin'},
      );
    });

    test('filters by category and low stock', () {
      expect(
        provider.filtered(filter: 'Tablet').map((medicine) => medicine.id),
        {'panadol', 'vitamin-d', 'metformin'},
      );
      expect(
        provider.filtered(filter: 'Low stock').map((medicine) => medicine.id),
        {'insulin'},
      );
    });

    test('sorts name ascending, name descending, and lowest stock', () {
      expect(
        provider
            .filtered(sort: MedicineSortOption.nameAscending)
            .map((medicine) => medicine.name),
        ['Insulin', 'Metformin', 'Panadol', 'Vitamin D'],
      );
      expect(
        provider
            .filtered(sort: MedicineSortOption.nameDescending)
            .map((medicine) => medicine.name),
        ['Vitamin D', 'Panadol', 'Metformin', 'Insulin'],
      );
      expect(
        provider
            .filtered(sort: MedicineSortOption.lowestStock)
            .map((medicine) => medicine.id),
        ['insulin', 'panadol', 'metformin', 'vitamin-d'],
      );
    });
  });

  test(
    'load failure leaves the list empty and retry loads successfully',
    () async {
      final retryProvider = MedicineProvider(
        _ThrowsOnceRepository(),
        notifications: NoopMedicineReminderCoordinator(),
      );
      addTearDown(retryProvider.dispose);
      await Future<void>.delayed(Duration.zero);

      expect(retryProvider.medicines, isEmpty);
      expect(retryProvider.error, isNotNull);

      await retryProvider.load();

      expect(retryProvider.error, isNull);
      expect(retryProvider.medicines, isNotEmpty);
    },
  );
}

class _ThrowsOnceRepository extends InMemoryRepository {
  bool _shouldThrow = true;

  @override
  Future<List<Medicine>> getMedicines() async {
    if (_shouldThrow) {
      _shouldThrow = false;
      throw StateError('unavailable');
    }
    return super.getMedicines();
  }
}
