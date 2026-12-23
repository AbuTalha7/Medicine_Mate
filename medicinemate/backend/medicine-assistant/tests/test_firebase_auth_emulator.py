import os
import uuid
from urllib.parse import urlparse

import httpx
import pytest

from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.security import FirebaseAdminTokenVerifier


def _local_auth_emulator_configured() -> bool:
    host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "")
    parsed = urlparse(f"http://{host}")
    return parsed.hostname in {"127.0.0.1", "localhost"} and parsed.port is not None


@pytest.mark.skipif(
    not _local_auth_emulator_configured(),
    reason="Requires the local Firebase Auth Emulator.",
)
def test_admin_verifier_accepts_auth_emulator_id_token(monkeypatch):
    auth_host = os.environ["FIREBASE_AUTH_EMULATOR_HOST"]
    firestore_host = os.environ.get("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)

    identity_response = httpx.post(
        "http://"
        + auth_host
        + "/identitytoolkit.googleapis.com/v1/accounts:signUp"
        "?key=fake-api-key",
        json={
            "email": f"{uuid.uuid4().hex}@example.test",
            "password": "local-emulator-test-password",
            "returnSecureToken": True,
        },
        timeout=5,
    )
    assert identity_response.status_code == 200
    identity = identity_response.json()

    firebase_project_id = os.environ.get(
        "FIREBASE_PROJECT_ID",
        LOCAL_EMULATOR_PROJECT_ID,
    )
    settings = Settings(
        firebase_project_id=firebase_project_id,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    try:
        claims = FirebaseAdminTokenVerifier(settings).verify_id_token(
            identity["idToken"]
        )
    except Exception as exc:
        raise AssertionError(
            f"Firebase Auth emulator token verification failed: {type(exc).__name__}"
        ) from None
    assert claims["uid"] == identity["localId"]
