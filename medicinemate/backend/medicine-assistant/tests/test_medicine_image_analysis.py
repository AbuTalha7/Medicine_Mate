from decimal import Decimal
from io import BytesIO
from uuid import uuid4

from fastapi.testclient import TestClient
from PIL import Image

from app.ai_idempotency import InMemoryAIIdempotencyStore
from app.ai_spend import InMemoryAISpendStore
from app.ai_usage import InMemoryAIUsageBudgetStore
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.main import create_app
from app.providers import (
    ProviderImageField,
    ProviderImageGeneration,
    ProviderImageObservation,
    ProviderUsage,
)
from app.quotas import InMemoryImageRequestQuotaStore, InMemoryRequestQuotaStore


class StubVerifier:
    def verify_id_token(self, token: str) -> dict[str, object]:
        if token != "valid-id-token":
            raise ValueError("invalid ID token")
        return {"uid": "image-test-user"}

    def verify_app_check_token(self, token: str) -> dict[str, object]:
        if token != "valid-app-check-token":
            raise ValueError("invalid App Check token")
        return {"app_id": "test-app"}


class StubImageProvider:
    def __init__(self, *, usage=ProviderUsage(220, 80)):
        self.usage = usage
        self.calls = []
        self.fields = (
            ProviderImageField(
                "brand_name",
                "Example Relief",
                "Example Relief",
                "high",
            ),
            ProviderImageField(
                "strength",
                "500 mg",
                "500 mg",
                "medium",
            ),
        )
        self.observations = (
            ProviderImageObservation("shape", "Round outline visible.", "medium"),
            ProviderImageObservation("imprint", "A 12 is partly readable.", "low"),
        )

    def generate(self, *args, **kwargs):
        raise AssertionError("Image tests must not use the text generation path.")

    def analyze_image(
        self,
        image_bytes,
        image_mime_type,
        analysis_type,
        *,
        max_output_tokens,
    ):
        self.calls.append(
            (image_bytes, image_mime_type, analysis_type, max_output_tokens)
        )
        return ProviderImageGeneration(
            fields=self.fields if analysis_type == "package" else (),
            observations=self.observations if analysis_type == "tablet" else (),
            uncertainty="Small text is difficult to read.",
            abstained=analysis_type == "tablet",
            usage=self.usage,
        )


def _settings(**overrides):
    values = {
        "firebase_project_id": LOCAL_EMULATOR_PROJECT_ID,
        "auth_emulator_host": "127.0.0.1:19099",
        "firestore_emulator_host": "127.0.0.1:18080",
        "ai_enabled": True,
        "ai_provider": "gemini",
        "ai_model": "gemini-3.8-flash",
        "ai_api_key": "test-only-key",
    }
    values.update(overrides)
    return Settings(**values)


def _client(provider=None, *, settings=None):
    active_settings = settings or _settings()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=active_settings.gemini_monthly_request_limit,
        input_token_limit=active_settings.gemini_monthly_input_token_limit,
        output_token_limit=active_settings.gemini_monthly_output_token_limit,
    )
    app = create_app(
        settings=active_settings,
        verifier=StubVerifier(),
        quota_store=InMemoryRequestQuotaStore(),
        image_quota_store=InMemoryImageRequestQuotaStore(),
        ai_provider=provider or StubImageProvider(),
        ai_spend_store=InMemoryAISpendStore(Decimal("5.00")),
        ai_usage_budget_store=usage_store,
        ai_idempotency_store=InMemoryAIIdempotencyStore(),
    )
    return TestClient(app), usage_store


def _jpeg(color="white", *, size=(240, 180)):
    image = Image.new("RGB", size, color)
    output = BytesIO()
    image.save(output, format="JPEG")
    return output.getvalue()


def _post_image(
    client,
    *,
    image=None,
    analysis_type="package",
    key=None,
    consent="true",
    privacy_reviewed="true",
    token="valid-id-token",
    app_check="valid-app-check-token",
    mime="image/jpeg",
):
    headers = {"Idempotency-Key": key or uuid4().hex}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    if app_check is not None:
        headers["X-Firebase-AppCheck"] = app_check
    fields = {
        "analysis_type": analysis_type,
        "consent": consent,
        "privacy_reviewed": privacy_reviewed,
        "consent_version": "medicine-image-v1",
    }
    return client.post(
        "/v1/medicine-info/image-analysis",
        headers=headers,
        data=fields,
        files={
            "image": (
                "medicine-photo.jpg",
                image if image is not None else _jpeg(),
                mime,
            )
        },
    )


