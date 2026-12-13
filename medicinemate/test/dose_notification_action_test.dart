import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/dose_notification_action.dart';
import 'package:medicinemate/utils/dose_schedule.dart';
import 'package:medicinemate/models/medicine.dart';

void main() {
  final today = DateTime(2026, 12, 13, 16);
  final payload = jsonEncode({
    'type': 'dose',
    'medicineId': 'med_one',
    'slotIndex': 2,
    'scheduledTime': DateTime(2026, 12, 13, 22).toIso8601String(),
  });

  test('maps action payload to the stable dose ID for today', () {
    final action = parseDoseNotificationAction(
      doseTakenActionId,
      payload,
      notificationId: 314,
      today: today,
    );
    final medicine = Medicine(
      id: 'med_one',
      name: 'Medicine',
      dosage: '1 tablet',
      frequency: 'Three times daily',
      time: '6:00 AM',
      foodInstruction: 'After food',
      remainingStock: 10,
    );

    expect(action, isNotNull);
    expect(action!.medicineId, 'med_one');
    expect(action.slot, 2);
    expect(action.action, DoseNotificationAction.taken);
    expect(action.scheduledTime, DateTime(2026, 12, 13, 22));
    expect(action.doseLogId, generateDailyDoses(medicine, today)[2].id);
  });

  test('returns null for missing or invalid action payloads', () {
    expect(
      parseDoseNotificationAction(
        'unknown',
        payload,
        notificationId: 1,
        today: today,
      ),
      isNull,
    );
    expect(
      parseDoseNotificationAction(
        doseSkipActionId,
        null,
        notificationId: 1,
        today: today,
      ),
      isNull,
    );
    expect(
      parseDoseNotificationAction(
        doseSkipActionId,
        '{invalid',
        notificationId: 1,
        today: today,
      ),
      isNull,
    );
    expect(
      parseDoseNotificationAction(
        doseSkipActionId,
        jsonEncode({'type': 'dose', 'medicineId': 'med'}),
        notificationId: 1,
        today: today,
      ),
      isNull,
    );
    expect(
      parseDoseNotificationAction(
        doseSkipActionId,
        jsonEncode({
          'type': 'dose',
          'medicineId': 'med',
          'slotIndex': 3,
          'scheduledTime': DateTime(2026, 12, 13, 8).toIso8601String(),
        }),
        notificationId: 1,
        today: today,
      ),
      isNull,
    );
  });

  test('recognizes Taken, Snooze, and Skip action IDs', () {
    final actionIds = {
      doseTakenActionId: DoseNotificationAction.taken,
      doseSnoozeActionId: DoseNotificationAction.snooze,
      doseSkipActionId: DoseNotificationAction.skip,
    };

    for (final entry in actionIds.entries) {
      expect(
        parseDoseNotificationAction(
          entry.key,
          payload,
          notificationId: 314,
          today: today,
        )?.action,
        entry.value,
      );
    }
  });

  test(
    'pending action holder runs each notification action only once',
    () async {
      final action = parseDoseNotificationAction(
        doseSnoozeActionId,
        payload,
        notificationId: 314,
        today: today,
      )!;
      final holder = PendingDoseActionHolder();
      var runs = 0;

      expect(holder.enqueue(action), isTrue);
      expect(holder.enqueue(action), isFalse);
      expect(
        await holder.runNext((_) async {
          runs++;
        }),
        isTrue,
      );
      expect(await holder.runNext((_) async => runs++), isFalse);
      expect(holder.enqueue(action), isFalse);
      expect(runs, 1);
    },
  );
}
