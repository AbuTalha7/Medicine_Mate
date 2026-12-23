from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timezone
from threading import Lock
from uuid import uuid4

from firebase_admin import firestore

from .config import Settings, normalize_gemini_model
from .security import firebase_admin_app


_MAX_LEDGER_INTEGER = 2**63 - 1


class AIUsageLimitExceeded(Exception):
    pass


@dataclass(frozen=True)
class UsageReservation:
    reservation_id: str
    month: str
    provider: str
    model: str
    input_tokens: int
    output_tokens: int


class AIUsageBudgetStore:
    def reserve(
        self,
        input_tokens: int,
        output_tokens: int,
        now: datetime | None = None,
    ) -> UsageReservation:
        raise NotImplementedError

    def settle(
        self,
        reservation: UsageReservation,
        actual_input_tokens: int | None,
        actual_output_tokens: int | None,
    ) -> bool:
        raise NotImplementedError

    def release(self, reservation: UsageReservation) -> None:
        raise NotImplementedError


class InMemoryAIUsageBudgetStore(AIUsageBudgetStore):
    def __init__(
        self,
        *,
        provider: str,
        model: str,
        request_limit: int,
        input_token_limit: int,
        output_token_limit: int,
    ):
        self._provider = provider
        self._model = model
        self._request_limit = request_limit
        self._input_token_limit = input_token_limit
        self._output_token_limit = output_token_limit
        self._lock = Lock()
        self._months: dict[str, dict[str, int | bool]] = {}
        self._reservations: dict[str, UsageReservation] = {}

    def reserve(
        self,
        input_tokens: int,
        output_tokens: int,
        now: datetime | None = None,
    ) -> UsageReservation:
        _validate_reservation(input_tokens, output_tokens)
        month = _month_key(now)
        reservation = UsageReservation(
            reservation_id=uuid4().hex,
            month=month,
            provider=self._provider,
            model=self._model,
            input_tokens=input_tokens,
            output_tokens=output_tokens,
        )
        with self._lock:
            ledger = self._months.setdefault(month, _empty_ledger())
            if (
                ledger["used_requests"] + ledger["reserved_requests"] + 1
                > self._request_limit
                or ledger["used_input_tokens"]
                + ledger["reserved_input_tokens"]
                + input_tokens
                > self._input_token_limit
                or ledger["used_output_tokens"]
                + ledger["reserved_output_tokens"]
                + output_tokens
                > self._output_token_limit
            ):
                raise AIUsageLimitExceeded
            _reserve_in_ledger(ledger, reservation)
            self._reservations[reservation.reservation_id] = reservation
        return reservation

    def settle(
        self,
        reservation: UsageReservation,
        actual_input_tokens: int | None,
        actual_output_tokens: int | None,
    ) -> bool:
        with self._lock:
            stored = self._reservations.get(reservation.reservation_id)
            if stored != reservation:
                raise RuntimeError("AI usage reservation is unavailable.")
            ledger = self._months[reservation.month]
            within_reservation = _settle_ledger(
                ledger,
                reservation,
                actual_input_tokens,
                actual_output_tokens,
            )
            del self._reservations[reservation.reservation_id]
            return within_reservation

    def release(self, reservation: UsageReservation) -> None:
        with self._lock:
            stored = self._reservations.pop(reservation.reservation_id, None)
            if stored != reservation:
                raise RuntimeError("AI usage reservation is unavailable.")
            ledger = self._months[reservation.month]
            _release_in_ledger(ledger, reservation)


