import json
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.config import (
    DEVELOPMENT_EMULATOR_PROJECT_ID,
    LOCAL_EMULATOR_PROJECT_ID,
    Settings,
)
from app.caregiver_service import FirestoreCaregiverRepository
from app.main import create_app
from app.quotas import InMemoryRequestQuotaStore
from app import security


_PRIVATE_KEY_SENTINEL = "render-test-private-key-must-not-be-logged"


def _service_account(project_id=DEVELOPMENT_EMULATOR_PROJECT_ID):
    return json.dumps(
        {
            "type": "service_account",
            "project_id": project_id,
            "private_key_id": "test-key-id",
            "private_key": _PRIVATE_KEY_SENTINEL,
            "client_email": "caregiver-runtime@example.invalid",
            "token_uri": "https://oauth2.googleapis.com/token",
        }
    )


def _set_render_environment(monkeypatch, **overrides):
    values = {
        "APP_ENV": "development_cloud",
        "FIREBASE_PROJECT_ID": DEVELOPMENT_EMULATOR_PROJECT_ID,
        "FIREBASE_AUTH_EMULATOR_HOST": "",
        "FIRESTORE_EMULATOR_HOST": "",
        "STORAGE_EMULATOR_HOST": "",
        "FIREBASE_STORAGE_EMULATOR_HOST": "",
        "FIREBASE_STORAGE_BUCKET": "",
        "FIREBASE_SERVICE_ACCOUNT_JSON": _service_account(),
        "MEDICINE_AI_ENABLED": "false",
        "CORS_ALLOWED_ORIGINS": "",
    }
    values.update(overrides)
    for key, value in values.items():
        monkeypatch.setenv(key, value)


def test_render_settings_are_development_only_and_keep_secret_out_of_repr(
    monkeypatch,
):
    _set_render_environment(monkeypatch)

    settings = Settings.from_env()

    assert settings.runtime_mode == "render_free_development"
    assert settings.firebase_project_id == DEVELOPMENT_EMULATOR_PROJECT_ID
    assert settings.storage_bucket is None
    assert _PRIVATE_KEY_SENTINEL not in repr(settings)


def test_render_settings_reject_production_project(monkeypatch):
    _set_render_environment(monkeypatch, FIREBASE_PROJECT_ID="medicine-mate")

    with pytest.raises(ValueError, match="DevelopmentCloud Firebase project"):
        Settings.from_env()


def test_render_settings_require_service_account_for_the_development_project(
    monkeypatch,
):
    _set_render_environment(
        monkeypatch,
        FIREBASE_SERVICE_ACCOUNT_JSON=_service_account("medicine-mate"),
    )

    with pytest.raises(ValueError, match="service account project"):
        Settings.from_env()


@pytest.mark.parametrize(
    "key,value",
    [
        ("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099"),
        ("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080"),
        ("STORAGE_EMULATOR_HOST", "127.0.0.1:9199"),
    ],
)
def test_render_settings_reject_emulator_routing(monkeypatch, key, value):
    _set_render_environment(monkeypatch, **{key: value})

    with pytest.raises(ValueError, match="emulator"):
        Settings.from_env()


def test_render_settings_require_admin_secret(monkeypatch):
    _set_render_environment(monkeypatch, FIREBASE_SERVICE_ACCOUNT_JSON="")

    with pytest.raises(ValueError, match="SERVICE_ACCOUNT_JSON"):
        Settings.from_env()


def test_render_free_backend_cannot_enable_paid_ai_provider(monkeypatch):
    _set_render_environment(monkeypatch, MEDICINE_AI_ENABLED="true")

    with pytest.raises(ValueError, match="disabled"):
        Settings.from_env()


def test_cors_origins_must_be_explicit_https_origins(monkeypatch):
    _set_render_environment(
        monkeypatch,
        CORS_ALLOWED_ORIGINS="https://app.example.test,https://admin.example.test",
    )
    settings = Settings.from_env()
    assert settings.cors_allowed_origins == (
        "https://app.example.test",
        "https://admin.example.test",
    )

    _set_render_environment(monkeypatch, CORS_ALLOWED_ORIGINS="*")
    with pytest.raises(ValueError, match="HTTPS"):
        Settings.from_env()

    _set_render_environment(monkeypatch, CORS_ALLOWED_ORIGINS="http://app.example.test")
    with pytest.raises(ValueError, match="HTTPS"):
        Settings.from_env()


