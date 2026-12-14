import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/caregiver_relationship.dart';
import 'package:medicinemate/providers/caregiver_relationship_provider.dart';
import 'package:medicinemate/services/caregiver_relationship_service.dart';

void main() {
  test('invite requires explicit least-privilege permission', () async {
    final provider = CaregiverRelationshipProvider(
      service: _FakeCaregiverService(),
    );

    final result = await provider.invite(
      ownerUid: 'owner',
      inviteeIdentifier: 'caregiver@example.test',
      relation: 'Family',
      permissions: const CaregiverPermissions(),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );

    expect(result, isNull);
    expect(provider.error, 'Allow at least one health-data permission.');
  });

  test('expired invitation is rejected', () async {
    final provider = CaregiverRelationshipProvider(
      service: _FakeCaregiverService(),
    );

    final result = await provider.invite(
      ownerUid: 'owner',
      inviteeIdentifier: 'caregiver@example.test',
      relation: 'Family',
      permissions: const CaregiverPermissions(missedDoseAlerts: true),
      expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
    );

    expect(result, isNull);
    expect(provider.error, 'Invitation expiry must be in the future.');
  });

  test('accept and revoke update the relationship lifecycle', () async {
    final service = _FakeCaregiverService();
    final provider = CaregiverRelationshipProvider(service: service);
    final relationship = await provider.invite(
      ownerUid: 'owner',
      inviteeIdentifier: 'caregiver@example.test',
      relation: 'Family',
      permissions: const CaregiverPermissions(missedDoseAlerts: true),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );

    expect(relationship, isNotNull);
    expect(
      await provider.accept(
        relationshipId: relationship!.id,
        caregiverUid: 'caregiver',
      ),
      isTrue,
    );
    expect(
      provider.relationships.single.status,
      CaregiverRelationshipStatus.accepted,
    );

    expect(
      await provider.revoke(relationshipId: relationship.id, ownerUid: 'owner'),
      isTrue,
    );
    expect(
      provider.relationships.single.status,
      CaregiverRelationshipStatus.revoked,
    );
  });

  test('duplicate and UID mismatch failures are surfaced', () async {
    final service = _FakeCaregiverService(duplicate: true);
    final provider = CaregiverRelationshipProvider(service: service);

    await provider.invite(
      ownerUid: 'owner',
      inviteeIdentifier: 'duplicate@example.test',
      relation: 'Family',
      permissions: const CaregiverPermissions(missedDoseAlerts: true),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    expect(provider.error, 'Duplicate invitation.');

    service.mismatch = true;
    await provider.accept(
      relationshipId: 'relationship',
      caregiverUid: 'wrong-user',
    );
    expect(provider.error, 'UID mismatch.');
  });

  test('unavailable backend never grants client-only access', () async {
    final provider = CaregiverRelationshipProvider(
      service: const UnavailableCaregiverRelationshipService(),
    );

    await provider.load('owner');

    expect(provider.relationships, isEmpty);
    expect(provider.error, contains('trusted backend'));
  });
}

class _FakeCaregiverService implements CaregiverRelationshipService {
  bool duplicate;
  bool mismatch = false;
  final List<CaregiverRelationship> _relationships = [];

  _FakeCaregiverService({this.duplicate = false});

  @override
  Future<List<CaregiverRelationship>> listForUid(String uid) async =>
      _relationships;

  @override
  Future<CaregiverRelationship> invite({
    required String ownerUid,
    required String inviteeIdentifier,
    required String relation,
    required CaregiverPermissions permissions,
    required DateTime expiresAt,
  }) async {
    if (duplicate) {
      throw const CaregiverRelationshipException('Duplicate invitation.');
    }
    final relationship = CaregiverRelationship(
      id: 'relationship',
      ownerUid: ownerUid,
      caregiverUid: 'caregiver',
      relation: relation,
      status: CaregiverRelationshipStatus.pending,
      permissions: permissions,
      invitedAt: DateTime.now(),
      expiresAt: expiresAt,
    );
    _relationships.add(relationship);
    return relationship;
  }

  @override
  Future<CaregiverRelationship> accept({
    required String relationshipId,
    required String caregiverUid,
  }) async {
    if (mismatch) {
      throw const CaregiverRelationshipException('UID mismatch.');
    }
    final relationship = _relationships.single;
    final accepted = relationship.copyWith(
      status: CaregiverRelationshipStatus.accepted,
      consentAt: DateTime.now(),
    );
    _relationships[0] = accepted;
    return accepted;
  }

  @override
  Future<void> revoke({
    required String relationshipId,
    required String ownerUid,
  }) async {}
}
