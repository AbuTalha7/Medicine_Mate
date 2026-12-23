import hashlib
from dataclasses import dataclass
from typing import Protocol

from firebase_admin import messaging


@dataclass(frozen=True)
class PushDeliveryResult:
    success_count: int
    invalid_tokens: tuple[str, ...] = ()
    failed: bool = False


class CaregiverPushSender(Protocol):
    def send(
        self,
        tokens: tuple[str, ...],
        *,
        title: str,
        body: str,
        data: dict[str, str],
    ) -> PushDeliveryResult: ...


class FirebaseAdminCaregiverPushSender:
    def __init__(self, app):
        self._app = app

    def send(
        self,
        tokens: tuple[str, ...],
        *,
        title: str,
        body: str,
        data: dict[str, str],
    ) -> PushDeliveryResult:
        if not tokens:
            return PushDeliveryResult(success_count=0)
        messages = [
            messaging.Message(
                token=token,
                notification=messaging.Notification(title=title, body=body),
                data={key: str(value) for key, value in data.items()},
                android=messaging.AndroidConfig(
                    priority="high",
                ),
            )
            for token in tokens
        ]
        try:
            response = messaging.send_each(messages, app=self._app)
        except Exception:
            return PushDeliveryResult(success_count=0, failed=True)

        invalid: list[str] = []
        for token, result in zip(tokens, response.responses, strict=True):
            if result.success:
                continue
            code = getattr(result.exception, "code", "") if result.exception else ""
            if code in {
                "messaging/registration-token-not-registered",
                "messaging/invalid-registration-token",
                "messaging/invalid-argument",
            }:
                invalid.append(token)
        return PushDeliveryResult(
            success_count=response.success_count,
            invalid_tokens=tuple(invalid),
            failed=response.failure_count > 0,
        )


class NoopCaregiverPushSender:
    def send(
        self,
        tokens: tuple[str, ...],
        *,
        title: str,
        body: str,
        data: dict[str, str],
    ) -> PushDeliveryResult:
        return PushDeliveryResult(success_count=0)


def caregiver_push_event_text(event_type: str) -> tuple[str, str]:
    return {
        "medicine_schedule_changed": (
            "Medicine schedule updated",
            "Your caregiver has a new medication schedule update.",
        ),
        "dose_history_changed": (
            "Dose history updated",
            "A caregiver-authorized dose history update is available.",
        ),
        "appointment_changed": (
            "Appointment updated",
            "A caregiver-authorized appointment update is available.",
        ),
        "permission_changed": (
            "Sharing permissions changed",
            "Your caregiver sharing permissions have changed.",
        ),
        "invitation_accepted": (
            "Caregiver sharing started",
            "A caregiver accepted a sharing invitation.",
        ),
        "invitation_revoked": (
            "Caregiver invitation revoked",
            "A caregiver invitation is no longer active.",
        ),
        "relationship_revoked": (
            "Caregiver sharing revoked",
            "Caregiver access was revoked.",
        ),
    }[event_type]


def push_event_fingerprint(event_id: str, relationship_id: str, event_type: str) -> str:
    value = f"{relationship_id}\0{event_type}\0{event_id}"
    return hashlib.sha256(value.encode("ascii")).hexdigest()
