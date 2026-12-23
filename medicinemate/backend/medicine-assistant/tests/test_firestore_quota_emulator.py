import os
import uuid
from datetime import datetime, timezone

import pytest

from app.config import DAILY_USER_LIMIT, LOCAL_EMULATOR_PROJECT_ID, Settings
from app.quotas import FirestoreRequestQuotaStore, QuotaExceeded


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_transaction_enforces_daily_quota(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreRequestQuotaStore(settings)
    test_id = uuid.uuid4().hex
    test_uid = f"emulator-test-{test_id}"
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    test_date = datetime(test_year, test_month, 1, tzinfo=timezone.utc)

    for _ in range(DAILY_USER_LIMIT):
        store.reserve(test_uid, test_date)
    with pytest.raises(QuotaExceeded):
        store.reserve(test_uid, test_date)
