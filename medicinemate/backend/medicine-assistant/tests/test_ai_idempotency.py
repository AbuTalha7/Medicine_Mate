from datetime import datetime, timedelta, timezone

import pytest

from app.ai_idempotency import (
    InMemoryAIIdempotencyStore,
    IdempotencyKeyInvalid,
    request_fingerprint,
    validate_idempotency_key,
)


def test_idempotency_claim_is_user_scoped_and_fingerprint_bound():
    store = InMemoryAIIdempotencyStore()
    fingerprint = request_fingerprint(
        {"medicine_name": "Aspirin", "query": "What warnings are listed?"},
        idempotency_key="request-key-0001",
    )

    assert store.claim("user-a", "request-key-0001", fingerprint).action == (
        "claimed"
    )
    assert store.claim("user-a", "request-key-0001", fingerprint).action == (
        "in_progress"
    )
    assert store.check(
        "user-a",
        "request-key-0001",
        request_fingerprint(
            {"medicine_name": "Ibuprofen"},
            idempotency_key="request-key-0001",
        ),
    ).action == "conflict"
    assert store.claim("user-b", "request-key-0001", fingerprint).action == (
        "claimed"
    )


def test_completed_idempotency_response_is_replayed_and_abort_releases_claim():
    store = InMemoryAIIdempotencyStore()
    fingerprint = request_fingerprint(
        {"query": "What warnings are listed?"},
        idempotency_key="request-key-0002",
    )
    key = "request-key-0002"

    store.claim("user-a", key, fingerprint)
    store.complete(
        "user-a",
        key,
        fingerprint,
        200,
        {"status": "generated", "answer": "Label text."},
    )
    replay = store.check("user-a", key, fingerprint)
    assert replay.action == "replay"
    assert replay.status_code == 200
    assert replay.response == {"status": "generated", "answer": "Label text."}

    other_key = "request-key-0003"
    store.claim("user-a", other_key, fingerprint)
    store.abort("user-a", other_key, fingerprint)
    assert store.claim("user-a", other_key, fingerprint).action == "claimed"


@pytest.mark.parametrize(
    "key",
    ["short", "has spaces", "contains/slash", "x" * 129],
)
def test_idempotency_key_validation_rejects_malformed_values(key):
    with pytest.raises(IdempotencyKeyInvalid):
        validate_idempotency_key(key)


def test_idempotency_key_validation_accepts_bounded_url_safe_key():
    key = "aB09._~-" * 8
    assert validate_idempotency_key(key) == key


def test_request_fingerprint_is_keyed_and_not_cross_request_reusable():
    request = {"medicine_name": "Low Dose Aspirin 81 mg"}
    first = request_fingerprint(request, idempotency_key="request-key-0004")
    second = request_fingerprint(request, idempotency_key="request-key-0005")
    assert first != second


def test_expired_response_is_pruned_and_same_key_can_be_claimed_again():
    store = InMemoryAIIdempotencyStore()
    now = datetime.now(timezone.utc)
    key = "expired-response-key-0001"
    fingerprint = request_fingerprint(
        {"query": "What warnings are listed?"},
        idempotency_key=key,
    )
    store.claim("user-a", key, fingerprint, now)
    store.complete(
        "user-a",
        key,
        fingerprint,
        200,
        {"status": "generated", "answer": "Public label statement."},
    )

    later = now + timedelta(hours=25)
    assert store.check("user-a", key, fingerprint, later).action == "new"
    assert store.claim("user-a", key, fingerprint, later).action == "claimed"


def test_pending_settlement_does_not_expire_and_can_be_completed():
    store = InMemoryAIIdempotencyStore()
    now = datetime.now(timezone.utc)
    key = "pending-settlement-key-0001"
    fingerprint = request_fingerprint(
        {"query": "What warnings are listed?"},
        idempotency_key=key,
    )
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

    store.claim("user-a", key, fingerprint, now)
    store.defer_settlement("user-a", key, fingerprint, settlement)
    pending = store.check(
        "user-a",
        key,
        fingerprint,
        now + timedelta(days=365),
    )
    assert pending.action == "settlement_pending"
    assert pending.response == settlement

    store.complete(
        "user-a",
        key,
        fingerprint,
        503,
        {"error": "ai_budget_unavailable"},
    )
    assert store.check("user-a", key, fingerprint).action == "replay"
