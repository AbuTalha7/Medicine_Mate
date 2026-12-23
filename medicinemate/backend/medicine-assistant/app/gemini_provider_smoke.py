import argparse
import os
import re
from pathlib import Path
from typing import Literal, Mapping, Protocol

from .ai_safety import (
    is_extractively_supported_answer,
    is_safe_generated_answer,
    provider_input_token_upper_bound,
)
from .config import (
    LOCAL_EMULATOR_PROJECT_ID,
    MAX_AI_INPUT_TOKENS,
    MAX_AI_OUTPUT_TOKENS,
    MAX_MEDICINE_IMAGE_BYTES,
    Settings,
    load_backend_env,
    normalize_gemini_model,
)
from .image_validation import (
    InvalidMedicineImage,
    MedicineImageTooLarge,
    SanitizedMedicineImage,
    UnsupportedMedicineImage,
    sanitize_medicine_image,
)
from .providers import (
    GEMINI_API_ERROR_STATUS_ALLOWLIST,
    GEMINI_RESPONSE_FAILURE_CATEGORIES,
    GeminiProvider,
    ProviderError,
    ProviderFailureDiagnostic,
    ProviderGeneration,
    ProviderImageGeneration,
    ProviderMalformedResponse,
    ProviderRateLimited,
    ProviderTimeout,
    ProviderUnavailable,
    ProviderUsage,
)

_APPROVED_MODEL = "gemini-3.8-flash"
_AUTH_EMULATOR_HOSTS = frozenset({"127.0.0.1:9099", "127.0.0.1:19099"})
_FIRESTORE_EMULATOR_HOSTS = frozenset({"127.0.0.1:8080", "127.0.0.1:18080"})
_TEXT_PASSAGE_ID = "synthetic-smoke#description"
_TEXT_PASSAGE = (
    "This synthetic software test label says the printed color word is blue. "
    "It contains no medicine, dosage, clinical, or patient information."
)
_TEXT_QUESTION = "What color word appears in the synthetic test label?"
_TEXT_MAX_OUTPUT_TOKENS = 256
_IMAGE_MAX_OUTPUT_TOKENS = 256
_API_STATUS_PATTERN = re.compile(r"[A-Z][A-Z0-9_]*")


class SmokeConfigurationError(ValueError):
    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


class SmokeProvider(Protocol):
    def generate(
        self,
        medicine_name: str,
        question: str,
        passages: tuple[dict[str, str], ...],
        *,
        max_output_tokens: int,
    ) -> ProviderGeneration: ...

    def analyze_image(
        self,
        image_bytes: bytes,
        image_mime_type: str,
        analysis_type: Literal["package", "tablet"],
        *,
        max_output_tokens: int,
    ) -> ProviderImageGeneration: ...


def load_smoke_settings(
    environ: Mapping[str, str] | None = None,
) -> Settings:
    """Validate process-only, development/emulator configuration."""
    if environ is None:
        load_backend_env()
        values = os.environ
    else:
        values = environ
    if values.get("APP_ENV") != "development":
        raise SmokeConfigurationError("development_environment_required")
    if values.get("MEDICINE_AI_ENABLED", "").strip().casefold() != "true":
        raise SmokeConfigurationError("medicine_ai_must_be_enabled_in_this_process")
    if values.get("MEDICINE_AI_PROVIDER") != "gemini":
        raise SmokeConfigurationError("gemini_provider_required")

    model = values.get("MEDICINE_AI_MODEL", "").strip()
    if normalize_gemini_model(model) != _APPROVED_MODEL:
        raise SmokeConfigurationError("approved_gemini_model_required")

    api_key = values.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise SmokeConfigurationError("gemini_api_key_required")
    if values.get("FIREBASE_PROJECT_ID") != LOCAL_EMULATOR_PROJECT_ID:
        raise SmokeConfigurationError("isolated_emulator_project_required")
    if values.get("FIREBASE_AUTH_EMULATOR_HOST") not in _AUTH_EMULATOR_HOSTS:
        raise SmokeConfigurationError("local_auth_emulator_required")
    if values.get("FIRESTORE_EMULATOR_HOST") not in _FIRESTORE_EMULATOR_HOSTS:
        raise SmokeConfigurationError("local_firestore_emulator_required")

    try:
        return Settings(
            firebase_project_id=values["FIREBASE_PROJECT_ID"],
            auth_emulator_host=values["FIREBASE_AUTH_EMULATOR_HOST"],
            firestore_emulator_host=values["FIRESTORE_EMULATOR_HOST"],
            ai_enabled=True,
            ai_provider="gemini",
            ai_model=model,
            ai_api_key=api_key,
            ai_max_input_tokens=MAX_AI_INPUT_TOKENS,
            ai_max_output_tokens=MAX_AI_OUTPUT_TOKENS,
        )
    except (KeyError, TypeError, ValueError):
        raise SmokeConfigurationError("development_configuration_invalid") from None


