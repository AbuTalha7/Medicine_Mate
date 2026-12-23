from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation, ROUND_CEILING, localcontext
from threading import Lock
from uuid import uuid4

from firebase_admin import firestore

from .config import Settings
from .security import firebase_admin_app


_MICRO_USD = Decimal("1000000")
_MAX_LEDGER_INTEGER = 2**63 - 1


class AISpendLimitExceeded(Exception):
    pass


@dataclass(frozen=True)
class SpendReservation:
    reservation_id: str
    month: str
    reserved_microusd: int


class AISpendStore:
    def reserve(
        self,
        maximum_cost_usd: Decimal,
        now: datetime | None = None,
    ) -> SpendReservation:
        raise NotImplementedError

    def settle(
        self,
        reservation: SpendReservation,
        actual_cost_usd: Decimal | None,
    ) -> bool:
        raise NotImplementedError

    def release(self, reservation: SpendReservation) -> None:
        raise NotImplementedError


class InMemoryAISpendStore(AISpendStore):
    """Thread-safe test-only ledger; production uses the Firestore emulator."""

    def __init__(self, ceiling_usd: Decimal = Decimal("5.00")):
        self._ceiling_microusd = _to_microusd(ceiling_usd)
        self._lock = Lock()
        self._months: dict[str, dict[str, int | bool]] = {}
        self._reservations: dict[str, SpendReservation] = {}
        self._settled: dict[str, tuple[SpendReservation, bool]] = {}
        self._gemini_settlements: dict[
            str,
            tuple[object, bool, bool],
        ] = {}

    def reserve(
        self,
        maximum_cost_usd: Decimal,
        now: datetime | None = None,
    ) -> SpendReservation:
        amount = _to_microusd(maximum_cost_usd)
        month = _month_key(now)
        reservation = SpendReservation(uuid4().hex, month, amount)
        with self._lock:
            ledger = self._months.setdefault(
                month,
                {
                    "spent_microusd": 0,
                    "reserved_microusd": 0,
                    "over_budget": False,
                },
            )
            if (
                ledger["over_budget"]
                or ledger["spent_microusd"]
                + ledger["reserved_microusd"]
                + amount
                > self._ceiling_microusd
            ):
                raise AISpendLimitExceeded
            ledger["reserved_microusd"] += amount
            self._reservations[reservation.reservation_id] = reservation
        return reservation

    def settle(
        self,
        reservation: SpendReservation,
        actual_cost_usd: Decimal | None,
    ) -> bool:
        with self._lock:
            stored = self._reservations.get(reservation.reservation_id)
            if stored != reservation:
                settled = self._settled.get(reservation.reservation_id)
                if settled is not None and settled[0] == reservation:
                    return settled[1]
                raise RuntimeError("AI spending reservation is unavailable.")
            ledger = self._months[reservation.month]
            if ledger["reserved_microusd"] < reservation.reserved_microusd:
                raise RuntimeError("AI spending reservation ledger is invalid.")
            actual = (
                reservation.reserved_microusd
                if actual_cost_usd is None
                else _actual_microusd(actual_cost_usd)
            )
            ledger["reserved_microusd"] -= reservation.reserved_microusd
            ledger["spent_microusd"] += actual
            ledger["over_budget"] = (
                ledger.get("over_budget", False)
                or ledger["spent_microusd"] > self._ceiling_microusd
            )
            del self._reservations[reservation.reservation_id]
            result = actual <= reservation.reserved_microusd
            self._settled[reservation.reservation_id] = (reservation, result)
            return result

    def release(self, reservation: SpendReservation) -> None:
        with self._lock:
            stored = self._reservations.pop(reservation.reservation_id, None)
            if stored != reservation:
                raise RuntimeError("AI spending reservation is unavailable.")
            ledger = self._months[reservation.month]
            if ledger["reserved_microusd"] < reservation.reserved_microusd:
                raise RuntimeError("AI spending reservation ledger is invalid.")
            ledger["reserved_microusd"] -= reservation.reserved_microusd


