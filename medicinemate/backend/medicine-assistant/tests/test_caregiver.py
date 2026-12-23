import hashlib
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

from app.caregiver_models import (
    InvitationStatus,
    PermissionSet,
    RelationshipStatus,
)
from app.caregiver_service import CaregiverService
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.main import create_app
from app.quotas import InMemoryRequestQuotaStore
from app.retrieval import MedicineRetriever


class MemoryCaregiverRepository:
    def __init__(self):
        self.invitations = []
        self.relationships = []
        self.audit = []
        self.records = {}
        self.names = {}
        self.devices = {}
        self.push_events = set()

    def register_push_device(self, user_uid, token, platform, now):
        if not 20 <= len(token) <= 4096 or "/" in token:
            return False
        self.devices[(user_uid, token)] = {
            "installationId": token,
            "platform": platform,
            "updatedAt": now,
        }
        return True

    def unregister_push_device(self, user_uid, token):
        return self.devices.pop((user_uid, token), None) is not None

    def list_push_tokens(self, user_uid):
        return tuple(
            token
            for (uid, token) in self.devices
            if uid == user_uid
            and self.devices[(uid, token)].get("pushEnabled", True) is True
        )

    def claim_push_event(self, event_fingerprint, event):
        if event_fingerprint in self.push_events:
            return False
        self.push_events.add(event_fingerprint)
        return True

    def record_push_delivery(self, event_fingerprint, delivery):
        return None

    def cleanup_push_devices(self, user_uid):
        keys = [key for key in self.devices if key[0] == user_uid]
        for key in keys:
            del self.devices[key]
        return len(keys)

    def create_invitation(self, invitation):
        self.invitations.append(dict(invitation))

    def find_invitation(self, token_hash):
        return next(
            (item for item in self.invitations if item.get("token_hash") == token_hash),
            None,
        )

    def mark_invitation_expired(self, invitation_id, now):
        invitation = next(item for item in self.invitations if item["id"] == invitation_id)
        invitation.update({"status": InvitationStatus.EXPIRED.value, "token_hash": None})

    def accept_invitation(self, token_hash, caregiver_uid, now):
        invitation = self.find_invitation(token_hash)
        if (
            invitation is None
            or invitation["status"] != InvitationStatus.PENDING.value
            or invitation["patient_uid"] == caregiver_uid
            or now >= invitation["expires_at"]
        ):
            return None
        invitation.update({
            "status": InvitationStatus.ACCEPTED.value,
            "caregiver_uid": caregiver_uid,
            "token_hash": None,
            "consumed_at": now,
        })
        relationship = {
            "id": invitation["relationship_id"],
            "patient_uid": invitation["patient_uid"],
            "caregiver_uid": caregiver_uid,
            "relation": invitation["relation"],
            "status": RelationshipStatus.ACTIVE.value,
            "permissions": dict(invitation["permissions"]),
            "created_at": invitation["created_at"],
            "accepted_at": now,
            "revoked_at": None,
            "expires_at": None,
            "last_updated_at": now,
            "consent": {
                "patient_uid": invitation["patient_uid"],
                "caregiver_uid": caregiver_uid,
                "permissions": dict(invitation["permissions"]),
                "consent_at": invitation["created_at"],
                "consent_version": "caregiver-consent-v1",
                "revoked_at": None,
            },
        }
        self.relationships.append(relationship)
        return relationship

    def decline_invitation(self, token_hash, caregiver_uid, now):
        invitation = self.find_invitation(token_hash)
        if invitation is None or invitation["status"] != InvitationStatus.PENDING.value:
            return None
        invitation.update({
            "status": InvitationStatus.DECLINED.value,
            "caregiver_uid": caregiver_uid,
            "token_hash": None,
            "consumed_at": now,
        })
        return invitation

    def list_patient_relationships(self, patient_uid):
        return [item for item in self.relationships if item["patient_uid"] == patient_uid]

    def list_patient_invitations(self, patient_uid):
        return [item for item in self.invitations if item["patient_uid"] == patient_uid]

    def list_caregiver_relationships(self, caregiver_uid):
        return [item for item in self.relationships if item["caregiver_uid"] == caregiver_uid]

    def get_relationship(self, relationship_id):
        return next((item for item in self.relationships if item["id"] == relationship_id), None)

    def get_invitation_by_relationship_id(self, relationship_id):
        return next(
            (
                item for item in self.invitations
                if item["relationship_id"] == relationship_id
            ),
            None,
        )

    def update_permissions(self, relationship_id, patient_uid, permissions, now):
        relationship = self.get_relationship(relationship_id)
        if relationship is None or relationship["patient_uid"] != patient_uid:
            return None
        relationship.update({
            "permissions": permissions.model_dump(),
            "last_updated_at": now,
        })
        return relationship

    def revoke_relationship(self, relationship_id, patient_uid, now):
        relationship = self.get_relationship(relationship_id)
        if relationship is None or relationship["patient_uid"] != patient_uid:
            return False
        relationship.update({
            "status": RelationshipStatus.REVOKED.value,
            "permissions": PermissionSet().model_dump(),
            "revoked_at": now,
            "last_updated_at": now,
        })
        return True

    def remove_relationship(self, relationship_id, caregiver_uid, now):
        relationship = self.get_relationship(relationship_id)
        if relationship is None or relationship["caregiver_uid"] != caregiver_uid:
            return False
        relationship.update({
            "status": RelationshipStatus.REVOKED.value,
            "permissions": PermissionSet().model_dump(),
            "revoked_at": now,
            "last_updated_at": now,
        })
        return True

    def revoke_invitation(self, invitation_id, patient_uid, now):
        invitation = next((item for item in self.invitations if item["id"] == invitation_id), None)
        if invitation is None or invitation["patient_uid"] != patient_uid:
            return False
        invitation.update({"status": InvitationStatus.REVOKED.value, "token_hash": None})
        return True

    def list_audit(self, relationship_id):
        return [item for item in self.audit if item["relationship_id"] == relationship_id]

    def patient_display_name(self, patient_uid):
        return self.names.get(patient_uid)

    def is_account_deleting(self, user_uid):
        return False

    def list_user_records(self, patient_uid, collection_name, limit):
        return self.records.get((patient_uid, collection_name), [])[:limit]

    def get_user_record(self, patient_uid, collection_name, record_id):
        return next(
            (
                item for item in self.records.get((patient_uid, collection_name), [])
                if item.get("id") == record_id
            ),
            None,
        )

    def download_private_document(self, patient_uid, storage_path):
        return None

    def cleanup_user(self, user_uid, *, clear_health_data):
        relationship_count = 0
        for relationship in self.relationships:
            is_patient = relationship["patient_uid"] == user_uid
            is_caregiver = relationship["caregiver_uid"] == user_uid
            if not clear_health_data and not (is_patient or is_caregiver):
                continue
            if clear_health_data and not is_patient:
                continue
            if relationship["status"] == RelationshipStatus.REVOKED.value:
                continue
            relationship.update({
                "status": RelationshipStatus.REVOKED.value,
                "permissions": PermissionSet().model_dump(),
                "revoked_at": datetime.now(timezone.utc),
                "last_updated_at": datetime.now(timezone.utc),
            })
            relationship_count += 1
        invitation_count = 0
        for invitation in self.invitations:
            if invitation["patient_uid"] != user_uid:
                continue
            if invitation["status"] != InvitationStatus.PENDING.value:
                continue
            invitation.update({
                "status": InvitationStatus.REVOKED.value,
                "token_hash": None,
            })
            invitation_count += 1
        return relationship_count, invitation_count


