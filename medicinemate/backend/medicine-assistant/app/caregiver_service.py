import hashlib
import secrets
import uuid
from collections.abc import Mapping
from datetime import datetime, timedelta, timezone
from typing import Protocol

from fastapi import HTTPException, status
from firebase_admin import firestore
from google.api_core.exceptions import GoogleAPIError, NotFound
from google.cloud.firestore_v1 import transactional

from .caregiver_models import (
    CaregiverPermission,
    CaregiverAuditEventResponse,
    CreatedInvitationResponse,
    InvitationDocument,
    InvitationPreviewResponse,
    InvitationResponse,
    InvitationStatus,
    PermissionSet,
    RelationshipResponse,
    RelationshipStatus,
)
from .config import EMULATOR_RUNTIME_MODE, RENDER_FREE_RUNTIME_MODE, Settings
from .caregiver_push import (
    CaregiverPushSender,
    NoopCaregiverPushSender,
    caregiver_push_event_text,
    push_event_fingerprint,
)
from .security import firebase_admin_app


CONSENT_VERSION = "caregiver-consent-v1"
INVITATION_TTL = timedelta(days=7)
INVITATION_RATE_LIMIT = 5
MAX_RELATIONSHIPS = 100
MAX_MEDICINES = 250
MAX_DOSE_RECORDS = 500
MAX_APPOINTMENTS = 100
MAX_PRESCRIPTIONS = 100
MAX_REPORTS = 100
MAX_WELLNESS_DAYS = 30
MAX_DOCUMENT_BYTES = 10 * 1024 * 1024
_INVITATION_UNAVAILABLE = HTTPException(
    status_code=status.HTTP_404_NOT_FOUND,
    detail="unavailable",
)


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode("ascii")).hexdigest()


def _parse_datetime(value: object) -> datetime | None:
    if isinstance(value, datetime):
        parsed = value
    elif isinstance(value, str):
        try:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            return None
    else:
        return None
    return parsed.replace(tzinfo=timezone.utc) if parsed.tzinfo is None else parsed.astimezone(timezone.utc)


def _is_wellness_date_key(value: object) -> bool:
    if not isinstance(value, str):
        return False
    try:
        return datetime.strptime(value, "%Y-%m-%d").strftime("%Y-%m-%d") == value
    except ValueError:
        return False


def _bounded_integer(value: object, maximum: int) -> int | None:
    if (
        isinstance(value, bool)
        or not isinstance(value, int)
        or value < 0
        or value > maximum
    ):
        return None
    return value


class CaregiverRepository(Protocol):
    def create_invitation(self, invitation: Mapping[str, object]) -> None: ...

    def find_invitation(self, token_hash: str) -> dict[str, object] | None: ...

    def mark_invitation_expired(self, invitation_id: str, now: datetime) -> None: ...

    def accept_invitation(
        self, token_hash: str, caregiver_uid: str, now: datetime
    ) -> dict[str, object] | None: ...

    def decline_invitation(
        self, token_hash: str, caregiver_uid: str, now: datetime
    ) -> dict[str, object] | None: ...

    def list_patient_relationships(self, patient_uid: str) -> list[dict[str, object]]: ...

    def list_patient_invitations(self, patient_uid: str) -> list[dict[str, object]]: ...

    def list_caregiver_relationships(self, caregiver_uid: str) -> list[dict[str, object]]: ...

    def get_relationship(self, relationship_id: str) -> dict[str, object] | None: ...

    def get_invitation_by_relationship_id(
        self, relationship_id: str
    ) -> dict[str, object] | None: ...

    def update_permissions(
        self, relationship_id: str, patient_uid: str,
        permissions: PermissionSet, now: datetime,
    ) -> dict[str, object] | None: ...

    def revoke_relationship(
        self, relationship_id: str, patient_uid: str, now: datetime
    ) -> bool: ...

    def remove_relationship(
        self, relationship_id: str, caregiver_uid: str, now: datetime
    ) -> bool: ...

    def revoke_invitation(
        self, invitation_id: str, patient_uid: str, now: datetime
    ) -> bool: ...

    def list_audit(self, relationship_id: str) -> list[dict[str, object]]: ...

    def patient_display_name(self, patient_uid: str) -> str | None: ...

    def is_account_deleting(self, user_uid: str) -> bool: ...

    def list_user_records(
        self, patient_uid: str, collection_name: str, limit: int
    ) -> list[dict[str, object]]: ...

    def get_user_record(
        self, patient_uid: str, collection_name: str, record_id: str
    ) -> dict[str, object] | None: ...

    def download_private_document(
        self, patient_uid: str, storage_path: str
    ) -> tuple[bytes, str, str] | None: ...

    def cleanup_user(self, user_uid: str, *, clear_health_data: bool) -> tuple[int, int]: ...

    def register_push_device(
        self, user_uid: str, token: str, platform: str, now: datetime
    ) -> bool: ...

    def unregister_push_device(self, user_uid: str, token: str) -> bool: ...

    def list_push_tokens(self, user_uid: str) -> tuple[str, ...]: ...

    def claim_push_event(
        self,
        event_fingerprint: str,
        event: Mapping[str, object],
    ) -> bool: ...

    def record_push_delivery(
        self,
        event_fingerprint: str,
        delivery: Mapping[str, object],
    ) -> None: ...

    def cleanup_push_devices(self, user_uid: str) -> int: ...