class FirestoreAISpendStore(AISpendStore):
    def __init__(self, settings: Settings):
        self._db = firestore.client(app=firebase_admin_app(settings))
        self._ceiling_microusd = _to_microusd(
            settings.ai_monthly_spend_ceiling_usd
        )

    def reserve(
        self,
        maximum_cost_usd: Decimal,
        now: datetime | None = None,
    ) -> SpendReservation:
        amount = _to_microusd(maximum_cost_usd)
        month = _month_key(now)
        reservation = SpendReservation(uuid4().hex, month, amount)
        month_ref = self._db.collection("medicineInfoAISpending").document(month)
        reservation_ref = month_ref.collection("reservations").document(
            reservation.reservation_id
        )
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def reserve_in_transaction(transaction):
            month_snapshot = month_ref.get(transaction=transaction)
            reservation_snapshot = reservation_ref.get(transaction=transaction)
            if reservation_snapshot.exists:
                raise RuntimeError("Duplicate AI spending reservation.")
            data = _ledger_data(month_snapshot)
            spent = _stored_count(data, "spent_microusd")
            reserved = _stored_count(data, "reserved_microusd")
            if (
                _stored_flag(data, "over_budget")
                or _stored_flag(data, "spent_counter_overflowed")
                or spent + reserved + amount > self._ceiling_microusd
            ):
                raise AISpendLimitExceeded
            transaction.set(
                month_ref,
                {
                    "spent_microusd": spent,
                    "reserved_microusd": reserved + amount,
                    "over_budget": False,
                    "updated_at": _as_utc(now).isoformat(),
                },
                merge=True,
            )
            transaction.set(
                reservation_ref,
                {"reserved_microusd": amount, "status": "reserved"},
            )

        reserve_in_transaction(transaction)
        return reservation

    def settle(
        self,
        reservation: SpendReservation,
        actual_cost_usd: Decimal | None,
    ) -> bool:
        return self._finish(reservation, actual_cost_usd, release=False)

    def release(self, reservation: SpendReservation) -> None:
        self._finish(reservation, None, release=True)

    def _finish(
        self,
        reservation: SpendReservation,
        actual_cost_usd: Decimal | None,
        *,
        release: bool,
    ) -> bool | None:
        month_ref = self._db.collection("medicineInfoAISpending").document(
            reservation.month
        )
        reservation_ref = month_ref.collection("reservations").document(
            reservation.reservation_id
        )
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def finish_in_transaction(transaction):
            month_snapshot = month_ref.get(transaction=transaction)
            reservation_snapshot = reservation_ref.get(transaction=transaction)
            month_data = _ledger_data(month_snapshot)
            reservation_data = reservation_snapshot.to_dict()
            if (
                not release
                and isinstance(reservation_data, Mapping)
                and reservation_data.get("status") == "settled"
            ):
                if (
                    _stored_count(reservation_data, "reserved_microusd")
                    != reservation.reserved_microusd
                    or not isinstance(
                        reservation_data.get(
                            "actual_cost_exceeded_reservation"
                        ),
                        bool,
                    )
                ):
                    raise RuntimeError("AI spending settlement record is invalid.")
                return not reservation_data[
                    "actual_cost_exceeded_reservation"
                ]
            month_update, reservation_update, result = (
                _prepare_firestore_spend_update(
                    month_data,
                    reservation_data,
                    reservation,
                    actual_cost_usd,
                    ceiling_microusd=self._ceiling_microusd,
                    release=release,
                )
            )
            transaction.set(
                month_ref,
                month_update,
                merge=True,
            )
            transaction.set(reservation_ref, reservation_update, merge=True)
            return result

        result = finish_in_transaction(transaction)
        return None if release else result


def calculate_cost_usd(
    *,
    input_tokens: int,
    output_tokens: int,
    input_price_per_million: Decimal,
    output_price_per_million: Decimal,
) -> Decimal:
    if input_tokens < 0 or output_tokens < 0:
        raise ValueError("Token usage cannot be negative.")
    if input_price_per_million <= 0 or output_price_per_million <= 0:
        raise ValueError("Token prices must be positive.")
    input_digits = _integer_decimal_digits(input_tokens)
    output_digits = _integer_decimal_digits(output_tokens)
    input_price_parts = input_price_per_million.as_tuple()
    output_price_parts = output_price_per_million.as_tuple()
    product_digits = max(
        input_digits + len(input_price_parts.digits),
        output_digits + len(output_price_parts.digits),
    )
    product_exponents = (
        input_price_parts.exponent,
        output_price_parts.exponent,
    )
    product_adjusted = max(
        input_digits - 1 + input_price_per_million.adjusted(),
        output_digits - 1 + output_price_per_million.adjusted(),
    )
    addition_digits = product_adjusted - min(product_exponents) + 1
    with localcontext() as context:
        context.prec = max(28, product_digits, addition_digits) + 2
        return (
            Decimal(input_tokens) * input_price_per_million
            + Decimal(output_tokens) * output_price_per_million
        ) / Decimal(1_000_000)


