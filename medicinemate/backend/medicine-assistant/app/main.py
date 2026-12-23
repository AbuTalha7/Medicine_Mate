import logging
import hashlib
import os
import uuid
from contextlib import asynccontextmanager
from decimal import Decimal
from pathlib import Path
from typing import AsyncIterator
from urllib.parse import quote

from fastapi import (
    Depends,
    FastAPI,
    File,
    Form,
    HTTPException,
    Request,
    UploadFile,
    status,
)
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.responses import StreamingResponse
from starlette.concurrency import run_in_threadpool
from starlette.middleware.cors import CORSMiddleware
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from .ai_safety import (
    INSUFFICIENT_EVIDENCE_ANSWER,
    SAFETY_NOTICE,
    PersonalHealthContextError,
    canonical_general_question,
    ensure_general_question,
    is_extractively_supported_answer,
    provider_input_token_upper_bound,
)
from .ai_accounting import settle_gemini_accounting
from .ai_idempotency import (
    AIIdempotencyStore,
    FirestoreAIIdempotencyStore,
    IdempotencyCapacityExceeded,
    IdempotencyDecision,
    IdempotencyKeyInvalid,
    InMemoryAIIdempotencyStore,
    request_fingerprint,
    validate_idempotency_key,
)
from .ai_spend import (
    AISpendLimitExceeded,
    AISpendStore,
    FirestoreAISpendStore,
    SpendReservation,
    calculate_cost_usd,
)
from .ai_usage import (
    AIUsageBudgetStore,
    AIUsageLimitExceeded,
    FirestoreAIUsageBudgetStore,
    UsageReservation,
)
from .config import (
    AI_SPEND_SAFETY_MULTIPLIER,
    MAX_MEDICINE_IMAGE_BYTES,
    MAX_MEDICINE_IMAGE_REQUEST_BYTES,
    MAX_REQUEST_BYTES,
    Settings,
    parse_cors_origins,
)
from .caregiver_models import (
    CreateInvitationRequest,
    CaregiverPushDeviceRequest,
    CaregiverPushEventRequest,
    TokenRequest,
    UpdatePermissionsRequest,
)
from .caregiver_service import CaregiverService, FirestoreCaregiverRepository
from .caregiver_push import NoopCaregiverPushSender
from .models import (
    AnswerStatus,
    EvidenceStatus,
    MedicineAnswerResponse,
    MedicineImageAnalysisResponse,
    MedicineImageField,
    MedicineImageObservation,
    RetrievalRequest,
    RetrievalResponse,
)
from .providers import (
    AIProvider,
    ImageAIProvider,
    ProviderMalformedResponse,
    ProviderRateLimited,
    ProviderTimeout,
    ProviderUnavailable,
    ProviderImageField,
    ProviderGeneration,
    ProviderImageGeneration,
    ProviderUsage,
    create_ai_provider,
)
from .quotas import (
    FirestoreImageRequestQuotaStore,
    FirestoreRequestQuotaStore,
    ImageRequestQuotaStore,
    InMemoryImageRequestQuotaStore,
    QuotaExceeded,
    RequestQuotaStore,
)
from .image_validation import (
    InvalidMedicineImage,
    MedicineImageTooLarge,
    UnsupportedMedicineImage,
    sanitize_medicine_image,
)
from .retrieval import MedicineRetriever
from .security import FirebaseAdminTokenVerifier, TokenVerifier, require_verified_identity


_LOGGER = logging.getLogger("medicine_info_api")
_CORPUS_PATH = Path(__file__).resolve().parents[1] / "knowledge" / "catalog.json"
_PACKAGE_IMAGE_FIELDS = (
    "brand_name",
    "generic_name",
    "active_ingredients",
    "strength",
    "concentration",
    "dosage_form",
    "manufacturer",
    "package_quantity",
    "warnings",
    "batch_number",
    "expiry_date",
)
_IMAGE_SAFETY_NOTICE = (
    "AI visual extraction is unverified and is not medical advice. Confirm all "
    "details against the package. Do not use this result to identify a tablet, "
    "choose a dose, or make treatment or personal-safety decisions."
)


class RequestSizeLimitMiddleware:
    def __init__(self, app: ASGIApp, maximum_bytes: int):
        self._app = app
        self._maximum_bytes = maximum_bytes

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self._app(scope, receive, send)
            return

        headers = {
            key.lower(): value
            for key, value in scope.get("headers", [])
        }
        request_path = scope.get("path", "")
        image_request = (
            scope.get("method") == "POST"
            and request_path == "/v1/medicine-info/image-analysis"
        )
        maximum_bytes = (
            MAX_MEDICINE_IMAGE_REQUEST_BYTES
            if image_request
            else self._maximum_bytes
        )
        if image_request:
            content_type = (
                headers.get(b"content-type", b"")
                .split(b";", 1)[0]
                .strip()
                .lower()
            )
            if content_type != b"multipart/form-data":
                await self._send_error(
                    send,
                    status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                    "unsupported_media_type",
                )
                return
        elif (
            scope.get("method") == "POST"
            and request_path in {
                "/v1/medicine-info/retrieve",
                "/v1/medicine-info/answer",
            }
        ) or (
            scope.get("method") in {"POST", "PATCH"}
            and request_path.startswith("/v1/caregiver/")
        ):
            content_type = (
                headers.get(b"content-type", b"")
                .split(b";", 1)[0]
                .strip()
                .lower()
            )
            if content_type != b"application/json":
                await self._send_error(
                    send,
                    status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                    "unsupported_media_type",
                )
                return

        content_length = headers.get(b"content-length")
        if content_length is not None:
            try:
                if int(content_length) > maximum_bytes:
                    await self._send_too_large(send)
                    return
            except ValueError:
                await self._send_too_large(send)
                return

        chunks: list[bytes] = []
        size = 0
        while True:
            message = await receive()
            if message["type"] == "http.disconnect":
                return
            if message["type"] != "http.request":
                continue
            chunk = message.get("body", b"")
            size += len(chunk)
            if size > maximum_bytes:
                await self._send_too_large(send)
                return
            chunks.append(chunk)
            if not message.get("more_body", False):
                break

        body = b"".join(chunks)
        delivered = False

        async def replay_body() -> Message:
            nonlocal delivered
            if delivered:
                return {"type": "http.request", "body": b"", "more_body": False}
            delivered = True
            return {"type": "http.request", "body": body, "more_body": False}

        await self._app(scope, replay_body, send)

    @staticmethod
    async def _send_too_large(send: Send) -> None:
        await RequestSizeLimitMiddleware._send_error(
            send,
            status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            "request_too_large",
        )

    @staticmethod
    async def _send_error(send: Send, status_code: int, code: str) -> None:
        body = ('{"error":"' + code + '"}').encode("ascii")
        await send(
            {
                "type": "http.response.start",
                "status": status_code,
                "headers": [
                    (b"content-type", b"application/json"),
                    (b"content-length", str(len(body)).encode("ascii")),
                ],
            }
        )
        await send({"type": "http.response.body", "body": body})


