import os
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone

import pytest
from google.api_core.exceptions import Aborted

from app.ai_idempotency import FirestoreAIIdempotencyStore
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_idempotency_claim_is_atomic_and_user_scoped(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreAIIdempotencyStore(settings)
    user_uid = "idempotency-user-" + os.urandom(8).hex()
    key = "concurrent-key-" + os.urandom(8).hex()
    fingerprint = "a" * 64

    def claim(_):
        try:
            return store.claim(user_uid, key, fingerprint).action
        except ValueError as error:
            if isinstance(error.__cause__, Aborted):
                return "retry_exhausted"
            raise

    with ThreadPoolExecutor(max_workers=2) as executor:
        outcomes = list(executor.map(claim, range(2)))

    assert outcomes.count("claimed") <= 1
    replay = store.claim(user_uid, key, fingerprint).action
    if "claimed" in outcomes or "in_progress" in outcomes:
        assert replay == "in_progress"
    else:
        assert replay == "claimed"
    assert store.claim("another-user", key, fingerprint).action == "claimed"


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_idempotency_replays_completion_rejects_conflict_and_expires(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreAIIdempotencyStore(settings)
    user_uid = "idempotency-user-" + os.urandom(8).hex()
    key = "completed-key-" + os.urandom(8).hex()
    fingerprint = "b" * 64
    now = datetime.now(timezone.utc)

    assert store.claim(user_uid, key, fingerprint, now).action == "claimed"
    response = {"status": "generated", "answer": "Public label statement."}
    store.complete(user_uid, key, fingerprint, 200, response)

    replay = store.check(user_uid, key, fingerprint)
    assert replay.action == "replay"
    assert replay.status_code == 200
    assert replay.response == response
    assert store.check(user_uid, key, "c" * 64).action == "conflict"
    assert store.check(
        user_uid,
        key,
        fingerprint,
        now + timedelta(hours=25),
    ).action == "new"
    assert not store._document(user_uid).get().exists


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_idempotency_abort_allows_claim_again(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreAIIdempotencyStore(settings)
    user_uid = "idempotency-user-" + os.urandom(8).hex()
    key = "aborted-key-" + os.urandom(8).hex()
    fingerprint = "d" * 64

    assert store.claim(user_uid, key, fingerprint).action == "claimed"
    store.abort(user_uid, key, fingerprint)
    assert store.claim(user_uid, key, fingerprint).action == "claimed"


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_pending_settlement_survives_expiry_until_completed(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
    )
    store = FirestoreAIIdempotencyStore(settings)
    user_uid = "pending-user-" + os.urandom(8).hex()
    key = "pending-key-" + os.urandom(8).hex()
    fingerprint = "e" * 64
    now = datetime.now(timezone.utc)
    settlement = {
        "spend_reservation": {
            "reservation_id": "reservation-1",
            "month": "2026-12",
            "reserved_microusd": 500,
        },
        "usage_reservation": None,
        "actual_cost_usd": "0.001",
        "actual_input_tokens": None,
        "actual_output_tokens": None,
    }

    assert store.claim(user_uid, key, fingerprint, now).action == "claimed"
    store.defer_settlement(user_uid, key, fingerprint, settlement)
    assert (
        store.check(
            user_uid,
            key,
            fingerprint,
            now + timedelta(days=365),
        ).action
        == "settlement_pending"
    )

    store.complete(
        user_uid,
        key,
        fingerprint,
        503,
        {"error": "ai_budget_unavailable"},
    )
    entry = store._document(user_uid).get().to_dict()["entries"][0]
    assert "settlement" not in entry
    assert entry["expires_at"] < now + timedelta(days=365)
