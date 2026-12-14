import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/dose_log.dart';
import 'package:medicinemate/utils/dose_notification_action.dart';
import 'package:medicinemate/utils/dose_schedule.dart';
import 'package:medicinemate/models/medicine.dart';

void main() {
  final today = DateTime(2026, 12, 13, 16);
  final payload = jsonEncode({
    'type': 'dose',
    'userId': 'user-a',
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
    expect(action!.userId, 'user-a');
    expect(action.medicineId, 'med_one');
    expect(action.slot, 2);
    expect(action.action, DoseNotificationAction.taken);
    expect(action.scheduledTime, DateTime(2026, 12, 13, 22));
    expect(action.doseLogId, generateDailyDoses(medicine, today)[2].id);
  });

  test('snooze actions retain the originating dose ID across midnight', () {
    final snoozeAt = DateTime(2026, 12, 14, 0, 5);
    final action = parseDoseNotificationAction(
      doseSnoozeActionId,
      jsonEncode({
        'type': 'dose',
        'userId': 'user-a',
        'medicineId': 'med_one',
        'slotIndex': 2,
        'scheduledTime': snoozeAt.toIso8601String(),
        'doseLogId': 'med_one_2026-12-13_2',
      }),
      notificationId: 315,
      today: DateTime(2026, 12, 14),
    );

    expect(action?.doseLogId, 'med_one_2026-12-13_2');
    expect(action?.scheduledTime, snoozeAt);
    expect(
      matchesDoseNotificationActionDose(
        action!,
        DoseLog(
          id: 'med_one_2026-12-13_2',
          medicineId: 'med_one',
          scheduledTime: snoozeAt,
          status: DoseStatus.snoozed,
        ),
      ),
      isTrue,
    );
    expect(
      parseDoseNotificationAction(
        doseSnoozeActionId,
        jsonEncode({
          'type': 'dose',
          'userId': 'user-a',
          'medicineId': 'med_one',
          'slotIndex': 1,
          'scheduledTime': snoozeAt.toIso8601String(),
          'doseLogId': 'med_one_2026-12-13_2',
        }),
        notificationId: 315,
        today: DateTime(2026, 12, 14),
      ),
      isNull,
    );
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
          'userId': ' ',
          'medicineId': 'med',
          'slotIndex': 0,
          'scheduledTime': DateTime(2026, 12, 13, 8).toIso8601String(),
        }),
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
      holder.setAuthenticatedUser('user-a');

      expect(holder.enqueue(action), isTrue);
      expect(holder.enqueue(action), isFalse);
      expect(
        await holder.runNextForUser('user-a', (_) async {
          runs++;
        }),
        isTrue,
      );
      expect(
        await holder.runNextForUser('user-a', (_) async => runs++),
        isFalse,
      );
      expect(holder.enqueue(action), isFalse);
      expect(runs, 1);
    },
  );

  test(
    'logout discards the old account action across account switches',
    () async {
      final action = parseDoseNotificationAction(
        doseTakenActionId,
        payload,
        notificationId: 314,
        today: today,
      )!;
      final holder = PendingDoseActionHolder()..setAuthenticatedUser('user-a');

      expect(holder.enqueue(action), isTrue);
      holder.setAuthenticatedUser(null);
      expect(holder.enqueue(action), isFalse);
      holder.setAuthenticatedUser('user-b');
      var executed = false;
      expect(
        await holder.runNextForUser('user-b', (_) async => executed = true),
        isFalse,
      );
      holder.setAuthenticatedUser('user-a');
      expect(
        await holder.runNextForUser('user-a', (_) async => executed = true),
        isFalse,
      );
      expect(executed, isFalse);
    },
  );

  test(
    'logout clears only the signed-out account action identifiers',
    () async {
      final actionA = parseDoseNotificationAction(
        doseTakenActionId,
        payload,
        notificationId: 314,
        today: today,
      )!;
      final payloadB = jsonEncode({
        'type': 'dose',
        'userId': 'user-b',
        'medicineId': 'med_one',
        'slotIndex': 2,
        'scheduledTime': DateTime(2026, 12, 13, 22).toIso8601String(),
      });
      final actionB = parseDoseNotificationAction(
        doseTakenActionId,
        payloadB,
        notificationId: 314,
        today: today,
      )!;
      final holder = PendingDoseActionHolder()..setAuthenticatedUser('user-a');

      expect(holder.enqueue(actionA), isTrue);
      await holder.runNextForUser('user-a', (_) async {});
      holder.setAuthenticatedUser(null);
      holder.setAuthenticatedUser('user-b');

      expect(holder.enqueue(actionB), isTrue);
      holder.setAuthenticatedUser(null);
      holder.setAuthenticatedUser('user-a');
      expect(holder.enqueue(actionA), isTrue);
    },
  );

  test(
    'cold-start action waits for and runs only under its matching account',
    () async {
      final action = parseDoseNotificationAction(
        doseSkipActionId,
        payload,
        notificationId: 314,
        today: today,
      )!;
      final holder = PendingDoseActionHolder();
      var executed = false;

      expect(holder.enqueue(action), isTrue);
      expect(
        await holder.runNextForUser('user-a', (_) async => executed = true),
        isFalse,
      );
      holder.setAuthenticatedUser('user-a');
      expect(
        await holder.runNextForUser('user-a', (_) async => executed = true),
        isTrue,
      );
      expect(executed, isTrue);
    },
  );

  test('account deletion clears only that user pending actions', () async {
    final userBPayload = jsonEncode({
      'type': 'dose',
      'userId': 'user-b',
      'medicineId': 'med_one',
      'slotIndex': 2,
      'scheduledTime': DateTime(2026, 12, 13, 22).toIso8601String(),
    });
    final userAAction = parseDoseNotificationAction(
      doseTakenActionId,
      payload,
      notificationId: 314,
      today: today,
    )!;
    final userBAction = parseDoseNotificationAction(
      doseSkipActionId,
      userBPayload,
      notificationId: 315,
      today: today,
    )!;
    final holder = PendingDoseActionHolder();
    holder
      ..enqueue(userAAction)
      ..enqueue(userBAction)
      ..discardPendingForUser('user-a')
      ..setAuthenticatedUser('user-b');

    DoseNotificationActionRequest? executed;
    expect(
      await holder.runNextForUser('user-b', (action) async {
        executed = action;
      }),
      isTrue,
    );
    expect(executed?.userId, 'user-b');
  });

  test(
    'signed-out cold start quarantines actions until matching login',
    () async {
      final action = parseDoseNotificationAction(
        doseSkipActionId,
        payload,
        notificationId: 314,
        today: today,
      )!;
      final holder = PendingDoseActionHolder();

      expect(holder.enqueue(action), isTrue);
      holder.setAuthenticatedUser(null);
      expect(await holder.runNextForUser(null, (_) async {}), isFalse);
      holder.setAuthenticatedUser('user-b');
      expect(await holder.runNextForUser('user-b', (_) async {}), isFalse);
      holder.setAuthenticatedUser('user-a');
      expect(await holder.runNextForUser('user-a', (_) async {}), isTrue);
    },
  );

  test('stale or mismatched dose details do not match an action', () {
    final action = parseDoseNotificationAction(
      doseTakenActionId,
      payload,
      notificationId: 314,
      today: today,
    )!;
    final validDose = DoseLog(
      id: action.doseLogId,
      medicineId: action.medicineId,
      scheduledTime: DateTime(2026, 12, 13, 22),
      status: DoseStatus.upcoming,
    );

    expect(matchesDoseNotificationActionDose(action, validDose), isTrue);
    expect(
      matchesDoseNotificationActionDose(
        action,
        validDose.copyWith(scheduledTime: DateTime(2026, 12, 13, 21)),
      ),
      isFalse,
    );
    expect(
      matchesDoseNotificationActionDose(
        action,
        DoseLog(
          id: action.doseLogId,
          medicineId: 'other-medicine',
          scheduledTime: validDose.scheduledTime,
          status: DoseStatus.upcoming,
        ),
      ),
      isFalse,
    );
  });
}