def test_authenticated_package_analysis_returns_reviewable_text_fields():
    provider = StubImageProvider()
    client, usage_store = _client(provider)
    with client:
        response = _post_image(client)

    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "analyzed"
    assert data["analysis_type"] == "package"
    assert data["possible_matches"] == []
    assert data["fields"][0]["visible_text"] == "Example Relief"
    assert data["fields"][0]["interpretation"] == "Example Relief"
    assert data["fields"][3]["confidence"] == "medium"
    assert "not medical advice" in data["safety_notice"]
    assert len(provider.calls) == 1
    assert provider.calls[0][1] == "image/jpeg"
    assert "image-test-user" not in repr(provider.calls)
    assert "test-only-key" not in repr(provider.calls)
    ledger = next(iter(usage_store._months.values()))
    assert ledger["used_requests"] == 1
    assert ledger["reserved_requests"] == 0


def test_tablet_mode_always_abstains_without_catalog_matches():
    provider = StubImageProvider()
    client, _ = _client(provider)
    with client:
        response = _post_image(client, analysis_type="tablet")

    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "abstained"
    assert data["possible_matches"] == []
    assert data["fields"] == []
    assert {item["feature"] for item in data["observations"]} == {
        "shape",
        "imprint",
    }
    assert "No verified tablet-imprint" in data["message"]
    assert "pharmacist" in data["message"]


def test_image_analysis_requires_authentication_app_check_and_consent():
    client, _ = _client()
    with client:
        missing_auth = _post_image(client, token=None)
        missing_app_check = _post_image(client, app_check=None)
        missing_consent = _post_image(client, consent="false")
        missing_privacy_review = _post_image(client, privacy_reviewed="false")

    assert missing_auth.status_code == 401
    assert missing_app_check.status_code == 401
    assert missing_consent.status_code == 422
    assert missing_consent.json()["error"] == "consent_required"
    assert missing_privacy_review.status_code == 422
    assert missing_privacy_review.json()["error"] == "privacy_review_required"


def test_image_analysis_rejects_mime_mismatch_invalid_content_and_large_files():
    client, _ = _client()
    with client:
        bad_mime = _post_image(client, mime="image/png")
        invalid = _post_image(client, image=b"not an image")
        oversized = _post_image(client, image=b"x" * (1024 * 1024 + 1))

    assert bad_mime.status_code == 415
    assert invalid.status_code == 422
    assert invalid.json()["error"] == "invalid_image"
    assert oversized.status_code == 413
    assert oversized.json()["error"] == "image_too_large"


def test_image_analysis_requires_gemini_and_is_disabled_by_default():
    provider = StubImageProvider()
    openai_settings = _settings(ai_provider="openai", ai_model="gpt-6-luna")
    client, _ = _client(provider, settings=openai_settings)
    with client:
        response = _post_image(client)

    assert response.status_code == 503
    assert response.json()["error"] == "feature_disabled"
    assert provider.calls == []


def test_same_idempotency_key_replays_without_second_provider_call():
    provider = StubImageProvider()
    client, _ = _client(provider)
    key = uuid4().hex
    image = _jpeg()
    with client:
        first = _post_image(client, image=image, key=key)
        replay = _post_image(client, image=image, key=key)
        conflict = _post_image(
            client,
            image=_jpeg("blue"),
            key=key,
        )

    assert first.status_code == 200
    assert replay.status_code == 200
    assert replay.json() == first.json()
    assert conflict.status_code == 409
    assert conflict.json()["error"] == "idempotency_conflict"
    assert len(provider.calls) == 1


def test_image_specific_daily_quota_is_enforced():
    provider = StubImageProvider()
    client, _ = _client(provider)
    with client:
        first = _post_image(client, key=uuid4().hex)
        second = _post_image(client, key=uuid4().hex)
        third = _post_image(client, key=uuid4().hex)

    assert first.status_code == 200
    assert second.status_code == 200
    assert third.status_code == 429
    assert third.json()["error"] == "image_quota_exceeded"
    assert len(provider.calls) == 2


def test_missing_provider_usage_settles_reservation_and_rejects_response():
    provider = StubImageProvider(usage=None)
    client, usage_store = _client(provider)
    with client:
        response = _post_image(client)

    assert response.status_code == 502
    assert response.json()["error"] == "provider_invalid_response"
    ledger = next(iter(usage_store._months.values()))
    assert ledger["reserved_requests"] == 0
    assert ledger["used_requests"] == 1
    assert ledger["used_input_tokens"] == 4096
    assert ledger["used_output_tokens"] == 512
