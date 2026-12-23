import os
import json
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from decimal import Decimal, InvalidOperation
from pathlib import Path
from urllib.parse import urlparse, urlsplit

from dotenv import load_dotenv


LOCAL_EMULATOR_PROJECT_ID = "demo-medicinemate-integration"
DEVELOPMENT_EMULATOR_PROJECT_ID = "medicine-mate-dev-abutalha"
DEVELOPMENT_CLOUD_PROJECT_ID = "medicine-mate-dev-abutalha"
SUPPORTED_LOCAL_EMULATOR_PROJECT_IDS = frozenset(
    {LOCAL_EMULATOR_PROJECT_ID, DEVELOPMENT_EMULATOR_PROJECT_ID}
)
EMULATOR_RUNTIME_MODE = "emulator"
RENDER_FREE_RUNTIME_MODE = "render_free_development"
MAX_REQUEST_BYTES = 8 * 1024
MAX_MEDICINE_IMAGE_BYTES = 1024 * 1024
MAX_MEDICINE_IMAGE_REQUEST_BYTES = MAX_MEDICINE_IMAGE_BYTES + 64 * 1024
MAX_MEDICINE_IMAGE_DIMENSION = 2048
MAX_MEDICINE_IMAGE_PIXELS = 4_000_000
DAILY_IMAGE_ANALYSIS_LIMIT = 2
MAX_MEDICINE_NAME_LENGTH = 120
MAX_QUERY_LENGTH = 500
MAX_RETURNED_PASSAGES = 5
DAILY_USER_LIMIT = 10
MONTHLY_USER_LIMIT = 60
MONTHLY_GLOBAL_LIMIT = 300
MAX_AI_INPUT_TOKENS = 4096
MAX_AI_OUTPUT_TOKENS = 512
MAX_AI_MONTHLY_SPEND_USD = Decimal("5.00")
AI_SPEND_SAFETY_MULTIPLIER = Decimal("2")
GEMINI_MONTHLY_REQUEST_LIMIT = 10
GEMINI_MONTHLY_INPUT_TOKEN_LIMIT = (
    GEMINI_MONTHLY_REQUEST_LIMIT * MAX_AI_INPUT_TOKENS
)
GEMINI_MONTHLY_OUTPUT_TOKEN_LIMIT = (
    GEMINI_MONTHLY_REQUEST_LIMIT * MAX_AI_OUTPUT_TOKENS
)
VERIFIED_OPENAI_MODEL_PRICES = {
    "gpt-4o-mini": (Decimal("0.15"), Decimal("0.60")),
    "gpt-6-luna": (Decimal("0.10"), Decimal("0.50")),
}
VERIFIED_GEMINI_MODEL_PRICES = {
    "gemini-3.8-flash": (
        (
            date.min,
            date(2027, 1, 1),
            Decimal("0.75"),
            Decimal("3.75"),
        ),
        (
            date(2027, 1, 1),
            None,
            Decimal("1.50"),
            Decimal("7.50"),
        ),
    ),
}
_BACKEND_ROOT = Path(__file__).resolve().parents[1]
_BACKEND_ENV_PATH = _BACKEND_ROOT / ".env"