class StubVerifier:
    def verify_id_token(self, token):
        if token == "valid-id-token":
            return {"uid": "patient-from-token"}
        if token == "valid-caregiver-token":
            return {"uid": "caregiver-from-token"}
        raise ValueError("invalid")

    def verify_app_check_token(self, token):
        if token != "valid-app-check":
            raise ValueError("invalid")
        return {"app_id": "test"}


class RecordingPushSender:
    def __init__(self):
        self.calls = []

    def send(self, tokens, *, title, body, data):
        self.calls.append({
            "tokens": tokens,
            "title": title,
            "body": body,
            "data": data,
        })
        from app.caregiver_push import PushDeliveryResult
        return PushDeliveryResult(success_count=len(tokens))


class InvalidTokenPushSender:
    def __init__(self, invalid_token):
        self.invalid_token = invalid_token

    def send(self, tokens, *, title, body, data):
        from app.caregiver_push import PushDeliveryResult
        return PushDeliveryResult(
            success_count=0,
            invalid_tokens=tuple(
                token for token in tokens if token == self.invalid_token
            ),
        )


def _permissions(**granted):
    return PermissionSet(**granted)


def test_invitation_returns_secret_once_and_stores_only_hash():
    repository = MemoryCaregiverRepository()
    service = CaregiverService(repository)
    created = service.create_invitation(
        "patient-1",
        "Daughter",
        _permissions(medicine_list=True),
        expiry_hours=24,
    )
    saved = repository.invitations[0]

    assert len(created.token) >= 40
    assert saved["token_hash"] == hashlib.sha256(created.token.encode()).hexdigest()
    assert saved["token_hash"] != created.token
    assert created.invitation.patient_uid == "patient-1"
    assert created.invitation.expires_at - created.invitation.created_at == timedelta(hours=24)
    assert "token_hash" not in created.invitation.model_dump()


