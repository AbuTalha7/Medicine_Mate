import pytest

from app.config import LOCAL_EMULATOR_PROJECT_ID
from app.gemini_provider_smoke import (
    SmokeConfigurationError,
    load_smoke_settings,
    main,
    run_provider_smoke,
)
from app.providers import (
    ProviderFailureDiagnostic,
    ProviderGeneration,
    ProviderImageGeneration,
    ProviderMalformedResponse,
    ProviderUnavailable,
)


def _environment(**overrides):
    values = {
        "APP_ENV": "development",
        "MEDICINE_AI_ENABLED": "true",
        "MEDICINE_AI_PROVIDER": "gemini",
        "MEDICINE_AI_MODEL": "models/gemini-3.8-flash",
        "GEMINI_API_KEY": "test-key-must-never-be-printed",
        "FIREBASE_PROJECT_ID": LOCAL_EMULATOR_PROJECT_ID,
        "FIREBASE_AUTH_EMULATOR_HOST": "127.0.0.1:19099",
        "FIRESTORE_EMULATOR_HOST": "127.0.0.1:18080",
    }
    values.update(overrides)
    return values


class _SuccessfulProvider:
    def __init__(self):
        self.image_request = None
        self.text_max_output_tokens = None

    def generate(
        self,
        medicine_name,
        question,
        passages,
        *,
        max_output_tokens,
    ):
        self.text_max_output_tokens = max_output_tokens
        return ProviderGeneration(
            answer=(
                "This synthetic software test label says the printed color word "
                "is blue."
            ),
            cited_passage_ids=("synthetic-smoke#description",),
            insufficient_evidence=False,
            usage=None,
        )

    def analyze_image(
        self,
        image_bytes,
        image_mime_type,
        analysis_type,
        *,
        max_output_tokens,
    ):
        self.image_request = (image_bytes, image_mime_type, analysis_type)
        return ProviderImageGeneration(
            fields=(),
            observations=(),
            uncertainty="Image details are unclear.",
            abstained=True,
            usage=None,
        )


@pytest.mark.parametrize(
    ("name", "value", "reason"),
    [
        ("APP_ENV", "production", "development_environment_required"),
        ("MEDICINE_AI_ENABLED", "false", "medicine_ai_must_be_enabled_in_this_process"),
        ("MEDICINE_AI_PROVIDER", "openai", "gemini_provider_required"),
        ("MEDICINE_AI_MODEL", "models/unapproved", "approved_gemini_model_required"),
        ("GEMINI_API_KEY", "", "gemini_api_key_required"),
        ("FIREBASE_PROJECT_ID", "medicine-mate", "isolated_emulator_project_required"),
        (
            "FIREBASE_AUTH_EMULATOR_HOST",
            "firebase.google.com:19099",
            "local_auth_emulator_required",
        ),
        (
            "FIRESTORE_EMULATOR_HOST",
            "firestore.googleapis.com:18080",
            "local_firestore_emulator_required",
        ),
    ],
)
def test_smoke_configuration_fails_closed(name, value, reason):
    with pytest.raises(SmokeConfigurationError) as caught:
        load_smoke_settings(_environment(**{name: value}))

    assert caught.value.reason == reason
    assert "test-key-must-never-be-printed" not in str(caught.value)


def test_smoke_configuration_accepts_only_the_approved_model():
    settings = load_smoke_settings(_environment())

    assert settings.ai_model == "models/gemini-3.8-flash"
    assert settings.ai_enabled is True
    assert settings.firebase_project_id == LOCAL_EMULATOR_PROJECT_ID


def test_smoke_configuration_accepts_standard_local_emulator_ports():
    settings = load_smoke_settings(
        _environment(
            FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099",
            FIRESTORE_EMULATOR_HOST="127.0.0.1:8080",
        )
    )

    assert settings.auth_emulator_host == "127.0.0.1:9099"
    assert settings.firestore_emulator_host == "127.0.0.1:8080"


def test_smoke_loader_loads_backend_dotenv_when_process_environment_is_used(
    monkeypatch,
):
    calls = []
    monkeypatch.setattr(
        "app.gemini_provider_smoke.load_backend_env",
        lambda: calls.append(True),
    )
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "gemini")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "models/gemini-3.8-flash")
    monkeypatch.setenv("GEMINI_API_KEY", "test-key-must-never-be-printed")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:19099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:18080")

    settings = load_smoke_settings()

    assert calls == [True]
    assert settings.ai_model == "models/gemini-3.8-flash"


def test_text_smoke_prints_status_without_response_content_or_provider_secrets(
    capsys,
):
    settings = load_smoke_settings(_environment())
    provider = _SuccessfulProvider()

    result = run_provider_smoke(settings, provider)

    output = capsys.readouterr().out
    assert result == 0
    assert provider.text_max_output_tokens == 256
    assert "gemini_smoke=PASS mode=text" in output
    assert "structured_response=PASS" in output
    assert "answer_text=not_printed" in output
    assert "accounting=not_exercised" in output
    assert "printed color word is blue" not in output
    assert "test-key-must-never-be-printed" not in output