@dataclass(frozen=True)
class Settings:
    firebase_project_id: str
    auth_emulator_host: str
    firestore_emulator_host: str
    runtime_mode: str = EMULATOR_RUNTIME_MODE
    firebase_service_account_json: str | None = field(default=None, repr=False)
    cors_allowed_origins: tuple[str, ...] = ()
    ai_enabled: bool = False
    ai_provider: str | None = None
    ai_model: str | None = None
    ai_api_key: str | None = field(default=None, repr=False)
    openai_chat_model: str | None = None
    openai_embedding_model: str | None = None
    rag_data_dir: str = "data"
    ai_max_input_tokens: int = MAX_AI_INPUT_TOKENS
    ai_max_output_tokens: int = MAX_AI_OUTPUT_TOKENS
    ai_monthly_spend_ceiling_usd: Decimal = MAX_AI_MONTHLY_SPEND_USD
    gemini_monthly_request_limit: int = GEMINI_MONTHLY_REQUEST_LIMIT
    gemini_monthly_input_token_limit: int = GEMINI_MONTHLY_INPUT_TOKEN_LIMIT
    gemini_monthly_output_token_limit: int = GEMINI_MONTHLY_OUTPUT_TOKEN_LIMIT
    storage_emulator_host: str | None = None
    storage_bucket: str | None = None

    def __post_init__(self) -> None:
        if self.runtime_mode == EMULATOR_RUNTIME_MODE:
            if self.firebase_project_id not in SUPPORTED_LOCAL_EMULATOR_PROJECT_IDS:
                raise ValueError(
                    "The emulator backend only supports its isolated local Firebase projects."
                )
            if not _is_local_host(self.auth_emulator_host):
                raise ValueError("Firebase Auth must use a local emulator host.")
            if not _is_local_host(self.firestore_emulator_host):
                raise ValueError("Firestore must use a local emulator host.")
            if (
                self.storage_emulator_host is not None
                and not _is_local_host(self.storage_emulator_host)
            ):
                raise ValueError("Firebase Storage must use a local emulator host.")
            if self.storage_bucket is not None and not self.storage_emulator_host:
                raise ValueError(
                    "A Storage bucket requires an explicitly configured local emulator."
                )
        elif self.runtime_mode == RENDER_FREE_RUNTIME_MODE:
            if self.firebase_project_id != DEVELOPMENT_CLOUD_PROJECT_ID:
                raise ValueError(
                    "Render Free is restricted to the DevelopmentCloud Firebase project."
                )
            if (
                self.auth_emulator_host
                or self.firestore_emulator_host
                or self.storage_emulator_host
                or os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
                or os.environ.get("FIRESTORE_EMULATOR_HOST")
                or os.environ.get("STORAGE_EMULATOR_HOST")
                or os.environ.get("FIREBASE_STORAGE_EMULATOR_HOST")
            ):
                raise ValueError(
                    "Firebase emulator routing must be disabled in Render Free."
                )
            service_account = _parse_service_account(
                self.firebase_service_account_json
            )
            if service_account.get("project_id") != DEVELOPMENT_CLOUD_PROJECT_ID:
                raise ValueError(
                    "The Render service account project must match DevelopmentCloud."
                )
            if self.ai_enabled:
                raise ValueError(
                    "AI provider calls are disabled in the Render Free backend."
                )
            if self.storage_emulator_host is not None:
                raise ValueError(
                    "Firebase Storage emulator routing is not supported on Render."
                )
        else:
            raise ValueError("The backend runtime mode is not supported.")

        _validate_storage_bucket(self.storage_bucket)
        for origin in self.cors_allowed_origins:
            _validate_cors_origin(origin)

        if not 0 < self.ai_max_input_tokens <= MAX_AI_INPUT_TOKENS:
            raise ValueError("The AI input-token limit exceeds the development safety cap.")
        if not 0 < self.ai_max_output_tokens <= MAX_AI_OUTPUT_TOKENS:
            raise ValueError("The AI output-token limit exceeds the development safety cap.")
        if (
            self.ai_monthly_spend_ceiling_usd <= 0
            or self.ai_monthly_spend_ceiling_usd > MAX_AI_MONTHLY_SPEND_USD
        ):
            raise ValueError(
                "The AI monthly spending ceiling must be positive and no more than $5."
            )
        if (
            not 0 < self.gemini_monthly_request_limit <= MONTHLY_GLOBAL_LIMIT
            or not 0
            < self.gemini_monthly_input_token_limit
            <= self.gemini_monthly_request_limit * MAX_AI_INPUT_TOKENS
            or not 0
            < self.gemini_monthly_output_token_limit
            <= self.gemini_monthly_request_limit * MAX_AI_OUTPUT_TOKENS
        ):
            raise ValueError("Gemini usage limits exceed the backend safety caps.")
        if self.ai_enabled:
            if self.ai_provider not in {"openai", "gemini"}:
                raise ValueError("AI must explicitly select a supported provider.")
            if not self.ai_model or not self.ai_model.strip():
                raise ValueError("An AI model identifier must be explicitly configured.")
            if _model_prices(
                self.ai_provider,
                self.ai_model,
            ) is None:
                raise ValueError(
                    "The selected AI model has no verified spending-price configuration."
                )

    @property
    def ai_input_price_per_million_usd(self) -> Decimal | None:
        prices = _model_prices(self.ai_provider, self.ai_model)
        if prices is None:
            return None
        return prices[0]

    @property
    def ai_output_price_per_million_usd(self) -> Decimal | None:
        prices = _model_prices(self.ai_provider, self.ai_model)
        if prices is None:
            return None
        return prices[1]

    @classmethod
    def from_env(cls) -> "Settings":
        load_backend_env()
        app_env = os.environ.get("APP_ENV")
        if app_env not in {"development", "development_cloud"}:
            raise ValueError(
                "APP_ENV must be explicitly set to development or development_cloud."
            )
        runtime_mode = (
            EMULATOR_RUNTIME_MODE
            if app_env == "development"
            else RENDER_FREE_RUNTIME_MODE
        )
        project_id = os.environ.get("FIREBASE_PROJECT_ID", "")
        auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "")
        firestore_host = os.environ.get("FIRESTORE_EMULATOR_HOST", "")
        ai_provider = os.environ.get("MEDICINE_AI_PROVIDER")
        if ai_provider == "openai":
            ai_api_key = os.environ.get("OPENAI_API_KEY") or None
            ai_model = (
                os.environ.get("OPENAI_CHAT_MODEL")
                or os.environ.get("MEDICINE_AI_MODEL")
            )
        elif ai_provider == "gemini":
            ai_api_key = os.environ.get("GEMINI_API_KEY") or None
            ai_model = os.environ.get("MEDICINE_AI_MODEL")
        else:
            ai_api_key = None
            ai_model = os.environ.get("MEDICINE_AI_MODEL")
        ai_enabled = _read_bool("MEDICINE_AI_ENABLED", default=False)
        if runtime_mode == RENDER_FREE_RUNTIME_MODE and ai_enabled:
            raise ValueError(
                "AI provider calls are disabled in the Render Free backend."
            )
        return cls(
            firebase_project_id=project_id,
            auth_emulator_host=auth_host,
            firestore_emulator_host=firestore_host,
            runtime_mode=runtime_mode,
            firebase_service_account_json=(
                os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON")
                if runtime_mode == RENDER_FREE_RUNTIME_MODE
                else None
            ),
            cors_allowed_origins=parse_cors_origins(
                os.environ.get("CORS_ALLOWED_ORIGINS", "")
            ),
            storage_emulator_host=(
                os.environ.get("STORAGE_EMULATOR_HOST")
                or os.environ.get("FIREBASE_STORAGE_EMULATOR_HOST")
                or None
            ),
            ai_enabled=ai_enabled,
            ai_provider=ai_provider,
            ai_model=ai_model,
            ai_api_key=ai_api_key,
            openai_chat_model=os.environ.get("OPENAI_CHAT_MODEL"),
            openai_embedding_model=os.environ.get("OPENAI_EMBEDDING_MODEL"),
            rag_data_dir=os.environ.get("RAG_DATA_DIR", "data"),
            ai_max_input_tokens=_read_int(
                "MEDICINE_AI_MAX_INPUT_TOKENS",
                default=MAX_AI_INPUT_TOKENS,
            ),
            ai_max_output_tokens=_read_int(
                "MEDICINE_AI_MAX_OUTPUT_TOKENS",
                default=MAX_AI_OUTPUT_TOKENS,
            ),
            ai_monthly_spend_ceiling_usd=_read_decimal(
                "MEDICINE_AI_MONTHLY_SPEND_CEILING_USD",
                default=MAX_AI_MONTHLY_SPEND_USD,
            ),
            gemini_monthly_request_limit=_read_int(
                "MEDICINE_AI_GEMINI_MONTHLY_REQUEST_LIMIT",
                default=GEMINI_MONTHLY_REQUEST_LIMIT,
            ),
            gemini_monthly_input_token_limit=_read_int(
                "MEDICINE_AI_GEMINI_MONTHLY_INPUT_TOKEN_LIMIT",
                default=GEMINI_MONTHLY_INPUT_TOKEN_LIMIT,
            ),
            gemini_monthly_output_token_limit=_read_int(
                "MEDICINE_AI_GEMINI_MONTHLY_OUTPUT_TOKEN_LIMIT",
                default=GEMINI_MONTHLY_OUTPUT_TOKEN_LIMIT,
            ),
            storage_bucket=os.environ.get("FIREBASE_STORAGE_BUCKET") or None,
        )