def test_duplicate_pending_invitation_is_rejected():
    repository = MemoryCaregiverRepository()
    service = CaregiverService(repository)
    service.create_invitation(
        "patient-1",
        "Daughter",
        _permissions(medicine_list=True),
        expiry_hours=24,
    )

    with pytest.raises(HTTPException) as error:
        service.create_invitation(
            "patient-1",
            "Daughter",
            _permissions(dose_history=True),
            expiry_hours=72,
        )

    assert error.value.status_code == 409


def test_caregiver_can_remove_its_own_relationship():
    repository = MemoryCaregiverRepository()
    service = CaregiverService(repository)
    created = service.create_invitation(
        "patient-1",
        "Daughter",
        _permissions(medicine_list=True),
        expiry_hours=24,
    )
    relationship = service.accept_invitation(created.token, "caregiver-1")

    service.remove_relationship("caregiver-1", relationship.id)

    stored = repository.get_relationship(relationship.id)
    assert stored["status"] == RelationshipStatus.REVOKED.value
    assert stored["permissions"] == PermissionSet().model_dump()


def test_patient_can_read_audit_history_for_unaccepted_invitation_only():
    repository = MemoryCaregiverRepository()
    service = CaregiverService(repository)
    invitation = service.create_invitation(
        "patient-1",
        "Caregiver",
        _permissions(medicine_list=True),
    ).invitation
    occurred_at = datetime.now(timezone.utc)
    repository.audit.append({
        "id": "event-1",
        "actor_uid": "patient-1",
        "relationship_id": invitation.id,
        "event_type": "invitation_created",
        "occurred_at": occurred_at,
    })

    history = service.audit_history("patient-1", invitation.id)

    assert [event.event_type for event in history] == ["invitation_created"]
    with pytest.raises(HTTPException) as unauthorized:
        service.audit_history("unrelated-user", invitation.id)
    assert unauthorized.value.status_code == 404


def test_invitation_validation_blocks_self_use_and_expired_tokens():
    repository = MemoryCaregiverRepository()
    repository.names["patient-1"] = "Patient"
    service = CaregiverService(repository)
    created = service.create_invitation(
        "patient-1", "Caregiver", _permissions(appointments=True)
    )

    with pytest.raises(HTTPException) as self_invite:
        service.validate_invitation(created.token, "patient-1")
    assert self_invite.value.status_code == 404

    preview = service.validate_invitation(created.token, "caregiver-1")
    assert preview.patient_display_name == "Patient"
    assert preview.invitation.permissions.appointments is True

    repository.invitations[0]["expires_at"] = datetime.now(timezone.utc) - timedelta(seconds=1)
    with pytest.raises(HTTPException) as expired:
        service.validate_invitation(created.token, "caregiver-1")
    assert expired.value.status_code == 404
    assert repository.invitations[0]["status"] == InvitationStatus.EXPIRED.value


