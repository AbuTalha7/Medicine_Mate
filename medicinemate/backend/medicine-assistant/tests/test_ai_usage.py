from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

import pytest

from app.ai_usage import AIUsageLimitExceeded, InMemoryAIUsageBudgetStore


def _store(
    *,
    request_limit=2,
    input_token_limit=100,
    output_token_limit=50,
):
    return InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=request_limit,
        input_token_limit=input_token_limit,
        output_token_limit=output_token_limit,
    )


def test_usage_budget_reserves_token_capacity_and_settles_actual_usage():
    store = _store()
    now = datetime(2026, 12, 20, tzinfo=timezone.utc)

    reservation = store.reserve(80, 40, now)
    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(30, 10, now)

    store.settle(reservation, 30, 12)
    next_reservation = store.reserve(70, 38, now)
    store.settle(next_reservation, 70, 38)

    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(1, 1, now)


def test_missing_usage_is_charged_at_full_reserved_amount():
    store = _store(request_limit=1)
    reservation = store.reserve(80, 40)

    store.settle(reservation, None, None)

    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(1, 1)


def test_usage_above_reservation_is_recorded_and_blocks_new_reservations():
    store = _store(
        request_limit=3,
        input_token_limit=100,
        output_token_limit=50,
    )
    reservation = store.reserve(40, 20)

    assert store.settle(reservation, 101, 51) is False
    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(1, 1)


def test_concurrent_over_reservation_settlements_do_not_lose_token_usage():
    store = _store(
        request_limit=3,
        input_token_limit=100,
        output_token_limit=50,
    )
    reservations = [
        store.reserve(40, 20)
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
        store.reserve(1, 1)


def test_extremely_large_usage_remains_visible_and_fails_closed():
    store = _store(
        request_limit=3,
        input_token_limit=100,
        output_token_limit=50,
    )
    reservation = store.reserve(10, 5)

    assert store.settle(reservation, 2**80, 2**80) is False
    assert store._months[reservation.month]["used_input_tokens"] == 2**80
    assert store._months[reservation.month]["used_output_tokens"] == 2**80
    with pytest.raises(AIUsageLimitExceeded):
        store.reserve(1, 1)


def test_concurrent_reservations_cannot_exceed_monthly_request_cap():
    store = _store(request_limit=1)
    now = datetime(2026, 12, 20, tzinfo=timezone.utc)

    def try_reserve(_):
        try:
            return store.reserve(10, 5, now)
        except AIUsageLimitExceeded:
            return None

    with ThreadPoolExecutor(max_workers=12) as executor:
        reservations = list(executor.map(try_reserve, range(12)))

    accepted = [reservation for reservation in reservations if reservation]
    assert len(accepted) == 1
    store.release(accepted[0])

    assert store.reserve(10, 5, now)
