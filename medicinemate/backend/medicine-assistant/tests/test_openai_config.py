from decimal import Decimal

from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings, _model_prices


def test_openai_configuration_loads_models_and_uses_chat_model(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "openai")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "legacy-model-setting")
    monkeypatch.setenv("OPENAI_CHAT_MODEL", "gpt-6-luna")
    monkeypatch.setenv("OPENAI_EMBEDDING_MODEL", "text-embedding-3-small")
    monkeypatch.setenv("RAG_DATA_DIR", "data")
    monkeypatch.setenv("OPENAI_API_KEY", "test-only-openai-key")

    settings = Settings.from_env()

    assert settings.openai_chat_model == "gpt-6-luna"
    assert settings.ai_model == "gpt-6-luna"
    assert settings.openai_embedding_model == "text-embedding-3-small"
    assert settings.rag_data_dir == "data"
    assert settings.ai_api_key == "test-only-openai-key"
    assert "test-only-openai-key" not in repr(settings)
    assert settings.ai_input_price_per_million_usd == Decimal("0.10")
    assert settings.ai_output_price_per_million_usd == Decimal("0.50")


def test_openai_chat_model_falls_back_to_legacy_model_setting(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "openai")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "gpt-6-luna")
    monkeypatch.delenv("OPENAI_CHAT_MODEL", raising=False)
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)

    settings = Settings.from_env()

    assert settings.ai_model == "gpt-6-luna"
    assert settings.ai_api_key is None
    assert _model_prices("openai", "unverified-model") is None


def test_deprecated_gpt4o_mini_loads_with_verified_spend_prices(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "openai")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "gpt-4o-mini")
    monkeypatch.setenv("OPENAI_CHAT_MODEL", "gpt-4o-mini")
    monkeypatch.setenv("OPENAI_API_KEY", "test-only-openai-key")

    settings = Settings.from_env()

    assert settings.ai_model == settings.openai_chat_model == "gpt-4o-mini"
    assert settings.ai_input_price_per_million_usd == Decimal("0.15")
    assert settings.ai_output_price_per_million_usd == Decimal("0.60")