@pytest.mark.parametrize(
    ("permission_field", "resource_call"),
    [
        ("medicine_list", "medicines"),
        ("medication_schedule", "schedule"),
        ("dose_history", "dose_history"),
        ("appointments", "appointments"),
        ("health_reports", "reports"),
        ("prescription_information", "prescriptions"),
        ("wellness_summary", "wellness"),
    ],
)
def test_complete_permission_resource_matrix(permission_field, resource_call):
    resource_methods = {
        "medicines": lambda service: service.medicines("caregiver-1", "patient-1"),
        "schedule": lambda service: service.medication_schedule(
            "caregiver-1", "patient-1"
        ),
        "dose_history": lambda service: service.dose_history(
            "caregiver-1", "patient-1"
        ),
        "appointments": lambda service: service.appointments(
            "caregiver-1", "patient-1"
        ),
        "reports": lambda service: service.reports("caregiver-1", "patient-1"),
        "prescriptions": lambda service: service.prescriptions(
            "caregiver-1", "patient-1"
        ),
        "wellness": lambda service: service.wellness_summary(
            "caregiver-1", "patient-1"
        ),
    }
    all_permission_fields = (
        "medicine_list",
        "medication_schedule",
        "dose_history",
        "appointments",
        "health_reports",
        "prescription_information",
        "wellness_summary",
    )
    for granted_field in all_permission_fields:
        repository = MemoryCaregiverRepository()
        repository.relationships.append({
            "id": "relationship-1",
            "patient_uid": "patient-1",
            "caregiver_uid": "caregiver-1",
            "status": RelationshipStatus.ACTIVE.value,
            "expires_at": None,
            "permissions": _permissions(**{granted_field: True}).model_dump(),
        })
        service = CaregiverService(repository)
        if granted_field == permission_field:
            resource_methods[resource_call](service)
        else:
            with pytest.raises(HTTPException) as unauthorized:
                resource_methods[resource_call](service)
            assert unauthorized.value.status_code == 404


def test_resource_reads_require_exact_active_permission_and_filter_fields():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(medicine_list=True).model_dump(),
    })
    repository.records[("patient-1", "medicines")] = [{
        "id": "medicine-1",
        "name": "Example",
        "dosage": "10 mg",
        "category": "tablet",
        "active": True,
        "privateNotes": "must not be exposed",
    }]
    service = CaregiverService(repository)

    assert service.medicines("caregiver-1", "patient-1") == [{
        "id": "medicine-1",
        "name": "Example",
        "dosage": "10 mg",
        "category": "tablet",
        "active": True,
    }]
    with pytest.raises(HTTPException) as no_schedule_permission:
        service.medication_schedule("caregiver-1", "patient-1")
    assert no_schedule_permission.value.status_code == 404

    repository.relationships[0]["status"] = RelationshipStatus.REVOKED.value
    with pytest.raises(HTTPException):
        service.medicines("caregiver-1", "patient-1")


def test_wellness_summary_requires_consent_and_excludes_sensitive_fields():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(wellness_summary=True).model_dump(),
    })
    repository.records[("patient-1", "wellnessDays")] = [
        {
            "id": "2026-12-20",
            "dateKey": "2026-12-20",
            "steps": 1200,
            "waterMl": 800,
            "weightKg": 68.5,
            "privateNotes": "must not be exposed",
        },
        {
            "id": "2026-12-19",
            "dateKey": "2026-12-19",
            "steps": True,
            "waterMl": 1000,
            "weightKg": 67.5,
        },
    ]
    service = CaregiverService(repository)

    assert service.wellness_summary("caregiver-1", "patient-1") == {
        "records": [
            {"date_key": "2026-12-20", "steps": 1200, "water_ml": 800},
            {"date_key": "2026-12-19", "steps": None, "water_ml": 1000},
        ],
    }

    repository.relationships[0]["permissions"] = _permissions().model_dump()
    with pytest.raises(HTTPException) as no_wellness_consent:
        service.wellness_summary("caregiver-1", "patient-1")
    assert no_wellness_consent.value.status_code == 404


def test_push_devices_validate_uid_scope_and_support_multiple_devices():
    repository = MemoryCaregiverRepository()
    sender = RecordingPushSender()
    service = CaregiverService(repository, push_sender=sender)

    token_a = "A" * 64
    token_b = "B" * 64
    assert service.register_push_device("caregiver-1", token_a, "android") is True
    assert service.register_push_device("caregiver-1", token_b, "ios") is True
    assert repository.list_push_tokens("caregiver-1") == (token_a, token_b)
    assert service.unregister_push_device("caregiver-1", token_a) is True
    assert repository.list_push_tokens("caregiver-1") == (token_b,)
    assert service.register_push_device("caregiver-1", "short", "android") is False


