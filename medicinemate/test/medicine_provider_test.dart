import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/models/refill_record.dart';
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

  test(
    'low-stock filtering honors each medicine threshold inclusively',
    () async {
      await provider.addMedicine(
        const Medicine(
          id: 'threshold-boundary',
          name: 'Threshold boundary',
          dosage: '1 tablet',
          frequency: 'Once daily',
          time: '8:00 AM',
          foodInstruction: '',
          totalStock: 8,
          remainingStock: 5,
          lowStockThreshold: 5,
        ),
      );
      await provider.addMedicine(
        const Medicine(
          id: 'above-threshold',
          name: 'Above threshold',
          dosage: '1 tablet',
          frequency: 'Once daily',
          time: '8:00 AM',
          foodInstruction: '',
          totalStock: 8,
          remainingStock: 6,
          lowStockThreshold: 5,
        ),
      );

      expect(
        provider.lowStockMedicines.map((medicine) => medicine.id),
        contains('threshold-boundary'),
      );
      expect(
        provider.lowStockMedicines.map((medicine) => medicine.id),
        isNot(contains('above-threshold')),
      );
    },
  );

  test(
    'stale unrelated edits cannot overwrite stock or refill updates',
    () async {
      final staleMedicine = provider.findById('panadol')!;
      await provider.repository.applyRefill(
        RefillRecord(
          id: 'refill-before-stale-edit',
          medicineId: staleMedicine.id,
          quantityAdded: 3,
          date: DateTime(2026, 12, 12),
          pharmacy: '',
        ),
      );

      await provider.updateMedicine(
        staleMedicine.copyWith(
          name: 'Updated Panadol',
          totalStock: staleMedicine.remainingStock,
          remainingStock: staleMedicine.remainingStock,
        ),
      );

      final updated = provider.findById('panadol')!;
      expect(updated.name, 'Updated Panadol');
      expect(updated.totalStock, 23);
      expect(updated.remainingStock, 15);
    },
  );

  test('rejects invalid stock values on add and update', () async {
    const invalidMedicine = Medicine(
      id: 'invalid',
      name: 'Invalid',
      dosage: '1 tablet',
      frequency: 'Once daily',
      time: '8:00 AM',
      foodInstruction: '',
      totalStock: 2,
      remainingStock: -1,
    );
    await expectLater(
      provider.addMedicine(invalidMedicine),
      throwsArgumentError,
    );
    await expectLater(
      provider.addMedicine(invalidMedicine.copyWith(remainingStock: 3)),
      throwsArgumentError,
    );
    await expectLater(
      provider.addMedicine(invalidMedicine.copyWith(lowStockThreshold: -1)),
      throwsArgumentError,
    );

    final medicine = provider.findById('panadol')!;
    await expectLater(
      provider.updateMedicine(medicine.copyWith(remainingStock: -1)),
      throwsArgumentError,
    );
  });

  test(
    'stock adjustment is bounded and does not change the total baseline',
    () async {
      await provider.adjustStock('panadol', 2);
      expect(provider.findById('panadol')?.remainingStock, 14);
      expect(provider.findById('panadol')?.totalStock, 20);

      await expectLater(provider.adjustStock('panadol', 7), throwsStateError);
      await expectLater(provider.adjustStock('panadol', -15), throwsStateError);
      expect(provider.findById('panadol')?.remainingStock, 14);
    },
  );

  group('refill', () {
    test('updates stock and records the refill exactly once', () async {
      await provider.refill(
        medicineId: 'panadol',
        quantity: 5,
        pharmacy: 'Main Pharmacy',
        refillId: 'refill-provider-test',
      );
      await provider.refill(
        medicineId: 'panadol',
        quantity: 5,
        pharmacy: 'Main Pharmacy',
        refillId: 'refill-provider-test',
      );

      final medicine = provider.findById('panadol')!;
      expect(medicine.totalStock, 25);
      expect(medicine.remainingStock, 17);
      final refills = await provider.repository.getRefillRecords();
      expect(refills, hasLength(1));
      expect(refills.single.quantityAdded, 5);
    });

    test(
      'rejects invalid quantities and missing medicines without changes',
      () async {
        await expectLater(
          provider.refill(
            medicineId: 'panadol',
            quantity: 0,
            refillId: 'invalid-refill',
          ),
          throwsArgumentError,
        );
        await expectLater(
          provider.refill(
            medicineId: 'missing',
            quantity: 5,
            refillId: 'missing-medicine-refill',
          ),
          throwsStateError,
        );

        expect(provider.findById('panadol')?.remainingStock, 12);
        expect(await provider.repository.getRefillRecords(), isEmpty);
      },
    );

    test(
      'retry after an ambiguous committed result does not add stock twice',
      () async {
        final repository = _CommitThenThrowOnceRepository();
        final retryProvider = MedicineProvider(
          repository,
          notifications: NoopMedicineReminderCoordinator(),
        );
        addTearDown(retryProvider.dispose);
        await retryProvider.load();

        Future<void> refill() => retryProvider.refill(
          medicineId: 'panadol',
          quantity: 4,
          pharmacy: 'Main Pharmacy',
          refillId: 'refill-retry-test',
        );

        await expectLater(refill(), throwsStateError);
        await refill();

        expect(retryProvider.findById('panadol')?.remainingStock, 16);
        expect(await repository.getRefillRecords(), hasLength(1));
      },
    );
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

class _CommitThenThrowOnceRepository extends InMemoryRepository {
  bool _shouldThrow = true;

  @override
  Future<bool> applyRefill(RefillRecord refill) async {
    final applied = await super.applyRefill(refill);
    if (_shouldThrow) {
      _shouldThrow = false;
      throw StateError('The committed result was not received.');
    }
    return applied;
  }
}
