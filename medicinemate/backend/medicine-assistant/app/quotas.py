from datetime import datetime, timezone
from threading import Lock
from collections.abc import Mapping

from firebase_admin import firestore

from .config import (
    DAILY_IMAGE_ANALYSIS_LIMIT,
    DAILY_USER_LIMIT,
    MONTHLY_GLOBAL_LIMIT,
    MONTHLY_USER_LIMIT,
    Settings,
)
from .security import firebase_admin_app


class QuotaExceeded(Exception):
    pass


class RequestQuotaStore:
    def reserve(self, uid: str, now: datetime | None = None) -> None:
        raise NotImplementedError


class ImageRequestQuotaStore:
    def reserve(self, uid: str, now: datetime | None = None) -> None:
        raise NotImplementedError


class InMemoryImageRequestQuotaStore(ImageRequestQuotaStore):
    def __init__(self) -> None:
        self._lock = Lock()
        self._daily: dict[tuple[str, str], int] = {}

    def reserve(self, uid: str, now: datetime | None = None) -> None:
        day = _as_utc(now).date().isoformat()
        key = (uid, day)
        with self._lock:
            count = self._daily.get(key, 0)
            if count >= DAILY_IMAGE_ANALYSIS_LIMIT:
                raise QuotaExceeded
            self._daily[key] = count + 1


class FirestoreImageRequestQuotaStore(ImageRequestQuotaStore):
    def __init__(self, settings: Settings):
        self._db = firestore.client(app=firebase_admin_app(settings))

    def reserve(self, uid: str, now: datetime | None = None) -> None:
        current = _as_utc(now)
        day = current.date().isoformat()
        quota_ref = (
            self._db.collection("medicineInfoImageUsage")
            .document(uid)
            .collection("days")
            .document(day)
        )
        transaction = self._db.transaction(max_attempts=10)

        @firestore.transactional
        def reserve_in_transaction(transaction):
            snapshot = quota_ref.get(transaction=transaction)
            count = _request_count(snapshot)
            if count >= DAILY_IMAGE_ANALYSIS_LIMIT:
                raise QuotaExceeded
            transaction.set(
                quota_ref,
                {
                    "request_count": count + 1,
                    "updated_at": current.isoformat(),
                },
                merge=True,
            )

        reserve_in_transaction(transaction)


class InMemoryRequestQuotaStore(RequestQuotaStore):
    """Test-only quota store. The running service never selects this store."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._daily: dict[tuple[str, str], int] = {}
        self._monthly: dict[tuple[str, str], int] = {}
        self._global: dict[str, int] = {}

    def reserve(self, uid: str, now: datetime | None = None) -> None:
        current = _as_utc(now)
        day = current.date().isoformat()
        month = current.strftime("%Y-%m")
        daily_key = (uid, day)
        monthly_key = (uid, month)
        with self._lock:
            if (
                self._daily.get(daily_key, 0) >= DAILY_USER_LIMIT
                or self._monthly.get(monthly_key, 0) >= MONTHLY_USER_LIMIT
                or self._global.get(month, 0) >= MONTHLY_GLOBAL_LIMIT
            ):
                raise QuotaExceeded
            self._daily[daily_key] = self._daily.get(daily_key, 0) + 1
            self._monthly[monthly_key] = self._monthly.get(monthly_key, 0) + 1
            self._global[month] = self._global.get(month, 0) + 1


class FirestoreRequestQuotaStore(RequestQuotaStore):
    def __init__(self, settings: Settings):
        self._db = firestore.client(app=firebase_admin_app(settings))

    def reserve(self, uid: str, now: datetime | None = None) -> None:
        current = _as_utc(now)
        day = current.date().isoformat()
        month = current.strftime("%Y-%m")
        user_root = self._db.collection("medicineInfoUsage").document(uid)
        daily_ref = user_root.collection("days").document(day)
        monthly_ref = user_root.collection("months").document(month)
        global_ref = self._db.collection("medicineInfoGlobalUsage").document(month)
        transaction = self._db.transaction(max_attempts=5)

        @firestore.transactional
        def reserve_in_transaction(transaction):
            daily_snapshot = daily_ref.get(transaction=transaction)
            monthly_snapshot = monthly_ref.get(transaction=transaction)
            global_snapshot = global_ref.get(transaction=transaction)
            daily_count = _request_count(daily_snapshot)
            monthly_count = _request_count(monthly_snapshot)
            global_count = _request_count(global_snapshot)
            if (
                daily_count >= DAILY_USER_LIMIT
                or monthly_count >= MONTHLY_USER_LIMIT
                or global_count >= MONTHLY_GLOBAL_LIMIT
            ):
                raise QuotaExceeded

            updated_at = current.isoformat()
            transaction.set(
                daily_ref,
                {"request_count": daily_count + 1, "updated_at": updated_at},
            )
            transaction.set(
                monthly_ref,
                {"request_count": monthly_count + 1, "updated_at": updated_at},
            )
            transaction.set(
                global_ref,
                {"request_count": global_count + 1, "updated_at": updated_at},
            )

        reserve_in_transaction(transaction)


def _request_count(snapshot) -> int:
    if not snapshot.exists:
        return 0
    data = snapshot.to_dict()
    if not isinstance(data, Mapping):
        raise RuntimeError("Stored request quota is invalid.")
    value = data.get("request_count")
    if not isinstance(value, int) or value < 0:
        raise RuntimeError("Stored request quota is invalid.")
    return value


def _as_utc(value: datetime | None) -> datetime:
    current = value or datetime.now(timezone.utc)
    if current.tzinfo is None:
        return current.replace(tzinfo=timezone.utc)
    return current.astimezone(timezone.utc)