def test_push_event_requires_permission_and_deduplicates_by_event_id():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(
            medicine_list=True,
            medication_schedule=True,
        ).model_dump(),
    })
    repository.devices[("caregiver-1", "C" * 64)] = {
        "installationId": "C" * 64,
        "platform": "android",
    }
    sender = RecordingPushSender()
    service = CaregiverService(repository, push_sender=sender)

    blocked = service.report_caregiver_push_event(
        "patient-1",
        "relationship-1",
        "event-000000000001",
        "appointment_changed",
    )
    assert blocked["delivered"] == 0
    assert sender.calls == []

    result = service.report_caregiver_push_event(
        "patient-1",
        "relationship-1",
        "event-000000000002",
        "medicine_schedule_changed",
    )
    assert result["delivered"] == 1
    assert result["deduplicated"] is False
    assert sender.calls[0]["title"] == "Medicine schedule updated"
    assert "Example" not in sender.calls[0]["body"]
    assert sender.calls[0]["data"] == {
        "type": "caregiver",
        "uid": "caregiver-1",
        "eventType": "medicine_schedule_changed",
        "eventId": "event-000000000002",
        "relationshipId": "relationship-1",
        "recordId": "relationship-1",
        "route": "/family-caregiver",
    }

    duplicate = service.report_caregiver_push_event(
        "patient-1",
        "relationship-1",
        "event-000000000002",
        "medicine_schedule_changed",
    )
    assert duplicate["deduplicated"] is True
    assert len(sender.calls) == 1


def test_private_document_download_is_denied_after_permission_revocation():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(health_reports=True).model_dump(),
    })
    repository.records[("patient-1", "healthReports")] = [{
        "id": "report-1",
        "storagePath": "users/patient-1/healthReports/report-1.pdf",
    }]
    repository.download_private_document = lambda patient_uid, storage_path: (
        b"%PDF-1.4 report",
        "application/pdf",
        "report-1.pdf",
    )
    service = CaregiverService(repository)

    assert service.private_document(
        "caregiver-1", "patient-1", "reports", "report-1"
    )[0] == b"%PDF-1.4 report"
    repository.relationships[0]["permissions"] = _permissions().model_dump()

    with pytest.raises(HTTPException) as revoked:
        service.private_document(
            "caregiver-1", "patient-1", "reports", "report-1"
        )
    assert revoked.value.status_code == 404


def test_partial_account_cleanup_stays_fail_closed_and_retryable():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "owner-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "permissions": _permissions(medicine_list=True).model_dump(),
    })
    repository.devices[("owner-1", "O" * 64)] = {"pushEnabled": True}
    service = CaregiverService(repository)

    original_cleanup = repository.cleanup_push_devices

    def fail_once(user_uid):
        raise RuntimeError("push cleanup unavailable")

    repository.cleanup_push_devices = fail_once
    with pytest.raises(RuntimeError):
        service.cleanup_account("owner-1")

    assert repository.relationships[0]["status"] == RelationshipStatus.REVOKED.value
    assert repository.relationships[0]["permissions"] == PermissionSet().model_dump()

    repository.cleanup_push_devices = original_cleanup
    assert service.cleanup_account("owner-1") == (0, 0)
    assert repository.list_push_tokens("owner-1") == ()


