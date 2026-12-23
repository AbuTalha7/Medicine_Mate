import os
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import pytest

from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.quotas import FirestoreImageRequestQuotaStore, QuotaExceeded


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_image_quota_is_transactional_under_concurrent_reservations(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:19099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreImageRequestQuotaStore(settings)
    test_uid = f"image-quota-{uuid4().hex}"

    def reserve(_):
        try:
            store.reserve(test_uid)
            return "reserved"
        except QuotaExceeded:
            return "limited"

    with ThreadPoolExecutor(max_workers=4) as executor:
        outcomes = list(executor.map(reserve, range(4)))

    assert outcomes.count("reserved") == 2
    assert outcomes.count("limited") == 2