class FirestoreCaregiverRepository:
    """Admin-only store; all client access to its collections is denied by rules."""

    def __init__(self, settings: Settings):
        self._settings = settings
        self._client = None

    @property
    def _db(self):
        if self._client is None:
            self._client = firestore.client(app=firebase_admin_app(self._settings))
        return self._client

    @property
    def _relationships(self):
        return self._db.collection("caregiverRelationships")

    @property
    def _invitations(self):
        return self._db.collection("caregiverInvitations")

    @property
    def _audit(self):
        return self._db.collection("caregiverAuditEvents")

    def create_invitation(self, invitation: Mapping[str, object]) -> None:
        invitation_ref = self._invitations.document(str(invitation["id"]))
        audit_ref = self._audit.document()
        patient_uid = str(invitation["patient_uid"])
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            rate_ref = self._rate_ref(patient_uid, invitation["created_at"])
            rate_snapshot = _transaction_document(tx, rate_ref)
            rate_count = int(
                ((rate_snapshot.to_dict() if rate_snapshot is not None else {}) or {})
                .get("count", 0)
            )
            if rate_count >= INVITATION_RATE_LIMIT:
                raise InvitationRateLimited
            profile_ref = self._db.collection("users").document(patient_uid)
            lock_ref = self._db.collection("accountDeletionLocks").document(patient_uid)
            profile = _transaction_document(tx, profile_ref)
            lock = _transaction_document(tx, lock_ref)
            if (
                (profile is not None and profile.exists
                 and (profile.to_dict() or {}).get("accountDeletionPending") is True)
                or (lock is not None and lock.exists)
            ):
                raise InvitationUnavailable
            tx.set(rate_ref, {"count": rate_count + 1})
            tx.create(invitation_ref, dict(invitation))
            tx.create(
                audit_ref,
                self._audit_data(
                    patient_uid,
                    str(invitation["relationship_id"]),
                    "invitation_created",
                    invitation["created_at"],
                ),
            )

        commit(transaction)

    def find_invitation(self, token_hash: str) -> dict[str, object] | None:
        matches = list(
            self._invitations.where("token_hash", "==", token_hash).limit(1).stream()
        )
        return _document_data(matches[0]) if matches else None

    def get_invitation_by_relationship_id(
        self, relationship_id: str
    ) -> dict[str, object] | None:
        matches = list(
            self._invitations.where(
                "relationship_id", "==", relationship_id
            ).limit(1).stream()
        )
        return _document_data(matches[0]) if matches else None

    def mark_invitation_expired(self, invitation_id: str, now: datetime) -> None:
        reference = self._invitations.document(invitation_id)
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            if snapshot is None or not snapshot.exists:
                return
            data = snapshot.to_dict() or {}
            if data.get("status") != InvitationStatus.PENDING.value:
                return
            tx.update(reference, {
                "status": InvitationStatus.EXPIRED.value,
                "token_hash": None,
            })
            event_ref = self._audit.document()
            tx.create(
                event_ref,
                self._audit_data(
                    str(data["patient_uid"]),
                    str(data["relationship_id"]),
                    "invitation_expired",
                    now,
                ),
            )

        commit(transaction)

    def accept_invitation(
        self, token_hash: str, caregiver_uid: str, now: datetime
    ) -> dict[str, object] | None:
        invitation = self.find_invitation(token_hash)
        if invitation is None:
            return None
        invitation_id = str(invitation["id"])
        invitation_ref = self._invitations.document(invitation_id)
        relationship_ref = self._relationships.document(str(invitation["relationship_id"]))
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, invitation_ref)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if (
                current is not None
                and current.get("status") == InvitationStatus.PENDING.value
                and current.get("token_hash") == token_hash
                and (_parse_datetime(current.get("expires_at")) is None
                     or now >= _parse_datetime(current.get("expires_at")))
            ):
                tx.update(invitation_ref, {
                    "status": InvitationStatus.EXPIRED.value,
                    "token_hash": None,
                })
                tx.create(
                    event_ref,
                    self._audit_data(
                        str(current["patient_uid"]),
                        str(current["relationship_id"]),
                        "invitation_expired",
                        now,
                    ),
                )
                return None
            if not self._invitation_is_usable(current, token_hash, caregiver_uid, now):
                return None
            patient_uid = str(current["patient_uid"])
            profile_ref = self._db.collection("users").document(patient_uid)
            lock_ref = self._db.collection("accountDeletionLocks").document(patient_uid)
            profile = _transaction_document(tx, profile_ref)
            lock = _transaction_document(tx, lock_ref)
            if (
                (profile is not None and profile.exists
                 and (profile.to_dict() or {}).get("accountDeletionPending") is True)
                or (lock is not None and lock.exists)
            ):
                return None
            duplicate_query = self._relationships.where(
                "patient_uid", "==", patient_uid
            ).limit(MAX_RELATIONSHIPS)
            duplicate_records = [
                item for item in tx.get(duplicate_query)
                if (item.to_dict() or {}).get("caregiver_uid") == caregiver_uid
                and (item.to_dict() or {}).get("status") == RelationshipStatus.ACTIVE.value
            ]
            if duplicate_records:
                return None

            permissions = dict(current["permissions"])
            consent = {
                "patient_uid": patient_uid,
                "caregiver_uid": caregiver_uid,
                "permissions": permissions,
                "consent_at": current["created_at"],
                "consent_version": CONSENT_VERSION,
                "revoked_at": None,
            }
            relationship = {
                "id": str(current["relationship_id"]),
                "patient_uid": patient_uid,
                "caregiver_uid": caregiver_uid,
                "relation": str(current["relation"]),
                "status": RelationshipStatus.ACTIVE.value,
                "permissions": permissions,
                "created_at": current["created_at"],
                "accepted_at": now,
                "revoked_at": None,
                "expires_at": None,
                "last_updated_at": now,
                "consent": consent,
                "invitation_id": invitation_id,
            }
            tx.create(relationship_ref, relationship)
            tx.update(invitation_ref, {
                "status": InvitationStatus.ACCEPTED.value,
                "consumed_at": now,
                "caregiver_uid": caregiver_uid,
                "token_hash": None,
            })
            tx.create(
                event_ref,
                self._audit_data(
                    caregiver_uid,
                    str(current["relationship_id"]),
                    "invitation_accepted",
                    now,
                ),
            )
            return relationship

        return commit(transaction)

    @staticmethod
    def _invitation_is_usable(
        data: dict[str, object] | None,
        token_hash: str,
        caregiver_uid: str,
        now: datetime,
    ) -> bool:
        if data is None or data.get("status") != InvitationStatus.PENDING.value:
            return False
        if data.get("token_hash") != token_hash:
            return False
        if data.get("patient_uid") == caregiver_uid:
            return False
        expiry = _parse_datetime(data.get("expires_at"))
        return expiry is not None and now < expiry

    def decline_invitation(
        self, token_hash: str, caregiver_uid: str, now: datetime
    ) -> dict[str, object] | None:
        invitation = self.find_invitation(token_hash)
        if invitation is None:
            return None
        reference = self._invitations.document(str(invitation["id"]))
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if not self._invitation_is_usable(current, token_hash, caregiver_uid, now):
                return None
            tx.update(reference, {
                "status": InvitationStatus.DECLINED.value,
                "consumed_at": now,
                "caregiver_uid": caregiver_uid,
                "token_hash": None,
            })
            tx.create(
                event_ref,
                self._audit_data(
                    caregiver_uid,
                    str(current["relationship_id"]),
                    "invitation_declined",
                    now,
                ),
            )
            return {
                **current,
                "status": InvitationStatus.DECLINED.value,
                "consumed_at": now,
                "caregiver_uid": caregiver_uid,
                "token_hash": None,
            }

        return commit(transaction)

    def list_patient_relationships(self, patient_uid: str) -> list[dict[str, object]]:
        return _query_documents(
            self._relationships.where("patient_uid", "==", patient_uid)
            .limit(MAX_RELATIONSHIPS)
        )

    def list_patient_invitations(self, patient_uid: str) -> list[dict[str, object]]:
        return _query_documents(
            self._invitations.where("patient_uid", "==", patient_uid)
            .limit(MAX_RELATIONSHIPS)
        )

    def list_caregiver_relationships(self, caregiver_uid: str) -> list[dict[str, object]]:
        return _query_documents(
            self._relationships.where("caregiver_uid", "==", caregiver_uid)
            .limit(MAX_RELATIONSHIPS)
        )

    def get_relationship(self, relationship_id: str) -> dict[str, object] | None:
        snapshot = self._relationships.document(relationship_id).get()
        return _document_data(snapshot) if snapshot.exists else None

    def update_permissions(
        self,
        relationship_id: str,
        patient_uid: str,
        permissions: PermissionSet,
        now: datetime,
    ) -> dict[str, object] | None:
        reference = self._relationships.document(relationship_id)
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if not self._patient_can_manage(current, patient_uid, now):
                return None
            profile_ref = self._db.collection("users").document(patient_uid)
            lock_ref = self._db.collection("accountDeletionLocks").document(patient_uid)
            profile = _transaction_document(tx, profile_ref)
            lock = _transaction_document(tx, lock_ref)
            if (
                (profile is not None and profile.exists
                 and (profile.to_dict() or {}).get("accountDeletionPending") is True)
                or (lock is not None and lock.exists)
            ):
                return None
            previous = current.get("permissions", {})
            updated = permissions.model_dump()
            previous_enabled = {
                key for key, value in previous.items() if value is True
            }
            next_enabled = {
                key for key, value in updated.items() if value is True
            }
            granted = next_enabled - previous_enabled
            revoked = previous_enabled - next_enabled
            if not granted and not revoked:
                return current
            consent = {
                "patient_uid": patient_uid,
                "caregiver_uid": current["caregiver_uid"],
                "permissions": updated,
                "consent_at": now,
                "consent_version": CONSENT_VERSION,
                "revoked_at": None,
            }
            tx.update(reference, {
                "permissions": updated,
                "consent": consent,
                "last_updated_at": now,
            })
            if granted:
                tx.create(
                    event_ref,
                    self._audit_data(
                        patient_uid,
                        relationship_id,
                        "permissions_granted",
                        now,
                        {key: True for key in granted},
                    ),
                )
            if revoked:
                revoke_event_ref = self._audit.document()
                tx.create(
                    revoke_event_ref,
                    self._audit_data(
                        patient_uid,
                        relationship_id,
                        "permissions_revoked",
                        now,
                        {key: False for key in revoked},
                    ),
                )
            return {**current, "permissions": updated, "consent": consent, "last_updated_at": now}

        return commit(transaction)

    def revoke_relationship(
        self, relationship_id: str, patient_uid: str, now: datetime
    ) -> bool:
        reference = self._relationships.document(relationship_id)
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if current is None or current.get("patient_uid") != patient_uid:
                return False
            if current.get("status") in {
                RelationshipStatus.REVOKED.value,
                RelationshipStatus.EXPIRED.value,
            }:
                return True
            empty_permissions = PermissionSet().model_dump()
            consent = dict(current.get("consent", {}))
            consent.update({
                "permissions": empty_permissions,
                "revoked_at": now,
            })
            invitation_ref = None
            invitation = None
            invitation_id = current.get("invitation_id")
            if isinstance(invitation_id, str):
                invitation_ref = self._invitations.document(invitation_id)
                invitation = _transaction_document(tx, invitation_ref)
            tx.update(reference, {
                "status": RelationshipStatus.REVOKED.value,
                "permissions": empty_permissions,
                "revoked_at": now,
                "last_updated_at": now,
                "consent": consent,
            })
            if invitation_ref is not None and invitation is not None and invitation.exists:
                tx.update(invitation_ref, {"token_hash": None})
            tx.create(
                event_ref,
                self._audit_data(
                    patient_uid, relationship_id, "relationship_revoked", now
                ),
            )
            return True

        return commit(transaction)

    def remove_relationship(
        self, relationship_id: str, caregiver_uid: str, now: datetime
    ) -> bool:
        reference = self._relationships.document(relationship_id)
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if current is None or current.get("caregiver_uid") != caregiver_uid:
                return False
            if current.get("status") in {
                RelationshipStatus.REVOKED.value,
                RelationshipStatus.EXPIRED.value,
            }:
                return True
            empty_permissions = PermissionSet().model_dump()
            consent = dict(current.get("consent", {}))
            consent.update({
                "permissions": empty_permissions,
                "revoked_at": now,
            })
            invitation = None
            invitation_ref = None
            invitation_id = current.get("invitation_id")
            if isinstance(invitation_id, str):
                invitation_ref = self._invitations.document(invitation_id)
                invitation = _transaction_document(tx, invitation_ref)
            tx.update(reference, {
                "status": RelationshipStatus.REVOKED.value,
                "permissions": empty_permissions,
                "revoked_at": now,
                "last_updated_at": now,
                "consent": consent,
            })
            if invitation is not None and invitation.exists:
                tx.update(invitation_ref, {"token_hash": None})
            tx.create(
                event_ref,
                self._audit_data(
                    caregiver_uid, relationship_id, "relationship_revoked", now
                ),
            )
            return True

        return commit(transaction)

    def revoke_invitation(
        self, invitation_id: str, patient_uid: str, now: datetime
    ) -> bool:
        reference = self._invitations.document(invitation_id)
        event_ref = self._audit.document()
        transaction = self._db.transaction()

        @transactional
        def commit(tx):
            snapshot = _transaction_document(tx, reference)
            current = snapshot.to_dict() if snapshot is not None and snapshot.exists else None
            if current is None or current.get("patient_uid") != patient_uid:
                return False
            if current.get("status") != InvitationStatus.PENDING.value:
                return False
            tx.update(reference, {
                "status": InvitationStatus.REVOKED.value,
                "revoked_at": now,
                "token_hash": None,
            })
            tx.create(
                event_ref,
                self._audit_data(
                    patient_uid, str(current["relationship_id"]),
                    "invitation_revoked", now,
                ),
            )
            return True

        return commit(transaction)

    def list_audit(self, relationship_id: str) -> list[dict[str, object]]:
        events = _query_documents(
            self._audit.where("relationship_id", "==", relationship_id).limit(200)
        )
        return sorted(
            events,
            key=lambda event: _parse_datetime(event.get("occurred_at")) or datetime.min.replace(tzinfo=timezone.utc),
        )

    def patient_display_name(self, patient_uid: str) -> str | None:
        snapshot = self._db.collection("users").document(patient_uid).get()
        if not snapshot.exists:
            return None
        value = (snapshot.to_dict() or {}).get("name")
        if not isinstance(value, str) or not value.strip():
            return "MedicineMate user"
        return value.strip()[:80]

    def is_account_deleting(self, user_uid: str) -> bool:
        profile = self._db.collection("users").document(user_uid).get()
        lock = self._db.collection("accountDeletionLocks").document(user_uid).get()
        return (
            (profile.exists and (profile.to_dict() or {}).get("accountDeletionPending") is True)
            or lock.exists
        )

    def list_user_records(
        self,
        patient_uid: str,
        collection_name: str,
        limit: int,
    ) -> list[dict[str, object]]:
        allowed = {
            "medicines",
            "doseLogs",
            "appointments",
            "prescriptions",
            "healthReports",
            "wellnessDays",
        }
        if collection_name not in allowed:
            return []
        query = self._db.collection("users").document(patient_uid).collection(
            collection_name
        )
        if collection_name == "wellnessDays":
            query = query.order_by("dateKey", direction="DESCENDING")
        return _query_documents(query.limit(limit))

    def get_user_record(
        self, patient_uid: str, collection_name: str, record_id: str
    ) -> dict[str, object] | None:
        if collection_name not in {"prescriptions", "healthReports"}:
            return None
        snapshot = (
            self._db.collection("users")
            .document(patient_uid)
            .collection(collection_name)
            .document(record_id)
            .get()
        )
        return _document_data(snapshot) if snapshot.exists else None

    def download_private_document(
        self,
        patient_uid: str,
        storage_path: str,
    ) -> tuple[bytes, str, str] | None:
        if not storage_path.startswith(
            f"users/{patient_uid}/prescriptions/"
        ) and not storage_path.startswith(f"users/{patient_uid}/healthReports/"):
            return None
        if ".." in storage_path.split("/") or len(storage_path) > 512:
            return None
        bucket_name = self._settings.storage_bucket
        if not bucket_name:
            return None
        if self._settings.runtime_mode == EMULATOR_RUNTIME_MODE:
            host = self._settings.storage_emulator_host or ""
            if not _is_local_emulator_host(host):
                return None
            import os

            os.environ["STORAGE_EMULATOR_HOST"] = (
                host if "://" in host else f"http://{host}"
            )
        elif self._settings.runtime_mode != RENDER_FREE_RUNTIME_MODE:
            return None
        try:
            from firebase_admin import storage

            bucket = storage.bucket(
                name=bucket_name,
                app=firebase_admin_app(self._settings),
            )
            blob = bucket.blob(storage_path)
            blob.reload()
            if blob.size is None or blob.size > MAX_DOCUMENT_BYTES:
                return None
            data = blob.download_as_bytes(
                start=0,
                end=MAX_DOCUMENT_BYTES - 1,
            )
            if not data or len(data) > MAX_DOCUMENT_BYTES:
                return None
            content_type = blob.content_type or "application/octet-stream"
            if content_type not in {"application/pdf", "image/jpeg", "image/png"}:
                return None
            filename = storage_path.rsplit("/", 1)[-1]
            return data, content_type, filename
        except NotFound:
            return None
        except GoogleAPIError as error:
            raise HTTPException(503, detail="resource_unavailable") from error

    def cleanup_user(
        self, user_uid: str, *, clear_health_data: bool
    ) -> tuple[int, int]:
        now = _utc_now()
        relationships = self._relationships.where(
            "patient_uid", "==", user_uid
        ).limit(MAX_RELATIONSHIPS).stream()
        if not clear_health_data:
            relationships = list(relationships) + list(
                self._relationships.where(
                    "caregiver_uid", "==", user_uid
                ).limit(MAX_RELATIONSHIPS).stream()
            )
        relationship_records = {}
        for snapshot in relationships:
            relationship_records[snapshot.id] = (snapshot.reference, snapshot.to_dict() or {})

        invitations = list(
            self._invitations.where("patient_uid", "==", user_uid)
            .limit(MAX_RELATIONSHIPS)
            .stream()
        )
        relationship_count = 0
        invitation_count = 0
        batch = self._db.batch()
        for relationship_id, (reference, data) in relationship_records.items():
            if data.get("status") in {
                RelationshipStatus.REVOKED.value,
                RelationshipStatus.EXPIRED.value,
            }:
                continue
            consent = dict(data.get("consent", {}))
            consent.update({
                "permissions": PermissionSet().model_dump(),
                "revoked_at": now,
            })
            batch.update(reference, {
                "status": RelationshipStatus.REVOKED.value,
                "permissions": PermissionSet().model_dump(),
                "revoked_at": now,
                "last_updated_at": now,
                "consent": consent,
            })
            audit_ref = self._audit.document()
            batch.set(
                audit_ref,
                self._audit_data(
                    user_uid, relationship_id, "relationship_revoked", now
                ),
            )
            relationship_count += 1
        for snapshot in invitations:
            data = snapshot.to_dict() or {}
            if data.get("status") != InvitationStatus.PENDING.value:
                continue
            batch.update(snapshot.reference, {
                "status": InvitationStatus.REVOKED.value,
                "revoked_at": now,
                "token_hash": None,
            })
            audit_ref = self._audit.document()
            batch.set(
                audit_ref,
                self._audit_data(
                    user_uid,
                    str(data.get("relationship_id", snapshot.id)),
                    "invitation_revoked",
                    now,
                ),
            )
            invitation_count += 1
        if relationship_count or invitation_count:
            batch.commit()
        return relationship_count, invitation_count

    def register_push_device(
        self, user_uid: str, token: str, platform: str, now: datetime
    ) -> bool:
        if not 20 <= len(token) <= 4096 or "/" in token:
            return False
        reference = (
            self._db.collection("users")
            .document(user_uid)
            .collection("devices")
            .document(token)
        )
        reference.set({
            "installationId": token,
            "updatedAt": now,
            "platform": platform,
            "pushEnabled": True,
        })
        return True

    def unregister_push_device(self, user_uid: str, token: str) -> bool:
        if not 20 <= len(token) <= 4096:
            return False
        reference = (
            self._db.collection("users")
            .document(user_uid)
            .collection("devices")
            .document(token)
        )
        if not reference.get().exists:
            return True
        reference.delete()
        return True

    def list_push_tokens(self, user_uid: str) -> tuple[str, ...]:
        snapshots = (
            self._db.collection("users")
            .document(user_uid)
            .collection("devices")
            .stream()
        )
        tokens: list[str] = []
        for snapshot in snapshots:
            data = snapshot.to_dict() or {}
            token = str(data.get("installationId") or snapshot.id)
            if data.get("pushEnabled", True) is not True:
                continue
            if (
                20 <= len(token) <= 4096
                and "/" not in token
                and "\n" not in token
                and "\r" not in token
            ):
                tokens.append(token)
        return tuple(dict.fromkeys(tokens))

    def claim_push_event(
        self,
        event_fingerprint: str,
        event: Mapping[str, object],
    ) -> bool:
        reference = self._db.collection("caregiverPushEvents").document(
            event_fingerprint
        )
        if reference.get().exists:
            return False
        reference.set(dict(event))
        return True

    def record_push_delivery(
        self,
        event_fingerprint: str,
        delivery: Mapping[str, object],
    ) -> None:
        reference = self._db.collection("caregiverPushEvents").document(
            event_fingerprint
        )
        reference.update(dict(delivery))

    def cleanup_push_devices(self, user_uid: str) -> int:
        devices = (
            self._db.collection("users")
            .document(user_uid)
            .collection("devices")
            .stream()
        )
        batch = self._db.batch()
        count = 0
        for snapshot in devices:
            batch.delete(snapshot.reference)
            count += 1
        if count:
            batch.commit()
        return count

    def _rate_ref(self, patient_uid: str, now: datetime):
        hour = now.astimezone(timezone.utc).strftime("%Y%m%d%H")
        digest = hashlib.sha256(patient_uid.encode("utf-8")).hexdigest()
        return self._db.collection("caregiverRateLimits").document(f"{digest}_{hour}")

    @staticmethod
    def _patient_can_manage(
        current: dict[str, object] | None,
        patient_uid: str,
        now: datetime,
    ) -> bool:
        if current is None or current.get("patient_uid") != patient_uid:
            return False
        if current.get("status") != RelationshipStatus.ACTIVE.value:
            return False
        expiry = _parse_datetime(current.get("expires_at"))
        return expiry is None or now < expiry

    @staticmethod
    def _audit_data(
        actor_uid: str,
        relationship_id: str,
        event_type: str,
        occurred_at: datetime,
        permissions_changed: dict[str, bool] | None = None,
    ) -> dict[str, object]:
        return {
            "id": uuid.uuid4().hex,
            "actor_uid": actor_uid,
            "relationship_id": relationship_id,
            "event_type": event_type,
            "occurred_at": occurred_at,
            "permissions_changed": permissions_changed or {},
        }


