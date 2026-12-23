import os
import uuid

import pytest
import requests


PROJECT_ID = "demo-medicinemate-integration"


def _auth_host() -> str | None:
    host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
    if not host:
        return None
    return host if "://" in host else f"http://{host}"


def _sign_up(email: str) -> tuple[str, str]:
    host = _auth_host()
    assert host is not None
    response = requests.post(
        f"{host}/identitytoolkit.googleapis.com/v1/accounts:signUp",
        params={"key": "fake-api-key"},
        json={
            "email": email,
            "password": "LocalEmulatorTest!9081",
            "returnSecureToken": True,
        },
        timeout=10,
    )
    response.raise_for_status()
    body = response.json()
    return body["idToken"], body["localId"]


@pytest.mark.skipif(
    not os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
    or not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires Auth and Firestore Emulators.",
)
def test_direct_firestore_caregiver_collection_and_cross_uid_access_are_denied():
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    firestore_host = (
        firestore_host if "://" in firestore_host else f"http://{firestore_host}"
    )
    owner_token, owner_uid = _sign_up(
        f"owner-{uuid.uuid4().hex}@example.test"
    )
    caregiver_token, caregiver_uid = _sign_up(
        f"caregiver-{uuid.uuid4().hex}@example.test"
    )
    base = (
        f"{firestore_host}/v1/projects/{PROJECT_ID}/"
        "databases/(default)/documents"
    )

    owner_headers = {"Authorization": f"Bearer {owner_token}"}
    caregiver_headers = {"Authorization": f"Bearer {caregiver_token}"}

    relationship = requests.patch(
        f"{base}/caregiverRelationships/guessed-{uuid.uuid4().hex}",
        headers=owner_headers,
        json={
            "fields": {
                "patient_uid": {"stringValue": owner_uid},
                "caregiver_uid": {"stringValue": caregiver_uid},
            }
        },
        timeout=10,
    )
    assert relationship.status_code == 403

    invitation = requests.get(
        f"{base}/caregiverInvitations/guessed-invitation",
        headers=caregiver_headers,
        timeout=10,
    )
    assert invitation.status_code == 403

    cross_user = requests.get(
        f"{base}/users/{owner_uid}/medicines/guessed-medicine",
        headers=caregiver_headers,
        timeout=10,
    )
    assert cross_user.status_code in {403, 404}


@pytest.mark.skipif(
    not os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
    or not os.environ.get("FIREBASE_STORAGE_EMULATOR_HOST"),
    reason="Requires Auth and Storage Emulators.",
)
def test_direct_storage_cross_uid_read_and_write_are_denied():
    storage_host = os.environ["FIREBASE_STORAGE_EMULATOR_HOST"]
    storage_host = (
        storage_host if "://" in storage_host else f"http://{storage_host}"
    )
    owner_token, owner_uid = _sign_up(
        f"owner-storage-{uuid.uuid4().hex}@example.test"
    )
    caregiver_token, _ = _sign_up(
        f"caregiver-storage-{uuid.uuid4().hex}@example.test"
    )
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    firestore_host = (
        firestore_host if "://" in firestore_host else f"http://{firestore_host}"
    )
    profile = requests.patch(
        (
            f"{firestore_host}/v1/projects/{PROJECT_ID}/"
            f"databases/(default)/documents/users/{owner_uid}"
        ),
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "fields": {
                "name": {"stringValue": "Synthetic Owner"},
                "email": {"stringValue": "owner-storage@example.test"},
                "phone": {"stringValue": "15555550100"},
            }
        },
        timeout=10,
    )
    assert profile.status_code in {200, 201}
    bucket = f"{PROJECT_ID}.appspot.com"
    object_name = f"users/{owner_uid}/prescriptions/private.pdf"
    url = f"{storage_host}/v0/b/{bucket}/o"

    owner_upload = requests.post(
        url,
        params={"name": object_name},
        headers={
            "Authorization": f"Bearer {owner_token}",
            "Content-Type": "application/pdf",
        },
        data=b"%PDF-1.4 private",
        timeout=10,
    )
    assert owner_upload.status_code in {200, 201}

    caregiver_upload = requests.post(
        url,
        params={"name": object_name},
        headers={
            "Authorization": f"Bearer {caregiver_token}",
            "Content-Type": "application/pdf",
        },
        data=b"%PDF-1.4 unauthorized",
        timeout=10,
    )
    assert caregiver_upload.status_code in {403, 401}

    caregiver_read = requests.get(
        url,
        params={"name": object_name},
        headers={"Authorization": f"Bearer {caregiver_token}"},
        timeout=10,
    )
    assert caregiver_read.status_code in {403, 401, 404}
