import os
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from decimal import Decimal

import pytest
from google.api_core.exceptions import Aborted, DeadlineExceeded

from app.ai_accounting import _settle_firestore, settle_gemini_accounting
from app.ai_spend import AISpendLimitExceeded, FirestoreAISpendStore
from app.ai_usage import AIUsageLimitExceeded, FirestoreAIUsageBudgetStore
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_transaction_enforces_ai_budget_reservations(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_monthly_spend_ceiling_usd=Decimal("0.001"),
    )
    store = FirestoreAISpendStore(settings)
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)

    first = store.reserve(Decimal("0.0007"), now)
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0004"), now)

    assert store.settle(first, Decimal("0.0002")) is True
    assert store.settle(first, Decimal("0.0002")) is True
    second = store.reserve(Decimal("0.0008"), now)
    store.settle(second, None)

    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"), now)


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_transaction_never_exceeds_concurrent_gemini_usage_budget(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=1,
        gemini_monthly_input_token_limit=4096,
        gemini_monthly_output_token_limit=512,
    )
    store = FirestoreAIUsageBudgetStore(settings)

    def try_reserve(_):
        try:
            return store.reserve(10, 5, now)
        except AIUsageLimitExceeded:
            return None
        except ValueError as error:
            if isinstance(error.__cause__, Aborted):
                return None
            raise

    with ThreadPoolExecutor(max_workers=8) as executor:
        reservations = list(executor.map(try_reserve, range(8)))

    accepted = [reservation for reservation in reservations if reservation]
    assert len(accepted) <= 1
    month_data = (
        store._month_ref(now.strftime("%Y-%m")).get().to_dict()
    )
    if month_data is None:
        month_data = {}
    assert month_data.get("reserved_requests", 0) <= 1
    assert month_data.get("reserved_input_tokens", 0) <= 10
    assert month_data.get("reserved_output_tokens", 0) <= 5
    if accepted:
        assert month_data["reserved_requests"] == 1
        assert month_data["reserved_input_tokens"] == 10
        assert month_data["reserved_output_tokens"] == 5
        store.release(accepted[0])


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_gemini_usage_settlement_preserves_actual_token_counts(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    store = FirestoreAIUsageBudgetStore(settings)
    reservation = store.reserve(80, 40, now)

    assert store.settle(reservation, 30, 12) is True
    month = (
        store._db.collection("medicineInfoProviderUsage")
        .document("gemini-gemini-3.8-flash-" + reservation.month)
        .get()
        .to_dict()
    )
    record = (
        store._db.collection("medicineInfoProviderUsage")
        .document("gemini-gemini-3.8-flash-" + reservation.month)
        .collection("reservations")
        .document(reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert month["used_input_tokens"] == 30
    assert month["used_output_tokens"] == 12
    assert record["actual_input_tokens_exact"] == "30"
    assert record["actual_output_tokens_exact"] == "12"


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_transaction_records_concurrent_over_reservation_settlements(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_monthly_spend_ceiling_usd=Decimal("0.001"),
    )
    store = FirestoreAISpendStore(settings)
    reservations = [
        store.reserve(Decimal("0.0004"), now)
        for _ in range(2)
    ]

    with ThreadPoolExecutor(max_workers=2) as executor:
        outcomes = list(
            executor.map(
                lambda reservation: store.settle(
                    reservation,
                    Decimal("0.0008"),
                ),
                reservations,
            )
        )

    assert outcomes == [False, False]
    month_data = (
        store._db.collection("medicineInfoAISpending")
        .document(reservations[0].month)
        .get()
        .to_dict()
    )
    assert month_data["spent_microusd"] == 1600
    assert month_data["over_budget"] is True
    for reservation in reservations:
        reservation_data = (
            store._db.collection("medicineInfoAISpending")
            .document(reservation.month)
            .collection("reservations")
            .document(reservation.reservation_id)
            .get()
            .to_dict()
        )
        assert reservation_data["actual_microusd_exact"] == "800"
        assert reservation_data["actual_cost_known"] is True
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"), now)


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_transaction_records_concurrent_gemini_usage_settlements(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=3,
        gemini_monthly_input_token_limit=100,
        gemini_monthly_output_token_limit=50,
    )
    store = FirestoreAIUsageBudgetStore(settings)
    reservations = [
        store.reserve(40, 20, now)
        for _ in range(2)
    ]

    with ThreadPoolExecutor(max_workers=2) as executor:
        outcomes = list(
            executor.map(
                lambda reservation: store.settle(reservation, 80, 40),
                reservations,
            )
        )

    assert outcomes == [False, False]
    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(1, 1, now)


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_keeps_exact_values_when_numeric_counters_saturate(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", firestore_host)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", auth_host)

    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_monthly_spend_ceiling_usd=Decimal("0.001"),
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=3,
        gemini_monthly_input_token_limit=100,
        gemini_monthly_output_token_limit=50,
    )
    spend_store = FirestoreAISpendStore(settings)
    spend_reservation = spend_store.reserve(Decimal("0.0001"), now)
    assert spend_store.settle(spend_reservation, Decimal("1e1000")) is False

    spend_month = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()
    )
    spend_record = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .collection("reservations")
        .document(spend_reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert spend_month["spent_microusd"] == 2**63 - 1
    assert spend_month["spent_counter_overflowed"] is True
    assert spend_month["over_budget"] is True
    assert int(spend_record["actual_microusd_exact"]) > 2**63 - 1
    with pytest.raises(AISpendLimitExceeded):
        spend_store.reserve(Decimal("0.0001"), now)

    usage_store = FirestoreAIUsageBudgetStore(settings)
    usage_reservation = usage_store.reserve(10, 5, now)
    assert usage_store.settle(usage_reservation, 2**80, 2**80) is False
    usage_month = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(
            "gemini-gemini-3.8-flash-" + usage_reservation.month
        )
        .get()
        .to_dict()
    )
    usage_record = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(
            "gemini-gemini-3.8-flash-" + usage_reservation.month
        )
        .collection("reservations")
        .document(usage_reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert usage_month["used_input_tokens"] == 2**63 - 1
    assert usage_month["usage_counter_overflowed"] is True
    assert usage_record["actual_input_tokens_exact"] == str(2**80)
    assert usage_record["actual_output_tokens_exact"] == str(2**80)
    assert usage_record["usage_counter_saturated"] is True
    with pytest.raises(AIUsageLimitExceeded):
        usage_store.reserve(1, 1, now)


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_gemini_settlement_updates_both_ledgers_atomically(monkeypatch):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = FirestoreAISpendStore(settings)
    usage_store = FirestoreAIUsageBudgetStore(settings)
    spend_reservation = spend_store.reserve(Decimal("0.001"), now)
    usage_reservation = usage_store.reserve(100, 50, now)

    original_settle = _settle_firestore
    attempts = 0

    def commit_then_raise_once(*args, **kwargs):
        nonlocal attempts
        attempts += 1
        result = original_settle(*args, **kwargs)
        if attempts == 1:
            raise DeadlineExceeded("ambiguous commit result")
        return result

    monkeypatch.setattr(
        "app.ai_accounting._settle_firestore",
        commit_then_raise_once,
    )
    outcome = settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        Decimal("0.0002"),
        40,
        20,
    )

    assert outcome == (True, True)
    assert attempts == 2
    spend_month = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()
    )
    usage_document_id = (
        "gemini-gemini-3.8-flash-" + usage_reservation.month
    )
    usage_month = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .get()
        .to_dict()
    )
    spend_record = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .collection("reservations")
        .document(spend_reservation.reservation_id)
        .get()
        .to_dict()
    )
    usage_record = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .collection("reservations")
        .document(usage_reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert spend_month["reserved_microusd"] == 0
    assert spend_month["spent_microusd"] == 200
    assert usage_month["reserved_requests"] == 0
    assert usage_month["used_requests"] == 1
    assert usage_month["used_input_tokens"] == 40
    assert usage_month["used_output_tokens"] == 20
    assert spend_record["status"] == "settled"
    assert usage_record["status"] == "settled"
    assert usage_record["usage_within_reservation"] is True

    repeated_outcome = settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        Decimal("0.0002"),
        40,
        20,
    )
    assert repeated_outcome == outcome
    assert (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()["spent_microusd"]
        == 200
    )
    assert (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .get()
        .to_dict()["used_requests"]
        == 1
    )


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_gemini_settlement_failure_leaves_both_ledgers_reserved(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = FirestoreAISpendStore(settings)
    usage_store = FirestoreAIUsageBudgetStore(settings)
    spend_reservation = spend_store.reserve(Decimal("0.001"), now)
    usage_reservation = usage_store.reserve(100, 50, now)

    def fail_usage_settlement(*args, **kwargs):
        raise RuntimeError("injected settlement failure")

    monkeypatch.setattr(
        "app.ai_accounting._prepare_usage_settlement",
        fail_usage_settlement,
    )
    with pytest.raises(RuntimeError, match="injected settlement failure"):
        settle_gemini_accounting(
            spend_store,
            spend_reservation,
            usage_store,
            usage_reservation,
            Decimal("0.0002"),
            40,
            20,
        )

    spend_month = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()
    )
    usage_document_id = (
        "gemini-gemini-3.8-flash-" + usage_reservation.month
    )
    usage_month = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .get()
        .to_dict()
    )
    spend_record = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .collection("reservations")
        .document(spend_reservation.reservation_id)
        .get()
        .to_dict()
    )
    usage_record = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .collection("reservations")
        .document(usage_reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert spend_month["reserved_microusd"] == spend_reservation.reserved_microusd
    assert spend_month["spent_microusd"] == 0
    assert usage_month["reserved_requests"] == 1
    assert usage_month["used_requests"] == 0
    assert spend_record["status"] == "reserved"
    assert usage_record["status"] == "reserved"


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_gemini_concurrent_and_duplicate_settlement_is_idempotent(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = FirestoreAISpendStore(settings)
    usage_store = FirestoreAIUsageBudgetStore(settings)
    spend_reservation = spend_store.reserve(Decimal("0.001"), now)
    usage_reservation = usage_store.reserve(100, 50, now)

    def settle_once(_):
        return settle_gemini_accounting(
            spend_store,
            spend_reservation,
            usage_store,
            usage_reservation,
            Decimal("0.0002"),
            40,
            20,
        )

    with ThreadPoolExecutor(max_workers=2) as executor:
        outcomes = list(executor.map(settle_once, range(2)))

    assert outcomes == [(True, True), (True, True)]
    assert settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        Decimal("0.0002"),
        40,
        20,
    ) == (True, True)

    spend_month = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()
    )
    usage_month = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document("gemini-gemini-3.8-flash-" + usage_reservation.month)
        .get()
        .to_dict()
    )
    assert spend_month["spent_microusd"] == 200
    assert usage_month["used_requests"] == 1
    assert usage_month["used_input_tokens"] == 40
    assert usage_month["used_output_tokens"] == 20