class InvitationRateLimited(Exception):
    pass


class InvitationUnavailable(Exception):
    pass


class CaregiverService:
    def __init__(
        self,
        repository: CaregiverRepository,
        push_sender: CaregiverPushSender | None = None,
    ):
        self._repository = repository
        self._push_sender = push_sender or NoopCaregiverPushSender()

    def register_push_device(
        self, user_uid: str, token: str, platform: str
    ) -> bool:
        return self._repository.register_push_device(
            user_uid, token, platform, _utc_now()
        )

    def unregister_push_device(self, user_uid: str, token: str) -> bool:
        return self._repository.unregister_push_device(user_uid, token)

    def cleanup_push_devices(self, user_uid: str) -> int:
        return self._repository.cleanup_push_devices(user_uid)

    def _notify_caregiver(
        self,
        *,
        relationship: Mapping[str, object],
        event_id: str,
        event_type: str,
        permission: CaregiverPermission | None = None,
    ) -> dict[str, object]:
        if (
            relationship.get("status") != RelationshipStatus.ACTIVE.value
            and event_type not in {
                "invitation_revoked",
                "relationship_revoked",
            }
        ):
            return {"delivered": 0, "failed": False, "deduplicated": True}
        expiry = _parse_datetime(relationship.get("expires_at"))
        if expiry is not None and _utc_now() >= expiry:
            return {"delivered": 0, "failed": False, "deduplicated": True}
        if permission is not None:
            permissions = PermissionSet.model_validate(
                relationship.get("permissions", {})
            )
            if not permissions.allows(permission):
                return {"delivered": 0, "failed": False, "deduplicated": True}

        relationship_id = str(relationship["id"])
        caregiver_uid = str(relationship["caregiver_uid"])
        fingerprint = push_event_fingerprint(
            event_id, relationship_id, event_type
        )
        if not self._repository.claim_push_event(
            fingerprint,
            {
                "id": fingerprint,
                "relationship_id": relationship_id,
                "event_type": event_type,
                "occurred_at": _utc_now(),
                "delivery": "pending",
            },
        ):
            return {"delivered": 0, "failed": False, "deduplicated": True}

        title, body = caregiver_push_event_text(event_type)
        tokens = self._repository.list_push_tokens(caregiver_uid)
        result = self._push_sender.send(
            tokens,
            title=title,
            body=body,
            data={
                "type": "caregiver",
                "uid": caregiver_uid,
                "eventType": event_type,
                "eventId": event_id,
                "relationshipId": relationship_id,
                "recordId": relationship_id,
                "route": "/family-caregiver",
            },
        )
        for token in result.invalid_tokens:
            self._repository.unregister_push_device(caregiver_uid, token)

        self._repository.record_push_delivery(
            fingerprint,
            {
                "delivery": "delivered" if result.success_count else "failed",
                "delivered_count": result.success_count,
                "invalid_token_count": len(result.invalid_tokens),
                "failed": result.failed,
                "completed_at": _utc_now(),
            },
        )

        return {
            "delivered": result.success_count,
            "failed": result.failed,
            "deduplicated": False,
        }

    def create_invitation(
        self,
        patient_uid: str,
        relation: str,
        permissions: PermissionSet,
        expiry_hours: int = 168,
    ) -> CreatedInvitationResponse:
        now = _utc_now()
        if not permissions.has_any:
            raise HTTPException(422, detail="invalid_request")
        if expiry_hours not in {24, 72, 168}:
            raise HTTPException(422, detail="invalid_request")
        if self._repository.is_account_deleting(patient_uid):
            raise _INVITATION_UNAVAILABLE
        for existing in self._repository.list_patient_invitations(patient_uid):
            expiry = _parse_datetime(existing.get("expires_at"))
            if existing.get("status") != InvitationStatus.PENDING.value:
                continue
            if expiry is not None and now >= expiry:
                self._repository.mark_invitation_expired(
                    str(existing["id"]), now
                )
                continue
            if expiry is not None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="pending_invitation_exists",
                )
        token = secrets.token_urlsafe(32)
        invitation_id = uuid.uuid4().hex
        document = InvitationDocument(
            id=invitation_id,
            patient_uid=patient_uid,
            relation=relation.strip(),
            permissions=permissions,
            token_hash=_token_hash(token),
            status=InvitationStatus.PENDING,
            created_at=now,
            expires_at=now + timedelta(hours=expiry_hours),
            relationship_id=invitation_id,
        )
        try:
            self._repository.create_invitation(document.model_dump(mode="python"))
        except InvitationRateLimited as error:
            raise HTTPException(429, detail="quota_exceeded") from error
        except InvitationUnavailable as error:
            raise _INVITATION_UNAVAILABLE from error
        return CreatedInvitationResponse(
            invitation=document.public_response(),
            token=token,
        )

    def validate_invitation(
        self, token: str, caller_uid: str
    ) -> InvitationPreviewResponse:
        invitation = self._repository.find_invitation(_token_hash(token))
        if not self._is_invitation_usable(invitation):
            raise _INVITATION_UNAVAILABLE
        if invitation.get("patient_uid") == caller_uid:
            raise _INVITATION_UNAVAILABLE
        if self._repository.is_account_deleting(str(invitation["patient_uid"])):
            raise _INVITATION_UNAVAILABLE
        expiry = _parse_datetime(invitation.get("expires_at"))
        if expiry is None or _utc_now() >= expiry:
            self._repository.mark_invitation_expired(
                str(invitation["id"]), _utc_now()
            )
            raise _INVITATION_UNAVAILABLE
        display_name = self._repository.patient_display_name(
            str(invitation["patient_uid"])
        )
        if display_name is None:
            raise _INVITATION_UNAVAILABLE
        return InvitationPreviewResponse(
            invitation=_validated_invitation_document(invitation).public_response(),
            patient_display_name=display_name,
        )

    def accept_invitation(
        self, token: str, caregiver_uid: str
    ) -> RelationshipResponse:
        now = _utc_now()
        relationship = self._repository.accept_invitation(
            _token_hash(token), caregiver_uid, now
        )
        if relationship is None:
            raise _INVITATION_UNAVAILABLE
        self._notify_caregiver(
            relationship=relationship,
            event_id=f"invitation-accepted-{relationship['id']}",
            event_type="invitation_accepted",
        )
        return RelationshipResponse.model_validate(relationship)

    def decline_invitation(self, token: str, caregiver_uid: str) -> InvitationResponse:
        invitation = self._repository.decline_invitation(
            _token_hash(token), caregiver_uid, _utc_now()
        )
        if invitation is None:
            raise _INVITATION_UNAVAILABLE
        return InvitationResponse.model_validate(
            _invitation_document_fields(invitation)
        )

    def patient_relationships(self, patient_uid: str) -> dict[str, list[object]]:
        relationships = self._repository.list_patient_relationships(patient_uid)
        invitations = self._repository.list_patient_invitations(patient_uid)
        now = _utc_now()
        return {
            "relationships": [
                _relationship_response_data(item, now) for item in relationships
            ],
            "invitations": [
                _invitation_response_data(item, now) for item in invitations
            ],
        }

    def caregiver_relationships(self, caregiver_uid: str) -> list[RelationshipResponse]:
        return [
            RelationshipResponse.model_validate(
                _relationship_response_data(item, _utc_now())
            )
            for item in self._repository.list_caregiver_relationships(caregiver_uid)
        ]

    def patient_preview(
        self, caregiver_uid: str, patient_uid: str
    ) -> dict[str, object]:
        for relationship in self._repository.list_caregiver_relationships(caregiver_uid):
            if (
                relationship.get("patient_uid") != patient_uid
                or relationship.get("status") != RelationshipStatus.ACTIVE.value
                or not PermissionSet.model_validate(
                    relationship.get("permissions", {})
                ).has_any
            ):
                continue
            expiry = _parse_datetime(relationship.get("expires_at"))
            if expiry is not None and _utc_now() >= expiry:
                continue
            if self._repository.is_account_deleting(patient_uid):
                raise _INVITATION_UNAVAILABLE
            display_name = self._repository.patient_display_name(patient_uid)
            if display_name is None:
                raise _INVITATION_UNAVAILABLE
            return {
                "patient_uid": patient_uid,
                "display_name": display_name,
                "permissions": relationship["permissions"],
                "expires_at": relationship.get("expires_at"),
            }
        raise _INVITATION_UNAVAILABLE

    def revoke_invitation(self, patient_uid: str, invitation_id: str) -> None:
        if not self._repository.revoke_invitation(
            invitation_id, patient_uid, _utc_now()
        ):
            raise _INVITATION_UNAVAILABLE

    def update_permissions(
        self,
        patient_uid: str,
        relationship_id: str,
        permissions: PermissionSet,
    ) -> RelationshipResponse:
        updated = self._repository.update_permissions(
            relationship_id, patient_uid, permissions, _utc_now()
        )
        if updated is None:
            raise _INVITATION_UNAVAILABLE
        self._notify_caregiver(
            relationship=updated,
            event_id=f"permission-changed-{relationship_id}-{_utc_now().isoformat()}",
            event_type="permission_changed",
        )
        return RelationshipResponse.model_validate(updated)

    def revoke_relationship(self, patient_uid: str, relationship_id: str) -> None:
        if not self._repository.revoke_relationship(
            relationship_id, patient_uid, _utc_now()
        ):
            raise _INVITATION_UNAVAILABLE
        relationship = self._repository.get_relationship(relationship_id)
        if relationship is not None:
            self._notify_caregiver(
                relationship=relationship,
                event_id=f"relationship-revoked-{relationship_id}",
                event_type="relationship_revoked",
            )

    def remove_relationship(self, caregiver_uid: str, relationship_id: str) -> None:
        if not self._repository.remove_relationship(
            relationship_id, caregiver_uid, _utc_now()
        ):
            raise _INVITATION_UNAVAILABLE
        relationship = self._repository.get_relationship(relationship_id)
        if relationship is not None:
            self._notify_caregiver(
                relationship=relationship,
                event_id=f"relationship-revoked-{relationship_id}",
                event_type="relationship_revoked",
            )

    def report_caregiver_push_event(
        self,
        patient_uid: str,
        relationship_id: str,
        event_id: str,
        event_type: str,
    ) -> dict[str, object]:
        relationship = self._repository.get_relationship(relationship_id)
        if (
            relationship is None
            or relationship.get("patient_uid") != patient_uid
            or relationship.get("status") != RelationshipStatus.ACTIVE.value
        ):
            raise _INVITATION_UNAVAILABLE
        expiry = _parse_datetime(relationship.get("expires_at"))
        if expiry is not None and _utc_now() >= expiry:
            raise _INVITATION_UNAVAILABLE
        if self._repository.is_account_deleting(patient_uid):
            raise _INVITATION_UNAVAILABLE

        permission = {
            "medicine_schedule_changed": CaregiverPermission.MEDICATION_SCHEDULE,
            "dose_history_changed": CaregiverPermission.DOSE_HISTORY,
            "appointment_changed": CaregiverPermission.APPOINTMENTS,
        }.get(event_type)
        if event_type not in {
            "medicine_schedule_changed",
            "dose_history_changed",
            "appointment_changed",
            "permission_changed",
        }:
            raise HTTPException(422, detail="invalid_request")
        return self._notify_caregiver(
            relationship=relationship,
            event_id=event_id,
            event_type=event_type,
            permission=permission,
        )

    def audit_history(
        self, actor_uid: str, relationship_id: str
    ) -> list[CaregiverAuditEventResponse]:
        relationship = self._repository.get_relationship(relationship_id)
        if relationship is not None:
            authorized = actor_uid in {
                relationship.get("patient_uid"),
                relationship.get("caregiver_uid"),
            }
        else:
            invitation = self._repository.get_invitation_by_relationship_id(
                relationship_id
            )
            authorized = (
                invitation is not None
                and actor_uid == invitation.get("patient_uid")
            )
        if not authorized:
            raise _INVITATION_UNAVAILABLE
        return [
            CaregiverAuditEventResponse.model_validate(item)
            for item in self._repository.list_audit(relationship_id)
        ]

    def authorized_relationship(
        self,
        caregiver_uid: str,
        patient_uid: str,
        permission: CaregiverPermission,
    ) -> dict[str, object]:
        relationships = self._repository.list_caregiver_relationships(caregiver_uid)
        now = _utc_now()
        for relationship in relationships:
            if relationship.get("patient_uid") != patient_uid:
                continue
            if relationship.get("status") != RelationshipStatus.ACTIVE.value:
                continue
            expiry = _parse_datetime(relationship.get("expires_at"))
            if expiry is not None and now >= expiry:
                continue
            if self._repository.is_account_deleting(patient_uid):
                continue
            granted = PermissionSet.model_validate(relationship.get("permissions", {}))
            if granted.allows(permission):
                return relationship
        raise _INVITATION_UNAVAILABLE

    def medicines(self, caregiver_uid: str, patient_uid: str) -> list[dict[str, object]]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.MEDICINE_LIST
        )
        items = self._repository.list_user_records(
            patient_uid, "medicines", MAX_MEDICINES
        )
        return [
            {
                "id": item.get("id", ""),
                "name": item.get("name", ""),
                "dosage": item.get("dosage", ""),
                "category": item.get("category", ""),
                "active": item.get("active") if isinstance(item.get("active"), bool) else None,
            }
            for item in items
        ]

    def medication_schedule(
        self, caregiver_uid: str, patient_uid: str
    ) -> list[dict[str, object]]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.MEDICATION_SCHEDULE
        )
        items = self._repository.list_user_records(
            patient_uid, "medicines", MAX_MEDICINES
        )
        return [
            {
                "id": item.get("id", ""),
                "name": item.get("name", ""),
                "dosage": item.get("dosage", ""),
                "frequency": item.get("frequency", ""),
                "time": item.get("time", ""),
                "dose_times": item.get("doseTimes", []),
                "exact_daily_dose_times": item.get("exactDailyDoseTimes", []),
                "food_instruction": item.get("foodInstruction", ""),
            }
            for item in items
        ]

    def dose_history(
        self, caregiver_uid: str, patient_uid: str
    ) -> dict[str, object]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.DOSE_HISTORY
        )
        items = self._repository.list_user_records(
            patient_uid, "doseLogs", MAX_DOSE_RECORDS
        )
        records = []
        counts = {"taken": 0, "missed": 0, "skipped": 0}
        for item in items:
            state = item.get("status")
            if state not in counts:
                continue
            counts[state] += 1
            records.append({
                "id": item.get("id", ""),
                "status": state,
                "scheduled_time": item.get("scheduledTime"),
                "actual_time": item.get("actualTime"),
            })
        resolved = counts["taken"] + counts["missed"] + counts["skipped"]
        adherence = counts["taken"] / resolved if resolved else None
        return {
            "records": records,
            "adherence_summary": {
                **counts,
                "resolved": resolved,
                "adherence": adherence,
            } if resolved else None,
        }

    def appointments(
        self, caregiver_uid: str, patient_uid: str
    ) -> list[dict[str, object]]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.APPOINTMENTS
        )
        items = self._repository.list_user_records(
            patient_uid, "appointments", MAX_APPOINTMENTS
        )
        return [
            {
                "id": item.get("id", ""),
                "doctor_name": item.get("doctorName", ""),
                "reason": item.get("reason", ""),
                "date_time": item.get("dateTime"),
                "location": item.get("location", ""),
                "status": None,
            }
            for item in items
        ]

    def prescriptions(
        self, caregiver_uid: str, patient_uid: str
    ) -> list[dict[str, object]]:
        self.authorized_relationship(
            caregiver_uid,
            patient_uid,
            CaregiverPermission.PRESCRIPTION_INFORMATION,
        )
        items = self._repository.list_user_records(
            patient_uid, "prescriptions", MAX_PRESCRIPTIONS
        )
        return [
            {
                "id": item.get("id", ""),
                "title": item.get("title", ""),
                "doctor_name": item.get("doctorName", ""),
                "date": item.get("date"),
                "document_available": bool(item.get("storagePath")),
            }
            for item in items
        ]

    def reports(
        self, caregiver_uid: str, patient_uid: str
    ) -> list[dict[str, object]]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.HEALTH_REPORTS
        )
        items = self._repository.list_user_records(
            patient_uid, "healthReports", MAX_REPORTS
        )
        return [
            {
                "id": item.get("id", ""),
                "title": item.get("title", ""),
                "period_start": item.get("periodStart"),
                "period_end": item.get("periodEnd"),
                "generated_at": item.get("generatedAt"),
                "document_available": bool(item.get("storagePath")),
            }
            for item in items
        ]

    def wellness_summary(
        self, caregiver_uid: str, patient_uid: str
    ) -> dict[str, list[dict[str, object]]]:
        self.authorized_relationship(
            caregiver_uid, patient_uid, CaregiverPermission.WELLNESS_SUMMARY
        )
        items = self._repository.list_user_records(
            patient_uid, "wellnessDays", MAX_WELLNESS_DAYS
        )
        records: list[dict[str, object]] = []
        for item in items:
            date_key = item.get("dateKey")
            if not _is_wellness_date_key(date_key):
                continue
            steps = _bounded_integer(item.get("steps"), 200_000)
            water_ml = _bounded_integer(item.get("waterMl"), 20_000)
            if steps is None and water_ml is None:
                continue
            records.append({
                "date_key": date_key,
                "steps": steps,
                "water_ml": water_ml,
            })
        records.sort(key=lambda item: str(item["date_key"]), reverse=True)
        return {"records": records[:MAX_WELLNESS_DAYS]}

    def private_document(
        self,
        caregiver_uid: str,
        patient_uid: str,
        resource_type: str,
        resource_id: str,
    ) -> tuple[bytes, str, str]:
        if resource_type == "prescriptions":
            collection_name = "prescriptions"
            permission = CaregiverPermission.PRESCRIPTION_INFORMATION
        elif resource_type == "reports":
            collection_name = "healthReports"
            permission = CaregiverPermission.HEALTH_REPORTS
        else:
            raise _INVITATION_UNAVAILABLE
        self.authorized_relationship(caregiver_uid, patient_uid, permission)
        resource = self._repository.get_user_record(
            patient_uid, collection_name, resource_id
        )
        if resource is None:
            raise _INVITATION_UNAVAILABLE
        storage_path = resource.get("storagePath")
        if not isinstance(storage_path, str) or not storage_path:
            raise _INVITATION_UNAVAILABLE
        downloaded = self._repository.download_private_document(
            patient_uid, storage_path
        )
        if downloaded is None:
            raise HTTPException(503, detail="resource_unavailable")
        return downloaded

    def cleanup_account(self, user_uid: str) -> tuple[int, int]:
        result = self._repository.cleanup_user(user_uid, clear_health_data=False)
        self._repository.cleanup_push_devices(user_uid)
        return result

    def clear_patient_health_data(self, user_uid: str) -> tuple[int, int]:
        result = self._repository.cleanup_user(user_uid, clear_health_data=True)
        return result

    @staticmethod
    def _is_invitation_usable(
        invitation: dict[str, object] | None,
    ) -> bool:
        if invitation is None or invitation.get("status") != InvitationStatus.PENDING.value:
            return False
        return invitation.get("single_use") is True


