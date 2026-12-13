import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/providers/dose_provider.dart';
import 'package:medicinemate/providers/medicine_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/utils/dose_schedule.dart';

import 'support/noop_medicine_reminder_coordinator.dart';

void main() {
  group('generateDailyDoses', () {
    final date = DateTime(2026, 12, 12);

    test('generates once-daily and custom doses', () {
      expect(
        _schedule(
          'Once daily',
          '8:15 AM',
          date,
        ).map((dose) => dose.scheduledTime),
        [DateTime(2026, 12, 12, 8, 15)],
      );
      expect(
        _schedule('Custom', '8:15 AM', date).map((dose) => dose.scheduledTime),
        [DateTime(2026, 12, 12, 8, 15)],
      );
    });

    test('generates twice-daily doses 12 hours apart', () {
      expect(
        _schedule(
          'Twice daily',
          '8:15 AM',
          date,
        ).map((dose) => dose.scheduledTime),
        [DateTime(2026, 12, 12, 8, 15), DateTime(2026, 12, 12, 20, 15)],
      );
    });

    test('generates three doses 8 hours apart', () {
      expect(
        _schedule(
          'Three times daily',
          '8:15 AM',
          date,
        ).map((dose) => dose.scheduledTime),
        [
          DateTime(2026, 12, 12, 8, 15),
          DateTime(2026, 12, 12, 16, 15),
          DateTime(2026, 12, 12, 0, 15),
        ],
      );
    });

    test('returns no doses for invalid time text', () {
      expect(_schedule('Once daily', 'after breakfast', date), isEmpty);
      expect(_schedule('Once daily', '8:90 AM', date), isEmpty);
    });

    test('uses medicine, date, and slot for stable IDs', () {
      final doses = _schedule('Twice daily', '8:15 AM', date);
      expect(doses.map((dose) => dose.id), [
        'test-medicine_2026-12-12_0',
        'test-medicine_2026-12-12_1',
      ]);
    });
  });

  group('DoseProvider', () {
    late InMemoryRepository repository;
    late MedicineProvider medicines;
    late DoseProvider doses;
    late DateTime now;

    setUp(() async {
      now = DateTime(2026, 12, 12, 7);
      repository = InMemoryRepository();
      for (final medicine in await repository.getMedicines()) {
        await repository.deleteMedicine(medicine.id);
      }
      await repository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      medicines = MedicineProvider(
        repository,
        notifications: NoopMedicineReminderCoordinator(),
      );
      await medicines.load();
      doses = DoseProvider(repository, medicines, clock: () => now);
      await doses.load();
    });

    tearDown(() {
      doses.dispose();
      medicines.dispose();
    });

    test('creating today logs is idempotent', () async {
      await doses.ensureTodayDoses();
      await doses.ensureTodayDoses();

      final logs = await repository.getDoseLogs();
      expect(logs, hasLength(1));
      expect(logs.single.id, 'test-medicine_2026-12-12_0');
    });

    test('snooze moves the dose 10 minutes and keeps it upcoming', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;

      expect(await doses.snooze(logId), DoseActionResult.success);
      expect(doses.todayDoses.single.status, DoseStatus.snoozed);
      expect(
        doses.todayDoses.single.scheduledTime,
        DateTime(2026, 12, 12, 8, 10),
      );
      expect(doses.nextUpcomingDose?.id, logId);

      doses.dispose();
      doses = DoseProvider(repository, medicines, clock: () => now);
      await doses.load();
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.snoozed);
      expect(
        doses.todayDoses.single.scheduledTime,
        DateTime(2026, 12, 12, 8, 10),
      );
    });

    test(
      'schedule edits update current slots and add newly required slots',
      () async {
        await doses.ensureTodayDoses();
        await medicines.updateMedicine(
          _medicine(
            time: '9:00 AM',
            stock: 3,
          ).copyWith(frequency: 'Three times daily'),
        );
        await doses.regenerateTodayDoses();

        expect(doses.todayDoses, hasLength(3));
        expect(doses.todayDoses.map((dose) => dose.scheduledTime).toSet(), {
          DateTime(2026, 12, 12, 9),
          DateTime(2026, 12, 12, 17),
          DateTime(2026, 12, 12, 1),
        });
      },
    );

    test('marks a dose missed only when more than 60 minutes late', () async {
      now = DateTime(2026, 12, 12, 9);
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.upcoming);

      now = DateTime(2026, 12, 12, 9, 1);
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.missed);
    });

    test('taken reduces stock once and updates the dose log', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;

      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(await doses.markTaken(logId), DoseActionResult.alreadyHandled);
      expect(medicines.findById('test-medicine')?.remainingStock, 2);
      expect(doses.todayDoses.single.status, DoseStatus.taken);
      expect(doses.todayDoses.single.actualTime, now);
    });

    test('refuses Taken when stock is zero', () async {
      await medicines.updateMedicine(_medicine(time: '8:00 AM', stock: 0));
      await doses.ensureTodayDoses();

      expect(
        await doses.markTaken(doses.todayDoses.single.id),
        DoseActionResult.noStock,
      );
      expect(doses.todayDoses.single.status, DoseStatus.upcoming);
      expect(medicines.findById('test-medicine')?.remainingStock, 0);
    });

    test('undo restores the dose status and stock', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;

      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(await doses.undo(logId), DoseActionResult.success);
      expect(await doses.undo(logId), DoseActionResult.alreadyHandled);
      expect(doses.todayDoses.single.status, DoseStatus.upcoming);
      expect(doses.todayDoses.single.actualTime, isNull);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);
    });

    test(
      'streak skips empty days and does not count an in-progress today',
      () async {
        now = DateTime(2026, 12, 12, 9);
        for (final log in [
          _log('first', DateTime(2026, 12, 10), DoseStatus.taken),
          _log('second', DateTime(2026, 12, 12, 8), DoseStatus.upcoming),
        ]) {
          await repository.logDose(log);
        }
        await doses.load();

        expect(doses.currentStreak, 1);
      },
    );

    test('streak includes today when every scheduled dose is taken', () async {
      for (final log in [
        _log('yesterday', DateTime(2026, 12, 11, 8), DoseStatus.taken),
        _log('today', DateTime(2026, 12, 12, 8), DoseStatus.taken),
      ]) {
        await repository.logDose(log);
      }
      await doses.load();

      expect(doses.currentStreak, 2);
    });

    test(
      'undo of Skip restores the previous status without changing stock',
      () async {
        await doses.ensureTodayDoses();
        final logId = doses.todayDoses.single.id;

        expect(await doses.markSkipped(logId), DoseActionResult.success);
        expect(doses.todayDoses.single.status, DoseStatus.skipped);
        expect(await doses.undo(logId), DoseActionResult.success);
        expect(doses.todayDoses.single.status, DoseStatus.upcoming);
        expect(medicines.findById('test-medicine')?.remainingStock, 3);
      },
    );
  });
}

List<DoseLog> _schedule(String frequency, String time, DateTime date) =>
    generateDailyDoses(
      Medicine(
        id: 'test-medicine',
        name: 'Test',
        dosage: '1 tablet',
        frequency: frequency,
        time: time,
        foodInstruction: '',
        remainingStock: 5,
      ),
      date,
    );

Medicine _medicine({required String time, required int stock}) => Medicine(
  id: 'test-medicine',
  name: 'Test',
  dosage: '1 tablet',
  frequency: 'Once daily',
  time: time,
  foodInstruction: '',
  remainingStock: stock,
);

DoseLog _log(String id, DateTime date, DoseStatus status) => DoseLog(
  id: id,
  medicineId: 'test-medicine',
  scheduledTime: date,
  status: status,
);
