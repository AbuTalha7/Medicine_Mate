from collections.abc import Mapping
from decimal import Decimal

from firebase_admin import firestore
from google.api_core.exceptions import (
    Aborted,
    DeadlineExceeded,
    ServiceUnavailable,
)

from .ai_spend import (
    AISpendStore,
    FirestoreAISpendStore,
    InMemoryAISpendStore,
    SpendReservation,
    _actual_microusd,
    _ledger_data as _spend_ledger_data,
    _prepare_firestore_spend_update,
    _stored_count as _stored_spend_count,
)
from .ai_usage import (
    AIUsageBudgetStore,
    FirestoreAIUsageBudgetStore,
    InMemoryAIUsageBudgetStore,
    UsageReservation,
    _empty_ledger as _empty_usage_ledger,
    _ledger_data as _usage_ledger_data,
    _prepare_usage_settlement,
    _settle_ledger,
    _stored_count as _stored_usage_count,
)


def settle_gemini_accounting(
    spend_store: AISpendStore,
    spend_reservation: SpendReservation,
    usage_store: AIUsageBudgetStore,
    usage_reservation: UsageReservation,
    actual_cost_usd: Decimal | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[bool, bool]:
    if isinstance(spend_store, FirestoreAISpendStore) and isinstance(
        usage_store,
        FirestoreAIUsageBudgetStore,
    ):
        for attempt in range(2):
            try:
                return _settle_firestore(
                    spend_store,
                    spend_reservation,
                    usage_store,
                    usage_reservation,
                    actual_cost_usd,
                    actual_input_tokens,
                    actual_output_tokens,
                )
            except Exception as error:
                retryable = isinstance(
                    error,
                    (Aborted, DeadlineExceeded, ServiceUnavailable),
                ) or (
                    isinstance(error, ValueError)
                    and isinstance(error.__cause__, Aborted)
                )
                if attempt == 0 and retryable:
                    continue
                raise
    if isinstance(spend_store, InMemoryAISpendStore) and isinstance(
        usage_store,
        InMemoryAIUsageBudgetStore,
    ):
        return _settle_in_memory(
            spend_store,
            spend_reservation,
            usage_store,
            usage_reservation,
            actual_cost_usd,
            actual_input_tokens,
            actual_output_tokens,
        )
    raise TypeError("Gemini accounting stores do not support atomic settlement.")


def _settle_firestore(
    spend_store: FirestoreAISpendStore,
    spend_reservation: SpendReservation,
    usage_store: FirestoreAIUsageBudgetStore,
    usage_reservation: UsageReservation,
    actual_cost_usd: Decimal | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[bool, bool]:
    if (
        usage_store._provider != usage_reservation.provider
        or usage_store._model != usage_reservation.model
        or usage_reservation.provider != "gemini"
    ):
        raise RuntimeError("AI usage reservation does not match its store.")

    db = spend_store._db
    spend_month_ref = db.collection("medicineInfoAISpending").document(
        spend_reservation.month
    )
    spend_reservation_ref = spend_month_ref.collection("reservations").document(
        spend_reservation.reservation_id
    )
    usage_month_id = (
        f"{usage_reservation.provider}-{usage_reservation.model}-"
        f"{usage_reservation.month}"
    )
    usage_month_ref = db.collection("medicineInfoProviderUsage").document(
        usage_month_id
    )
    usage_reservation_ref = usage_month_ref.collection("reservations").document(
        usage_reservation.reservation_id
    )
    transaction = db.transaction(max_attempts=5)

    @firestore.transactional
    def settle_in_transaction(transaction):
        spend_month_snapshot = spend_month_ref.get(transaction=transaction)
        spend_reservation_snapshot = spend_reservation_ref.get(
            transaction=transaction
        )
        usage_month_snapshot = usage_month_ref.get(transaction=transaction)
        usage_reservation_snapshot = usage_reservation_ref.get(
            transaction=transaction
        )

        spend_reservation_data = spend_reservation_snapshot.to_dict()
        usage_reservation_data = usage_reservation_snapshot.to_dict()
        spend_status = (
            spend_reservation_data.get("status")
            if isinstance(spend_reservation_data, Mapping)
            else None
        )
        usage_status = (
            usage_reservation_data.get("status")
            if isinstance(usage_reservation_data, Mapping)
            else None
        )
        if spend_status == "settled" or usage_status == "settled":
            if spend_status != "settled" or usage_status != "settled":
                raise RuntimeError("AI accounting reservations are inconsistent.")
            spend_exceeded = spend_reservation_data.get(
                "actual_cost_exceeded_reservation"
            )
            usage_within = usage_reservation_data.get(
                "usage_within_reservation"
            )
            if (
                not isinstance(spend_exceeded, bool)
                or not isinstance(usage_within, bool)
            ):
                raise RuntimeError("AI accounting settlement record is invalid.")
            return not spend_exceeded, usage_within

        spend_month_update, spend_reservation_update, spend_result = (
            _prepare_firestore_spend_update(
                _spend_ledger_data(spend_month_snapshot),
                spend_reservation_data,
                spend_reservation,
                actual_cost_usd,
                ceiling_microusd=spend_store._ceiling_microusd,
                release=False,
            )
        )
        if (
            not isinstance(usage_reservation_data, Mapping)
            or usage_status != "reserved"
            or usage_reservation_data.get("provider")
            != usage_reservation.provider
            or usage_reservation_data.get("model") != usage_reservation.model
            or _stored_usage_count(
                usage_reservation_data,
                "input_tokens",
            )
            != usage_reservation.input_tokens
            or _stored_usage_count(
                usage_reservation_data,
                "output_tokens",
            )
            != usage_reservation.output_tokens
        ):
            raise RuntimeError("AI usage reservation is unavailable.")
        usage_month_update, usage_reservation_update, usage_result = (
            _prepare_usage_settlement(
                _usage_ledger_data(usage_month_snapshot),
                usage_reservation,
                actual_input_tokens,
                actual_output_tokens,
            )
        )
        usage_month_update["updated_at"] = _timestamp()

        transaction.set(spend_month_ref, spend_month_update, merge=True)
        transaction.set(
            spend_reservation_ref,
            spend_reservation_update,
            merge=True,
        )
        transaction.set(usage_month_ref, usage_month_update, merge=True)
        transaction.set(
            usage_reservation_ref,
            usage_reservation_update,
            merge=True,
        )
        return spend_result, usage_result

    result = settle_in_transaction(transaction)
    if not isinstance(result, tuple) or len(result) != 2:
        raise RuntimeError("Atomic AI settlement returned an invalid result.")
    spend_result, usage_result = result
    if not isinstance(spend_result, bool) or not isinstance(usage_result, bool):
        raise RuntimeError("Atomic AI settlement returned an invalid result.")
    return spend_result, usage_result


def _settle_in_memory(
    spend_store: InMemoryAISpendStore,
    spend_reservation: SpendReservation,
    usage_store: InMemoryAIUsageBudgetStore,
    usage_reservation: UsageReservation,
    actual_cost_usd: Decimal | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[bool, bool]:
    locks = sorted((spend_store._lock, usage_store._lock), key=id)
    for lock in locks:
        lock.acquire()
    try:
        settled = spend_store._gemini_settlements.get(
            spend_reservation.reservation_id
        )
        if settled is not None:
            stored_usage_reservation, spend_result, usage_result = settled
            if stored_usage_reservation != usage_reservation:
                raise RuntimeError("AI accounting reservation is unavailable.")
            return spend_result, usage_result
        if (
            spend_store._reservations.get(spend_reservation.reservation_id)
            != spend_reservation
            or usage_store._reservations.get(usage_reservation.reservation_id)
            != usage_reservation
        ):
            raise RuntimeError("AI accounting reservation is unavailable.")
        spend_ledger = dict(spend_store._months[spend_reservation.month])
        usage_ledger = dict(
            usage_store._months[usage_reservation.month]
        )
        if spend_ledger["reserved_microusd"] < spend_reservation.reserved_microusd:
            raise RuntimeError("AI spending reservation ledger is invalid.")

        actual_microusd = (
            spend_reservation.reserved_microusd
            if actual_cost_usd is None
            else _actual_microusd(actual_cost_usd)
        )
        spend_ledger["reserved_microusd"] -= spend_reservation.reserved_microusd
        spend_ledger["spent_microusd"] += actual_microusd
        spend_ledger["over_budget"] = (
            spend_ledger.get("over_budget", False)
            or spend_ledger["spent_microusd"] > spend_store._ceiling_microusd
        )
        usage_within_reservation = _settle_ledger(
            usage_ledger,
            usage_reservation,
            actual_input_tokens,
            actual_output_tokens,
        )

        spend_store._months[spend_reservation.month] = spend_ledger
        usage_store._months[usage_reservation.month] = usage_ledger
        del spend_store._reservations[spend_reservation.reservation_id]
        del usage_store._reservations[usage_reservation.reservation_id]
        result = (
            actual_microusd <= spend_reservation.reserved_microusd,
            usage_within_reservation,
        )
        spend_store._gemini_settlements[
            spend_reservation.reservation_id
        ] = (usage_reservation, *result)
        return result
    finally:
        for lock in reversed(locks):
            lock.release()


def _timestamp() -> str:
    from datetime import datetime, timezone

    return datetime.now(timezone.utc).isoformat()
