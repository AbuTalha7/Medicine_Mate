import hashlib
import hmac
import json
import re
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from threading import Lock
from typing import Protocol

from firebase_admin import firestore

from .config import Settings
from .security import firebase_admin_app


_COLLECTION = "medicineInfoAnswerIdempotency"
_KEY_PATTERN = re.compile(r"^[A-Za-z0-9._~-]{8,128}$")
_MAX_ENTRIES_PER_USER = 12
_MAX_RESPONSE_BYTES = 16 * 1024
_ENTRY_TTL = timedelta(hours=24)
_PENDING_EXPIRY = datetime(9999, 12, 31, tzinfo=timezone.utc)


class IdempotencyKeyInvalid(ValueError):
    pass


class IdempotencyConflict(Exception):
    pass


class IdempotencyCapacityExceeded(Exception):
    pass


class AIIdempotencyStore(Protocol):
    def check(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> "IdempotencyDecision": ...

    def claim(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> "IdempotencyDecision": ...

    def complete(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        status_code: int,
        response: Mapping[str, object],
    ) -> None: ...

    def defer_settlement(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        settlement: Mapping[str, object],
    ) -> None: ...

    def abort(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
    ) -> None: ...


@dataclass(frozen=True)
class IdempotencyDecision:
    action: str
    status_code: int | None = None
    response: dict[str, object] | None = None


def validate_idempotency_key(value: str | None) -> str:
    if not isinstance(value, str) or not _KEY_PATTERN.fullmatch(value):
        raise IdempotencyKeyInvalid
    return value


def request_fingerprint(
    value: Mapping[str, object],
    *,
    idempotency_key: str,
) -> str:
    validated_key = validate_idempotency_key(idempotency_key)
    serialized = json.dumps(
        value,
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=False,
    )
    return hmac.new(
        validated_key.encode("ascii"),
        serialized.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


class InMemoryAIIdempotencyStore:
    def __init__(self) -> None:
        self._lock = Lock()
        self._entries: dict[str, list[dict[str, object]]] = {}

    def check(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> IdempotencyDecision:
        current = _as_utc(now)
        with self._lock:
            entries = self._entries.get(user_uid, [])
            active = _active_entries(entries, current)
            self._entries[user_uid] = active
            return _find_decision(active, _key_hash(key), fingerprint)

    def claim(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> IdempotencyDecision:
        current = _as_utc(now)
        key_hash = _key_hash(key)
        with self._lock:
            active = _active_entries(
                self._entries.get(user_uid, []),
                current,
            )
            decision = _find_decision(active, key_hash, fingerprint)
            if decision.action != "new":
                self._entries[user_uid] = active
                return decision
            if len(active) >= _MAX_ENTRIES_PER_USER:
                raise IdempotencyCapacityExceeded
            active.append(_new_entry(key_hash, fingerprint, current))
            self._entries[user_uid] = active
            return IdempotencyDecision("claimed")

    def complete(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        status_code: int,
        response: Mapping[str, object],
    ) -> None:
        response_value = _validated_response(status_code, response)
        key_hash = _key_hash(key)
        with self._lock:
            entries = self._active_or_raise(user_uid, key_hash, fingerprint)
            entry = _find_entry(entries, key_hash)
            _complete_entry(entry, status_code, response_value)

    def defer_settlement(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        settlement: Mapping[str, object],
    ) -> None:
        settlement_value = _validated_settlement(settlement)
        key_hash = _key_hash(key)
        with self._lock:
            entries = self._active_or_raise(user_uid, key_hash, fingerprint)
            entry = _find_entry(entries, key_hash)
            _defer_entry(entry, settlement_value)

    def abort(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
    ) -> None:
        key_hash = _key_hash(key)
        with self._lock:
            entries = self._entries.get(user_uid, [])
            self._entries[user_uid] = [
                entry
                for entry in entries
                if not (
                    entry.get("key_hash") == key_hash
                    and entry.get("request_hash") == fingerprint
                    and entry.get("state") == "in_progress"
                )
            ]

    def _active_or_raise(
        self,
        user_uid: str,
        key_hash: str,
        fingerprint: str,
    ) -> list[dict[str, object]]:
        entries = _active_entries(self._entries.get(user_uid, []), _as_utc(None))
        decision = _find_decision(entries, key_hash, fingerprint)
        if decision.action == "conflict":
            raise IdempotencyConflict
        if decision.action == "new":
            raise RuntimeError("AI idempotency claim is unavailable.")
        self._entries[user_uid] = entries
        return entries


class FirestoreAIIdempotencyStore:
    def __init__(self, settings: Settings):
        self._db = firestore.client(app=firebase_admin_app(settings))

    def check(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> IdempotencyDecision:
        current = _as_utc(now)
        document = self._document(user_uid)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def check_in_transaction(transaction):
            snapshot = document.get(transaction=transaction)
            data = snapshot.to_dict() if snapshot.exists else {}
            if not isinstance(data, Mapping):
                raise RuntimeError("AI idempotency record is invalid.")
            stored_entries = data.get("entries", [])
            entries = _active_entries(stored_entries, current)
            if entries != stored_entries:
                if entries:
                    transaction.set(
                        document,
                        {
                            "entries": entries,
                            "expires_at": max(
                                entry["expires_at"] for entry in entries
                            ),
                            "updated_at": current,
                        },
                        merge=True,
                    )
                else:
                    transaction.delete(document)
            return _find_decision(entries, _key_hash(key), fingerprint)

        return check_in_transaction(transaction)

    def claim(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        now: datetime | None = None,
    ) -> IdempotencyDecision:
        current = _as_utc(now)
        document = self._document(user_uid)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def claim_in_transaction(transaction):
            snapshot = document.get(transaction=transaction)
            data = snapshot.to_dict() if snapshot.exists else {}
            if not isinstance(data, Mapping):
                raise RuntimeError("AI idempotency record is invalid.")
            entries = _active_entries(data.get("entries", []), current)
            decision = _find_decision(entries, _key_hash(key), fingerprint)
            if decision.action != "new":
                return decision
            if len(entries) >= _MAX_ENTRIES_PER_USER:
                raise IdempotencyCapacityExceeded
            entries.append(_new_entry(_key_hash(key), fingerprint, current))
            transaction.set(
                document,
                {
                    "entries": entries,
                    "expires_at": max(
                        entry["expires_at"] for entry in entries
                    ),
                    "updated_at": current,
                },
                merge=True,
            )
            return IdempotencyDecision("claimed")

        return claim_in_transaction(transaction)

    def complete(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        status_code: int,
        response: Mapping[str, object],
    ) -> None:
        response_value = _validated_response(status_code, response)
        key_hash = _key_hash(key)
        document = self._document(user_uid)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def complete_in_transaction(transaction):
            snapshot = document.get(transaction=transaction)
            data = snapshot.to_dict() if snapshot.exists else {}
            if not isinstance(data, Mapping):
                raise RuntimeError("AI idempotency record is invalid.")
            entries = _active_entries(data.get("entries", []), _as_utc(None))
            entry = _find_entry(entries, key_hash)
            if entry is None or entry.get("request_hash") != fingerprint:
                raise RuntimeError("AI idempotency claim is unavailable.")
            _complete_entry(entry, status_code, response_value)
            transaction.set(
                document,
                {
                    "entries": entries,
                    "expires_at": max(
                        candidate["expires_at"] for candidate in entries
                    ),
                    "updated_at": _as_utc(None),
                },
                merge=True,
            )

        complete_in_transaction(transaction)

    def defer_settlement(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
        settlement: Mapping[str, object],
    ) -> None:
        settlement_value = _validated_settlement(settlement)
        key_hash = _key_hash(key)
        document = self._document(user_uid)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def defer_in_transaction(transaction):
            snapshot = document.get(transaction=transaction)
            data = snapshot.to_dict() if snapshot.exists else {}
            if not isinstance(data, Mapping):
                raise RuntimeError("AI idempotency record is invalid.")
            entries = _active_entries(data.get("entries", []), _as_utc(None))
            entry = _find_entry(entries, key_hash)
            if entry is None or entry.get("request_hash") != fingerprint:
                raise RuntimeError("AI idempotency claim is unavailable.")
            _defer_entry(entry, settlement_value)
            transaction.set(
                document,
                {
                    "entries": entries,
                    "expires_at": max(
                        candidate["expires_at"] for candidate in entries
                    ),
                    "updated_at": _as_utc(None),
                },
                merge=True,
            )

        defer_in_transaction(transaction)

    def abort(
        self,
        user_uid: str,
        key: str,
        fingerprint: str,
    ) -> None:
        key_hash = _key_hash(key)
        document = self._document(user_uid)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def abort_in_transaction(transaction):
            snapshot = document.get(transaction=transaction)
            if not snapshot.exists:
                return
            data = snapshot.to_dict()
            if not isinstance(data, Mapping):
                raise RuntimeError("AI idempotency record is invalid.")
            entries = _active_entries(data.get("entries", []), _as_utc(None))
            entry = _find_entry(entries, key_hash)
            if (
                entry is None
                or entry.get("request_hash") != fingerprint
                or entry.get("state") != "in_progress"
            ):
                return
            entries.remove(entry)
            transaction.set(
                document,
                {
                    "entries": entries,
                    "expires_at": max(
                        (candidate["expires_at"] for candidate in entries),
                        default=_as_utc(None),
                    ),
                    "updated_at": _as_utc(None),
                },
                merge=True,
            )

        abort_in_transaction(transaction)

    def _document(self, user_uid: str):
        if not user_uid:
            raise ValueError("A verified user identity is required.")
        owner_hash = hashlib.sha256(user_uid.encode("utf-8")).hexdigest()
        return self._db.collection(_COLLECTION).document(owner_hash)


def _find_decision(
    entries: list[dict[str, object]],
    key_hash: str,
    fingerprint: str,
) -> IdempotencyDecision:
    entry = _find_entry(entries, key_hash)
    if entry is None:
        return IdempotencyDecision("new")
    if entry.get("request_hash") != fingerprint:
        return IdempotencyDecision("conflict")
    if entry.get("state") == "in_progress":
        return IdempotencyDecision("in_progress")
    if entry.get("state") == "completed":
        status_code = entry.get("status_code")
        response = entry.get("response")
        if (
            isinstance(status_code, int)
            and not isinstance(status_code, bool)
            and isinstance(response, Mapping)
        ):
            return IdempotencyDecision(
                "replay",
                status_code,
                dict(response),
            )
    if entry.get("state") == "settlement_pending":
        settlement = entry.get("settlement")
        if isinstance(settlement, Mapping):
            return IdempotencyDecision(
                "settlement_pending",
                response=dict(settlement),
            )
    raise RuntimeError("AI idempotency record is invalid.")


def _find_entry(
    entries: list[dict[str, object]],
    key_hash: str,
) -> dict[str, object] | None:
    return next(
        (
            entry
            for entry in entries
            if entry.get("key_hash") == key_hash
        ),
        None,
    )


def _active_entries(
    value: object,
    now: datetime,
) -> list[dict[str, object]]:
    if not isinstance(value, list):
        raise RuntimeError("AI idempotency record is invalid.")
    entries: list[dict[str, object]] = []
    for candidate in value:
        if not isinstance(candidate, Mapping):
            raise RuntimeError("AI idempotency record is invalid.")
        entry = dict(candidate)
        expiry = entry.get("expires_at")
        if not isinstance(expiry, datetime):
            raise RuntimeError("AI idempotency record is invalid.")
        if _as_utc(expiry) > now:
            entries.append(entry)
    return entries


def _new_entry(
    key_hash: str,
    fingerprint: str,
    now: datetime,
) -> dict[str, object]:
    return {
        "key_hash": key_hash,
        "request_hash": fingerprint,
        "state": "in_progress",
        "created_at": now,
        "expires_at": now + _ENTRY_TTL,
        "status_code": None,
        "response": None,
    }


def _complete_entry(
    entry: dict[str, object],
    status_code: int,
    response: dict[str, object],
) -> None:
    if entry.get("state") == "completed":
        if (
            entry.get("status_code") == status_code
            and entry.get("response") == response
        ):
            return
        raise RuntimeError("AI idempotency key was already completed.")
    if entry.get("state") not in {"in_progress", "settlement_pending"}:
        raise RuntimeError("AI idempotency claim is unavailable.")
    entry.pop("settlement", None)
    entry.update(
        {
            "state": "completed",
            "status_code": status_code,
            "response": response,
            "expires_at": _as_utc(None) + _ENTRY_TTL,
        }
    )


def _defer_entry(
    entry: dict[str, object],
    settlement: dict[str, object],
) -> None:
    if entry.get("state") == "settlement_pending":
        if entry.get("settlement") == settlement:
            return
        raise RuntimeError("AI settlement recovery data was already recorded.")
    if entry.get("state") != "in_progress":
        raise RuntimeError("AI idempotency claim is unavailable.")
    entry.update(
        {
            "state": "settlement_pending",
            "settlement": settlement,
            "expires_at": _PENDING_EXPIRY,
        }
    )


def _validated_response(
    status_code: int,
    response: Mapping[str, object],
) -> dict[str, object]:
    if not 100 <= status_code <= 599 or not isinstance(response, Mapping):
        raise ValueError("AI idempotency response is invalid.")
    response_value = dict(response)
    try:
        serialized = json.dumps(
            response_value,
            separators=(",", ":"),
            ensure_ascii=False,
        ).encode("utf-8")
    except (TypeError, ValueError) as error:
        raise ValueError("AI idempotency response is invalid.") from error
    if len(serialized) > _MAX_RESPONSE_BYTES:
        raise ValueError("AI idempotency response exceeds its storage limit.")
    return response_value


def _validated_settlement(
    settlement: Mapping[str, object],
) -> dict[str, object]:
    if not isinstance(settlement, Mapping):
        raise ValueError("AI settlement recovery data is invalid.")
    settlement_value = dict(settlement)
    try:
        serialized = json.dumps(
            settlement_value,
            separators=(",", ":"),
            ensure_ascii=False,
        ).encode("utf-8")
    except (TypeError, ValueError) as error:
        raise ValueError("AI settlement recovery data is invalid.") from error
    if len(serialized) > _MAX_RESPONSE_BYTES:
        raise ValueError("AI settlement recovery data exceeds its storage limit.")
    return settlement_value


def _key_hash(key: str) -> str:
    return hashlib.sha256(validate_idempotency_key(key).encode("ascii")).hexdigest()


def _as_utc(value: datetime | None) -> datetime:
    current = value or datetime.now(timezone.utc)
    if current.tzinfo is None:
        return current.replace(tzinfo=timezone.utc)
    return current.astimezone(timezone.utc)
