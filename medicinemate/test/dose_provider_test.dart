import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/providers/dose_provider.dart';
import 'package:medicinemate/providers/medicine_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/services/notification_service.dart';
import 'package:medicinemate/services/preferences_service.dart';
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

    test('does not generate doses before the local start date', () {
      final medicine = _medicine(
        time: '8:00 AM',
        stock: 3,
      ).copyWith(startDate: DateTime(2026, 12, 13, 23, 45));

      expect(generateDailyDoses(medicine, DateTime(2026, 12, 12)), isEmpty);
      expect(
        generateDailyDoses(medicine, DateTime(2026, 12, 13)),
        hasLength(1),
      );
    });

    test('converts an offset start date to its local calendar day', () {
      final offsetStart = DateTime.parse('2026-12-13T00:30:00+02:00');
      final localStart = offsetStart.toLocal();
      final medicine = _medicine(
        time: '8:00 AM',
        stock: 3,
      ).copyWith(startDate: offsetStart);
      final startDay = DateTime(
        localStart.year,
        localStart.month,
        localStart.day,
      );
      final previousDay = startDay.subtract(const Duration(days: 1));

      expect(generateDailyDoses(medicine, previousDay), isEmpty);
      expect(generateDailyDoses(medicine, startDay), hasLength(1));
    });

    test('medicines without a start date keep legacy scheduling', () {
      expect(_schedule('Once daily', '8:15 AM', date), hasLength(1));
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
    late NoopMedicineReminderCoordinator reminders;
    late DateTime now;

    setUp(() async {
      now = DateTime(2026, 12, 12, 7);
      repository = InMemoryRepository();
      for (final medicine in await repository.getMedicines()) {
        await repository.deleteMedicine(medicine.id);
      }
      await repository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      reminders = NoopMedicineReminderCoordinator();
      medicines = MedicineProvider(repository, notifications: reminders);
      await medicines.load();
      doses = DoseProvider(
        repository,
        medicines,
        clock: () => now,
        reminderCoordinator: reminders,
        preferences: _DoseReminderPreferences(),
      );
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

    test(
      'deletion synchronizes active doses but retains historical logs',
      () async {
        now = DateTime.now();
        var futureTime = DateTime(now.year, now.month, now.day, 23, 59);
        if (!futureTime.isAfter(now)) {
          now = DateTime(now.year, now.month, now.day + 1);
          futureTime = now.add(const Duration(hours: 1));
        }
        final futureLog = DoseLog(
          id: 'future-dose',
          medicineId: 'test-medicine',
          scheduledTime: futureTime,
          status: DoseStatus.upcoming,
        );
        final historicalLog = DoseLog(
          id: 'taken-history',
          medicineId: 'test-medicine',
          scheduledTime: now.subtract(const Duration(days: 1)),
          actualTime: now.subtract(const Duration(days: 1)),
          status: DoseStatus.taken,
        );
        await repository.logDose(futureLog);
        await repository.logDose(historicalLog);
        await doses.load();
        reminders.activeUserId = 'user-a';

        expect(doses.todayDoses, contains(futureLog));
        await medicines.deleteMedicine('test-medicine');

        expect(medicines.findById('test-medicine'), isNull);
        expect(doses.todayDoses, isEmpty);
        expect(doses.history.map((log) => log.id), contains('taken-history'));
        expect(
          doses.history.map((log) => log.id),
          isNot(contains('future-dose')),
        );
        expect(
          (await repository.getDoseLogs()).map((log) => log.id),
          contains('taken-history'),
        );
        expect(reminders.cancelledDoses, contains(futureLog));
      },
    );

    test('failed deletion keeps medicine and active dose state', () async {
      final failingRepository = _FailingMedicineDeleteRepository();
      for (final medicine in await failingRepository.getMedicines()) {
        await failingRepository.deleteMedicine(medicine.id);
      }
      await failingRepository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      final failingMedicines = MedicineProvider(
        failingRepository,
        notifications: NoopMedicineReminderCoordinator(),
      );
      addTearDown(failingMedicines.dispose);
      await failingMedicines.load();
      final failingDoses = DoseProvider(
        failingRepository,
        failingMedicines,
        clock: () => now,
      );
      addTearDown(failingDoses.dispose);
      await failingDoses.load();
      await failingDoses.ensureTodayDoses();
      failingRepository.failDeletion = true;

      await expectLater(
        failingMedicines.deleteMedicine('test-medicine'),
        throwsStateError,
      );

      expect(failingMedicines.findById('test-medicine'), isNotNull);
      expect(failingDoses.todayDoses, hasLength(1));
      expect(
        (await failingRepository.getDoseLogs()).single.status,
        DoseStatus.upcoming,
      );
    });

    test(
      'deleting a missing medicine leaves active medicine state intact',
      () async {
        await doses.ensureTodayDoses();

        await medicines.deleteMedicine('missing-medicine');

        expect(medicines.findById('test-medicine'), isNotNull);
        expect(doses.todayDoses, hasLength(1));
        expect(await repository.getDoseLogs(), hasLength(1));
      },
    );

    test(
      'history can page older logs beyond the initial load window',
      () async {
        final oldLog = DoseLog(
          id: 'old-history',
          medicineId: 'test-medicine',
          scheduledTime: now.subtract(const Duration(days: 500)),
          status: DoseStatus.taken,
        );
        await repository.logDose(oldLog);
        await doses.load();

        expect(doses.history.map((log) => log.id), isNot(contains(oldLog.id)));
        expect(doses.hasMoreHistory, isTrue);
        await doses.loadMoreHistory(pageSize: 1);

        expect(doses.history.map((log) => log.id), contains(oldLog.id));
      },
    );

    test('a pending Taken action cannot act after medicine deletion', () async {
      final pendingRepository = _BlockingDoseUpdateRepository();
      for (final medicine in await pendingRepository.getMedicines()) {
        await pendingRepository.deleteMedicine(medicine.id);
      }
      await pendingRepository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      final pendingMedicines = MedicineProvider(
        pendingRepository,
        notifications: NoopMedicineReminderCoordinator(),
      );
      addTearDown(pendingMedicines.dispose);
      await pendingMedicines.load();
      final pendingDoses = DoseProvider(
        pendingRepository,
        pendingMedicines,
        clock: () => now,
      );
      addTearDown(pendingDoses.dispose);
      await pendingDoses.load();
      now = DateTime.now();
      final pendingLog = DoseLog(
        id: 'pending-dose',
        medicineId: 'test-medicine',
        scheduledTime: now.add(const Duration(hours: 1)),
        status: DoseStatus.upcoming,
      );
      await pendingRepository.logDose(pendingLog);
      await pendingDoses.load();

      final action = pendingDoses.markTaken(pendingLog.id);
      await pendingRepository.updateStarted.future;
      await pendingMedicines.deleteMedicine('test-medicine');
      pendingRepository.allowUpdate.complete();

      expect(await action, DoseActionResult.unavailable);
      expect(pendingMedicines.findById('test-medicine'), isNull);
      expect(pendingDoses.todayDoses, isEmpty);
      expect(await pendingRepository.getDoseLogs(), isEmpty);
    });

    test('snooze moves the dose 10 minutes and keeps it upcoming', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;
      reminders.activeUserId = 'user-a';

      expect(await doses.snooze(logId), DoseActionResult.success);
      expect(doses.todayDoses.single.status, DoseStatus.snoozed);
      expect(
        doses.todayDoses.single.scheduledTime,
        DateTime(2026, 12, 12, 7, 10),
      );
      expect(doses.nextUpcomingDose?.id, logId);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);
      expect(reminders.reconciledDoses.single.status, DoseStatus.snoozed);
      expect(await doses.snooze(logId), DoseActionResult.success);
      expect(
        doses.todayDoses.single.scheduledTime,
        DateTime(2026, 12, 12, 7, 10),
      );

      doses.dispose();
      doses = DoseProvider(repository, medicines, clock: () => now);
      await doses.load();
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.snoozed);
      expect(
        doses.todayDoses.single.scheduledTime,
        DateTime(2026, 12, 12, 7, 10),
      );
      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(medicines.findById('test-medicine')?.remainingStock, 2);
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
      reminders.activeUserId = 'user-a';
      now = DateTime(2026, 12, 12, 9);
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.upcoming);

      now = DateTime(2026, 12, 12, 9, 1);
      await doses.ensureTodayDoses();
      expect(doses.todayDoses.single.status, DoseStatus.missed);
      expect(reminders.reconciledDoses.last.status, DoseStatus.missed);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);
    });

    test('taken reduces stock once and updates the dose log', () async {
      await doses.ensureTodayDoses();
      reminders.activeUserId = 'user-a';
      final logId = doses.todayDoses.single.id;

      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(await doses.markTaken(logId), DoseActionResult.alreadyHandled);
      expect(medicines.findById('test-medicine')?.remainingStock, 2);
      expect(doses.todayDoses.single.status, DoseStatus.taken);
      expect(doses.todayDoses.single.actualTime, now);
      expect(
        reminders.reconciledDoses.every(
          (dose) => dose.status == DoseStatus.taken,
        ),
        isTrue,
      );
    });

    test(
      'notification action passes its expected user to the repository',
      () async {
        final scopedRepository = _ExpectedUserDoseUpdateRepository();
        for (final medicine in await scopedRepository.getMedicines()) {
          await scopedRepository.deleteMedicine(medicine.id);
        }
        await scopedRepository.addMedicine(
          _medicine(time: '8:00 AM', stock: 3),
        );
        final scopedReminders = NoopMedicineReminderCoordinator()
          ..activeUserId = 'user-a';
        final scopedMedicines = MedicineProvider(
          scopedRepository,
          notifications: scopedReminders,
        );
        addTearDown(scopedMedicines.dispose);
        await scopedMedicines.load();
        final scopedDoses = DoseProvider(
          scopedRepository,
          scopedMedicines,
          clock: () => now,
          reminderCoordinator: scopedReminders,
          preferences: _DoseReminderPreferences(),
        );
        addTearDown(scopedDoses.dispose);
        await scopedDoses.load();
        await scopedDoses.ensureTodayDoses();

        expect(
          await scopedDoses.markTaken(
            scopedDoses.todayDoses.single.id,
            expectedUserId: 'user-a',
          ),
          DoseActionResult.success,
        );
        expect(scopedRepository.lastExpectedUserId, 'user-a');
      },
    );

    test(
      'concurrent Taken requests from separate providers deduct once',
      () async {
        await doses.ensureTodayDoses();
        final otherMedicines = MedicineProvider(
          repository,
          notifications: NoopMedicineReminderCoordinator(),
        );
        addTearDown(otherMedicines.dispose);
        await otherMedicines.load();
        final otherDoses = DoseProvider(
          repository,
          otherMedicines,
          clock: () => now,
        );
        addTearDown(otherDoses.dispose);
        await otherDoses.load();
        final logId = doses.todayDoses.single.id;

        final results = await Future.wait([
          doses.markTaken(logId),
          otherDoses.markTaken(logId),
        ]);

        expect(
          results.where((result) => result == DoseActionResult.success),
          hasLength(1),
        );
        expect(
          results.where((result) => result == DoseActionResult.alreadyHandled),
          hasLength(1),
        );
        expect(medicines.findById('test-medicine')?.remainingStock, 2);
        expect(
          (await repository.getDoseLogs()).single.status,
          DoseStatus.taken,
        );
      },
    );

    test('Skip cannot be followed directly by Taken', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;

      expect(await doses.markSkipped(logId), DoseActionResult.success);
      expect(await doses.markTaken(logId), DoseActionResult.alreadyHandled);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);
      expect(doses.todayDoses.single.status, DoseStatus.skipped);

      expect(await doses.undo(logId), DoseActionResult.success);
      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(medicines.findById('test-medicine')?.remainingStock, 2);
    });

    test('Taken cannot be followed by Skip', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;

      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(await doses.markSkipped(logId), DoseActionResult.alreadyHandled);
      expect(medicines.findById('test-medicine')?.remainingStock, 2);
      expect(doses.todayDoses.single.status, DoseStatus.taken);
    });

    test(
      'concurrent Taken and Skip preserve the winning state and stock',
      () async {
        await doses.ensureTodayDoses();
        final otherMedicines = MedicineProvider(
          repository,
          notifications: NoopMedicineReminderCoordinator(),
        );
        addTearDown(otherMedicines.dispose);
        await otherMedicines.load();
        final otherDoses = DoseProvider(
          repository,
          otherMedicines,
          clock: () => now,
        );
        addTearDown(otherDoses.dispose);
        await otherDoses.load();
        final logId = doses.todayDoses.single.id;

        final results = await Future.wait([
          doses.markTaken(logId),
          otherDoses.markSkipped(logId),
        ]);
        final stored = (await repository.getDoseLogs()).single;
        final stock = medicines.findById('test-medicine')?.remainingStock;

        expect(
          results.where((result) => result == DoseActionResult.success),
          hasLength(1),
        );
        expect(
          results.where((result) => result == DoseActionResult.alreadyHandled),
          hasLength(1),
        );
        if (stored.status == DoseStatus.taken) {
          expect(stock, 2);
        } else {
          expect(stored.status, DoseStatus.skipped);
          expect(stock, 3);
        }
      },
    );

    test('missing dose or medicine is reported as unavailable', () async {
      await doses.ensureTodayDoses();
      final logId = doses.todayDoses.single.id;
      await repository.deleteDoseLog(logId);
      expect(await doses.markTaken(logId), DoseActionResult.unavailable);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);

      await doses.ensureTodayDoses();
      await repository.deleteMedicine('test-medicine');
      expect(await doses.markTaken(logId), DoseActionResult.unavailable);
    });

    test('retries after a pre-commit transaction failure safely', () async {
      final failingRepository = _FailBeforeDoseUpdateOnceRepository();
      for (final medicine in await failingRepository.getMedicines()) {
        await failingRepository.deleteMedicine(medicine.id);
      }
      await failingRepository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      final retryMedicines = MedicineProvider(
        failingRepository,
        notifications: NoopMedicineReminderCoordinator(),
      );
      addTearDown(retryMedicines.dispose);
      await retryMedicines.load();
      final retryDoses = DoseProvider(
        failingRepository,
        retryMedicines,
        clock: () => now,
      );
      addTearDown(retryDoses.dispose);
      await retryDoses.load();
      await retryDoses.ensureTodayDoses();
      final logId = retryDoses.todayDoses.single.id;

      await expectLater(retryDoses.markTaken(logId), throwsStateError);
      expect(retryDoses.todayDoses.single.status, DoseStatus.upcoming);
      expect(retryMedicines.findById('test-medicine')?.remainingStock, 3);

      expect(await retryDoses.markTaken(logId), DoseActionResult.success);
      expect(retryMedicines.findById('test-medicine')?.remainingStock, 2);
    });

    test('ambiguous committed transaction result refreshes state without retrying stock', () async {
      final failingRepository = _CommitThenThrowDoseUpdateOnceRepository();
      for (final medicine in await failingRepository.getMedicines()) {
        await failingRepository.deleteMedicine(medicine.id);
      }
      await failingRepository.addMedicine(_medicine(time: '8:00 AM', stock: 3));
      final retryMedicines = MedicineProvider(
        failingRepository,
        notifications: NoopMedicineReminderCoordinator(),
      );
      addTearDown(retryMedicines.dispose);
      await retryMedicines.load();
      final retryDoses = DoseProvider(
        failingRepository,
        retryMedicines,
        clock: () => now,
      );
      addTearDown(retryDoses.dispose);
      await retryDoses.load();
      await retryDoses.ensureTodayDoses();
      final logId = retryDoses.todayDoses.single.id;

      expect(await retryDoses.markTaken(logId), DoseActionResult.success);
      expect(retryDoses.todayDoses.single.status, DoseStatus.taken);
      expect(retryMedicines.findById('test-medicine')?.remainingStock, 2);
      expect(
        await retryDoses.markTaken(logId),
        DoseActionResult.alreadyHandled,
      );
      expect(retryMedicines.findById('test-medicine')?.remainingStock, 2);
    });

    test('refuses Taken when stock is zero', () async {
      await repository.adjustStock('test-medicine', -3);
      await medicines.load();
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
      reminders.activeUserId = 'user-a';
      final logId = doses.todayDoses.single.id;

      expect(await doses.markTaken(logId), DoseActionResult.success);
      expect(await doses.undo(logId), DoseActionResult.success);
      expect(await doses.undo(logId), DoseActionResult.alreadyHandled);
      expect(doses.todayDoses.single.status, DoseStatus.upcoming);
      expect(doses.todayDoses.single.actualTime, isNull);
      expect(medicines.findById('test-medicine')?.remainingStock, 3);
      expect(reminders.reconciledDoses.map((dose) => dose.status), [
        DoseStatus.taken,
        DoseStatus.upcoming,
      ]);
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
        reminders.activeUserId = 'user-a';
        final logId = doses.todayDoses.single.id;

        expect(await doses.markSkipped(logId), DoseActionResult.success);
        expect(doses.todayDoses.single.status, DoseStatus.skipped);
        expect(await doses.markSkipped(logId), DoseActionResult.alreadyHandled);
        expect(await doses.undo(logId), DoseActionResult.success);
        expect(doses.todayDoses.single.status, DoseStatus.upcoming);
        expect(medicines.findById('test-medicine')?.remainingStock, 3);
        expect(reminders.reconciledDoses.last.status, DoseStatus.upcoming);
      },
    );

    test(
      'reminder failure reports a warning but preserves Taken and stock',
      () async {
        await doses.ensureTodayDoses();
        reminders
          ..activeUserId = 'user-a'
          ..reconciliationResult = DoseReminderSyncResult.failed;
        final logId = doses.todayDoses.single.id;

        expect(
          await doses.markTaken(logId),
          DoseActionResult.reminderSyncFailed,
        );
        expect(doses.todayDoses.single.status, DoseStatus.taken);
        expect(medicines.findById('test-medicine')?.remainingStock, 2);
        expect(doses.reminderError, isNotNull);
        expect(await doses.undo(logId), DoseActionResult.reminderSyncFailed);
        expect(await doses.undo(logId), DoseActionResult.alreadyHandled);
        expect(doses.todayDoses.single.status, DoseStatus.upcoming);
        expect(medicines.findById('test-medicine')?.remainingStock, 3);
      },
    );

    test(
      'restart reconciliation restores reminders from persisted dose state',
      () async {
        await doses.ensureTodayDoses();
        reminders.activeUserId = 'user-a';
        final logId = doses.todayDoses.single.id;
        expect(await doses.markTaken(logId), DoseActionResult.success);

        final restartReminders = NoopMedicineReminderCoordinator()
          ..activeUserId = 'user-a';
        final restartedDoses = DoseProvider(
          repository,
          medicines,
          clock: () => now,
          reminderCoordinator: restartReminders,
          preferences: _DoseReminderPreferences(),
        );
        addTearDown(restartedDoses.dispose);
        await restartedDoses.load();
        await restartedDoses.ensureTodayDoses();

        expect(restartedDoses.todayDoses.single.status, DoseStatus.taken);
        expect(
          restartReminders.reconciledDoses.single.status,
          DoseStatus.taken,
        );
        expect(medicines.findById('test-medicine')?.remainingStock, 2);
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

class _DoseReminderPreferences extends PreferencesService {
  @override
  Future<bool> loadDoseRemindersEnabled({required String? userId}) async =>
      true;
}

DoseLog _log(String id, DateTime date, DoseStatus status) => DoseLog(
  id: id,
  medicineId: 'test-medicine',
  scheduledTime: date,
  status: status,
);

class _FailBeforeDoseUpdateOnceRepository extends InMemoryRepository {
  bool _shouldThrow = true;

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    if (_shouldThrow) {
      _shouldThrow = false;
      throw StateError('The transaction did not commit.');
    }
    return super.batchUpdateDoseAndStock(
      doseLog,
      stockDelta: stockDelta,
      allowedStatuses: allowedStatuses,
      expectedUserId: expectedUserId,
    );
  }
}

class _ExpectedUserDoseUpdateRepository extends InMemoryRepository {
  String? lastExpectedUserId;

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) {
    lastExpectedUserId = expectedUserId;
    return super.batchUpdateDoseAndStock(
      doseLog,
      stockDelta: stockDelta,
      allowedStatuses: allowedStatuses,
      expectedUserId: expectedUserId,
    );
  }
}