def test_owner_and_caregiver_account_cleanup_are_idempotent():
    repository = MemoryCaregiverRepository()
    repository.relationships.extend([
        {
            "id": "owner-relation",
            "patient_uid": "owner-1",
            "caregiver_uid": "caregiver-1",
            "status": RelationshipStatus.ACTIVE.value,
            "permissions": _permissions(medicine_list=True).model_dump(),
        },
        {
            "id": "caregiver-other-relation",
            "patient_uid": "owner-2",
            "caregiver_uid": "caregiver-1",
            "status": RelationshipStatus.ACTIVE.value,
            "permissions": _permissions(dose_history=True).model_dump(),
        },
    ])
    repository.invitations.extend([
        {
            "id": "owner-invitation",
            "relationship_id": "owner-invitation",
            "patient_uid": "owner-1",
            "status": InvitationStatus.PENDING.value,
        },
        {
            "id": "accepted-history",
            "relationship_id": "accepted-history",
            "patient_uid": "owner-2",
            "status": InvitationStatus.ACCEPTED.value,
        },
    ])
    repository.devices[("owner-1", "O" * 64)] = {"pushEnabled": True}
    repository.devices[("caregiver-1", "C" * 64)] = {"pushEnabled": True}
    service = CaregiverService(repository)

    first_owner = service.cleanup_account("owner-1")
    assert first_owner == (1, 1)
    assert repository.relationships[0]["status"] == RelationshipStatus.REVOKED.value
    assert repository.invitations[0]["status"] == InvitationStatus.REVOKED.value
    assert repository.list_push_tokens("owner-1") == ()
    assert service.cleanup_account("owner-1") == (0, 0)

    first_caregiver = service.cleanup_account("caregiver-1")
    assert first_caregiver == (1, 0)
    assert all(
        relationship["status"] == RelationshipStatus.REVOKED.value
        for relationship in repository.relationships
    )
    assert repository.list_push_tokens("caregiver-1") == ()
    assert service.cleanup_account("caregiver-1") == (0, 0)


def test_invalid_push_token_is_removed_and_cleanup_removes_all_devices():
    repository = MemoryCaregiverRepository()
    invalid_token = "I" * 64
    valid_token = "V" * 64
    repository.devices[("caregiver-1", invalid_token)] = {"installationId": invalid_token}
    repository.devices[("caregiver-1", valid_token)] = {"installationId": valid_token}
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(medicine_list=True).model_dump(),
    })
    service = CaregiverService(
        repository,
        push_sender=InvalidTokenPushSender(invalid_token),
    )
    result = service.report_caregiver_push_event(
        "patient-1",
        "relationship-1",
        "event-000000000005",
        "permission_changed",
    )
    assert result["failed"] is False
    assert repository.list_push_tokens("caregiver-1") == (valid_token,)
    assert service.cleanup_push_devices("caregiver-1") == 1
    assert repository.list_push_tokens("caregiver-1") == ()


def test_revoked_relationship_blocks_push_event_and_delivery():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.REVOKED.value,
        "expires_at": None,
        "permissions": _permissions(medicine_list=True).model_dump(),
    })
    sender = RecordingPushSender()
    service = CaregiverService(repository, push_sender=sender)

    with pytest.raises(HTTPException) as denied:
        service.report_caregiver_push_event(
            "patient-1",
            "relationship-1",
            "event-000000000003",
            "medicine_schedule_changed",
        )
    assert denied.value.status_code == 404
    assert sender.calls == []

    repository.relationships[0]["permissions"] = _permissions(
        wellness_summary=True
    ).model_dump()
    repository.relationships[0]["status"] = RelationshipStatus.REVOKED.value
    with pytest.raises(HTTPException) as revoked:
        service.wellness_summary("caregiver-1", "patient-1")
    assert revoked.value.status_code == 404


def test_acceptance_consumes_invitation_and_rejects_replay():
    repository = MemoryCaregiverRepository()
    service = CaregiverService(repository)
    created = service.create_invitation(
        "patient-1", "Caregiver", _permissions(dose_history=True)
    )

    relationship = service.accept_invitation(created.token, "caregiver-1")
    assert relationship.status == RelationshipStatus.ACTIVE
    assert repository.invitations[0]["token_hash"] is None

    with pytest.raises(HTTPException) as replay:
        service.accept_invitation(created.token, "caregiver-1")
    assert replay.value.status_code == 404


