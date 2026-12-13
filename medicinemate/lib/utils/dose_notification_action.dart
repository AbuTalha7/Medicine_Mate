import 'dart:collection';
import 'dart:convert';

import 'dose_schedule.dart';

enum DoseNotificationAction { taken, snooze, skip }

const doseTakenActionId = 'dose_action_taken';
const doseSnoozeActionId = 'dose_action_snooze';
const doseSkipActionId = 'dose_action_skip';

class DoseNotificationActionRequest {
  final String medicineId;
  final int slot;
  final DoseNotificationAction action;
  final DateTime scheduledTime;
  final String doseLogId;
  final int? notificationId;
  final String deliveryKey;

  const DoseNotificationActionRequest({
    required this.medicineId,
    required this.slot,
    required this.action,
    required this.scheduledTime,
    required this.doseLogId,
    required this.notificationId,
    required this.deliveryKey,
  });
}

DoseNotificationActionRequest? parseDoseNotificationAction(
  String? actionId,
  String? payload, {
  int? notificationId,
  DateTime? today,
}) {
  final action = switch (actionId) {
    doseTakenActionId => DoseNotificationAction.taken,
    doseSnoozeActionId => DoseNotificationAction.snooze,
    doseSkipActionId => DoseNotificationAction.skip,
    _ => null,
  };
  if (action == null || payload == null || payload.isEmpty) return null;

  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map ||
        decoded['type'] != 'dose' ||
        decoded['medicineId'] is! String ||
        decoded['slotIndex'] is! int ||
        decoded['scheduledTime'] is! String) {
      return null;
    }

    final medicineId = (decoded['medicineId'] as String).trim();
    final slot = decoded['slotIndex'] as int;
    final scheduledTime = DateTime.tryParse(decoded['scheduledTime'] as String);
    if (medicineId.isEmpty || slot < 0 || slot > 2 || scheduledTime == null) {
      return null;
    }

    final localToday = (today ?? DateTime.now()).toLocal();
    final dateKey =
        '${localToday.year.toString().padLeft(4, '0')}-'
        '${localToday.month.toString().padLeft(2, '0')}-'
        '${localToday.day.toString().padLeft(2, '0')}';
    final doseLogId = doseLogIdForSlot(medicineId, localToday, slot);
    return DoseNotificationActionRequest(
      medicineId: medicineId,
      slot: slot,
      action: action,
      scheduledTime: scheduledTime.toLocal(),
      doseLogId: doseLogId,
      notificationId: notificationId,
      deliveryKey: '${notificationId ?? doseLogId}:$dateKey:$actionId',
    );
  } on FormatException {
    return null;
  }
}

class PendingDoseActionHolder {
  static const _maxRememberedActions = 256;

  final Queue<DoseNotificationActionRequest> _pending = Queue();
  final Queue<String> _handledOrder = Queue();
  final Set<String> _handledKeys = {};

  bool get hasPending => _pending.isNotEmpty;

  bool enqueue(DoseNotificationActionRequest action) {
    if (_handledKeys.contains(action.deliveryKey) ||
        _pending.any((pending) => pending.deliveryKey == action.deliveryKey)) {
      return false;
    }
    _pending.addLast(action);
    return true;
  }

  Future<bool> runNext(
    Future<void> Function(DoseNotificationActionRequest) runAction,
  ) async {
    if (_pending.isEmpty) return false;

    final action = _pending.removeFirst();
    _rememberHandled(action.deliveryKey);
    await runAction(action);
    return true;
  }

  void _rememberHandled(String key) {
    _handledKeys.add(key);
    _handledOrder.addLast(key);
    if (_handledOrder.length > _maxRememberedActions) {
      _handledKeys.remove(_handledOrder.removeFirst());
    }
  }
}
