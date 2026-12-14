import '../models/caregiver_relationship.dart';

class CaregiverRelationshipException implements Exception {
  final String message;

  const CaregiverRelationshipException(this.message);

  @override
  String toString() => message;
}

abstract class CaregiverRelationshipService {
  Future<List<CaregiverRelationship>> listForUid(String uid);

  Future<CaregiverRelationship> invite({
    required String ownerUid,
    required String inviteeIdentifier,
    required String relation,
    required CaregiverPermissions permissions,
    required DateTime expiresAt,
  });

  Future<CaregiverRelationship> accept({
    required String relationshipId,
    required String caregiverUid,
  });

  Future<void> revoke({
    required String relationshipId,
    required String ownerUid,
  });
}

class UnavailableCaregiverRelationshipService
    implements CaregiverRelationshipService {
  const UnavailableCaregiverRelationshipService();

  Never _blocked() {
    throw const CaregiverRelationshipException(
      'Secure caregiver sharing requires a trusted backend and Firebase rules.',
    );
  }

  @override
  Future<List<CaregiverRelationship>> listForUid(String uid) async =>
      _blocked();

  @override
  Future<CaregiverRelationship> invite({
    required String ownerUid,
    required String inviteeIdentifier,
    required String relation,
    required CaregiverPermissions permissions,
    required DateTime expiresAt,
  }) async => _blocked();

  @override
  Future<CaregiverRelationship> accept({
    required String relationshipId,
    required String caregiverUid,
  }) async => _blocked();

  @override
  Future<void> revoke({
    required String relationshipId,
    required String ownerUid,
  }) async => _blocked();
}
