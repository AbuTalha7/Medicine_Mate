enum FcmNotificationRouteType { medicine, dose, appointment }

class FcmNotificationRoute {
  final FcmNotificationRouteType type;
  final String uid;
  final String recordId;
  final String? medicineId;

  const FcmNotificationRoute({
    required this.type,
    required this.uid,
    required this.recordId,
    required this.medicineId,
  });

  String get dedupeKey => '$uid:${type.name}:$recordId:${medicineId ?? ''}';
}

FcmNotificationRoute? parseFcmNotificationRoute(
  Map<String, dynamic> data, {
  required String? currentUid,
}) {
  final uid = data['uid'];
  final type = data['type'];
  final recordId = data['recordId'];
  if (currentUid == null ||
      uid is! String ||
      uid.isEmpty ||
      uid != currentUid ||
      type is! String ||
      recordId is! String ||
      recordId.isEmpty) {
    return null;
  }
  final routeType = switch (type) {
    'medicine' => FcmNotificationRouteType.medicine,
    'dose' => FcmNotificationRouteType.dose,
    'appointment' => FcmNotificationRouteType.appointment,
    _ => null,
  };
  if (routeType == null) return null;
  final medicineId = data['medicineId'];
  if (routeType == FcmNotificationRouteType.dose &&
      (medicineId is! String || medicineId.isEmpty)) {
    return null;
  }
  return FcmNotificationRoute(
    type: routeType,
    uid: uid,
    recordId: recordId,
    medicineId: medicineId is String && medicineId.isNotEmpty
        ? medicineId
        : null,
  );
}

class FcmNotificationRouteDeduplicator {
  final Set<String> _handled = {};

  bool shouldHandle(FcmNotificationRoute route) {
    if (_handled.contains(route.dedupeKey)) return false;
    _handled.add(route.dedupeKey);
    return true;
  }

  void clear() => _handled.clear();
}