def load_backend_env() -> None:
    load_dotenv(dotenv_path=_BACKEND_ENV_PATH, override=False)


def _is_local_host(value: str) -> bool:
    parsed = urlparse(value if "://" in value else f"http://{value}")
    return parsed.hostname in {"127.0.0.1", "localhost"} and parsed.port is not None


def _parse_service_account(value: str | None) -> dict[str, object]:
    if not value:
        raise ValueError("FIREBASE_SERVICE_ACCOUNT_JSON is required for Render Free.")
    try:
        service_account = json.loads(value)
    except (TypeError, json.JSONDecodeError):
        raise ValueError(
            "FIREBASE_SERVICE_ACCOUNT_JSON must contain valid service-account JSON."
        ) from None
    if (
        not isinstance(service_account, dict)
        or service_account.get("type") != "service_account"
        or not isinstance(service_account.get("project_id"), str)
        or not isinstance(service_account.get("client_email"), str)
        or not isinstance(service_account.get("private_key"), str)
        or not isinstance(service_account.get("token_uri"), str)
    ):
        raise ValueError(
            "FIREBASE_SERVICE_ACCOUNT_JSON is missing required service-account fields."
        )
    return service_account


def _validate_storage_bucket(bucket: str | None) -> None:
    if bucket is not None and (
        not bucket
        or bucket != bucket.strip()
        or "://" in bucket
        or "/" in bucket
        or any(character.isspace() for character in bucket)
        or len(bucket) > 255
    ):
        raise ValueError("FIREBASE_STORAGE_BUCKET must be a bucket name only.")