def create_app(
    *,
    settings: Settings | None = None,
    verifier: TokenVerifier | None = None,
    quota_store: RequestQuotaStore | None = None,
    retriever: MedicineRetriever | None = None,
    ai_provider: AIProvider | None = None,
    ai_spend_store: AISpendStore | None = None,
    ai_usage_budget_store: AIUsageBudgetStore | None = None,
    ai_idempotency_store: AIIdempotencyStore | None = None,
    image_quota_store: ImageRequestQuotaStore | None = None,
    caregiver_repository=None,
    caregiver_push_sender=None,
) -> FastAPI:
    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        active_settings = settings or Settings.from_env()
        app.state.settings = active_settings
        app.state.token_verifier = verifier or FirebaseAdminTokenVerifier(active_settings)
        app.state.quota_store = quota_store or FirestoreRequestQuotaStore(active_settings)
        app.state.retriever = retriever or MedicineRetriever.from_file(_CORPUS_PATH)
        app.state.ai_provider = ai_provider or create_ai_provider(active_settings)
        app.state.ai_spend_store = ai_spend_store
        app.state.ai_usage_budget_store = ai_usage_budget_store
        app.state.ai_idempotency_store = ai_idempotency_store
        app.state.image_quota_store = image_quota_store
        app.state.caregiver_service = CaregiverService(
            caregiver_repository or FirestoreCaregiverRepository(active_settings),
            push_sender=(
                caregiver_push_sender
                or NoopCaregiverPushSender()
            ),
        )
        if active_settings.ai_enabled and app.state.ai_spend_store is None:
            app.state.ai_spend_store = FirestoreAISpendStore(active_settings)
        if (
            active_settings.ai_enabled
            and active_settings.ai_provider == "gemini"
            and app.state.ai_usage_budget_store is None
        ):
            app.state.ai_usage_budget_store = FirestoreAIUsageBudgetStore(
                active_settings
            )
        if (
            active_settings.ai_enabled
            and active_settings.ai_provider == "gemini"
            and app.state.image_quota_store is None
        ):
            if isinstance(app.state.quota_store, FirestoreRequestQuotaStore):
                app.state.image_quota_store = FirestoreImageRequestQuotaStore(
                    active_settings
                )
            else:
                app.state.image_quota_store = InMemoryImageRequestQuotaStore()
        if active_settings.ai_enabled and app.state.ai_idempotency_store is None:
            if isinstance(app.state.ai_spend_store, FirestoreAISpendStore):
                app.state.ai_idempotency_store = FirestoreAIIdempotencyStore(
                    active_settings
                )
            else:
                app.state.ai_idempotency_store = InMemoryAIIdempotencyStore()
        yield

    app = FastAPI(
        title="Medicine Information API",
        version="0.1.0",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )
    app.add_middleware(RequestSizeLimitMiddleware, maximum_bytes=MAX_REQUEST_BYTES)
    cors_allowed_origins = (
        settings.cors_allowed_origins
        if settings is not None
        else parse_cors_origins(os.environ.get("CORS_ALLOWED_ORIGINS", ""))
    )
    if cors_allowed_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=list(cors_allowed_origins),
            allow_credentials=False,
            allow_methods=["GET", "POST", "PATCH", "DELETE"],
            allow_headers=[
                "Authorization",
                "Content-Type",
                "X-Firebase-AppCheck",
            ],
            max_age=600,
        )

    @app.exception_handler(HTTPException)
    async def safe_http_error(
        request: Request,
        error: HTTPException,
    ) -> JSONResponse:
        error_codes = {
            status.HTTP_401_UNAUTHORIZED: "unauthorized",
            status.HTTP_403_FORBIDDEN: "unavailable",
            status.HTTP_404_NOT_FOUND: "unavailable",
            status.HTTP_413_REQUEST_ENTITY_TOO_LARGE: "request_too_large",
            status.HTTP_415_UNSUPPORTED_MEDIA_TYPE: "unsupported_media_type",
            status.HTTP_429_TOO_MANY_REQUESTS: "quota_exceeded",
            status.HTTP_422_UNPROCESSABLE_ENTITY: "invalid_request",
            status.HTTP_502_BAD_GATEWAY: "provider_invalid_response",
            status.HTTP_503_SERVICE_UNAVAILABLE: "provider_unavailable",
            status.HTTP_504_GATEWAY_TIMEOUT: "provider_timeout",
        }
        allowed_details = {
            "ai_budget_unavailable",
            "ai_spending_limit_reached",
            "consent_required",
            "feature_disabled",
            "image_quota_exceeded",
            "image_too_large",
            "invalid_image",
            "input_too_large",
            "idempotency_capacity_exceeded",
            "idempotency_conflict",
            "idempotency_in_progress",
            "idempotency_key_invalid",
            "idempotency_key_required",
            "personal_health_context_not_supported",
            "privacy_review_required",
            "provider_invalid_response",
            "provider_rate_limited",
            "provider_timeout",
            "provider_unavailable",
            "quota_exceeded",
            "request_too_large",
            "unauthorized",
            "unsupported_media_type",
            "unavailable",
            "resource_unavailable",
        }
        code = (
            error.detail
            if isinstance(error.detail, str) and error.detail in allowed_details
            else error_codes.get(error.status_code, "invalid_request")
        )
        return JSONResponse(
            status_code=error.status_code,
            content={"error": code},
            headers=error.headers,
        )

    @app.exception_handler(RequestValidationError)
    async def safe_validation_error(
        request: Request,
        error: RequestValidationError,
    ) -> JSONResponse:
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content={"error": "invalid_request"},
        )

    @app.exception_handler(Exception)
    async def safe_unexpected_error(
        request: Request,
        error: Exception,
    ) -> JSONResponse:
        request_id = getattr(request.state, "request_id", "unavailable")
        _LOGGER.error(
            "Unhandled request failure request_id=%s exception_type=%s",
            request_id,
            type(error).__name__,
        )
        return JSONResponse(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            content={"error": "internal_error"},
        )

    @app.get("/health")
    async def health() -> dict[str, str]:
        return {"status": "ok"}

    @app.post("/v1/caregiver/invitations")
    async def create_caregiver_invitation(
        body: CreateInvitationRequest,
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.create_invitation,
            patient_uid,
            body.relation,
            body.permissions,
            body.expiry_hours,
        )

    @app.post("/v1/caregiver/invitations/validate")
    async def validate_caregiver_invitation(
        body: TokenRequest,
        request: Request,
        _caller_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.validate_invitation,
            body.token,
            _caller_uid,
        )

    @app.post("/v1/caregiver/invitations/accept")
    async def accept_caregiver_invitation(
        body: TokenRequest,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.accept_invitation,
            body.token,
            caregiver_uid,
        )

    @app.post("/v1/caregiver/invitations/decline")
    async def decline_caregiver_invitation(
        body: TokenRequest,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.decline_invitation,
            body.token,
            caregiver_uid,
        )

    @app.get("/v1/caregiver/patient/relationships")
    async def list_patient_caregivers(
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.patient_relationships,
            patient_uid,
        )

    @app.get("/v1/caregiver/caregiver/relationships")
    async def list_caregiver_patients(
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.caregiver_relationships,
            caregiver_uid,
        )

    @app.delete("/v1/caregiver/invitations/{invitation_id}")
    async def revoke_caregiver_invitation(
        invitation_id: str,
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        await run_in_threadpool(
            request.app.state.caregiver_service.revoke_invitation,
            patient_uid,
            invitation_id,
        )
        return {"revoked": True}

    @app.patch("/v1/caregiver/relationships/{relationship_id}/permissions")
    async def update_caregiver_permissions(
        relationship_id: str,
        body: UpdatePermissionsRequest,
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.update_permissions,
            patient_uid,
            relationship_id,
            body.permissions,
        )

    @app.delete("/v1/caregiver/relationships/{relationship_id}")
    async def revoke_caregiver_relationship(
        relationship_id: str,
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        await run_in_threadpool(
            request.app.state.caregiver_service.revoke_relationship,
            patient_uid,
            relationship_id,
        )
        return {"revoked": True}

    @app.delete("/v1/caregiver/relationships/{relationship_id}/remove")
    async def remove_caregiver_relationship(
        relationship_id: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        await run_in_threadpool(
            request.app.state.caregiver_service.remove_relationship,
            caregiver_uid,
            relationship_id,
        )
        return {"removed": True}

    @app.post("/v1/caregiver/push/devices")
    async def register_caregiver_push_device(
        body: CaregiverPushDeviceRequest,
        request: Request,
        user_uid: str = Depends(require_verified_identity),
    ):
        registered = await run_in_threadpool(
            request.app.state.caregiver_service.register_push_device,
            user_uid,
            body.token,
            body.platform,
        )
        if not registered:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="invalid_request",
            )
        return {"registered": True}

    @app.delete("/v1/caregiver/push/devices")
    async def unregister_caregiver_push_device(
        body: CaregiverPushDeviceRequest,
        request: Request,
        user_uid: str = Depends(require_verified_identity),
    ):
        removed = await run_in_threadpool(
            request.app.state.caregiver_service.unregister_push_device,
            user_uid,
            body.token,
        )
        return {"removed": removed}

    @app.post("/v1/caregiver/push/events")
    async def report_caregiver_push_event(
        body: CaregiverPushEventRequest,
        request: Request,
        patient_uid: str = Depends(require_verified_identity),
    ):
        result = await run_in_threadpool(
            request.app.state.caregiver_service.report_caregiver_push_event,
            patient_uid,
            body.relationship_id,
            body.event_id,
            body.event_type,
        )
        return result

    @app.get("/v1/caregiver/relationships/{relationship_id}/audit")
    async def caregiver_audit_history(
        relationship_id: str,
        request: Request,
        caller_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.audit_history,
            caller_uid,
            relationship_id,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/medicines")
    async def shared_medicines(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.medicines,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/profile")
    async def shared_patient_profile(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.patient_preview,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/schedule")
    async def shared_schedule(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.medication_schedule,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/dose-history")
    async def shared_dose_history(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.dose_history,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/appointments")
    async def shared_appointments(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.appointments,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/prescriptions")
    async def shared_prescriptions(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.prescriptions,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/reports")
    async def shared_reports(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.reports,
            caregiver_uid,
            patient_uid,
        )

    @app.get("/v1/caregiver/patients/{patient_uid}/wellness-summary")
    async def shared_wellness_summary(
        patient_uid: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        return await run_in_threadpool(
            request.app.state.caregiver_service.wellness_summary,
            caregiver_uid,
            patient_uid,
        )

    @app.get(
        "/v1/caregiver/patients/{patient_uid}/{resource_type}/{resource_id}/document"
    )
    async def shared_document(
        patient_uid: str,
        resource_type: str,
        resource_id: str,
        request: Request,
        caregiver_uid: str = Depends(require_verified_identity),
    ):
        data, content_type, filename = await run_in_threadpool(
            request.app.state.caregiver_service.private_document,
            caregiver_uid,
            patient_uid,
            resource_type,
            resource_id,
        )
        encoded_filename = quote(filename, safe="")
        return StreamingResponse(
            iter([data]),
            media_type=content_type,
            headers={
                "Content-Disposition": (
                    f'attachment; filename="document"; filename*=UTF-8\'\'{encoded_filename}'
                ),
                "Cache-Control": "no-store",
                "X-Content-Type-Options": "nosniff",
            },
        )

    @app.post("/v1/caregiver/cleanup/account")
    async def cleanup_caregiver_account(
        request: Request,
        user_uid: str = Depends(require_verified_identity),
    ):
        relationships, invitations = await run_in_threadpool(
            request.app.state.caregiver_service.cleanup_account,
            user_uid,
        )
        return {
            "relationships_revoked": relationships,
            "invitations_revoked": invitations,
        }

    @app.post("/v1/caregiver/cleanup/health-data")
    async def cleanup_caregiver_health_data(
        request: Request,
        user_uid: str = Depends(require_verified_identity),
    ):
        relationships, invitations = await run_in_threadpool(
            request.app.state.caregiver_service.clear_patient_health_data,
            user_uid,
        )
        return {
            "relationships_revoked": relationships,
            "invitations_revoked": invitations,
        }

    @app.post(
        "/v1/medicine-info/retrieve",
        response_model=RetrievalResponse,
    )
    async def retrieve_medicine_info(
        payload: RetrievalRequest,
        request: Request,
        uid: str = Depends(require_verified_identity),
    ) -> RetrievalResponse:
        request_id = str(uuid.uuid4())
        try:
            await run_in_threadpool(app.state.quota_store.reserve, uid)
        except QuotaExceeded as error:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="quota_exceeded",
            ) from error

        result = app.state.retriever.retrieve(
            medicine_name=payload.medicine_name,
            query=payload.query,
        )
        return RetrievalResponse(
            status=result.status,
            passages=list(result.passages),
            candidates=list(result.candidates),
            message=result.message,
            request_id=request_id,
        )

    @app.post(
        "/v1/medicine-info/answer",
        response_model=MedicineAnswerResponse,
    )
    async def answer_medicine_info(
        payload: RetrievalRequest,
        request: Request,
        uid: str = Depends(require_verified_identity),
    ) -> MedicineAnswerResponse:
        request_id = str(uuid.uuid4())
        active_settings: Settings = request.app.state.settings
        if not active_settings.ai_enabled:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="feature_disabled",
            )
        provider: AIProvider | None = request.app.state.ai_provider
        if provider is None or not active_settings.ai_api_key:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_unavailable",
            )

        idempotency_store: AIIdempotencyStore | None = (
            request.app.state.ai_idempotency_store
        )
        idempotency_key = request.headers.get("Idempotency-Key")
        idempotency_fingerprint: str | None = None
        if idempotency_key is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="idempotency_key_required",
            )
        if idempotency_key is not None:
            try:
                idempotency_key = validate_idempotency_key(idempotency_key)
            except IdempotencyKeyInvalid as error:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="idempotency_key_invalid",
                ) from error
            if idempotency_store is None:
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                )
            idempotency_fingerprint = request_fingerprint(
                {
                    "medicine_name": payload.medicine_name,
                    "query": payload.query,
                    "provider": active_settings.ai_provider,
                    "model": active_settings.ai_model,
                },
                idempotency_key=idempotency_key,
            )
            try:
                decision = await run_in_threadpool(
                    idempotency_store.check,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                )
            except Exception as error:
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                ) from error
            cached_response = _idempotency_decision_response(decision)
            if cached_response is not None:
                return cached_response
            if decision.action == "settlement_pending":
                return await _resume_settlement_pending(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    decision.response,
                    request.app.state.ai_spend_store,
                    request.app.state.ai_usage_budget_store,
                )

        try:
            await run_in_threadpool(request.app.state.quota_store.reserve, uid)
        except QuotaExceeded as error:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="quota_exceeded",
            ) from error

        try:
            ensure_general_question(payload.query)
        except PersonalHealthContextError as error:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="personal_health_context_not_supported",
            ) from error

        safe_question = canonical_general_question(payload.query)
        if safe_question is None:
            return MedicineAnswerResponse(
                status=AnswerStatus.REJECTED,
                answer=(
                    "This development assistant supports only a limited set of "
                    "general medicine-label questions."
                ),
                medicine_name=payload.medicine_name,
                safety_notice=SAFETY_NOTICE,
                request_id=request_id,
            )

        result = request.app.state.retriever.retrieve(
            medicine_name=payload.medicine_name,
            query=safe_question,
        )
        if result.status == EvidenceStatus.REJECTED:
            return MedicineAnswerResponse(
                status=AnswerStatus.REJECTED,
                answer=(
                    "I can provide general medicine-label information only, "
                    "not diagnosis, dosing decisions, or individualized safety advice."
                ),
                medicine_name=payload.medicine_name,
                safety_notice=SAFETY_NOTICE,
                request_id=request_id,
            )
        if result.status == EvidenceStatus.AMBIGUOUS:
            return MedicineAnswerResponse(
                status=AnswerStatus.AMBIGUOUS,
                answer=result.message,
                medicine_name=payload.medicine_name,
                candidates=list(result.candidates),
                evidence_limitation_notice=(
                    "More than one product matched; no answer was generated."
                ),
                safety_notice=SAFETY_NOTICE,
                request_id=request_id,
            )
        if result.status == EvidenceStatus.INSUFFICIENT or not result.passages:
            return MedicineAnswerResponse(
                status=AnswerStatus.INSUFFICIENT,
                answer=INSUFFICIENT_EVIDENCE_ANSWER,
                medicine_name=payload.medicine_name,
                evidence_limitation_notice=(
                    "No sufficiently relevant retrieved evidence was available."
                ),
                safety_notice=SAFETY_NOTICE,
                request_id=request_id,
            )

        passages = tuple(
            {
                "passage_id": passage.passage_id,
                "section": passage.section,
                "text": passage.text,
            }
            for passage in result.passages
        )
        provider_medicine_name = result.passages[0].source.medicine_name
        input_token_upper_bound = provider_input_token_upper_bound(
            provider_medicine_name,
            safe_question,
            passages,
        )
        if input_token_upper_bound > active_settings.ai_max_input_tokens:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail="input_too_large",
            )

        idempotency_claimed = False
        if idempotency_key is not None:
            try:
                decision = await run_in_threadpool(
                    idempotency_store.claim,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                )
            except IdempotencyCapacityExceeded as error:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="idempotency_capacity_exceeded",
                ) from error
            except Exception as error:
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                ) from error
            cached_response = _idempotency_decision_response(decision)
            if cached_response is not None:
                return cached_response
            if decision.action == "settlement_pending":
                return await _resume_settlement_pending(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    decision.response,
                    request.app.state.ai_spend_store,
                    request.app.state.ai_usage_budget_store,
                )
            idempotency_claimed = decision.action == "claimed"

        input_price = active_settings.ai_input_price_per_million_usd
        output_price = active_settings.ai_output_price_per_million_usd
        if input_price is None or output_price is None:
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_unavailable",
            )
        maximum_cost = calculate_cost_usd(
            input_tokens=active_settings.ai_max_input_tokens,
            output_tokens=active_settings.ai_max_output_tokens,
            input_price_per_million=input_price,
            output_price_per_million=output_price,
        ) * AI_SPEND_SAFETY_MULTIPLIER

        usage_store: AIUsageBudgetStore | None = None
        usage_reservation: UsageReservation | None = None
        if active_settings.ai_provider == "gemini":
            usage_store = request.app.state.ai_usage_budget_store
            if usage_store is None:
                await _abort_idempotency_claim(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    idempotency_claimed,
                )
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                )
            try:
                usage_reservation = await run_in_threadpool(
                    usage_store.reserve,
                    active_settings.ai_max_input_tokens,
                    active_settings.ai_max_output_tokens,
                )
            except AIUsageLimitExceeded as error:
                await _abort_idempotency_claim(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    idempotency_claimed,
                )
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="quota_exceeded",
                ) from error
            except Exception as error:
                await _abort_idempotency_claim(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    idempotency_claimed,
                )
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                ) from error

        spend_store: AISpendStore | None = request.app.state.ai_spend_store
        if spend_store is None:
            await _release_usage_reservation(usage_store, usage_reservation)
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            )
        try:
            reservation = await run_in_threadpool(
                spend_store.reserve,
                maximum_cost,
            )
        except AISpendLimitExceeded as error:
            await _release_usage_reservation(usage_store, usage_reservation)
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="ai_spending_limit_reached",
            ) from error
        except Exception as error:
            await _release_usage_reservation(usage_store, usage_reservation)
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        try:
            generated = await run_in_threadpool(
                provider.generate,
                provider_medicine_name,
                safe_question,
                passages,
                max_output_tokens=active_settings.ai_max_output_tokens,
            )
        except ProviderTimeout as error:
            await _settle_failed_generation(
                spend_store,
                reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_504_GATEWAY_TIMEOUT,
                {"error": "provider_timeout"},
            )
            raise HTTPException(
                status_code=status.HTTP_504_GATEWAY_TIMEOUT,
                detail="provider_timeout",
            ) from error
        except ProviderRateLimited as error:
            await _settle_failed_generation(
                spend_store,
                reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_503_SERVICE_UNAVAILABLE,
                {"error": "provider_rate_limited"},
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_rate_limited",
            ) from error
        except ProviderUnavailable as error:
            await _settle_failed_generation(
                spend_store,
                reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_503_SERVICE_UNAVAILABLE,
                {"error": "provider_unavailable"},
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_unavailable",
            ) from error
        except ProviderMalformedResponse as error:
            await _settle_failed_generation(
                spend_store,
                reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            ) from error
        except Exception:
            await _settle_failed_generation(
                spend_store,
                reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_500_INTERNAL_SERVER_ERROR,
                {"error": "internal_error"},
            )
            raise

        if (
            not isinstance(generated, ProviderGeneration)
            or not isinstance(generated.answer, str)
            or len(generated.answer) > 3000
            or not isinstance(generated.cited_passage_ids, tuple)
            or not isinstance(generated.insufficient_evidence, bool)
            or (
                generated.usage is not None
                and not _is_valid_provider_usage(generated.usage)
            )
        ):
            try:
                await _defer_idempotency_settlement(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    idempotency_claimed,
                    _settlement_recovery_data(
                        reservation,
                        usage_reservation,
                        None,
                        None,
                        None,
                    ),
                )
                await _settle_generation_reservations(
                    spend_store,
                    reservation,
                    None,
                    usage_store,
                    usage_reservation,
                    None,
                    None,
                )
            except Exception as error:
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="ai_budget_unavailable",
                ) from error
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            )

        actual_cost: Decimal | None = None
        if isinstance(generated.usage, ProviderUsage):
            try:
                actual_cost = calculate_cost_usd(
                    input_tokens=generated.usage.input_tokens,
                    output_tokens=generated.usage.output_tokens,
                    input_price_per_million=input_price,
                    output_price_per_million=output_price,
                )
            except (ArithmeticError, TypeError, ValueError):
                actual_cost = None
                usage_metadata_invalid = True
            else:
                usage_metadata_invalid = False
        else:
            usage_metadata_invalid = False
        try:
            await _defer_idempotency_settlement(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                _settlement_recovery_data(
                    reservation,
                    usage_reservation,
                    actual_cost,
                    (
                        generated.usage.input_tokens
                        if isinstance(generated.usage, ProviderUsage)
                        else None
                    ),
                    (
                        generated.usage.output_tokens
                        if isinstance(generated.usage, ProviderUsage)
                        else None
                    ),
                ),
            )
            spend_within_reservation, usage_within_reservation = (
                await _settle_generation_reservations(
                    spend_store,
                    reservation,
                    actual_cost,
                    usage_store,
                    usage_reservation,
                    (
                        generated.usage.input_tokens
                        if isinstance(generated.usage, ProviderUsage)
                        else None
                    ),
                    (
                        generated.usage.output_tokens
                        if isinstance(generated.usage, ProviderUsage)
                        else None
                    ),
                )
            )
        except Exception as error:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        usage_within_request_limits = (
            not isinstance(generated.usage, ProviderUsage)
            or (
                generated.usage.input_tokens
                <= active_settings.ai_max_input_tokens
                and generated.usage.output_tokens
                <= active_settings.ai_max_output_tokens
            )
        )
        if not (
            spend_within_reservation
            and usage_within_reservation
            and usage_within_request_limits
            and not usage_metadata_invalid
        ):
            _LOGGER.error(
                "AI provider usage exceeded a reservation or configured limit "
                "(request_id=%s)",
                request_id,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            )

        if generated.insufficient_evidence:
            response = MedicineAnswerResponse(
                status=AnswerStatus.INSUFFICIENT,
                answer=INSUFFICIENT_EVIDENCE_ANSWER,
                medicine_name=provider_medicine_name,
                evidence_limitation_notice=(
                    "The retrieved passages did not support a reliable answer."
                ),
                safety_notice=SAFETY_NOTICE,
                request_id=request_id,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_200_OK,
                jsonable_encoder(response),
            )
            return response

        available_passages = {
            passage.passage_id: passage for passage in result.passages
        }
        cited_ids = generated.cited_passage_ids
        if (
            not isinstance(cited_ids, tuple)
            or len(cited_ids) > 5
            or any(not isinstance(passage_id, str) for passage_id in cited_ids)
            or not cited_ids
            or len(set(cited_ids)) != len(cited_ids)
            or any(passage_id not in available_passages for passage_id in cited_ids)
            or not is_extractively_supported_answer(
                generated.answer,
                tuple(
                    available_passages[passage_id].text
                    for passage_id in cited_ids
                    if passage_id in available_passages
                ),
            )
        ):
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            )

        sources = []
        seen_document_ids: set[str] = set()
        for passage_id in cited_ids:
            source = available_passages[passage_id].source
            if source.document_id not in seen_document_ids:
                sources.append(source)
                seen_document_ids.add(source.document_id)
        response = MedicineAnswerResponse(
            status=AnswerStatus.GENERATED,
            answer=generated.answer.strip(),
            medicine_name=provider_medicine_name,
            sources=sources,
            safety_notice=SAFETY_NOTICE,
            request_id=request_id,
        )
        await _complete_idempotency_claim(
            idempotency_store,
            uid,
            idempotency_key,
            idempotency_fingerprint,
            idempotency_claimed,
            status.HTTP_200_OK,
            jsonable_encoder(response),
        )
        return response

    @app.post(
        "/v1/medicine-info/image-analysis",
        response_model=MedicineImageAnalysisResponse,
    )
    async def analyze_medicine_image(
        request: Request,
        uid: str = Depends(require_verified_identity),
        image: UploadFile = File(...),
        analysis_type: str = Form(...),
        consent: str = Form(...),
        privacy_reviewed: str = Form(...),
        consent_version: str = Form(...),
    ) -> MedicineImageAnalysisResponse:
        request_id = str(uuid.uuid4())
        active_settings: Settings = request.app.state.settings
        if (
            not active_settings.ai_enabled
            or active_settings.ai_provider != "gemini"
            or not active_settings.ai_api_key
        ):
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="feature_disabled",
            )
        provider = request.app.state.ai_provider
        if not isinstance(provider, ImageAIProvider):
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_unavailable",
            )
        if analysis_type not in {"package", "tablet"}:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="invalid_request",
            )
        if consent != "true" or consent_version != "medicine-image-v1":
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="consent_required",
            )
        if privacy_reviewed != "true":
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="privacy_review_required",
            )
        if image.content_type not in {"image/jpeg", "image/png"}:
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail="unsupported_media_type",
            )
        try:
            upload_bytes = await image.read(MAX_MEDICINE_IMAGE_BYTES + 1)
            sanitized_image = sanitize_medicine_image(
                upload_bytes,
                image.content_type,
            )
        except MedicineImageTooLarge as error:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail="image_too_large",
            ) from error
        except UnsupportedMedicineImage as error:
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail="unsupported_media_type",
            ) from error
        except InvalidMedicineImage as error:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="invalid_image",
            ) from error
        finally:
            await image.close()

        idempotency_key = request.headers.get("Idempotency-Key")
        if idempotency_key is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="idempotency_key_required",
            )
        try:
            idempotency_key = validate_idempotency_key(idempotency_key)
        except IdempotencyKeyInvalid as error:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="idempotency_key_invalid",
            ) from error

        idempotency_store: AIIdempotencyStore | None = (
            request.app.state.ai_idempotency_store
        )
        if idempotency_store is None:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            )
        idempotency_fingerprint = request_fingerprint(
            {
                "analysis_type": analysis_type,
                "image_sha256": hashlib.sha256(sanitized_image.data).hexdigest(),
                "mime_type": sanitized_image.mime_type,
                "model": active_settings.ai_model,
                "provider": "gemini",
            },
            idempotency_key=idempotency_key,
        )
        try:
            decision = await run_in_threadpool(
                idempotency_store.check,
                uid,
                idempotency_key,
                idempotency_fingerprint,
            )
        except Exception as error:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error
        cached_response = _idempotency_decision_response(decision)
        if cached_response is not None:
            return cached_response
        if decision.action == "settlement_pending":
            return await _resume_settlement_pending(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                decision.response,
                request.app.state.ai_spend_store,
                request.app.state.ai_usage_budget_store,
            )

        try:
            decision = await run_in_threadpool(
                idempotency_store.claim,
                uid,
                idempotency_key,
                idempotency_fingerprint,
            )
        except IdempotencyCapacityExceeded as error:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="idempotency_capacity_exceeded",
            ) from error
        except Exception as error:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error
        cached_response = _idempotency_decision_response(decision)
        if cached_response is not None:
            return cached_response
        if decision.action == "settlement_pending":
            return await _resume_settlement_pending(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                decision.response,
                request.app.state.ai_spend_store,
                request.app.state.ai_usage_budget_store,
            )
        idempotency_claimed = decision.action == "claimed"

        try:
            await run_in_threadpool(request.app.state.quota_store.reserve, uid)
            image_quota_store: ImageRequestQuotaStore | None = (
                request.app.state.image_quota_store
            )
            if image_quota_store is None:
                raise RuntimeError("The image-analysis quota is unavailable.")
            await run_in_threadpool(image_quota_store.reserve, uid)
        except QuotaExceeded as error:
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="image_quota_exceeded",
            ) from error
        except Exception as error:
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        input_price = active_settings.ai_input_price_per_million_usd
        output_price = active_settings.ai_output_price_per_million_usd
        usage_store: AIUsageBudgetStore | None = (
            request.app.state.ai_usage_budget_store
        )
        spend_store: AISpendStore | None = request.app.state.ai_spend_store
        if (
            input_price is None
            or output_price is None
            or usage_store is None
            or spend_store is None
        ):
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            )

        maximum_cost = calculate_cost_usd(
            input_tokens=active_settings.ai_max_input_tokens,
            output_tokens=active_settings.ai_max_output_tokens,
            input_price_per_million=input_price,
            output_price_per_million=output_price,
        ) * AI_SPEND_SAFETY_MULTIPLIER
        try:
            usage_reservation = await run_in_threadpool(
                usage_store.reserve,
                active_settings.ai_max_input_tokens,
                active_settings.ai_max_output_tokens,
            )
        except AIUsageLimitExceeded as error:
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="quota_exceeded",
            ) from error
        except Exception as error:
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        try:
            spend_reservation = await run_in_threadpool(
                spend_store.reserve,
                maximum_cost,
            )
        except AISpendLimitExceeded as error:
            await _release_usage_reservation(usage_store, usage_reservation)
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="ai_spending_limit_reached",
            ) from error
        except Exception as error:
            await _release_usage_reservation(usage_store, usage_reservation)
            await _abort_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        async def fail_image_generation(
            response_status: int,
            error_code: str,
        ) -> None:
            await _settle_failed_generation(
                spend_store,
                spend_reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                response_status,
                {"error": error_code},
            )
            raise HTTPException(
                status_code=response_status,
                detail=error_code,
            )

        try:
            generated = await run_in_threadpool(
                provider.analyze_image,
                sanitized_image.data,
                sanitized_image.mime_type,
                analysis_type,
                max_output_tokens=active_settings.ai_max_output_tokens,
            )
        except ProviderTimeout as error:
            await fail_image_generation(
                status.HTTP_504_GATEWAY_TIMEOUT,
                "provider_timeout",
            )
            raise error
        except ProviderRateLimited as error:
            await fail_image_generation(
                status.HTTP_503_SERVICE_UNAVAILABLE,
                "provider_rate_limited",
            )
            raise error
        except ProviderUnavailable as error:
            await fail_image_generation(
                status.HTTP_503_SERVICE_UNAVAILABLE,
                "provider_unavailable",
            )
            raise error
        except ProviderMalformedResponse as error:
            await fail_image_generation(
                status.HTTP_502_BAD_GATEWAY,
                "provider_invalid_response",
            )
            raise error
        except Exception as error:
            await _settle_failed_generation(
                spend_store,
                spend_reservation,
                usage_store,
                usage_reservation,
                idempotency_store=idempotency_store,
                user_uid=uid,
                idempotency_key=idempotency_key,
                idempotency_fingerprint=idempotency_fingerprint,
                idempotency_claimed=idempotency_claimed,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_500_INTERNAL_SERVER_ERROR,
                {"error": "internal_error"},
            )
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="provider_unavailable",
            ) from error

        if (
            not isinstance(generated, ProviderImageGeneration)
            or not _is_valid_provider_usage(generated.usage)
        ):
            await fail_image_generation(
                status.HTTP_502_BAD_GATEWAY,
                "provider_invalid_response",
            )

        assert isinstance(generated, ProviderImageGeneration)
        assert isinstance(generated.usage, ProviderUsage)
        try:
            actual_cost = calculate_cost_usd(
                input_tokens=generated.usage.input_tokens,
                output_tokens=generated.usage.output_tokens,
                input_price_per_million=input_price,
                output_price_per_million=output_price,
            )
        except (ArithmeticError, TypeError, ValueError):
            actual_cost = None

        try:
            await _defer_idempotency_settlement(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                _settlement_recovery_data(
                    spend_reservation,
                    usage_reservation,
                    actual_cost,
                    generated.usage.input_tokens,
                    generated.usage.output_tokens,
                ),
            )
            spend_within_reservation, usage_within_reservation = (
                await _settle_generation_reservations(
                    spend_store,
                    spend_reservation,
                    actual_cost,
                    usage_store,
                    usage_reservation,
                    generated.usage.input_tokens,
                    generated.usage.output_tokens,
                )
            )
        except Exception as error:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            ) from error

        usage_within_request_limits = (
            generated.usage.input_tokens <= active_settings.ai_max_input_tokens
            and generated.usage.output_tokens
            <= active_settings.ai_max_output_tokens
        )
        if not (
            actual_cost is not None
            and spend_within_reservation
            and usage_within_reservation
            and usage_within_request_limits
        ):
            _LOGGER.error(
                "Image analysis usage exceeded a reservation or configured limit "
                "(request_id=%s)",
                request_id,
            )
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            )

        if (
            not isinstance(generated.fields, tuple)
            or not isinstance(generated.observations, tuple)
            or not isinstance(generated.uncertainty, str)
            or not isinstance(generated.abstained, bool)
        ):
            await _complete_idempotency_claim(
                idempotency_store,
                uid,
                idempotency_key,
                idempotency_fingerprint,
                idempotency_claimed,
                status.HTTP_502_BAD_GATEWAY,
                {"error": "provider_invalid_response"},
            )
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="provider_invalid_response",
            )

        if analysis_type == "tablet":
            response = MedicineImageAnalysisResponse(
                status="abstained",
                analysis_type="tablet",
                observations=[
                    MedicineImageObservation(
                        feature=item.feature,
                        observation=item.observation,
                        confidence=item.confidence,
                    )
                    for item in generated.observations
                ],
                possible_matches=[],
                message=(
                    "No verified tablet-imprint identification catalog is "
                    "configured. These visual observations are not an "
                    "identification; ask a pharmacist to confirm the tablet."
                ),
                uncertainty=generated.uncertainty,
                safety_notice=_IMAGE_SAFETY_NOTICE,
                request_id=request_id,
            )
        else:
            supplied_fields = {
                field.name: field
                for field in generated.fields
                if isinstance(field, ProviderImageField)
            }
            if len(supplied_fields) != len(generated.fields) or any(
                name not in _PACKAGE_IMAGE_FIELDS for name in supplied_fields
            ):
                await _complete_idempotency_claim(
                    idempotency_store,
                    uid,
                    idempotency_key,
                    idempotency_fingerprint,
                    idempotency_claimed,
                    status.HTTP_502_BAD_GATEWAY,
                    {"error": "provider_invalid_response"},
                )
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail="provider_invalid_response",
                )
            response_fields = [
                MedicineImageField(
                    name=name,
                    visible_text=(
                        supplied_fields[name].visible_text
                        if name in supplied_fields
                        else None
                    ),
                    interpretation=(
                        supplied_fields[name].interpretation
                        if name in supplied_fields
                        else None
                    ),
                    confidence=(
                        supplied_fields[name].confidence
                        if name in supplied_fields
                        else "low"
                    ),
                )
                for name in _PACKAGE_IMAGE_FIELDS
            ]
            has_visible_details = any(
                field.visible_text for field in response_fields
            )
            abstained = generated.abstained or not has_visible_details
            response = MedicineImageAnalysisResponse(
                status="abstained" if abstained else "analyzed",
                analysis_type="package",
                fields=response_fields,
                possible_matches=[],
                message=(
                    "Readable package text was extracted. Compare every value "
                    "with the package before using it."
                    if not abstained
                    else "The image did not provide enough readable package text. "
                    "Try a clearer, uncropped view of the package."
                ),
                uncertainty=generated.uncertainty,
                safety_notice=_IMAGE_SAFETY_NOTICE,
                request_id=request_id,
            )

        await _complete_idempotency_claim(
            idempotency_store,
            uid,
            idempotency_key,
            idempotency_fingerprint,
            idempotency_claimed,
            status.HTTP_200_OK,
            jsonable_encoder(response),
        )
        return response

    return app