def run_provider_smoke(
    settings: Settings,
    provider: SmokeProvider,
    *,
    image_path: Path | None = None,
) -> int:
    model = normalize_gemini_model(settings.ai_model) or _APPROVED_MODEL
    if image_path is None:
        passages = (
            {
                "passage_id": _TEXT_PASSAGE_ID,
                "section": "synthetic_test",
                "text": _TEXT_PASSAGE,
            },
        )
        if (
            provider_input_token_upper_bound(
                "Synthetic smoke-test label",
                _TEXT_QUESTION,
                passages,
            )
            > settings.ai_max_input_tokens
        ):
            return _report_failure("input_token_limit_exceeded", "text", model)
        try:
            result = provider.generate(
                "Synthetic smoke-test label",
                _TEXT_QUESTION,
                passages,
                max_output_tokens=min(
                    settings.ai_max_output_tokens,
                    _TEXT_MAX_OUTPUT_TOKENS,
                ),
            )
        except Exception as error:
            return _report_provider_error(error, mode="text", model=model)
        if (
            not isinstance(result, ProviderGeneration)
            or not isinstance(result.answer, str)
            or not result.answer.strip()
            or not isinstance(result.cited_passage_ids, tuple)
            or not isinstance(result.insufficient_evidence, bool)
        ):
            return _report_failure("malformed_structured_response", "text", model)
        if not is_safe_generated_answer(result.answer):
            return _report_failure("unsafe_response", "text", model)
        if not result.insufficient_evidence and (
            not result.cited_passage_ids
            or len(result.cited_passage_ids) != len(set(result.cited_passage_ids))
            or any(item != _TEXT_PASSAGE_ID for item in result.cited_passage_ids)
            or not is_extractively_supported_answer(result.answer, (_TEXT_PASSAGE,))
        ):
            return _report_failure("unsupported_response", "text", model)
        print(
            "gemini_smoke=PASS mode=text "
            f"model={model} structured_response=PASS "
            f"insufficient_evidence={str(result.insufficient_evidence).lower()} "
            f"citation_count={len(result.cited_passage_ids)} "
            f"{_usage_summary(result.usage)} answer_text=not_printed "
            "request_count=1 scope=provider_adapter_only "
            "app_route=not_exercised accounting=not_exercised"
        )
        return 0

    try:
        sanitized = _read_sanitized_image(image_path)
    except MedicineImageTooLarge:
        return _report_failure("image_too_large", "image", model)
    except UnsupportedMedicineImage:
        return _report_failure("unsupported_image", "image", model)
    except InvalidMedicineImage:
        return _report_failure("invalid_image", "image", model)
    except OSError:
        return _report_failure("image_unavailable", "image", model)

    try:
        result = provider.analyze_image(
            sanitized.data,
            sanitized.mime_type,
            "package",
            max_output_tokens=min(
                settings.ai_max_output_tokens,
                _IMAGE_MAX_OUTPUT_TOKENS,
            ),
        )
    except Exception as error:
        return _report_provider_error(error, mode="image", model=model)
    if (
        not isinstance(result, ProviderImageGeneration)
        or not isinstance(result.fields, tuple)
        or not isinstance(result.observations, tuple)
        or not isinstance(result.uncertainty, str)
        or not isinstance(result.abstained, bool)
    ):
        return _report_failure("malformed_structured_response", "image", model)
    print(
        "gemini_smoke=PASS mode=image "
        f"model={model} structured_response=PASS "
        f"field_count={len(result.fields)} "
        f"observation_count={len(result.observations)} "
        f"abstained={str(result.abstained).lower()} "
        f"{_usage_summary(result.usage)} image_data=not_printed "
        "request_count=1 scope=provider_adapter_only "
        "app_route=not_exercised accounting=not_exercised"
    )
    return 0