class FirestoreAIUsageBudgetStore(AIUsageBudgetStore):
    def __init__(self, settings: Settings):
        self._db = firestore.client(app=firebase_admin_app(settings))
        self._provider = "gemini"
        self._model = normalize_gemini_model(settings.ai_model) or ""
        self._request_limit = settings.gemini_monthly_request_limit
        self._input_token_limit = settings.gemini_monthly_input_token_limit
        self._output_token_limit = settings.gemini_monthly_output_token_limit

    def reserve(
        self,
        input_tokens: int,
        output_tokens: int,
        now: datetime | None = None,
    ) -> UsageReservation:
        _validate_reservation(input_tokens, output_tokens)
        month = _month_key(now)
        reservation = UsageReservation(
            reservation_id=uuid4().hex,
            month=month,
            provider=self._provider,
            model=self._model,
            input_tokens=input_tokens,
            output_tokens=output_tokens,
        )
        month_ref = self._month_ref(month)
        reservation_ref = month_ref.collection("reservations").document(
            reservation.reservation_id
        )
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def reserve_in_transaction(transaction):
            month_snapshot = month_ref.get(transaction=transaction)
            reservation_snapshot = reservation_ref.get(transaction=transaction)
            if reservation_snapshot.exists:
                raise RuntimeError("Duplicate AI usage reservation.")
            ledger = _ledger_data(month_snapshot)
            _ensure_usage_available(
                ledger,
                input_tokens=input_tokens,
                output_tokens=output_tokens,
                request_limit=self._request_limit,
                input_token_limit=self._input_token_limit,
                output_token_limit=self._output_token_limit,
            )
            updated = dict(ledger)
            _reserve_in_ledger(updated, reservation)
            updated["updated_at"] = _as_utc(now).isoformat()
            transaction.set(month_ref, updated, merge=True)
            transaction.set(
                reservation_ref,
                {
                    "provider": self._provider,
                    "model": self._model,
                    "input_tokens": input_tokens,
                    "output_tokens": output_tokens,
                    "status": "reserved",
                },
            )

        reserve_in_transaction(transaction)
        return reservation

    def settle(
        self,
        reservation: UsageReservation,
        actual_input_tokens: int | None,
        actual_output_tokens: int | None,
    ) -> bool:
        return self._finish(
            reservation,
            actual_input_tokens,
            actual_output_tokens,
            release=False,
        )

    def release(self, reservation: UsageReservation) -> None:
        self._finish(reservation, None, None, release=True)

    def _finish(
        self,
        reservation: UsageReservation,
        actual_input_tokens: int | None,
        actual_output_tokens: int | None,
        *,
        release: bool,
    ) -> bool | None:
        month_ref = self._month_ref(reservation.month)
        reservation_ref = month_ref.collection("reservations").document(
            reservation.reservation_id
        )
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def finish_in_transaction(transaction):
            month_snapshot = month_ref.get(transaction=transaction)
            reservation_snapshot = reservation_ref.get(transaction=transaction)
            ledger = _ledger_data(month_snapshot)
            data = reservation_snapshot.to_dict()
            if (
                not isinstance(data, Mapping)
                or data.get("status") != "reserved"
                or data.get("provider") != reservation.provider
                or data.get("model") != reservation.model
                or _stored_count(data, "input_tokens") != reservation.input_tokens
                or _stored_count(data, "output_tokens") != reservation.output_tokens
            ):
                raise RuntimeError("AI usage reservation is unavailable.")
            within_reservation = None
            if release:
                updated = dict(ledger)
                _release_in_ledger(updated, reservation)
                settled_data = {"status": "released"}
            else:
                (
                    updated,
                    settled_data,
                    within_reservation,
                ) = _prepare_usage_settlement(
                    ledger,
                    reservation,
                    actual_input_tokens,
                    actual_output_tokens,
                )
            updated["updated_at"] = datetime.now(timezone.utc).isoformat()
            transaction.set(month_ref, updated, merge=True)
            transaction.set(reservation_ref, settled_data, merge=True)
            return within_reservation

        return finish_in_transaction(transaction)

    def _month_ref(self, month: str):
        ledger_id = f"{self._provider}-{self._model}-{month}"
        return self._db.collection("medicineInfoProviderUsage").document(ledger_id)