def _validate_cors_origin(origin: str) -> None:
    parsed = urlsplit(origin)
    if (
        not origin
        or origin == "*"
        or parsed.scheme != "https"
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
        or parsed.path
        or parsed.query
        or parsed.fragment
        or parsed.port not in (None, 443)
        or origin != f"https://{parsed.netloc}"
    ):
        raise ValueError("CORS_ALLOWED_ORIGINS must contain exact HTTPS origins.")


def parse_cors_origins(value: str) -> tuple[str, ...]:
    origins = tuple(origin.strip() for origin in value.split(",") if origin.strip())
    for origin in origins:
        _validate_cors_origin(origin)
    return origins


def normalize_gemini_model(model: str | None) -> str | None:
    if model is None:
        return None
    normalized = model.strip()
    if normalized.startswith("models/"):
        normalized = normalized[len("models/") :]
    return normalized


def _model_prices(
    provider: str | None,
    model: str | None,
    *,
    as_of: date | None = None,
) -> tuple[Decimal, Decimal] | None:
    if provider == "openai":
        return VERIFIED_OPENAI_MODEL_PRICES.get(model or "")
    if provider != "gemini":
        return None
    pricing = VERIFIED_GEMINI_MODEL_PRICES.get(
        normalize_gemini_model(model) or ""
    )
    if pricing is None:
        return None
    current_date = as_of or datetime.now(timezone.utc).date()
    for starts_on, ends_before, input_price, output_price in pricing:
        if starts_on <= current_date and (
            ends_before is None or current_date < ends_before
        ):
            return input_price, output_price
    return None


def _read_bool(name: str, *, default: bool) -> bool:
    value = os.environ.get(name)
    if value is None:
        return default
    normalized = value.strip().casefold()
    if normalized not in {"true", "false"}:
        raise ValueError(f"{name} must be 'true' or 'false'.")
    return normalized == "true"


def _read_int(name: str, *, default: int) -> int:
    value = os.environ.get(name)
    if value is None:
        return default
    try:
        return int(value)
    except ValueError as error:
        raise ValueError(f"{name} must be an integer.") from error


def _read_decimal(
    name: str,
    *,
    default: Decimal | None = None,
) -> Decimal | None:
    value = os.environ.get(name)
    if value is None:
        return default
    try:
        parsed = Decimal(value)
    except InvalidOperation as error:
        raise ValueError(f"{name} must be a decimal number.") from error
    if not parsed.is_finite():
        raise ValueError(f"{name} must be finite.")
    return parsed