def test_cors_middleware_allows_only_configured_origins():
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
        cors_allowed_origins=("https://app.example.test",),
    )
    app = create_app(
        settings=settings,
        quota_store=InMemoryRequestQuotaStore(),
    )

    with TestClient(app) as client:
        allowed = client.options(
            "/v1/caregiver/invitations",
            headers={
                "Origin": "https://app.example.test",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": (
                    "authorization,content-type,x-firebase-appcheck"
                ),
            },
        )
        denied = client.options(
            "/v1/caregiver/invitations",
            headers={
                "Origin": "https://unlisted.example.test",
                "Access-Control-Request-Method": "POST",
            },
        )

    assert allowed.status_code == 200
    assert allowed.headers["access-control-allow-origin"] == "https://app.example.test"
    assert "access-control-allow-credentials" not in allowed.headers
    assert denied.status_code == 400
    assert "access-control-allow-origin" not in denied.headers


def test_render_health_endpoint_exposes_only_liveness(monkeypatch):
    _set_render_environment(monkeypatch)
    settings = Settings.from_env()
    app = create_app(
        settings=settings,
        quota_store=InMemoryRequestQuotaStore(),
    )

    with TestClient(app) as client:
        response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert _PRIVATE_KEY_SENTINEL not in response.text


def test_render_private_document_download_is_disabled_without_a_bucket(monkeypatch):
    _set_render_environment(monkeypatch)
    settings = Settings.from_env()
    repository = FirestoreCaregiverRepository(settings)

    assert settings.storage_bucket is None
    assert (
        repository.download_private_document(
            "patient-1",
            "users/patient-1/prescriptions/document.pdf",
        )
        is None
    )


def test_render_admin_app_uses_the_development_secret_and_project(
    monkeypatch,
):
    _set_render_environment(monkeypatch)
    settings = Settings.from_env()
    captured = {}
    marker = object()

    def initialize_app(credential, *, options, name):
        captured.update(credential=credential, options=options, name=name)
        return SimpleNamespace(project_id=options["projectId"])

    monkeypatch.setattr(security, "get_app", lambda name: (_ for _ in ()).throw(ValueError()))
    monkeypatch.setattr(
        security.credentials,
        "Certificate",
        lambda value: marker if value["project_id"] == DEVELOPMENT_EMULATOR_PROJECT_ID else None,
    )
    monkeypatch.setattr(security, "initialize_app", initialize_app)

    firebase_app = security.firebase_admin_app(settings)

    assert firebase_app.project_id == DEVELOPMENT_EMULATOR_PROJECT_ID
    assert captured["credential"] is marker
    assert captured["options"]["projectId"] == DEVELOPMENT_EMULATOR_PROJECT_ID
    assert captured["name"] == "medicinemate-render-development"


def test_render_id_and_app_check_tokens_still_use_verified_admin_app(monkeypatch):
    _set_render_environment(monkeypatch)
    settings = Settings.from_env()
    app_marker = object()
    id_calls = []
    app_check_calls = []
    monkeypatch.setattr(security, "firebase_admin_app", lambda value: app_marker)
    monkeypatch.setattr(
        security.auth,
        "verify_id_token",
        lambda token, *, app, check_revoked: (
            id_calls.append((token, app, check_revoked)) or {"uid": "user-1"}
        ),
    )
    monkeypatch.setattr(
        security.app_check,
        "verify_token",
        lambda token, *, app: app_check_calls.append((token, app)) or {"app_id": "app-1"},
    )

    verifier = security.FirebaseAdminTokenVerifier(settings)
    assert verifier.verify_id_token("firebase-id-token") == {"uid": "user-1"}
    assert verifier.verify_app_check_token("firebase-app-check-token") == {
        "app_id": "app-1"
    }
    assert id_calls == [("firebase-id-token", app_marker, True)]
    assert app_check_calls == [("firebase-app-check-token", app_marker)]