def _validate_reservation(input_tokens: int, output_tokens: int) -> None:
    if (
        not isinstance(input_tokens, int)
        or isinstance(input_tokens, bool)
        or not isinstance(output_tokens, int)
        or isinstance(output_tokens, bool)
        or input_tokens <= 0
        or output_tokens <= 0
    ):
        raise ValueError("AI usage reservations must use positive token counts.")


def _prepare_usage_settlement(
    ledger: Mapping[str, int | bool],
    reservation: UsageReservation,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[dict[str, int | bool], dict[str, object], bool]:
    (
        normalized_input_tokens,
        normalized_output_tokens,
        actual_usage_known,
    ) = _normalized_actual_usage(
        reservation,
        actual_input_tokens,
        actual_output_tokens,
    )
    updated = dict(ledger)
    usage_counter_saturated = (
        updated["used_input_tokens"] + normalized_input_tokens
        > _MAX_LEDGER_INTEGER
        or updated["used_output_tokens"] + normalized_output_tokens
        > _MAX_LEDGER_INTEGER
    )
    within_reservation = _settle_ledger(
        updated,
        reservation,
        normalized_input_tokens,
        normalized_output_tokens,
        saturate=True,
    )
    settled_data = {
        "status": "settled",
        "actual_usage_known": actual_usage_known,
        "usage_within_reservation": within_reservation,
        "actual_input_tokens_exact": (
            _exact_integer_text(normalized_input_tokens)
            if actual_usage_known
            else None
        ),
        "actual_input_tokens_radix": (
            _exact_integer_radix(normalized_input_tokens)
            if actual_usage_known
            else None
        ),
        "actual_output_tokens_exact": (
            _exact_integer_text(normalized_output_tokens)
            if actual_usage_known
            else None
        ),
        "actual_output_tokens_radix": (
            _exact_integer_radix(normalized_output_tokens)
            if actual_usage_known
            else None
        ),
        "usage_counter_saturated": usage_counter_saturated,
    }
    return updated, settled_data, within_reservation


def _ensure_usage_available(
    ledger: Mapping[str, object],
    *,
    input_tokens: int,
    output_tokens: int,
    request_limit: int,
    input_token_limit: int,
    output_token_limit: int,
) -> None:
    if _stored_flag(ledger, "usage_counter_overflowed") or (
        _stored_count(ledger, "used_requests")
        + _stored_count(ledger, "reserved_requests")
        + 1
        > request_limit
        or _stored_count(ledger, "used_input_tokens")
        + _stored_count(ledger, "reserved_input_tokens")
        + input_tokens
        > input_token_limit
        or _stored_count(ledger, "used_output_tokens")
        + _stored_count(ledger, "reserved_output_tokens")
        + output_tokens
        > output_token_limit
    ):
        raise AIUsageLimitExceeded


def _reserve_in_ledger(
    ledger: dict[str, int | bool],
    reservation: UsageReservation,
) -> None:
    ledger["reserved_requests"] += 1
    ledger["reserved_input_tokens"] += reservation.input_tokens
    ledger["reserved_output_tokens"] += reservation.output_tokens


def _settle_ledger(
    ledger: dict[str, int | bool],
    reservation: UsageReservation,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
    *,
    saturate: bool = False,
) -> bool:
    _ensure_reserved(ledger, reservation)
    (
        actual_input_tokens,
        actual_output_tokens,
        _,
    ) = _normalized_actual_usage(
        reservation,
        actual_input_tokens,
        actual_output_tokens,
    )
    within_reservation = (
        actual_input_tokens <= reservation.input_tokens
        and actual_output_tokens <= reservation.output_tokens
    )
    ledger["reserved_requests"] -= 1
    ledger["reserved_input_tokens"] -= reservation.input_tokens
    ledger["reserved_output_tokens"] -= reservation.output_tokens
    ledger["used_requests"] += 1
    input_total = ledger["used_input_tokens"] + actual_input_tokens
    output_total = ledger["used_output_tokens"] + actual_output_tokens
    if saturate:
        ledger["usage_counter_overflowed"] = (
            _stored_flag(ledger, "usage_counter_overflowed")
            or input_total > _MAX_LEDGER_INTEGER
            or output_total > _MAX_LEDGER_INTEGER
        )
        input_total = min(input_total, _MAX_LEDGER_INTEGER)
        output_total = min(output_total, _MAX_LEDGER_INTEGER)
    ledger["used_input_tokens"] = input_total
    ledger["used_output_tokens"] = output_total
    return within_reservation


def _release_in_ledger(
    ledger: dict[str, int | bool],
    reservation: UsageReservation,
) -> None:
    _ensure_reserved(ledger, reservation)
    ledger["reserved_requests"] -= 1
    ledger["reserved_input_tokens"] -= reservation.input_tokens
    ledger["reserved_output_tokens"] -= reservation.output_tokens


def _ensure_reserved(
    ledger: Mapping[str, int | bool],
    reservation: UsageReservation,
) -> None:
    if (
        ledger["reserved_requests"] < 1
        or ledger["reserved_input_tokens"] < reservation.input_tokens
        or ledger["reserved_output_tokens"] < reservation.output_tokens
    ):
        raise RuntimeError("AI usage reservation ledger is invalid.")


def _ledger_data(snapshot) -> dict[str, int | bool]:
    if not snapshot.exists:
        return _empty_ledger()
    data = snapshot.to_dict()
    if not isinstance(data, Mapping):
        raise RuntimeError("AI usage ledger is invalid.")
    ledger = _empty_ledger()
    for key in _NUMERIC_LEDGER_KEYS:
        ledger[key] = _stored_count(data, key)
    ledger["usage_counter_overflowed"] = _stored_flag(
        data,
        "usage_counter_overflowed",
    )
    return ledger


_NUMERIC_LEDGER_KEYS = (
    "used_requests",
    "reserved_requests",
    "used_input_tokens",
    "reserved_input_tokens",
    "used_output_tokens",
    "reserved_output_tokens",
)


def _empty_ledger() -> dict[str, int | bool]:
    return {
        "used_requests": 0,
        "reserved_requests": 0,
        "used_input_tokens": 0,
        "reserved_input_tokens": 0,
        "used_output_tokens": 0,
        "reserved_output_tokens": 0,
        "usage_counter_overflowed": False,
    }


def _stored_count(data: Mapping[str, object], key: str) -> int:
    value = data.get(key, 0)
    if (
        not isinstance(value, int)
        or isinstance(value, bool)
        or value < 0
        or value > _MAX_LEDGER_INTEGER
    ):
        raise RuntimeError("AI usage ledger is invalid.")
    return value


def _stored_flag(data: Mapping[str, object], key: str) -> bool:
    value = data.get(key, False)
    if not isinstance(value, bool):
        raise RuntimeError("AI usage ledger is invalid.")
    return value


def _normalized_actual_usage(
    reservation: UsageReservation,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[int, int, bool]:
    known = actual_input_tokens is not None and actual_output_tokens is not None
    if not known:
        return reservation.input_tokens, reservation.output_tokens, False
    if (
        not isinstance(actual_input_tokens, int)
        or isinstance(actual_input_tokens, bool)
        or actual_input_tokens < 0
        or not isinstance(actual_output_tokens, int)
        or isinstance(actual_output_tokens, bool)
        or actual_output_tokens < 0
    ):
        raise ValueError("AI token usage must be non-negative integers.")
    return actual_input_tokens, actual_output_tokens, True


def _exact_integer_text(value: int) -> str:
    try:
        return str(value)
    except ValueError:
        return format(value, "x")


def _exact_integer_radix(value: int) -> int:
    try:
        str(value)
    except ValueError:
        return 16
    return 10


def _month_key(value: datetime | None) -> str:
    return _as_utc(value).strftime("%Y-%m")


def _as_utc(value: datetime | None) -> datetime:
    current = value or datetime.now(timezone.utc)
    if current.tzinfo is None:
        return current.replace(tzinfo=timezone.utc)
    return current.astimezone(timezone.utc)
