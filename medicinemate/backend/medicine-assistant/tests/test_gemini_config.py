from datetime import date, datetime, timezone
from decimal import Decimal

import pytest

from app.config import (
    LOCAL_EMULATOR_PROJECT_ID,
    Settings,
    _model_prices,
)


def _settings(**overrides):
    values = {
        "firebase_project_id": LOCAL_EMULATOR_PROJECT_ID,
        "auth_emulator_host": "127.0.0.1:9099",
        "firestore_emulator_host": "127.0.0.1:8080",
        "ai_enabled": True,
        "ai_provider": "gemini",
        "ai_model": "models/gemini-3.8-flash",
        "ai_api_key": "test-gemini-key",
    }
    values.update(overrides)
    return Settings(**values)


def test_gemini_settings_normalize_sdk_model_and_use_dated_paid_prices():
    settings = _settings()
    current_prices = _model_prices(
        "gemini",
        "models/gemini-3.8-flash",
        as_of=datetime.now(timezone.utc).date(),
    )
    assert current_prices is not None
    assert settings.ai_input_price_per_million_usd == current_prices[0]
    assert settings.ai_output_price_per_million_usd == current_prices[1]
    assert _model_prices(
        "gemini",
        "models/gemini-3.8-flash",
        as_of=date(2026, 12, 31),
    ) == (Decimal("0.75"), Decimal("3.75"))
    assert _model_prices(
        "gemini",
        "models/gemini-3.8-flash",
        as_of=date(2027, 1, 1),
    ) == (Decimal("1.50"), Decimal("7.50"))


def test_unknown_gemini_model_cannot_be_enabled():
    with pytest.raises(ValueError, match="price configuration"):
        _settings(ai_model="models/unknown-model")


def test_gemini_usage_caps_cannot_exceed_global_request_and_token_caps():
    with pytest.raises(ValueError, match="safety caps"):
        _settings(gemini_monthly_request_limit=301)
    with pytest.raises(ValueError, match="safety caps"):
        _settings(gemini_monthly_input_token_limit=40961)


def test_from_env_selects_only_the_configured_providers_key(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "gemini")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "models/gemini-3.8-flash")
    monkeypatch.setenv("OPENAI_API_KEY", "must-not-be-selected")
    monkeypatch.setenv("GEMINI_API_KEY", "selected-gemini-key")

    settings = Settings.from_env()

    assert settings.ai_api_key == "selected-gemini-key"
    assert "selected-gemini-key" not in repr(settings)


def test_gemini_does_not_fall_back_to_openai_key(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "gemini")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "gemini-3.8-flash")
    monkeypatch.setenv("OPENAI_API_KEY", "openai-only")
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)

    settings = Settings.from_env()

    assert settings.ai_api_key is None
