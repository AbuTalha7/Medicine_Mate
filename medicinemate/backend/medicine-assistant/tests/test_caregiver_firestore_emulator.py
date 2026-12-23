import hashlib
import os
import uuid
from datetime import datetime, timedelta, timezone

import pytest
from fastapi import HTTPException
from firebase_admin import firestore

from app.caregiver_models import PermissionSet
from app.caregiver_service import CaregiverService, FirestoreCaregiverRepository
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.security import firebase_admin_app


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_invitation_permissions_revocation_and_cleanup(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    repository = FirestoreCaregiverRepository(settings)
    service = CaregiverService(repository)
    db = firestore.client(app=firebase_admin_app(settings))
    patient_uid = f"caregiver-test-{uuid.uuid4().hex}"
    caregiver_uid = f"caregiver-test-{uuid.uuid4().hex}"
    db.collection("users").document(patient_uid).set({"name": "Emulator Patient"})
    db.collection("users").document(patient_uid).collection("medicines").document(
        "medicine-1"
    ).set({
        "name": "Example",
        "dosage": "5 mg",
        "category": "tablet",
        "active": True,
        "privateNotes": "must not be returned",
    })

    created = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(medicine_list=True),
    )
    token_hash = hashlib.sha256(created.token.encode("ascii")).hexdigest()
    stored_invitation = repository.find_invitation(token_hash)
    assert stored_invitation is not None
    assert "token_hash" in stored_invitation
    assert created.token != stored_invitation["token_hash"]
    assert service.validate_invitation(created.token, caregiver_uid).patient_display_name == (
        "Emulator Patient"
    )

    relationship = service.accept_invitation(created.token, caregiver_uid)
    assert relationship.status.value == "active"
    with pytest.raises(HTTPException) as replay:
        service.accept_invitation(created.token, caregiver_uid)
    assert replay.value.status_code == 404

    medicines = service.medicines(caregiver_uid, patient_uid)
    assert medicines == [{
        "id": "medicine-1",
        "name": "Example",
        "dosage": "5 mg",
        "category": "tablet",
        "active": True,
    }]
    with pytest.raises(HTTPException):
        service.medication_schedule(caregiver_uid, patient_uid)

    service.update_permissions(
        patient_uid,
        relationship.id,
        PermissionSet(medication_schedule=True),
    )
    permission_events = service.audit_history(patient_uid, relationship.id)
    assert {
        event.event_type: event.permissions_changed
        for event in permission_events
        if event.event_type in {"permissions_granted", "permissions_revoked"}
    } == {
        "permissions_granted": {"medication_schedule": True},
        "permissions_revoked": {"medicine_list": False},
    }
    with pytest.raises(HTTPException):
        service.medicines(caregiver_uid, patient_uid)
    assert service.medication_schedule(caregiver_uid, patient_uid)[0]["name"] == "Example"

    service.revoke_relationship(patient_uid, relationship.id)
    with pytest.raises(HTTPException):
        service.medication_schedule(caregiver_uid, patient_uid)
    assert service.audit_history(patient_uid, relationship.id)

    second_caregiver = f"caregiver-test-{uuid.uuid4().hex}"
    second_invitation = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(appointments=True),
    )
    assert service.accept_invitation(
        second_invitation.token, second_caregiver
    ).status.value == "active"
    relationships_revoked, invitations_revoked = service.cleanup_account(
        second_caregiver
    )
    assert relationships_revoked == 1
    assert invitations_revoked == 0
    with pytest.raises(HTTPException):
        service.appointments(second_caregiver, patient_uid)

    third_caregiver = f"caregiver-test-{uuid.uuid4().hex}"
    third_invitation = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(medicine_list=True),
    )
    assert service.accept_invitation(
        third_invitation.token, third_caregiver
    ).status.value == "active"
    pending_invitation = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(dose_history=True),
    )
    relationships_revoked, invitations_revoked = service.clear_patient_health_data(
        patient_uid
    )
    assert relationships_revoked == 1
    assert invitations_revoked == 1
    with pytest.raises(HTTPException):
        service.medicines(third_caregiver, patient_uid)
    assert repository.find_invitation(
        hashlib.sha256(pending_invitation.token.encode("ascii")).hexdigest()
    ) is None


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_two_account_lifecycle_permissions_expiry_removal_and_cleanup(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    repository = FirestoreCaregiverRepository(settings)
    service = CaregiverService(repository)
    db = firestore.client(app=firebase_admin_app(settings))
    owner_uid = f"owner-{uuid.uuid4().hex}"
    caregiver_uid = f"caregiver-{uuid.uuid4().hex}"

    db.collection("users").document(owner_uid).set({"name": "Emulator Owner"})
    db.collection("users").document(owner_uid).collection("medicines").document(
        "medicine-1"
    ).set({"name": "Example", "dosage": "5 mg", "active": True})
    db.collection("users").document(owner_uid).collection("appointments").document(
        "appointment-1"
    ).set({"doctorName": "Example Doctor", "dateTime": "2026-12-22"})

    invitation = service.create_invitation(
        owner_uid,
        "Family",
        PermissionSet(medicine_list=True),
        expiry_hours=24,
    )
    assert service.validate_invitation(
        invitation.token, caregiver_uid
    ).patient_display_name == "Emulator Owner"
    relationship = service.accept_invitation(invitation.token, caregiver_uid)
    assert service.medicines(caregiver_uid, owner_uid)[0]["name"] == "Example"
    with pytest.raises(HTTPException):
        service.appointments(caregiver_uid, owner_uid)

    service.update_permissions(
        owner_uid,
        relationship.id,
        PermissionSet(appointments=True),
    )
    with pytest.raises(HTTPException):
        service.medicines(caregiver_uid, owner_uid)
    assert service.appointments(caregiver_uid, owner_uid)[0]["doctor_name"] == "Example Doctor"

    service.revoke_relationship(owner_uid, relationship.id)
    with pytest.raises(HTTPException):
        service.appointments(caregiver_uid, owner_uid)

    expired = service.create_invitation(
        owner_uid,
        "Family",
        PermissionSet(medicine_list=True),
        expiry_hours=24,
    )
    db_invitation = repository.find_invitation(
        hashlib.sha256(expired.token.encode("ascii")).hexdigest()
    )
    assert db_invitation is not None
    repository.mark_invitation_expired(
        str(db_invitation["id"]),
        datetime.now(timezone.utc),
    )
    recreated = service.create_invitation(
        owner_uid,
        "Family",
        PermissionSet(medicine_list=True),
        expiry_hours=72,
    )
    assert recreated.invitation.expires_at - recreated.invitation.created_at == timedelta(
        hours=72
    )
    recreated_relationship = service.accept_invitation(
        recreated.token, caregiver_uid
    )

    service.remove_relationship(caregiver_uid, recreated_relationship.id)
    with pytest.raises(HTTPException):
        service.medicines(caregiver_uid, owner_uid)

    owner_cleanup_relationships, owner_cleanup_invitations = service.cleanup_account(
        owner_uid
    )
    assert owner_cleanup_relationships >= 0
    assert owner_cleanup_invitations >= 0
    caregiver_cleanup_relationships, caregiver_cleanup_invitations = service.cleanup_account(
        caregiver_uid
    )
    assert caregiver_cleanup_relationships >= 0
    assert caregiver_cleanup_invitations >= 0


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_push_device_registration_refresh_and_cleanup(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    repository = FirestoreCaregiverRepository(settings)
    service = CaregiverService(repository)
    caregiver_uid = f"push-test-{uuid.uuid4().hex}"
    token_a = "A" * 64
    token_b = "B" * 64

    assert service.register_push_device(caregiver_uid, token_a, "android") is True
    assert service.register_push_device(caregiver_uid, token_a, "android") is True
    assert service.register_push_device(caregiver_uid, token_b, "ios") is True
    assert set(repository.list_push_tokens(caregiver_uid)) == {token_a, token_b}
    assert service.unregister_push_device(caregiver_uid, token_a) is True
    assert repository.list_push_tokens(caregiver_uid) == (token_b,)
    assert service.cleanup_push_devices(caregiver_uid) == 1
    assert repository.list_push_tokens(caregiver_uid) == ()