async def _settle_failed_generation(
    spend_store: AISpendStore,
    reservation,
    usage_store: AIUsageBudgetStore | None = None,
    usage_reservation: UsageReservation | None = None,
    *,
    idempotency_store: AIIdempotencyStore | None,
    user_uid: str,
    idempotency_key: str,
    idempotency_fingerprint: str,
    idempotency_claimed: bool,
) -> None:
    try:
        await _defer_idempotency_settlement(
            idempotency_store,
            user_uid,
            idempotency_key,
            idempotency_fingerprint,
            idempotency_claimed,
            _settlement_recovery_data(
                reservation,
                usage_reservation,
                None,
                None,
                None,
            ),
        )
        await _settle_generation_reservations(
            spend_store,
            reservation,
            None,
            usage_store,
            usage_reservation,
            None,
            None,
        )
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


async def _settle_generation_reservations(
    spend_store: AISpendStore,
    spend_reservation,
    actual_cost_usd: Decimal | None,
    usage_store: AIUsageBudgetStore | None,
    usage_reservation: UsageReservation | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> tuple[bool, bool]:
    if usage_store is None and usage_reservation is None:
        spend_result = await run_in_threadpool(
            spend_store.settle,
            spend_reservation,
            actual_cost_usd,
        )
        return spend_result, True
    if usage_store is None or usage_reservation is None:
        raise RuntimeError("AI usage reservation is incomplete.")
    return await run_in_threadpool(
        settle_gemini_accounting,
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        actual_cost_usd,
        actual_input_tokens,
        actual_output_tokens,
    )


async def _release_usage_reservation(
    usage_store: AIUsageBudgetStore | None,
    reservation: UsageReservation | None,
) -> None:
    if usage_store is None or reservation is None:
        return
    try:
        await run_in_threadpool(usage_store.release, reservation)
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


async def _abort_idempotency_claim(
    store: AIIdempotencyStore | None,
    user_uid: str,
    key: str | None,
    fingerprint: str | None,
    claimed: bool,
) -> None:
    if not claimed:
        return
    if store is None or key is None or fingerprint is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        )
    try:
        await run_in_threadpool(store.abort, user_uid, key, fingerprint)
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


