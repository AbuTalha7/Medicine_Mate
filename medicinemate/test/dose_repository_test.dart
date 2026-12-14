import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/repositories/medicine_repository.dart';

void main() {
  late InMemoryRepository repository;

  setUp(() async {
    repository = InMemoryRepository();
    for (final medicine in await repository.getMedicines()) {
      await repository.deleteMedicine(medicine.id);
    }
    await repository.addMedicine(
      const Medicine(
        id: 'medicine-1',
        name: 'Test medicine',
        dosage: '1 tablet',
        frequency: 'Once daily',
        time: '8:00 AM',
        foodInstruction: '',
        remainingStock: 3,
      ),
    );
  });

  test(
    'Taken transition changes dose and deducts stock exactly once',
    () async {
      final upcoming = _dose(DoseStatus.upcoming);
      await repository.logDose(upcoming);
      final taken = upcoming.copyWith(
        status: DoseStatus.taken,
        actualTime: DateTime(2026, 12, 13, 8),
      );

      expect(
        await repository.batchUpdateDoseAndStock(
          taken,
          stockDelta: -1,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
        ),
        isTrue,
      );
      expect(
        await repository.batchUpdateDoseAndStock(
          taken,
          stockDelta: -1,
          allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
        ),
        isFalse,
      );
      expect((await repository.getMedicines()).single.remainingStock, 2);
      expect((await repository.getDoseLogs()).single.status, DoseStatus.taken);
    },
  );

  test('rejects invalid state transitions and stock deltas', () async {
    final upcoming = _dose(DoseStatus.upcoming);
    await repository.logDose(upcoming);
    final taken = upcoming.copyWith(
      status: DoseStatus.taken,
      actualTime: DateTime(2026, 12, 13, 8),
    );

    expect(
      await repository.batchUpdateDoseAndStock(
        taken,
        stockDelta: 0,
        allowedStatuses: const {DoseStatus.upcoming},
      ),
      isFalse,
    );
    expect(
      await repository.batchUpdateDoseAndStock(
        upcoming.copyWith(status: DoseStatus.skipped),
        stockDelta: -1,
        allowedStatuses: const {DoseStatus.upcoming},
      ),
      isFalse,
    );
    expect((await repository.getMedicines()).single.remainingStock, 3);
    expect((await repository.getDoseLogs()).single.status, DoseStatus.upcoming);
  });

  test('a terminal Taken log cannot be overwritten by Skip', () async {
    final upcoming = _dose(DoseStatus.upcoming);
    await repository.logDose(upcoming);
    final taken = upcoming.copyWith(
      status: DoseStatus.taken,
      actualTime: DateTime(2026, 12, 13, 8),
    );
    await repository.batchUpdateDoseAndStock(
      taken,
      stockDelta: -1,
      allowedStatuses: const {DoseStatus.upcoming},
    );

    expect(
      await repository.batchUpdateDoseAndStock(
        taken.copyWith(status: DoseStatus.skipped, clearActualTime: true),
        stockDelta: 0,
        allowedStatuses: const {DoseStatus.taken},
      ),
      isFalse,
    );
    expect((await repository.getMedicines()).single.remainingStock, 2);
    expect((await repository.getDoseLogs()).single.status, DoseStatus.taken);
  });

  test('concurrent Taken and Skip allow only one transition', () async {
    final upcoming = _dose(DoseStatus.upcoming);
    await repository.logDose(upcoming);
    final taken = upcoming.copyWith(
      status: DoseStatus.taken,
      actualTime: DateTime(2026, 12, 13, 8),
    );
    final skipped = upcoming.copyWith(status: DoseStatus.skipped);

    final results = await Future.wait([
      repository.batchUpdateDoseAndStock(
        taken,
        stockDelta: -1,
        allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
      ),
      repository.batchUpdateDoseAndStock(
        skipped,
        stockDelta: 0,
        allowedStatuses: const {DoseStatus.upcoming, DoseStatus.snoozed},
      ),
    ]);

    expect(results.where((result) => result), hasLength(1));
    final stored = (await repository.getDoseLogs()).single;
    final stock = (await repository.getMedicines()).single.remainingStock;
    if (stored.status == DoseStatus.taken) {
      expect(stock, 2);
    } else {
      expect(stored.status, DoseStatus.skipped);
      expect(stock, 3);
    }
  });

  test('conditional deletion does not remove a terminal dose', () async {
    await repository.logDose(_dose(DoseStatus.taken));

    expect(
      await repository.deleteDoseLogIfStatus('dose-1', const {
        DoseStatus.upcoming,
        DoseStatus.snoozed,
      }),
      isFalse,
    );
    expect(await repository.getDoseLogs(), hasLength(1));
  });

  test(
    'medicine deletion removes future open logs and retains history',
    () async {
      final now = DateTime.now();
      final retained = [
        _dose(
          DoseStatus.taken,
          scheduledTime: now.subtract(const Duration(days: 1)),
        ),
        _dose(
          DoseStatus.upcoming,
          id: 'past-open',
          scheduledTime: now.subtract(const Duration(minutes: 5)),
        ),
        _dose(
          DoseStatus.skipped,
          id: 'future-skipped',
          scheduledTime: now.add(const Duration(hours: 2)),
        ),
      ];
      for (final dose in [
        ...retained,
        _dose(
          DoseStatus.upcoming,
          id: 'future-upcoming',
          scheduledTime: now.add(const Duration(hours: 1)),
        ),
        _dose(
          DoseStatus.snoozed,
          id: 'future-snoozed',
          scheduledTime: now.add(const Duration(hours: 3)),
        ),
      ]) {
        await repository.logDose(dose);
      }

      await repository.deleteMedicine('medicine-1');

      final remaining = await repository.getDoseLogs();
      expect(remaining.map((log) => log.id).toSet(), {
        for (final dose in retained) dose.id,
      });
      expect(await repository.getMedicines(), isEmpty);
    },
  );

  test('dose creation is rejected when its medicine is missing', () async {
    await repository.deleteMedicine('medicine-1');

    await expectLater(
      repository.createDoseLogIfMissing(_dose(DoseStatus.upcoming)),
      throwsStateError,
    );
    expect(await repository.getDoseLogs(), isEmpty);
  });

  test(
    'historical dose pages are ordered, bounded, and duplicate-free',
    () async {
      final firstDay = DateTime(2024, 1, 1);
      for (var index = 0; index < 125; index++) {
        await repository.logDose(
          _dose(
            DoseStatus.taken,
            id: 'historical-$index',
            scheduledTime: firstDay.add(Duration(days: index)),
          ),
        );
      }

      final seen = <String>{};
      DoseLogPageCursor? cursor = DoseLogPageCursor(
        olderThan: firstDay.add(const Duration(days: 60)),
      );
      while (cursor != null) {
        final page = await repository.getDoseLogsPage(
          pageSize: 17,
          cursor: cursor,
        );
        expect(
          seen.intersection(page.logs.map((log) => log.id).toSet()),
          isEmpty,
        );
        seen.addAll(page.logs.map((log) => log.id));
        cursor = page.nextCursor;
      }

      expect(seen, {
        for (var index = 0; index < 60; index++) 'historical-$index',
      });
    },
  );

  test('deleting a missing medicine leaves other medicines intact', () async {
    await repository.deleteMedicine('missing-medicine');

    expect(await repository.getMedicines(), hasLength(1));
    expect((await repository.getMedicines()).single.id, 'medicine-1');
  });
}

DoseLog _dose(
  DoseStatus status, {
  String id = 'dose-1',
  DateTime? scheduledTime,
}) => DoseLog(
  id: id,
  medicineId: 'medicine-1',
  scheduledTime: scheduledTime ?? DateTime(2026, 12, 13, 8),
  actualTime: status == DoseStatus.taken ? DateTime(2026, 12, 13, 8, 5) : null,
  status: status,
);