def _to_microusd(value: Decimal) -> int:
    try:
        amount = Decimal(value)
    except (InvalidOperation, TypeError, ValueError) as error:
        raise ValueError("AI spending amounts must be valid decimals.") from error
    if not amount.is_finite() or amount < 0:
        raise ValueError("AI spending amounts must be finite and non-negative.")
    result = _ceil_micro_usd(amount)
    if result > _MAX_LEDGER_INTEGER:
        raise ValueError("AI spending amount exceeds the ledger capacity.")
    return result


def _actual_microusd(value: Decimal) -> int:
    try:
        amount = Decimal(value)
    except (InvalidOperation, TypeError, ValueError) as error:
        raise ValueError("AI spending amounts must be valid decimals.") from error
    if not amount.is_finite() or amount < 0:
        raise ValueError("AI spending amounts must be finite and non-negative.")
    return _ceil_micro_usd(amount)


def _ceil_micro_usd(amount: Decimal) -> int:
    sign, digits, exponent = amount.as_tuple()
    scaled = Decimal((sign, digits, exponent + 6))
    return int(scaled.to_integral_value(rounding=ROUND_CEILING))


def _integer_decimal_digits(value: int) -> int:
    return Decimal(abs(value)).adjusted() + 1 if value else 1


def _exact_integer_representation(value: int) -> tuple[str, int]:
    try:
        return str(value), 10
    except ValueError:
        return format(value, "x"), 16


def _month_key(value: datetime | None) -> str:
    return _as_utc(value).strftime("%Y-%m")


def _as_utc(value: datetime | None) -> datetime:
    current = value or datetime.now(timezone.utc)
    if current.tzinfo is None:
        return current.replace(tzinfo=timezone.utc)
    return current.astimezone(timezone.utc)


def _ledger_data(snapshot) -> Mapping[str, object]:
    if not snapshot.exists:
        return {}
    data = snapshot.to_dict()
    if not isinstance(data, Mapping):
        raise RuntimeError("AI spending ledger is invalid.")
    return data


def _stored_count(data: Mapping[str, object], key: str) -> int:
    value = data.get(key, 0)
    if (
        not isinstance(value, int)
        or isinstance(value, bool)
        or value < 0
        or value > _MAX_LEDGER_INTEGER
    ):
        raise RuntimeError("AI spending ledger is invalid.")
    return value


def _stored_flag(data: Mapping[str, object], key: str) -> bool:
    value = data.get(key, False)
    if not isinstance(value, bool):
        raise RuntimeError("AI spending ledger is invalid.")
    return value


def _prepare_firestore_spend_update(
    month_data: Mapping[str, object],
    reservation_data: object,
    reservation: SpendReservation,
    actual_cost_usd: Decimal | None,
    *,
    ceiling_microusd: int,
    release: bool,
) -> tuple[dict[str, object], dict[str, object], bool | None]:
    if (
        not isinstance(reservation_data, Mapping)
        or reservation_data.get("status") != "reserved"
    ):
        raise RuntimeError("AI spending reservation is unavailable.")
    reserved_amount = _stored_count(reservation_data, "reserved_microusd")
    if reserved_amount != reservation.reserved_microusd:
        raise RuntimeError("AI spending reservation ledger is invalid.")
    spent = _stored_count(month_data, "spent_microusd")
    reserved = _stored_count(month_data, "reserved_microusd")
    if reserved < reserved_amount:
        raise RuntimeError("AI spending reservation ledger is invalid.")

    actual_known = actual_cost_usd is not None
    actual = 0
    if not release:
        actual = (
            reserved_amount
            if actual_cost_usd is None
            else _actual_microusd(actual_cost_usd)
        )
    spent_total = spent + actual
    month_update: dict[str, object] = {
        "spent_microusd": min(spent_total, _MAX_LEDGER_INTEGER),
        "spent_counter_overflowed": (
            _stored_flag(month_data, "spent_counter_overflowed")
            or spent_total > _MAX_LEDGER_INTEGER
        ),
        "over_budget": (
            _stored_flag(month_data, "over_budget")
            or spent_total > ceiling_microusd
        ),
        "reserved_microusd": reserved - reserved_amount,
        "updated_at": datetime.now(timezone.utc).isoformat(),
    }
    reservation_update: dict[str, object] = {
        "status": "released" if release else "settled",
    }
    if not release:
        actual_text, actual_radix = _exact_integer_representation(actual)
        reservation_update.update(
            {
                "actual_cost_known": actual_known,
                "actual_microusd_exact": actual_text,
                "actual_microusd_radix": actual_radix,
                "actual_cost_exceeded_reservation": (
                    actual > reserved_amount
                ),
            }
        )
    result = None if release else actual <= reserved_amount
    return month_update, reservation_update, result