def test_api_uses_verified_uid_and_requires_app_check():
    repository = MemoryCaregiverRepository()
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
    )
    app = create_app(
        settings=settings,
        verifier=StubVerifier(),
        quota_store=InMemoryRequestQuotaStore(),
        retriever=MedicineRetriever.from_file(
            Path(__file__).parents[1] / "knowledge" / "catalog.json"
        ),
        caregiver_repository=repository,
    )
    headers = {
        "Authorization": "Bearer valid-id-token",
        "X-Firebase-AppCheck": "valid-app-check",
    }

    with TestClient(app) as client:
        response = client.post(
            "/v1/caregiver/invitations",
            headers=headers,
            json={
                "patient_uid": "attacker-controlled",
                "relation": "Caregiver",
                "permissions": {"medicine_list": True},
            },
        )
        assert response.status_code == 422

        response = client.post(
            "/v1/caregiver/invitations",
            headers=headers,
            json={
                "relation": "Caregiver",
                "permissions": {"medicine_list": True},
                "expiry_hours": 72,
            },
        )
        assert response.status_code == 200
        assert response.json()["invitation"]["patient_uid"] == "patient-from-token"
        assert response.json()["invitation"]["expires_at"]
        assert response.json()["token"]

        no_app_check = client.get(
            "/v1/caregiver/patient/relationships",
            headers={"Authorization": "Bearer valid-id-token"},
        )
        assert no_app_check.status_code == 401


def test_push_device_and_event_api_require_auth_and_permission():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-from-token",
        "caregiver_uid": "caregiver-1",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(appointments=True).model_dump(),
    })
    repository.devices[("caregiver-1", "D" * 64)] = {
        "installationId": "D" * 64,
        "platform": "android",
    }
    sender = RecordingPushSender()
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
    )
    app = create_app(
        settings=settings,
        verifier=StubVerifier(),
        quota_store=InMemoryRequestQuotaStore(),
        retriever=MedicineRetriever.from_file(
            Path(__file__).parents[1] / "knowledge" / "catalog.json"
        ),
        caregiver_repository=repository,
        caregiver_push_sender=sender,
    )
    headers = {
        "Authorization": "Bearer valid-id-token",
        "X-Firebase-AppCheck": "valid-app-check",
    }
    with TestClient(app) as client:
        register = client.post(
            "/v1/caregiver/push/devices",
            headers=headers,
            json={"token": "E" * 64, "platform": "android"},
        )
        assert register.status_code == 200
        assert register.json() == {"registered": True}

        event = client.post(
            "/v1/caregiver/push/events",
            headers=headers,
            json={
                "relationship_id": "relationship-1",
                "event_id": "event-000000000004",
                "event_type": "appointment_changed",
            },
        )
        assert event.status_code == 200
        assert event.json()["delivered"] == 1
        assert sender.calls[0]["title"] == "Appointment updated"

        missing_app_check = client.post(
            "/v1/caregiver/push/devices",
            headers={"Authorization": "Bearer valid-id-token"},
            json={"token": "F" * 64, "platform": "android"},
        )
        assert missing_app_check.status_code == 401


def test_wellness_endpoint_requires_app_check_and_granted_relationship():
    repository = MemoryCaregiverRepository()
    repository.relationships.append({
        "id": "relationship-1",
        "patient_uid": "patient-1",
        "caregiver_uid": "caregiver-from-token",
        "status": RelationshipStatus.ACTIVE.value,
        "expires_at": None,
        "permissions": _permissions(wellness_summary=True).model_dump(),
    })
    repository.records[("patient-1", "wellnessDays")] = [{
        "dateKey": "2026-12-20",
        "steps": 1200,
        "waterMl": 800,
        "weightKg": 68.5,
    }]
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
    )
    app = create_app(
        settings=settings,
        verifier=StubVerifier(),
        quota_store=InMemoryRequestQuotaStore(),
        retriever=MedicineRetriever.from_file(
            Path(__file__).parents[1] / "knowledge" / "catalog.json"
        ),
        caregiver_repository=repository,
    )

    with TestClient(app) as client:
        missing_app_check = client.get(
            "/v1/caregiver/patients/patient-1/wellness-summary",
            headers={"Authorization": "Bearer valid-caregiver-token"},
        )
        assert missing_app_check.status_code == 401

        headers = {
            "Authorization": "Bearer valid-caregiver-token",
            "X-Firebase-AppCheck": "valid-app-check",
        }
        response = client.get(
            "/v1/caregiver/patients/patient-1/wellness-summary",
            headers=headers,
        )
        assert response.status_code == 200
        assert response.json() == {
            "records": [
                {"date_key": "2026-12-20", "steps": 1200, "water_ml": 800},
            ],
        }

        unauthorized = client.get(
            "/v1/caregiver/patients/another-patient/wellness-summary",
            headers=headers,
        )
        assert unauthorized.status_code == 404
