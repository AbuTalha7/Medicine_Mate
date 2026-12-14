enum CaregiverRelationshipStatus { pending, accepted, revoked, expired }

class CaregiverPermissions {
  final bool medicationSchedule;
  final bool missedDoseAlerts;
  final bool lowStockAlerts;
  final bool appointments;

  const CaregiverPermissions({
    this.medicationSchedule = false,
    this.missedDoseAlerts = false,
    this.lowStockAlerts = false,
    this.appointments = false,
  });

  bool get hasAny =>
      medicationSchedule || missedDoseAlerts || lowStockAlerts || appointments;

  Map<String, dynamic> toMap() => {
    'medicationSchedule': medicationSchedule,
    'missedDoseAlerts': missedDoseAlerts,
    'lowStockAlerts': lowStockAlerts,
    'appointments': appointments,
  };
}

class CaregiverRelationship {
  final String id;
  final String ownerUid;
  final String caregiverUid;
  final String relation;
  final CaregiverRelationshipStatus status;
  final CaregiverPermissions permissions;
  final DateTime invitedAt;
  final DateTime expiresAt;
  final DateTime? consentAt;
  final DateTime? revokedAt;

  const CaregiverRelationship({
    required this.id,
    required this.ownerUid,
    required this.caregiverUid,
    required this.relation,
    required this.status,
    required this.permissions,
    required this.invitedAt,
    required this.expiresAt,
    this.consentAt,
    this.revokedAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  CaregiverRelationship copyWith({
    CaregiverRelationshipStatus? status,
    DateTime? consentAt,
    DateTime? revokedAt,
  }) => CaregiverRelationship(
    id: id,
    ownerUid: ownerUid,
    caregiverUid: caregiverUid,
    relation: relation,
    status: status ?? this.status,
    permissions: permissions,
    invitedAt: invitedAt,
    expiresAt: expiresAt,
    consentAt: consentAt ?? this.consentAt,
    revokedAt: revokedAt ?? this.revokedAt,
  );
}
