import 'package:flutter/foundation.dart';

import '../models/caregiver_relationship.dart';
import '../services/caregiver_relationship_service.dart';

class CaregiverRelationshipProvider extends ChangeNotifier {
  final CaregiverRelationshipService service;
  List<CaregiverRelationship> relationships = [];
  bool isLoading = false;
  String? error;

  CaregiverRelationshipProvider({required this.service});

  Future<void> load(String uid) async {
    if (uid.isEmpty) return;
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      relationships = await service.listForUid(uid);
    } on CaregiverRelationshipException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Could not load caregiver relationships.';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<CaregiverRelationship?> invite({
    required String ownerUid,
    required String inviteeIdentifier,
    required String relation,
    required CaregiverPermissions permissions,
    required DateTime expiresAt,
  }) async {
    if (ownerUid.isEmpty || inviteeIdentifier.trim().isEmpty) {
      error = 'Enter a valid caregiver identifier.';
      notifyListeners();
      return null;
    }
    if (!permissions.hasAny) {
      error = 'Allow at least one health-data permission.';
      notifyListeners();
      return null;
    }
    if (!expiresAt.isAfter(DateTime.now())) {
      error = 'Invitation expiry must be in the future.';
      notifyListeners();
      return null;
    }
    try {
      final relationship = await service.invite(
        ownerUid: ownerUid,
        inviteeIdentifier: inviteeIdentifier.trim(),
        relation: relation,
        permissions: permissions,
        expiresAt: expiresAt,
      );
      relationships = [...relationships, relationship];
      error = null;
      notifyListeners();
      return relationship;
    } on CaregiverRelationshipException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Could not create the caregiver invitation.';
    }
    notifyListeners();
    return null;
  }

  Future<bool> accept({
    required String relationshipId,
    required String caregiverUid,
  }) async {
    try {
      final accepted = await service.accept(
        relationshipId: relationshipId,
        caregiverUid: caregiverUid,
      );
      relationships = relationships
          .map((item) => item.id == accepted.id ? accepted : item)
          .toList();
      error = null;
      notifyListeners();
      return true;
    } on CaregiverRelationshipException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Could not accept the caregiver invitation.';
    }
    notifyListeners();
    return false;
  }

  Future<bool> revoke({
    required String relationshipId,
    required String ownerUid,
  }) async {
    try {
      await service.revoke(relationshipId: relationshipId, ownerUid: ownerUid);
      relationships = relationships
          .map(
            (item) => item.id == relationshipId
                ? item.copyWith(
                    status: CaregiverRelationshipStatus.revoked,
                    revokedAt: DateTime.now(),
                  )
                : item,
          )
          .toList();
      error = null;
      notifyListeners();
      return true;
    } on CaregiverRelationshipException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Could not revoke caregiver access.';
    }
    notifyListeners();
    return false;
  }
}