def _document_data(snapshot) -> dict[str, object]:
    data = snapshot.to_dict() or {}
    return {"id": snapshot.id, **data}


def _transaction_document(transaction, reference):
    result = transaction.get(reference)
    if hasattr(result, "to_dict"):
        return result
    return next(iter(result), None)


def _query_documents(query) -> list[dict[str, object]]:
    return [_document_data(snapshot) for snapshot in query.stream()]


def _invitation_document_fields(data: Mapping[str, object]) -> dict[str, object]:
    return {
        key: data.get(key)
        for key in (
            "id", "patient_uid", "relation", "permissions", "status",
            "created_at", "expires_at", "single_use", "consumed_at", "revoked_at",
        )
    }


def _validated_invitation_document(
    data: Mapping[str, object],
) -> InvitationDocument:
    normalized = dict(data)
    normalized["status"] = InvitationStatus(normalized["status"])
    normalized["permissions"] = PermissionSet.model_validate(
        normalized["permissions"]
    )
    return InvitationDocument.model_validate(normalized)


def _invitation_response_data(
    data: dict[str, object], now: datetime
) -> dict[str, object]:
    result = _invitation_document_fields(data)
    if (
        result["status"] == InvitationStatus.PENDING.value
        and (_parse_datetime(result["expires_at"]) is None
             or now >= _parse_datetime(result["expires_at"]))
    ):
        result["status"] = InvitationStatus.EXPIRED.value
    return result


def _relationship_response_data(
    data: dict[str, object], now: datetime
) -> dict[str, object]:
    result = dict(data)
    result.pop("invitation_id", None)
    expiry = _parse_datetime(result.get("expires_at"))
    if (
        result.get("status") == RelationshipStatus.ACTIVE.value
        and expiry is not None
        and now >= expiry
    ):
        result["status"] = RelationshipStatus.EXPIRED.value
    return result


def _is_local_emulator_host(value: str) -> bool:
    from urllib.parse import urlparse

    parsed = urlparse(value if "://" in value else f"http://{value}")
    return (
        parsed.hostname in {"127.0.0.1", "localhost"}
        and parsed.port is not None
    )
