import os
import uuid

import pytest
from firebase_admin import firestore, storage

from app.caregiver_models import PermissionSet
from app.caregiver_service import CaregiverService, FirestoreCaregiverRepository
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.security import firebase_admin_app


def _storage_emulator_host() -> str | None:
    return (
        os.environ.get("STORAGE_EMULATOR_HOST")
        or os.environ.get("FIREBASE_STORAGE_EMULATOR_HOST")
    )


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST") or not _storage_emulator_host(),
    reason="Requires local Firestore and Storage Emulators.",
)
def test_private_prescription_document_is_streamed_only_after_permission(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    storage_host = _storage_emulator_host()
    assert storage_host is not None
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    monkeypatch.setenv(
        "STORAGE_EMULATOR_HOST",
        storage_host if "://" in storage_host else f"http://{storage_host}",
    )

    bucket_name = f"{LOCAL_EMULATOR_PROJECT_ID}.appspot.com"
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        storage_emulator_host=storage_host,
        storage_bucket=bucket_name,
    )
    firebase_app = firebase_admin_app(settings)
    db = firestore.client(app=firebase_app)
    bucket = storage.bucket(name=bucket_name, app=firebase_app)
    patient_uid = f"caregiver-storage-test-{uuid.uuid4().hex}"
    caregiver_uid = f"caregiver-storage-test-{uuid.uuid4().hex}"
    storage_path = f"users/{patient_uid}/prescriptions/prescription.pdf"
    db.collection("users").document(patient_uid).collection(
        "prescriptions"
    ).document("prescription-1").set({
        "title": "Prescription",
        "storagePath": storage_path,
    })
    bucket.blob(storage_path).upload_from_string(
        b"%PDF-1.4 test document",
        content_type="application/pdf",
    )

    service = CaregiverService(FirestoreCaregiverRepository(settings))
    invitation = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(prescription_information=True),
    )
    service.accept_invitation(invitation.token, caregiver_uid)
    records = service.prescriptions(caregiver_uid, patient_uid)
    assert records[0]["document_available"] is True
    content, content_type, filename = service.private_document(
        caregiver_uid,
        patient_uid,
        "prescriptions",
        "prescription-1",
    )
    assert content == b"%PDF-1.4 test document"
    assert content_type == "application/pdf"
    assert filename == "prescription.pdf"

    assert service._repository.download_private_document(
        caregiver_uid, f"users/{patient_uid}/prescriptions/prescription.pdf"
    ) is None

    report_path = f"users/{patient_uid}/healthReports/report-1.pdf"
    db.collection("users").document(patient_uid).collection(
        "healthReports"
    ).document("report-1").set({
        "title": "Health report",
        "periodStart": "2026-12-01T00:00:00Z",
        "periodEnd": "2026-12-20T00:00:00Z",
        "generatedAt": "2026-12-20T00:00:00Z",
        "storagePath": report_path,
    })
    bucket.blob(report_path).upload_from_string(
        b"%PDF-1.4 caregiver report",
        content_type="application/pdf",
    )
    report_invitation = service.create_invitation(
        patient_uid,
        "Family",
        PermissionSet(health_reports=True),
    )
    report_caregiver = f"caregiver-storage-test-{uuid.uuid4().hex}"
    service.accept_invitation(report_invitation.token, report_caregiver)
    reports = service.reports(report_caregiver, patient_uid)
    assert reports[0]["document_available"] is True
    content, content_type, filename = service.private_document(
        report_caregiver,
        patient_uid,
        "reports",
        "report-1",
    )
    assert content == b"%PDF-1.4 caregiver report"
    assert content_type == "application/pdf"
    assert filename == "report-1.pdf"
