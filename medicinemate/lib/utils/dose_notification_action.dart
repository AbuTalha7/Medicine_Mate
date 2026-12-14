import 'dart:collection';
import 'dart:convert';

import '../models/dose_log.dart';
import 'dose_schedule.dart';

enum DoseNotificationAction { taken, snooze, skip }

const doseTakenActionId = 'dose_action_taken';
const doseSnoozeActionId = 'dose_action_snooze';
const doseSkipActionId = 'dose_action_skip';

class DoseNotificationActionRequest {
  final String userId;
  final String medicineId;
  final int slot;
  final DoseNotificationAction action;
  final DateTime scheduledTime;
  final String doseLogId;
  final int? notificationId;
  final String deliveryKey;

  const DoseNotificationActionRequest({
    required this.userId,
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
        decoded['userId'] is! String ||
        decoded['medicineId'] is! String ||
        decoded['slotIndex'] is! int ||
        decoded['scheduledTime'] is! String ||
        (decoded['doseLogId'] != null && decoded['doseLogId'] is! String)) {
      return null;
    }

    final userId = (decoded['userId'] as String).trim();
    final medicineId = (decoded['medicineId'] as String).trim();
    final slot = decoded['slotIndex'] as int;
    final scheduledTime = DateTime.tryParse(decoded['scheduledTime'] as String);
    if (userId.isEmpty ||
        medicineId.isEmpty ||
        slot < 0 ||
        slot > 2 ||
        scheduledTime == null) {
      return null;
    }

    final localToday = (today ?? DateTime.now()).toLocal();
    final dateKey =
        '${localToday.year.toString().padLeft(4, '0')}-'
        '${localToday.month.toString().padLeft(2, '0')}-'
        '${localToday.day.toString().padLeft(2, '0')}';
    final suppliedDoseLogId = decoded['doseLogId'] as String?;
    final doseLogId = suppliedDoseLogId == null
        ? doseLogIdForSlot(medicineId, localToday, slot)
        : _validateDoseLogId(suppliedDoseLogId, medicineId, slot);
    if (doseLogId == null) return null;
    return DoseNotificationActionRequest(
      userId: userId,
      medicineId: medicineId,
      slot: slot,
      action: action,
      scheduledTime: scheduledTime.toLocal(),
      doseLogId: doseLogId,
      notificationId: notificationId,
      deliveryKey: '$userId:${notificationId ?? doseLogId}:$dateKey:$actionId',
    );
  } on FormatException {
    return null;
  }
}

String? _validateDoseLogId(String id, String medicineId, int slot) {
  final prefix = '${medicineId}_';
  if (!id.startsWith(prefix)) return null;
  final suffix = id.substring(prefix.length);
  final separator = suffix.lastIndexOf('_');
  if (separator <= 0) return null;
  final dateText = suffix.substring(0, separator);
  final idSlot = int.tryParse(suffix.substring(separator + 1));
  final date = DateTime.tryParse(dateText);
  if (idSlot != slot || date == null) return null;
  return doseLogIdForSlot(medicineId, date, slot) == id ? id : null;
}

bool matchesDoseNotificationActionDose(
  DoseNotificationActionRequest action,
  DoseLog dose,
) {
  final scheduled = action.scheduledTime.toLocal();
  final actual = dose.scheduledTime.toLocal();
  return dose.id == action.doseLogId &&
      dose.medicineId == action.medicineId &&
      actual.hour == scheduled.hour &&
      actual.minute == scheduled.minute;
}

class PendingDoseActionHolder {
  static const _maxRememberedActions = 256;

  final Queue<DoseNotificationActionRequest> _pending = Queue();
  final Queue<String> _handledOrder = Queue();
  final Set<String> _handledKeys = {};
  String? _authenticatedUserId;
  bool _authStateResolved = false;

  bool get hasPending => _pending.isNotEmpty;

  bool hasPendingForUser(String? userId) =>
      userId != null && _pending.any((action) => action.userId == userId);

  void setAuthenticatedUser(String? userId) {
    final normalizedId = userId?.trim();
    final nextUserId = normalizedId == null || normalizedId.isEmpty
        ? null
        : normalizedId;
    final previousUserId = _authenticatedUserId;
    if (_authStateResolved &&
        previousUserId != null &&
        previousUserId != nextUserId) {
      discardPendingForUser(previousUserId);
    }
    _authenticatedUserId = nextUserId;
    _authStateResolved = true;
  }

  void discardPendingForUser(String userId) {
    if (userId.isEmpty) return;
    final retained = _pending
        .where((action) => action.userId != userId)
        .toList(growable: false);
    _pending
      ..clear()
      ..addAll(retained);
    final handledPrefix = '$userId:';
    _handledOrder.removeWhere((key) => key.startsWith(handledPrefix));
    _handledKeys.removeWhere((key) => key.startsWith(handledPrefix));
  }

  bool enqueue(DoseNotificationActionRequest action) {
    if (action.userId.isEmpty ||
        (_authStateResolved && _authenticatedUserId != action.userId)) {
      return false;
    }
    if (_handledKeys.contains(action.deliveryKey) ||
        _pending.any((pending) => pending.deliveryKey == action.deliveryKey)) {
      return false;
    }
    _pending.addLast(action);
    return true;
  }

  Future<bool> runNextForUser(
    String? userId,
    Future<void> Function(DoseNotificationActionRequest) runAction,
  ) async {
    if (userId == null ||
        !_authStateResolved ||
        _authenticatedUserId != userId) {
      return false;
    }

    DoseNotificationActionRequest? action;
    for (final pending in _pending) {
      if (pending.userId == userId) {
        action = pending;
        break;
      }
    }
    if (action == null) return false;
    _pending.remove(action);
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