async def _complete_idempotency_claim(
    store: AIIdempotencyStore | None,
    user_uid: str,
    key: str | None,
    fingerprint: str | None,
    claimed: bool,
    response_status: int,
    response: dict[str, object],
) -> None:
    if not claimed:
        return
    if store is None or key is None or fingerprint is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        )
    try:
        await run_in_threadpool(
            store.complete,
            user_uid,
            key,
            fingerprint,
            response_status,
            response,
        )
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


async def _defer_idempotency_settlement(
    store: AIIdempotencyStore | None,
    user_uid: str,
    key: str | None,
    fingerprint: str | None,
    claimed: bool,
    settlement: dict[str, object],
) -> None:
    if not claimed:
        return
    if store is None or key is None or fingerprint is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        )
    try:
        await run_in_threadpool(
            store.defer_settlement,
            user_uid,
            key,
            fingerprint,
            settlement,
        )
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


def _settlement_recovery_data(
    spend_reservation: SpendReservation,
    usage_reservation: UsageReservation | None,
    actual_cost_usd: Decimal | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> dict[str, object]:
    return {
        "spend_reservation": {
            "reservation_id": spend_reservation.reservation_id,
            "month": spend_reservation.month,
            "reserved_microusd": spend_reservation.reserved_microusd,
        },
        "usage_reservation": (
            {
                "reservation_id": usage_reservation.reservation_id,
                "month": usage_reservation.month,
                "provider": usage_reservation.provider,
                "model": usage_reservation.model,
                "input_tokens": usage_reservation.input_tokens,
                "output_tokens": usage_reservation.output_tokens,
            }
            if usage_reservation is not None
            else None
        ),
        "actual_cost_usd": (
            str(actual_cost_usd) if actual_cost_usd is not None else None
        ),
        "actual_input_tokens": actual_input_tokens,
        "actual_output_tokens": actual_output_tokens,
    }


async def _resume_settlement_pending(
    store: AIIdempotencyStore,
    user_uid: str,
    key: str,
    fingerprint: str,
    settlement: dict[str, object] | None,
    spend_store: AISpendStore | None,
    usage_store: AIUsageBudgetStore | None,
) -> JSONResponse:
    try:
        if not isinstance(settlement, dict) or spend_store is None:
            raise ValueError("AI settlement recovery data is invalid.")
        spend_data = settlement.get("spend_reservation")
        usage_data = settlement.get("usage_reservation")
        if not isinstance(spend_data, dict):
            raise ValueError("AI settlement recovery data is invalid.")
        spend_reservation = SpendReservation(
            reservation_id=_required_recovery_string(
                spend_data,
                "reservation_id",
            ),
            month=_required_recovery_string(spend_data, "month"),
            reserved_microusd=_required_recovery_int(
                spend_data,
                "reserved_microusd",
            ),
        )
        usage_reservation = None
        if usage_data is not None:
            if not isinstance(usage_data, dict) or usage_store is None:
                raise ValueError("AI settlement recovery data is invalid.")
            usage_reservation = UsageReservation(
                reservation_id=_required_recovery_string(
                    usage_data,
                    "reservation_id",
                ),
                month=_required_recovery_string(usage_data, "month"),
                provider=_required_recovery_string(usage_data, "provider"),
                model=_required_recovery_string(usage_data, "model"),
                input_tokens=_required_recovery_int(
                    usage_data,
                    "input_tokens",
                ),
                output_tokens=_required_recovery_int(
                    usage_data,
                    "output_tokens",
                ),
            )
        cost_value = settlement.get("actual_cost_usd")
        actual_cost = Decimal(cost_value) if isinstance(cost_value, str) else None
        if actual_cost is not None and (
            not actual_cost.is_finite() or actual_cost < 0
        ):
            raise ValueError("AI settlement recovery data is invalid.")
        actual_input_tokens = _optional_recovery_int(
            settlement,
            "actual_input_tokens",
        )
        actual_output_tokens = _optional_recovery_int(
            settlement,
            "actual_output_tokens",
        )
        await _settle_generation_reservations(
            spend_store,
            spend_reservation,
            actual_cost,
            usage_store,
            usage_reservation,
            actual_input_tokens,
            actual_output_tokens,
        )
        response_body = {"error": "ai_budget_unavailable"}
        await _complete_idempotency_claim(
            store,
            user_uid,
            key,
            fingerprint,
            True,
            status.HTTP_503_SERVICE_UNAVAILABLE,
            response_body,
        )
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content=response_body,
        )
    except HTTPException:
        raise
    except Exception as error:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ai_budget_unavailable",
        ) from error