@pytest.mark.skipif(
    not os.environ.get("FIRESTORE_EMULATOR_HOST"),
    reason="Requires the local Firestore Emulator.",
)
def test_firestore_gemini_over_reservation_and_overflow_keep_exact_records(
    monkeypatch,
):
    firestore_host = os.environ["FIRESTORE_EMULATOR_HOST"]
    auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    test_id = uuid.uuid4().hex
    test_year = 2100 + int(test_id[:4], 16) % 7899
    test_month = 1 + int(test_id[4:6], 16) % 12
    now = datetime(test_year, test_month, 1, tzinfo=timezone.utc)
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host=auth_host,
        firestore_emulator_host=firestore_host,
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=2,
        gemini_monthly_input_token_limit=100,
        gemini_monthly_output_token_limit=50,
    )
    spend_store = FirestoreAISpendStore(settings)
    usage_store = FirestoreAIUsageBudgetStore(settings)
    spend_reservation = spend_store.reserve(Decimal("0.0001"), now)
    usage_reservation = usage_store.reserve(10, 5, now)
    actual_cost = Decimal("1e1000")
    actual_tokens = 2**80

    outcome = settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        actual_cost,
        actual_tokens,
        actual_tokens,
    )

    assert outcome == (False, False)
    spend_month = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .get()
        .to_dict()
    )
    usage_document_id = (
        "gemini-gemini-3.8-flash-" + usage_reservation.month
    )
    usage_month = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .get()
        .to_dict()
    )
    spend_record = (
        spend_store._db.collection("medicineInfoAISpending")
        .document(spend_reservation.month)
        .collection("reservations")
        .document(spend_reservation.reservation_id)
        .get()
        .to_dict()
    )
    usage_record = (
        usage_store._db.collection("medicineInfoProviderUsage")
        .document(usage_document_id)
        .collection("reservations")
        .document(usage_reservation.reservation_id)
        .get()
        .to_dict()
    )
    assert spend_month["spent_microusd"] == 2**63 - 1
    assert spend_month["spent_counter_overflowed"] is True
    assert int(spend_record["actual_microusd_exact"]) > 2**63 - 1
    assert usage_month["used_input_tokens"] == 2**63 - 1
    assert usage_month["usage_counter_overflowed"] is True
    assert usage_record["actual_input_tokens_exact"] == str(actual_tokens)
    assert usage_record["actual_output_tokens_exact"] == str(actual_tokens)
