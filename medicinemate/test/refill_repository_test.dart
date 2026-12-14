import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/refill_record.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';

void main() {
  late InMemoryRepository repository;

  setUp(() {
    repository = InMemoryRepository();
  });

  test(
    'updates medicine stock and creates the matching history record',
    () async {
      final applied = await repository.applyRefill(
        _refill(id: 'refill-1', quantity: 6, pharmacy: 'Main Pharmacy'),
      );

      final medicine = (await repository.getMedicines()).singleWhere(
        (item) => item.id == 'panadol',
      );
      final refills = await repository.getRefillRecords();
      expect(applied, isTrue);
      expect(medicine.totalStock, 26);
      expect(medicine.remainingStock, 18);
      expect(refills, hasLength(1));
      expect(refills.single.id, 'refill-1');
      expect(refills.single.quantityAdded, 6);
    },
  );

  test('reapplying the same refill ID is idempotent', () async {
    final refill = _refill(id: 'refill-retry', quantity: 3);

    expect(await repository.applyRefill(refill), isTrue);
    expect(
      await repository.applyRefill(
        _refill(id: 'refill-retry', quantity: 3, date: DateTime(2026, 12, 14)),
      ),
      isFalse,
    );

    final medicine = (await repository.getMedicines()).singleWhere(
      (item) => item.id == 'panadol',
    );
    expect(medicine.remainingStock, 15);
    expect(await repository.getRefillRecords(), hasLength(1));
  });

  test(
    'invalid quantity or missing medicine leaves both collections unchanged',
    () async {
      await expectLater(
        repository.applyRefill(_refill(id: 'invalid', quantity: 0)),
        throwsArgumentError,
      );
      await expectLater(
        repository.applyRefill(
          _refill(id: 'missing', medicineId: 'not-found', quantity: 5),
        ),
        throwsStateError,
      );

      final medicine = (await repository.getMedicines()).singleWhere(
        (item) => item.id == 'panadol',
      );
      expect(medicine.remainingStock, 12);
      expect(await repository.getRefillRecords(), isEmpty);
    },
  );

  test(
    'rejects a conflicting request that reuses an existing refill ID',
    () async {
      await repository.applyRefill(_refill(id: 'refill-conflict', quantity: 3));

      await expectLater(
        repository.applyRefill(_refill(id: 'refill-conflict', quantity: 8)),
        throwsStateError,
      );

      final medicine = (await repository.getMedicines()).singleWhere(
        (item) => item.id == 'panadol',
      );
      expect(medicine.remainingStock, 15);
      expect(await repository.getRefillRecords(), hasLength(1));
    },
  );
}

RefillRecord _refill({
  required String id,
  required int quantity,
  String medicineId = 'panadol',
  String pharmacy = '',
  DateTime? date,
}) => RefillRecord(
  id: id,
  medicineId: medicineId,
  quantityAdded: quantity,
  date: date ?? DateTime(2026, 12, 13),
  pharmacy: pharmacy,
);
