import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/models/medicine.dart';
import 'package:medicinemate/utils/dose_reminder_planner.dart';

void main() {
  test('reminder IDs are stable, slot-specific, and fit in a positive int', () {
    final firstSlot = medicineReminderNotificationId('medicine-1', 0);
    final secondSlot = medicineReminderNotificationId('medicine-1', 1);
    final otherMedicine = medicineReminderNotificationId('medicine-2', 0);

    expect(medicineReminderNotificationId('medicine-1', 0), firstSlot);
    expect({firstSlot, secondSlot, otherMedicine}, hasLength(3));
    for (final id in [firstSlot, secondSlot, otherMedicine]) {
      expect(id, inInclusiveRange(1, 0x7fffffff));
    }
  });

  test('plans the same frequency slots and content as the dose schedule', () {
    final reminders = planDoseReminders(
      [
        _medicine(
          id: 'twice-daily',
          frequency: 'Twice daily',
          time: '8:00 AM',
          critical: true,
        ),
        _medicine(id: 'custom', frequency: 'Custom', time: '7:30 PM'),
      ],
      DateTime(2026, 12, 12),
      userId: 'user-a',
    );

    expect(reminders, hasLength(3));
    expect(reminders.map((reminder) => reminder.userId).toSet(), {'user-a'});
    expect(
      reminders
          .where((reminder) => reminder.medicineId == 'twice-daily')
          .map((reminder) => reminder.scheduledTime),
      [DateTime(2026, 12, 12, 8), DateTime(2026, 12, 12, 20)],
    );
    expect(reminders.first.title, 'Time for twice-daily');
    expect(reminders.first.body, '1 tablet • After food');
    expect(reminders.first.isCritical, isTrue);
    expect(reminders.last.scheduledTime, DateTime(2026, 12, 12, 19, 30));
  });

  test('sends each plan through the injectable notification plugin', () async {
    final plugin = _FakeDoseReminderPlugin();

    await schedulePlannedDoseReminders(
      [
        _medicine(
          id: 'three-times',
          frequency: 'Three times daily',
          time: '9:00 AM',
        ),
      ],
      DateTime(2026, 12, 12),
      plugin,
      userId: 'user-a',
    );

    expect(plugin.scheduled, hasLength(3));
    expect(plugin.scheduled.map((reminder) => reminder.slotIndex), [0, 1, 2]);
    expect(
      plugin.scheduled.map((reminder) => reminder.id).toSet(),
      hasLength(3),
    );
  });

  test('invalid time produces no reminder plans', () {
    expect(
      planDoseReminders(
        [_medicine(id: 'invalid', frequency: 'Once daily', time: 'sometime')],
        DateTime(2026, 12, 12),
        userId: 'user-a',
      ),
      isEmpty,
    );
  });

  test('future start date delays the first reminder until that date', () {
    final medicine = _medicine(
      id: 'future-start',
      frequency: 'Twice daily',
      time: '8:00 AM',
    ).copyWith(startDate: DateTime(2026, 12, 15, 23, 30));

    final plans = planDoseReminders(
      [medicine],
      DateTime(2026, 12, 14),
      userId: 'user-a',
    );

    expect(plans, hasLength(2));
    expect(plans.map((plan) => plan.scheduledTime), [
      DateTime(2026, 12, 15, 8),
      DateTime(2026, 12, 15, 20),
    ]);
  });

  test('reconciliation defers terminal reminders until tomorrow', () {
    final medicine = _medicine(
      id: 'medicine-1',
      frequency: 'Once daily',
      time: '8:00 AM',
    );
    final now = DateTime(2026, 12, 12, 8, 5);
    final dose = DoseLog(
      id: 'medicine-1_2026-12-12_0',
      medicineId: medicine.id,
      scheduledTime: DateTime(2026, 12, 12, 8),
      status: DoseStatus.taken,
      actualTime: now,
    );

    final plan = planDoseReminderReconciliation(
      doseLog: dose,
      medicine: medicine,
      slotIndex: 0,
      now: now,
      userId: 'user-a',
    );

    expect(plan.recurringReminder?.firstReminderAt, DateTime(2026, 12, 13, 8));
    expect(plan.snoozeAt, isNull);
  });

  test('reconciliation restores an upcoming reminder and plans one snooze', () {
    final medicine = _medicine(
      id: 'medicine-1',
      frequency: 'Once daily',
      time: '8:00 AM',
    );
    final now = DateTime(2026, 12, 12, 7, 50);
    final upcoming = DoseLog(
      id: 'medicine-1_2026-12-12_0',
      medicineId: medicine.id,
      scheduledTime: DateTime(2026, 12, 12, 8),
      status: DoseStatus.upcoming,
    );
    final upcomingPlan = planDoseReminderReconciliation(
      doseLog: upcoming,
      medicine: medicine,
      slotIndex: 0,
      now: now,
      userId: 'user-a',
    );
    expect(
      upcomingPlan.recurringReminder?.firstReminderAt,
      DateTime(2026, 12, 12, 8),
    );
    expect(upcomingPlan.snoozeAt, isNull);

    final snoozeAt = now.add(const Duration(minutes: 10));
    final snoozedPlan = planDoseReminderReconciliation(
      doseLog: upcoming.copyWith(
        status: DoseStatus.snoozed,
        scheduledTime: snoozeAt,
      ),
      medicine: medicine,
      slotIndex: 0,
      now: now,
      userId: 'user-a',
    );
    expect(
      snoozedPlan.recurringReminder?.firstReminderAt,
      DateTime(2026, 12, 13, 8),
    );
    expect(snoozedPlan.snoozeAt, snoozeAt);
    expect(doseSlotIndexFromLog(upcoming), 0);
  });
}

Medicine _medicine({
  required String id,
  required String frequency,
  required String time,
  bool critical = false,
}) {
  return Medicine(
    id: id,
    name: id,
    dosage: '1 tablet',
    frequency: frequency,
    time: time,
    foodInstruction: 'After food',
    remainingStock: 10,
    isCritical: critical,
  );
}

class _FakeDoseReminderPlugin implements DoseReminderPlugin {
  final List<DoseReminderPlan> scheduled = [];

  @override
  Future<void> schedule(DoseReminderPlan reminder) async {
    scheduled.add(reminder);
  }
}