class _CommitThenThrowDoseUpdateOnceRepository extends InMemoryRepository {
  bool _shouldThrow = true;

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    final applied = await super.batchUpdateDoseAndStock(
      doseLog,
      stockDelta: stockDelta,
      allowedStatuses: allowedStatuses,
      expectedUserId: expectedUserId,
    );
    if (applied && _shouldThrow) {
      _shouldThrow = false;
      throw StateError('The transaction committed but its result was lost.');
    }
    return applied;
  }
}

class _FailingMedicineDeleteRepository extends InMemoryRepository {
  bool failDeletion = false;

  @override
  Future<void> deleteMedicine(String medicineId) async {
    if (failDeletion) throw StateError('The medicine could not be deleted.');
    await super.deleteMedicine(medicineId);
  }
}

class _BlockingDoseUpdateRepository extends InMemoryRepository {
  final updateStarted = Completer<void>();
  final allowUpdate = Completer<void>();

  @override
  Future<bool> batchUpdateDoseAndStock(
    DoseLog doseLog, {
    required int stockDelta,
    required Set<DoseStatus> allowedStatuses,
    String? expectedUserId,
  }) async {
    if (!updateStarted.isCompleted) updateStarted.complete();
    await allowUpdate.future;
    return super.batchUpdateDoseAndStock(
      doseLog,
      stockDelta: stockDelta,
      allowedStatuses: allowedStatuses,
      expectedUserId: expectedUserId,
    );
  }
}