def _required_recovery_string(
    data: dict[str, object],
    key: str,
) -> str:
    value = data.get(key)
    if not isinstance(value, str) or not value:
        raise ValueError("AI settlement recovery data is invalid.")
    return value


def _required_recovery_int(data: dict[str, object], key: str) -> int:
    value = data.get(key)
    if not isinstance(value, int) or isinstance(value, bool) or value < 0:
        raise ValueError("AI settlement recovery data is invalid.")
    return value


def _optional_recovery_int(
    data: dict[str, object],
    key: str,
) -> int | None:
    value = data.get(key)
    if value is None:
        return None
    return _required_recovery_int(data, key)


def _idempotency_decision_response(
    decision: IdempotencyDecision,
) -> JSONResponse | None:
    if decision.action == "replay":
        if decision.status_code is None or decision.response is None:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="ai_budget_unavailable",
            )
        return JSONResponse(
            status_code=decision.status_code,
            content=decision.response,
        )
    if decision.action == "conflict":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="idempotency_conflict",
        )
    if decision.action == "in_progress":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="idempotency_in_progress",
        )
    if decision.action in {"new", "claimed", "settlement_pending"}:
        return None
    raise HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="ai_budget_unavailable",
    )


async def _settle_usage_reservation(
    usage_store: AIUsageBudgetStore | None,
    reservation: UsageReservation | None,
    actual_input_tokens: int | None,
    actual_output_tokens: int | None,
) -> bool:
    if usage_store is None or reservation is None:
        return True
    return await run_in_threadpool(
        usage_store.settle,
        reservation,
        actual_input_tokens,
        actual_output_tokens,
    )


def _is_valid_provider_usage(usage: object) -> bool:
    return (
        isinstance(usage, ProviderUsage)
        and type(usage.input_tokens) is int
        and usage.input_tokens >= 0
        and type(usage.output_tokens) is int
        and usage.output_tokens >= 0
    )


app = create_app()
