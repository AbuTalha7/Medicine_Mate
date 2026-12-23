import re
from datetime import datetime
from enum import StrEnum
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StrictBool, StringConstraints
from pydantic import model_validator


class CaregiverPermission(StrEnum):
    MEDICINE_LIST = "medicine_list"
    MEDICATION_SCHEDULE = "medication_schedule"
    DOSE_HISTORY = "dose_history"
    APPOINTMENTS = "appointments"
    HEALTH_REPORTS = "health_reports"
    PRESCRIPTION_INFORMATION = "prescription_information"
    WELLNESS_SUMMARY = "wellness_summary"


class RelationshipStatus(StrEnum):
    PENDING = "pending"
    ACTIVE = "active"
    REVOKED = "revoked"
    EXPIRED = "expired"


class InvitationStatus(StrEnum):
    PENDING = "pending"
    ACCEPTED = "accepted"
    DECLINED = "declined"
    REVOKED = "revoked"
    EXPIRED = "expired"


class PermissionSet(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    medicine_list: StrictBool = False
    medication_schedule: StrictBool = False
    dose_history: StrictBool = False
    appointments: StrictBool = False
    health_reports: StrictBool = False
    prescription_information: StrictBool = False
    wellness_summary: StrictBool = False

    @property
    def granted(self) -> frozenset[CaregiverPermission]:
        return frozenset(
            permission
            for permission in CaregiverPermission
            if getattr(self, permission.value)
        )

    @property
    def has_any(self) -> bool:
        return bool(self.granted)

    def allows(self, permission: CaregiverPermission) -> bool:
        return bool(getattr(self, permission.value))


RelationLabel = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=64),
]
SafeUid = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=128),
]
InvitationToken = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=40, max_length=128),
]


class CreateInvitationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    relation: RelationLabel = "Caregiver"
    permissions: PermissionSet
    expiry_hours: Literal[24, 72, 168] = 168

    @model_validator(mode="after")
    def require_patient_granted_permission(self):
        if not self.permissions.has_any:
            raise ValueError("At least one patient-granted permission is required.")
        return self


class TokenRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    token: InvitationToken

    @model_validator(mode="after")
    def reject_non_urlsafe_token(self):
        if not re.fullmatch(r"[A-Za-z0-9_-]{40,128}", self.token):
            raise ValueError("Invitation is unavailable.")
        return self


class InvitationIdRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    invitation_id: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=128)
    ]


class UpdatePermissionsRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    permissions: PermissionSet


class InvitationResponse(BaseModel):
    id: str
    patient_uid: str
    relation: str
    permissions: PermissionSet
    status: InvitationStatus
    created_at: datetime
    expires_at: datetime
    single_use: bool = True
    consumed_at: datetime | None = None
    revoked_at: datetime | None = None


class CreatedInvitationResponse(BaseModel):
    invitation: InvitationResponse
    token: str


class InvitationPreviewResponse(BaseModel):
    invitation: InvitationResponse
    patient_display_name: str


class ConsentRecordResponse(BaseModel):
    patient_uid: str
    caregiver_uid: str
    permissions: PermissionSet
    consent_at: datetime
    consent_version: str
    revoked_at: datetime | None = None


class RelationshipResponse(BaseModel):
    id: str
    patient_uid: str
    caregiver_uid: str
    relation: str
    status: RelationshipStatus
    permissions: PermissionSet
    created_at: datetime
    accepted_at: datetime | None = None
    revoked_at: datetime | None = None
    expires_at: datetime | None = None
    last_updated_at: datetime
    consent: ConsentRecordResponse


class RelationshipListResponse(BaseModel):
    relationships: list[RelationshipResponse] = Field(default_factory=list)
    invitations: list[InvitationResponse] = Field(default_factory=list)


class CaregiverAuditEventResponse(BaseModel):
    id: str
    actor_uid: str
    relationship_id: str
    event_type: str
    occurred_at: datetime
    permissions_changed: dict[str, StrictBool] = Field(default_factory=dict)


class PatientPreviewResponse(BaseModel):
    patient_uid: str
    display_name: str
    permissions: PermissionSet
    expires_at: datetime


class SharedMedicineResponse(BaseModel):
    id: str
    name: str
    dosage: str
    category: str
    active: bool | None = None


class SharedScheduleResponse(BaseModel):
    medicines: list[dict[str, object]] = Field(default_factory=list)


class SharedDoseHistoryResponse(BaseModel):
    records: list[dict[str, object]] = Field(default_factory=list)
    adherence_summary: dict[str, int | float | None] | None = None


class SharedAppointmentResponse(BaseModel):
    appointments: list[dict[str, object]] = Field(default_factory=list)


class SharedPrescriptionResponse(BaseModel):
    prescriptions: list[dict[str, object]] = Field(default_factory=list)


class SharedReportResponse(BaseModel):
    reports: list[dict[str, object]] = Field(default_factory=list)


class ResourceCleanupResponse(BaseModel):
    relationships_revoked: int
    invitations_revoked: int


class CaregiverPushDeviceRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    token: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=20, max_length=4096)
    ]
    platform: Literal["android", "ios", "web"] = "android"


class CaregiverPushEventRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    relationship_id: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=128)
    ]
    event_id: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=16, max_length=128)
    ]
    event_type: Literal[
        "medicine_schedule_changed",
        "dose_history_changed",
        "appointment_changed",
        "permission_changed",
        "invitation_accepted",
        "invitation_revoked",
        "relationship_revoked",
    ]


class InvitationDocument(BaseModel):
    """Server-only invitation record; token_hash must never be serialized to clients."""

    model_config = ConfigDict(extra="forbid", strict=True)

    id: str
    patient_uid: str
    relation: str
    permissions: PermissionSet
    token_hash: str = Field(repr=False)
    status: InvitationStatus
    created_at: datetime
    expires_at: datetime
    single_use: bool = True
    consumed_at: datetime | None = None
    revoked_at: datetime | None = None
    caregiver_uid: str | None = None
    relationship_id: str

    @model_validator(mode="after")
    def validate_private_invitation(self):
        if not re.fullmatch(r"[0-9a-f]{64}", self.token_hash):
            raise ValueError("Invitation token hash must be SHA-256 hex.")
        if self.patient_uid == self.caregiver_uid and self.caregiver_uid is not None:
            raise ValueError("Self-invitations are not allowed.")
        if not self.single_use:
            raise ValueError("Caregiver invitations must be single-use.")
        if not self.expires_at > self.created_at:
            raise ValueError("Invitation expiry must follow creation.")
        return self

    def public_response(self) -> InvitationResponse:
        return InvitationResponse(
            id=self.id,
            patient_uid=self.patient_uid,
            relation=self.relation,
            permissions=self.permissions,
            status=self.status,
            created_at=self.created_at,
            expires_at=self.expires_at,
            single_use=self.single_use,
            consumed_at=self.consumed_at,
            revoked_at=self.revoked_at,
        )


class ConsentRecordDocument(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    patient_uid: str
    caregiver_uid: str
    permissions: PermissionSet
    consent_at: datetime
    consent_version: str = "caregiver-consent-v1"
    revoked_at: datetime | None = None


class RelationshipDocument(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    id: str
    patient_uid: str
    caregiver_uid: str
    relation: str
    status: RelationshipStatus
    permissions: PermissionSet
    created_at: datetime
    accepted_at: datetime | None = None
    revoked_at: datetime | None = None
    expires_at: datetime | None = None
    last_updated_at: datetime
    consent: ConsentRecordDocument
    invitation_id: str | None = None
