from datetime import datetime, timezone
from decimal import Decimal
from concurrent.futures import ThreadPoolExecutor

import pytest

from app.ai_spend import (
    AISpendLimitExceeded,
    InMemoryAISpendStore,
    calculate_cost_usd,
)


def test_cost_calculation_uses_decimal_per_million_rates():
    assert calculate_cost_usd(
        input_tokens=4096,
        output_tokens=512,
        input_price_per_million=Decimal("0.10"),
        output_price_per_million=Decimal("0.50"),
    ) == Decimal("0.0006656")


def test_monthly_budget_reserves_concurrent_exposure_and_settles_actual_cost():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    now = datetime(2026, 12, 16, tzinfo=timezone.utc)

    reservation = store.reserve(Decimal("0.0007"), now)
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0004"), now)

    store.settle(reservation, Decimal("0.0002"))
    second_reservation = store.reserve(Decimal("0.0008"), now)
    store.settle(second_reservation, Decimal("0.0008"))

    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"), now)


def test_unknown_provider_cost_is_charged_at_the_reserved_maximum():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    reservation = store.reserve(Decimal("0.0008"))

    store.settle(reservation, None)

    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0003"))


def test_repeated_settlement_returns_recorded_result_without_double_counting():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    reservation = store.reserve(Decimal("0.0008"))

    assert store.settle(reservation, Decimal("0.0002")) is True
    spent_after_first_settlement = store._months[reservation.month][
        "spent_microusd"
    ]
    assert store.settle(reservation, Decimal("0.0002")) is True
    assert (
        store._months[reservation.month]["spent_microusd"]
        == spent_after_first_settlement
    )


def test_cost_above_reservation_is_recorded_and_blocks_future_reservations():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    reservation = store.reserve(Decimal("0.0004"))

    within_reservation = store.settle(reservation, Decimal("0.0012"))

    assert within_reservation is False
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"))


def test_concurrent_over_reservation_settlements_do_not_lose_spend():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    reservations = [
        store.reserve(Decimal("0.0004"))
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
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"))


def test_extremely_large_actual_cost_remains_visible_and_fails_closed():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    reservation = store.reserve(Decimal("0.0001"))

    assert store.settle(reservation, Decimal("1e1000")) is False
    assert store._months[reservation.month]["spent_microusd"] > 2**63 - 1
    with pytest.raises(AISpendLimitExceeded):
        store.reserve(Decimal("0.0001"))


def test_budget_ledger_rejects_invalid_costs():
    store = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    with pytest.raises(ValueError):
        store.reserve(Decimal("-0.01"))