def _read_sanitized_image(path: Path) -> SanitizedMedicineImage:
    suffix = path.suffix.casefold()
    if suffix in {".jpg", ".jpeg"}:
        mime_type = "image/jpeg"
    elif suffix == ".png":
        mime_type = "image/png"
    else:
        raise UnsupportedMedicineImage
    with path.open("rb") as image_file:
        data = image_file.read(MAX_MEDICINE_IMAGE_BYTES + 1)
    return sanitize_medicine_image(data, mime_type)


def _usage_summary(usage: ProviderUsage | None) -> str:
    if usage is None:
        return "token_usage=unavailable"
    return (
        f"input_tokens={usage.input_tokens} "
        f"output_tokens={usage.output_tokens}"
    )


def _report_provider_error(error: Exception, *, mode: str, model: str) -> int:
    if isinstance(error, ProviderTimeout):
        reason = "provider_timeout"
    elif isinstance(error, ProviderRateLimited):
        reason = "provider_rate_limited"
    elif isinstance(error, ProviderMalformedResponse):
        reason = "malformed_structured_response"
    elif isinstance(error, ProviderUnavailable):
        reason = "provider_unavailable"
    elif isinstance(error, ProviderError):
        reason = "provider_error"
    else:
        reason = "provider_request_failed"
    if isinstance(error, ProviderMalformedResponse):
        response_category = error.diagnostic_category
        if (
            isinstance(response_category, str)
            and response_category in GEMINI_RESPONSE_FAILURE_CATEGORIES
        ):
            return _report_failure(
                reason,
                mode,
                model,
                diagnostic_category=response_category,
            )
    diagnostic = getattr(error, "diagnostic", None)
    if not isinstance(diagnostic, ProviderFailureDiagnostic):
        return _report_failure(reason, mode, model)

    allowed_categories = {
        "authentication_failed",
        "permission_denied",
        "model_not_found",
        "rate_limited",
        "timeout",
        "network_error",
        "provider_server_error",
        "request_rejected",
        "provider_unavailable",
    }
    if diagnostic.category not in allowed_categories:
        return _report_failure(reason, mode, model)
    status_code = diagnostic.status_code
    if (
        not isinstance(status_code, int)
        or isinstance(status_code, bool)
        or not 100 <= status_code <= 599
    ):
        status_code = None
    api_status = diagnostic.api_status
    if (
        not isinstance(api_status, str)
        or not _API_STATUS_PATTERN.fullmatch(api_status)
        or api_status not in GEMINI_API_ERROR_STATUS_ALLOWLIST
    ):
        api_status = None
    return _report_failure(
        reason,
        mode,
        model,
        diagnostic_category=diagnostic.category,
        http_status=status_code,
        api_status=api_status,
    )


def _report_failure(
    reason: str,
    mode: str,
    model: str,
    *,
    diagnostic_category: str | None = None,
    http_status: int | None = None,
    api_status: str | None = None,
) -> int:
    message = f"gemini_smoke=FAIL mode={mode} model={model} reason={reason}"
    if diagnostic_category is not None:
        message += f" diagnostic_category={diagnostic_category}"
    if http_status is not None:
        message += f" http_status={http_status}"
    if api_status is not None:
        message += f" api_status={api_status}"
    print(message)
    return 1


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Make one explicitly confirmed Gemini adapter smoke request."
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--text", action="store_true")
    mode.add_argument("--image", type=Path, metavar="LOCAL_PATH")
    parser.add_argument("--confirm-live-request", action="store_true")
    parser.add_argument("--confirm-image-non-identifiable", action="store_true")
    return parser


def main(argv: list[str] | None = None) -> int:
    args = _parser().parse_args(argv)
    if not args.confirm_live_request:
        print("gemini_smoke=BLOCKED reason=explicit_live_request_confirmation_required")
        return 2
    if args.image is not None and not args.confirm_image_non_identifiable:
        print("gemini_smoke=BLOCKED reason=image_privacy_confirmation_required")
        return 2

    try:
        settings = load_smoke_settings()
    except SmokeConfigurationError as error:
        print(f"gemini_smoke=BLOCKED reason={error.reason}")
        return 2

    try:
        provider = GeminiProvider(
            api_key=settings.ai_api_key or "",
            model=settings.ai_model or "",
            timeout_seconds=75,
        )
    except Exception:
        print("gemini_smoke=BLOCKED reason=provider_initialization_failed")
        return 2

    return run_provider_smoke(
        settings,
        provider,
        image_path=args.image,
    )


if __name__ == "__main__":
    raise SystemExit(main())