def test_provider_errors_are_sanitized(capsys):
    class _FailingProvider:
        def generate(self, *args, **kwargs):
            raise ProviderUnavailable("private response and secret-key-value")

    settings = load_smoke_settings(_environment())
    result = run_provider_smoke(settings, _FailingProvider())

    output = capsys.readouterr().out
    assert result == 1
    assert "reason=provider_unavailable" in output
    assert "private response" not in output
    assert "secret-key-value" not in output
    assert "test-key-must-never-be-printed" not in output


def test_smoke_reports_safe_response_failure_category(capsys):
    class _FailingProvider:
        def generate(self, *args, **kwargs):
            raise ProviderMalformedResponse(
                "private response text",
                diagnostic_category="incomplete_json",
            )

    settings = load_smoke_settings(_environment())
    result = run_provider_smoke(settings, _FailingProvider())

    output = capsys.readouterr().out
    assert result == 1
    assert "reason=malformed_structured_response" in output
    assert "diagnostic_category=incomplete_json" in output
    assert "private response text" not in output


def test_provider_diagnostic_reports_only_allowlisted_category_and_status(capsys):
    class _FailingProvider:
        def generate(self, *args, **kwargs):
            raise ProviderUnavailable(
                "provider body, request URL, and secret-key-value",
                diagnostic=ProviderFailureDiagnostic(
                    "authentication_failed",
                    401,
                    "UNAUTHENTICATED",
                ),
            )

    settings = load_smoke_settings(_environment())
    result = run_provider_smoke(settings, _FailingProvider())

    output = capsys.readouterr().out
    assert result == 1
    assert "reason=provider_unavailable" in output
    assert "diagnostic_category=authentication_failed" in output
    assert "http_status=401" in output
    assert "api_status=UNAUTHENTICATED" in output
    assert "provider body" not in output
    assert "request URL" not in output
    assert "secret-key-value" not in output


def test_smoke_ignores_invalid_provider_diagnostic_values(capsys):
    class _FailingProvider:
        def generate(self, *args, **kwargs):
            raise ProviderUnavailable(
                "private message",
                diagnostic=ProviderFailureDiagnostic(
                    "private-provider-details",
                    999,
                    "INVALID_ARGUMENT\nprivate-details",
                ),
            )

    settings = load_smoke_settings(_environment())
    result = run_provider_smoke(settings, _FailingProvider())

    output = capsys.readouterr().out
    assert result == 1
    assert "reason=provider_unavailable" in output
    assert "diagnostic_category=" not in output
    assert "http_status=" not in output
    assert "api_status=" not in output
    assert "private-provider-details" not in output
    assert "private message" not in output


def test_image_smoke_uses_sanitized_bytes_and_does_not_print_image_data(
    tmp_path,
    capsys,
):
    from PIL import Image

    image_path = tmp_path / "package.jpg"
    Image.new("RGB", (20, 20), color="white").save(image_path)
    settings = load_smoke_settings(_environment())
    provider = _SuccessfulProvider()

    result = run_provider_smoke(settings, provider, image_path=image_path)

    output = capsys.readouterr().out
    assert result == 0
    assert provider.image_request is not None
    assert provider.image_request[0].startswith(b"\xff\xd8")
    assert provider.image_request[1:] == ("image/jpeg", "package")
    assert "gemini_smoke=PASS mode=image" in output
    assert "structured_response=PASS" in output
    assert "image_data=not_printed" in output
    assert str(image_path) not in output


def test_main_requires_explicit_confirmation_before_configuration_or_provider(
    monkeypatch,
    capsys,
):
    monkeypatch.setattr(
        "app.gemini_provider_smoke.load_smoke_settings",
        lambda: pytest.fail("configuration must not be read before opt-in"),
    )

    result = main(["--text"])

    assert result == 2
    assert "explicit_live_request_confirmation_required" in capsys.readouterr().out


def test_image_main_requires_privacy_confirmation_before_configuration(
    monkeypatch,
    capsys,
):
    monkeypatch.setattr(
        "app.gemini_provider_smoke.load_smoke_settings",
        lambda: pytest.fail("configuration must not be read before image consent"),
    )

    result = main(
        [
            "--image",
            "package.jpg",
            "--confirm-live-request",
        ]
    )

    assert result == 2
    assert "image_privacy_confirmation_required" in capsys.readouterr().out


def test_configuration_error_does_not_include_key(monkeypatch, capsys):
    monkeypatch.setattr(
        "app.gemini_provider_smoke.load_smoke_settings",
        lambda: (_ for _ in ()).throw(
            SmokeConfigurationError("gemini_api_key_required")
        ),
    )

    result = main(["--text", "--confirm-live-request"])

    output = capsys.readouterr().out
    assert result == 2
    assert "gemini_api_key_required" in output
    assert "test-key-must-never-be-printed" not in output


def test_client_initialization_error_is_sanitized(monkeypatch, capsys):
    monkeypatch.setattr(
        "app.gemini_provider_smoke.load_smoke_settings",
        lambda: load_smoke_settings(_environment()),
    )
    monkeypatch.setattr(
        "app.gemini_provider_smoke.GeminiProvider",
        lambda **kwargs: (_ for _ in ()).throw(
            RuntimeError("private response contains key-material")
        ),
    )

    result = main(["--text", "--confirm-live-request"])

    output = capsys.readouterr().out
    assert result == 2
    assert "provider_initialization_failed" in output
    assert "private response" not in output
    assert "key-material" not in output
