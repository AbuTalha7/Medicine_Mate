from decimal import Decimal
from pathlib import Path
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.ai_spend import InMemoryAISpendStore
from app.ai_idempotency import InMemoryAIIdempotencyStore
from app.ai_usage import InMemoryAIUsageBudgetStore
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.main import create_app, settle_gemini_accounting
from app.providers import (
    ProviderGeneration,
    ProviderMalformedResponse,
    ProviderRateLimited,
    ProviderTimeout,
    ProviderUsage,
)
from app.quotas import InMemoryRequestQuotaStore
from app.retrieval import MedicineRetriever


BACKEND_ROOT = Path(__file__).resolve().parents[1]
CORPUS_PATH = BACKEND_ROOT / "knowledge" / "catalog.json"


class StubVerifier:
    def verify_id_token(self, token: str) -> dict[str, object]:
        if token != "valid-id-token":
            raise ValueError("invalid ID token")
        return {"uid": "test-user"}

    def verify_app_check_token(self, token: str) -> dict[str, object]:
        if token != "valid-app-check-token":
            raise ValueError("invalid App Check token")
        return {"app_id": "test-app"}


class StubProvider:
    def __init__(self, *, failure: Exception | None = None) -> None:
        self.failure = failure
        self.calls: list[
            tuple[str, str, tuple[dict[str, str], ...], int]
        ] = []

    def generate(
        self,
        medicine_name: str,
        question: str,
        passages: tuple[dict[str, str], ...],
        *,
        max_output_tokens: int,
    ) -> ProviderGeneration:
        self.calls.append((medicine_name, question, passages, max_output_tokens))
        if self.failure:
            raise self.failure
        return ProviderGeneration(
            answer=(
                "This product contains an NSAID, which may cause severe "
                "stomach bleeding."
            ),
            cited_passage_ids=(passages[0]["passage_id"],),
            insufficient_evidence=False,
            usage=ProviderUsage(input_tokens=200, output_tokens=50),
        )


def enabled_settings(**overrides) -> Settings:
    values = {
        "firebase_project_id": LOCAL_EMULATOR_PROJECT_ID,
        "auth_emulator_host": "127.0.0.1:9099",
        "firestore_emulator_host": "127.0.0.1:8080",
        "ai_enabled": True,
        "ai_provider": "openai",
        "ai_model": "gpt-6-luna",
        "ai_api_key": "test-only-key",
    }
    values.update(overrides)
    if values["ai_provider"] == "gemini" and "ai_api_key" not in overrides:
        values["ai_api_key"] = "test-only-key"
    return Settings(**values)


def authorized_headers(*, include_idempotency_key: bool = True) -> dict[str, str]:
    headers = {
        "Authorization": "Bearer valid-id-token",
        "X-Firebase-AppCheck": "valid-app-check-token",
    }
    if include_idempotency_key:
        headers["Idempotency-Key"] = uuid4().hex
    return headers


def create_client(
    *,
    provider: StubProvider | None = None,
    settings: Settings | None = None,
    quotas: InMemoryRequestQuotaStore | None = None,
    spend_store: InMemoryAISpendStore | None = None,
    usage_budget_store: InMemoryAIUsageBudgetStore | None = None,
    idempotency_store: InMemoryAIIdempotencyStore | None = None,
) -> TestClient:
    active_settings = settings or enabled_settings()
    if (
        active_settings.ai_enabled
        and active_settings.ai_provider == "gemini"
        and usage_budget_store is None
    ):
        usage_budget_store = InMemoryAIUsageBudgetStore(
            provider="gemini",
            model="gemini-3.8-flash",
            request_limit=active_settings.gemini_monthly_request_limit,
            input_token_limit=active_settings.gemini_monthly_input_token_limit,
            output_token_limit=active_settings.gemini_monthly_output_token_limit,
        )
    app = create_app(
        settings=active_settings,
        verifier=StubVerifier(),
        quota_store=quotas or InMemoryRequestQuotaStore(),
        retriever=MedicineRetriever.from_file(CORPUS_PATH),
        ai_provider=provider,
        ai_spend_store=spend_store or InMemoryAISpendStore(),
        ai_usage_budget_store=usage_budget_store,
        ai_idempotency_store=(
            idempotency_store or InMemoryAIIdempotencyStore()
        ),
    )
    return TestClient(app)


def answer(
    client: TestClient,
    query: str = "What warnings are listed?",
    *,
    idempotency_key: str | None = None,
):
    headers = authorized_headers()
    headers["Idempotency-Key"] = idempotency_key or uuid4().hex
    return client.post(
        "/v1/medicine-info/answer",
        headers=headers,
        json={
            "medicine_name": "Low Dose Aspirin 81 mg",
            "query": query,
        },
    )


def test_answer_is_grounded_in_server_selected_sources_and_disclaims_advice():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = answer(client)

    assert response.status_code == 200
    result = response.json()
    assert result["status"] == "generated"
    assert result["answer"] == (
        "This product contains an NSAID, which may cause severe stomach bleeding."
    )
    assert len(result["sources"]) == 1
    assert result["sources"][0]["source_url"].startswith("https://api.fda.gov/")
    assert "not personalized medical advice" in result["safety_notice"].lower()
    assert provider.calls[0][1] == "What warnings are listed?"
    assert provider.calls[0][3] == 512
    assert "test-user" not in repr(provider.calls)
    assert "test-only-key" not in repr(provider.calls)


def test_gemini_settles_spend_and_usage_before_returning_answer():
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = InMemoryAISpendStore()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=8192,
        output_token_limit=1024,
    )
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend_store,
        usage_budget_store=usage_store,
    ) as client:
        response = answer(client)

    assert response.status_code == 200
    spend_ledger = next(iter(spend_store._months.values()))
    usage_ledger = next(iter(usage_store._months.values()))
    assert spend_ledger["reserved_microusd"] == 0
    assert spend_ledger["spent_microusd"] > 0
    assert usage_ledger["reserved_requests"] == 0
    assert usage_ledger["used_requests"] == 1
    assert usage_ledger["used_input_tokens"] == 200
    assert usage_ledger["used_output_tokens"] == 50


def test_in_memory_gemini_settlement_is_idempotent():
    spend_store = InMemoryAISpendStore()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=8192,
        output_token_limit=1024,
    )
    spend_reservation = spend_store.reserve(Decimal("0.001"))
    usage_reservation = usage_store.reserve(4096, 512)

    first = settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        Decimal("0.0002"),
        200,
        50,
    )
    second = settle_gemini_accounting(
        spend_store,
        spend_reservation,
        usage_store,
        usage_reservation,
        Decimal("0.0002"),
        200,
        50,
    )

    assert first == second == (True, True)
    spend_ledger = next(iter(spend_store._months.values()))
    usage_ledger = next(iter(usage_store._months.values()))
    assert spend_ledger["spent_microusd"] == 200
    assert usage_ledger["used_requests"] == 1
    assert usage_ledger["used_input_tokens"] == 200
    assert usage_ledger["used_output_tokens"] == 50


def test_gemini_requires_idempotency_key_before_provider_call():
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    with create_client(provider=provider, settings=settings) as client:
        response = client.post(
            "/v1/medicine-info/answer",
            headers=authorized_headers(include_idempotency_key=False),
            json={
                "medicine_name": "Low Dose Aspirin 81 mg",
                "query": "What warnings are listed?",
            },
        )

    assert response.status_code == 400
    assert response.json() == {"error": "idempotency_key_required"}
    assert provider.calls == []


def test_gemini_rejects_malformed_idempotency_key_before_provider_call():
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    headers = authorized_headers()
    headers["Idempotency-Key"] = "contains spaces"
    with create_client(provider=provider, settings=settings) as client:
        response = client.post(
            "/v1/medicine-info/answer",
            headers=headers,
            json={
                "medicine_name": "Low Dose Aspirin 81 mg",
                "query": "What warnings are listed?",
            },
        )

    assert response.status_code == 400
    assert response.json() == {"error": "idempotency_key_invalid"}
    assert provider.calls == []


def test_gemini_retry_replays_cached_response_without_second_provider_call():
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    with create_client(provider=provider, settings=settings) as client:
        first = answer(client, idempotency_key="same-logical-request-0001")
        replay = answer(client, idempotency_key="same-logical-request-0001")

    assert first.status_code == replay.status_code == 200
    assert first.json() == replay.json()
    assert len(provider.calls) == 1


def test_idempotency_key_cannot_be_reused_for_a_different_request():
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    with create_client(provider=provider, settings=settings) as client:
        first = answer(client, idempotency_key="same-logical-request-0002")
        conflict = answer(
            client,
            "What is this medicine used for?",
            idempotency_key="same-logical-request-0002",
        )

    assert first.status_code == 200
    assert conflict.status_code == 409
    assert conflict.json() == {"error": "idempotency_conflict"}
    assert len(provider.calls) == 1


def test_provider_failure_settles_both_ledgers_and_retry_is_not_regenerated():
    provider = StubProvider(failure=ProviderTimeout())
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = InMemoryAISpendStore()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=8192,
        output_token_limit=1024,
    )
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend_store,
        usage_budget_store=usage_store,
    ) as client:
        first = answer(client, idempotency_key="provider-failure-key-0001")
        replay = answer(client, idempotency_key="provider-failure-key-0001")

    assert first.status_code == replay.status_code == 504
    assert first.json() == replay.json() == {"error": "provider_timeout"}
    spend_ledger = next(iter(spend_store._months.values()))
    usage_ledger = next(iter(usage_store._months.values()))
    assert spend_ledger["reserved_microusd"] == 0
    assert spend_ledger["spent_microusd"] > 0
    assert usage_ledger["reserved_requests"] == 0
    assert usage_ledger["used_requests"] == 1
    assert usage_ledger["used_input_tokens"] == 4096
    assert usage_ledger["used_output_tokens"] == 512
    assert len(provider.calls) == 1


def test_atomic_settlement_failure_does_not_settle_either_ledger(monkeypatch):
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = InMemoryAISpendStore()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=8192,
        output_token_limit=1024,
    )

    def fail_atomic_settlement(*args, **kwargs):
        raise RuntimeError("transaction unavailable")

    monkeypatch.setattr(
        "app.main.settle_gemini_accounting",
        fail_atomic_settlement,
    )
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend_store,
        usage_budget_store=usage_store,
    ) as client:
        key = "atomic-settlement-failure-0001"
        response = answer(client, idempotency_key=key)
        replay = answer(client, idempotency_key=key)

    assert response.status_code == 503
    assert replay.status_code == 503
    assert response.json() == {"error": "ai_budget_unavailable"}
    assert replay.json() == response.json()
    spend_ledger = next(iter(spend_store._months.values()))
    usage_ledger = next(iter(usage_store._months.values()))
    assert spend_ledger["reserved_microusd"] > 0
    assert spend_ledger["spent_microusd"] == 0
    assert usage_ledger["reserved_requests"] == 1
    assert usage_ledger["used_requests"] == 0
    assert len(provider.calls) == 1


def test_pending_atomic_settlement_recovers_without_second_provider_call(
    monkeypatch,
):
    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    spend_store = InMemoryAISpendStore()
    usage_store = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=8192,
        output_token_limit=1024,
    )
    original_settle = settle_gemini_accounting
    attempts = 0

    def fail_once(*args, **kwargs):
        nonlocal attempts
        attempts += 1
        if attempts == 1:
            raise RuntimeError("temporary settlement failure")
        return original_settle(*args, **kwargs)

    monkeypatch.setattr("app.main.settle_gemini_accounting", fail_once)
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend_store,
        usage_budget_store=usage_store,
    ) as client:
        key = "settlement-recovery-request-0001"
        first = answer(client, idempotency_key=key)
        recovered = answer(client, idempotency_key=key)

    assert first.status_code == recovered.status_code == 503
    assert recovered.json() == {"error": "ai_budget_unavailable"}
    assert len(provider.calls) == 1
    spend_ledger = next(iter(spend_store._months.values()))
    usage_ledger = next(iter(usage_store._months.values()))
    assert spend_ledger["reserved_microusd"] == 0
    assert spend_ledger["spent_microusd"] > 0
    assert usage_ledger["reserved_requests"] == 0
    assert usage_ledger["used_requests"] == 1
    assert usage_ledger["used_input_tokens"] == 200
    assert usage_ledger["used_output_tokens"] == 50


def test_openai_requires_idempotency_key_before_provider_call():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = client.post(
            "/v1/medicine-info/answer",
            headers=authorized_headers(include_idempotency_key=False),
            json={
                "medicine_name": "Low Dose Aspirin 81 mg",
                "query": "What warnings are listed?",
            },
        )

    assert response.status_code == 400
    assert response.json() == {"error": "idempotency_key_required"}
    assert provider.calls == []


def test_openai_retry_replays_cached_response_without_second_provider_call():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        first = answer(client, idempotency_key="openai-request-key-0001")
        replay = answer(client, idempotency_key="openai-request-key-0001")

    assert first.status_code == replay.status_code == 200
    assert first.json() == replay.json()
    assert len(provider.calls) == 1


def test_openai_idempotent_replay_settles_reported_cost_once():
    provider = StubProvider()
    spend_store = InMemoryAISpendStore()
    key = "openai-cost-accounting-request-0001"
    with create_client(
        provider=provider,
        settings=enabled_settings(ai_model="gpt-6-luna"),
        spend_store=spend_store,
    ) as client:
        first = answer(client, idempotency_key=key)
        replay = answer(client, idempotency_key=key)

    assert first.status_code == replay.status_code == 200
    assert first.json() == replay.json()
    assert len(provider.calls) == 1
    ledger = next(iter(spend_store._months.values()))
    assert ledger["reserved_microusd"] == 0
    assert ledger["spent_microusd"] == 45


@pytest.mark.parametrize(
    "medicine_name",
    ["Unknown medicine", "Aspirin"],
)
def test_missing_or_ambiguous_evidence_abstains_without_calling_provider(
    medicine_name,
):
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = client.post(
            "/v1/medicine-info/answer",
            headers=authorized_headers(),
            json={
                "medicine_name": medicine_name,
                "query": "What warnings are listed?",
            },
        )

    assert response.status_code == 200
    result = response.json()
    assert result["status"] in {"insufficient_evidence", "ambiguous"}
    assert result["sources"] == []
    assert result["evidence_limitation_notice"]
    assert provider.calls == []


def test_unsupported_question_does_not_call_provider():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = answer(client, "What dose does the label recommend?")

    assert response.status_code == 200
    assert response.json()["status"] == "rejected"
    assert provider.calls == []


def test_personal_health_context_is_rejected_before_provider_call():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = answer(client, "I have diabetes; what warnings apply to me?")

    assert response.status_code == 422
    assert response.json() == {"error": "personal_health_context_not_supported"}
    assert provider.calls == []


def test_provider_never_receives_user_identity_or_health_records():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = answer(client)

    assert response.status_code == 200
    medicine_name, question, passages, _ = provider.calls[0]
    assert medicine_name
    assert question == "What warnings are listed?"
    assert passages
    assert all(set(passage) == {"passage_id", "section", "text"} for passage in passages)
    assert "uid" not in repr(provider.calls).lower()
    assert "test-user" not in repr(provider.calls)


@pytest.mark.parametrize(
    ("failure", "expected_status", "expected_error"),
    [
        (ProviderTimeout(), 504, "provider_timeout"),
        (ProviderRateLimited(), 503, "provider_rate_limited"),
        (ProviderMalformedResponse(), 502, "provider_invalid_response"),
    ],
)
def test_provider_failures_are_safe_and_consume_reserved_cost(
    failure,
    expected_status,
    expected_error,
):
    provider = StubProvider(failure=failure)
    spend = InMemoryAISpendStore()
    with create_client(provider=provider, spend_store=spend) as client:
        response = answer(client)

    assert response.status_code == expected_status
    assert response.json() == {"error": expected_error}
    assert provider.calls
    with pytest.raises(Exception):
        spend.reserve(Decimal("5.00"))


def test_invalid_model_citation_is_rejected_and_never_returned():
    class InvalidCitationProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer="Unsupported claim.",
                cited_passage_ids=("invented-document#section",),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    with create_client(provider=InvalidCitationProvider()) as client:
        response = answer(client)

    assert response.status_code == 502
    assert response.json() == {"error": "provider_invalid_response"}


@pytest.mark.parametrize(
    "answer_text",
    [
        "See https://example.invalid/label.",
        "According to the FDA, this warning is important.",
    ],
)
def test_model_cannot_supply_external_urls_or_source_attributions(answer_text):
    class ExternalSourceProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=answer_text,
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    with create_client(provider=ExternalSourceProvider()) as client:
        response = answer(client)

    assert response.status_code == 502
    assert response.json() == {"error": "provider_invalid_response"}


@pytest.mark.parametrize(
    "answer_text",
    [
        "You should stop taking aspirin.",
        "Take 2 tablets daily.",
        "Take aspirin for stomach bleeding.",
        "This medicine is safe for you to take.",
        "Aspirin cures heart disease.",
        "Aspirin does not cause stomach bleeding.",
        "The label lists stomach bleeding and heart failure as warnings.",
    ],
)
def test_prohibited_or_unsupported_answers_are_rejected(answer_text):
    class UnsafeProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=answer_text,
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    with create_client(provider=UnsafeProvider()) as client:
        response = answer(client)

    assert response.status_code == 502
    assert response.json() == {"error": "provider_invalid_response"}


@pytest.mark.parametrize(
    "answer_text",
    [
        "This product contains an NSAID, which may cause severe stomach bleeding.",
        "this product contains an NSAID, which may cause severe stomach bleeding",
    ],
)
def test_borderline_supported_informational_answer_remains_available(answer_text):
    class SupportedProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=answer_text,
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    provider = SupportedProvider()
    with create_client(provider=provider) as client:
        response = answer(client)

    assert response.status_code == 200
    assert response.json()["status"] == "generated"
    assert response.json()["answer"] == answer_text


def test_malformed_provider_answer_is_rejected():
    class MalformedProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=None,
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    with create_client(provider=MalformedProvider()) as client:
        response = answer(client)

    assert response.status_code == 502
    assert response.json() == {"error": "provider_invalid_response"}


def test_corrupt_usage_metadata_is_settled_conservatively():
    class CorruptUsageProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            usage = ProviderUsage(input_tokens=100, output_tokens=20)
            object.__setattr__(usage, "input_tokens", True)
            return ProviderGeneration(
                answer=(
                    "This product contains an NSAID, which may cause severe "
                    "stomach bleeding."
                ),
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=usage,
            )

    provider = CorruptUsageProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=1,
        gemini_monthly_input_token_limit=4096,
        gemini_monthly_output_token_limit=512,
    )
    budget = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=1,
        input_token_limit=4096,
        output_token_limit=512,
    )

    with create_client(
        provider=provider,
        settings=settings,
        usage_budget_store=budget,
    ) as client:
        first = answer(client)
        second = answer(client)

    assert first.status_code == 502
    assert first.json() == {"error": "provider_invalid_response"}
    assert second.status_code == 429
    assert second.json() == {"error": "quota_exceeded"}
    assert len(provider.calls) == 1


def test_model_can_abstain_when_retrieval_is_related_but_not_sufficient():
    class AbstainingProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer="",
                cited_passage_ids=(),
                insufficient_evidence=True,
                usage=ProviderUsage(input_tokens=100, output_tokens=20),
            )

    with create_client(provider=AbstainingProvider()) as client:
        response = answer(client)

    assert response.status_code == 200
    result = response.json()
    assert result["status"] == "insufficient_evidence"
    assert result["sources"] == []
    assert "enough relevant evidence" in result["answer"].lower()


def test_input_token_limit_fails_before_provider_call():
    provider = StubProvider()
    with create_client(
        provider=provider,
        settings=enabled_settings(ai_max_input_tokens=20),
    ) as client:
        response = answer(client)

    assert response.status_code == 413
    assert response.json() == {"error": "input_too_large"}
    assert provider.calls == []


def test_missing_api_key_and_disabled_feature_never_call_provider():
    provider = StubProvider()
    no_key = enabled_settings(ai_api_key=None)
    with create_client(provider=provider, settings=no_key) as client:
        missing_key_response = answer(client)
    assert missing_key_response.status_code == 503
    assert missing_key_response.json() == {"error": "provider_unavailable"}
    assert provider.calls == []

    disabled = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
    )
    with create_client(provider=provider, settings=disabled) as client:
        disabled_response = answer(client)
    assert disabled_response.status_code == 503
    assert disabled_response.json() == {"error": "feature_disabled"}
    assert provider.calls == []


def test_answer_endpoint_requires_both_authentication_tokens():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        missing_tokens = client.post(
            "/v1/medicine-info/answer",
            json={
                "medicine_name": "Low Dose Aspirin 81 mg",
                "query": "What warnings are listed?",
            },
        )
        missing_app_check = client.post(
            "/v1/medicine-info/answer",
            headers={"Authorization": "Bearer valid-id-token"},
            json={
                "medicine_name": "Low Dose Aspirin 81 mg",
                "query": "What warnings are listed?",
            },
        )

    assert missing_tokens.status_code == 401
    assert missing_tokens.json() == {"error": "unauthorized"}
    assert missing_app_check.status_code == 401
    assert missing_app_check.json() == {"error": "unauthorized"}
    assert provider.calls == []


def test_answer_endpoint_enforces_request_size_limit():
    provider = StubProvider()
    with create_client(provider=provider) as client:
        response = client.post(
            "/v1/medicine-info/answer",
            headers={
                **authorized_headers(),
                "Content-Type": "application/json",
            },
            content=b"x" * (8 * 1024 + 1),
        )

    assert response.status_code == 413
    assert response.json() == {"error": "request_too_large"}
    assert provider.calls == []


def test_ai_requests_keep_existing_per_user_quota():
    provider = StubProvider()
    quotas = InMemoryRequestQuotaStore()
    with create_client(provider=provider, quotas=quotas) as client:
        responses = [answer(client) for _ in range(11)]

    assert all(response.status_code == 200 for response in responses[:10])
    assert responses[10].status_code == 429
    assert responses[10].json() == {"error": "quota_exceeded"}
    assert len(provider.calls) == 10


def test_global_budget_reservation_blocks_provider_call_before_spend_ceiling():
    provider = StubProvider()
    settings = enabled_settings(
        ai_monthly_spend_ceiling_usd=Decimal("0.001"),
    )
    spend = InMemoryAISpendStore(ceiling_usd=Decimal("0.001"))
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend,
    ) as client:
        response = answer(client)

    assert response.status_code == 429
    assert response.json() == {"error": "ai_spending_limit_reached"}
    assert provider.calls == []


def test_gemini_request_and_token_budget_is_reserved_and_settled():
    class MissingUsageProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=(
                    "This product contains an NSAID, which may cause severe "
                    "stomach bleeding."
                ),
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=None,
            )

    provider = MissingUsageProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="models/gemini-3.8-flash",
        gemini_monthly_request_limit=1,
        gemini_monthly_input_token_limit=4096,
        gemini_monthly_output_token_limit=512,
    )
    budget = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=1,
        input_token_limit=4096,
        output_token_limit=512,
    )

    with create_client(
        provider=provider,
        settings=settings,
        usage_budget_store=budget,
    ) as client:
        first = answer(client)
        second = answer(client)

    assert first.status_code == 200
    assert second.status_code == 429
    assert second.json() == {"error": "quota_exceeded"}
    assert len(provider.calls) == 1


def test_gemini_usage_budget_failure_blocks_provider_call():
    class UnavailableUsageBudget(InMemoryAIUsageBudgetStore):
        def reserve(self, input_tokens, output_tokens, now=None):
            raise RuntimeError("private ledger detail")

    provider = StubProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
    )
    budget = UnavailableUsageBudget(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=1,
        input_token_limit=4096,
        output_token_limit=512,
    )

    with create_client(
        provider=provider,
        settings=settings,
        usage_budget_store=budget,
    ) as client:
        response = answer(client)

    assert response.status_code == 503
    assert response.json() == {"error": "ai_budget_unavailable"}
    assert provider.calls == []


def test_usage_over_per_request_limit_is_settled_and_answer_rejected():
    class ExcessUsageProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=(
                    "This product contains an NSAID, which may cause severe "
                    "stomach bleeding."
                ),
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=4097, output_tokens=512),
            )

    provider = ExcessUsageProvider()
    settings = enabled_settings(
        ai_provider="gemini",
        ai_model="gemini-3.8-flash",
        gemini_monthly_request_limit=2,
        gemini_monthly_input_token_limit=4096,
        gemini_monthly_output_token_limit=512,
    )
    budget = InMemoryAIUsageBudgetStore(
        provider="gemini",
        model="gemini-3.8-flash",
        request_limit=2,
        input_token_limit=4096,
        output_token_limit=512,
    )
    with create_client(
        provider=provider,
        settings=settings,
        usage_budget_store=budget,
    ) as client:
        first = answer(client)
        second = answer(client)

    assert first.status_code == 502
    assert first.json() == {"error": "provider_invalid_response"}
    assert second.status_code == 429
    assert second.json() == {"error": "quota_exceeded"}
    assert len(provider.calls) == 1


def test_actual_openai_spend_above_reservation_blocks_future_generation():
    class ExcessUsageProvider(StubProvider):
        def generate(self, medicine_name, question, passages, *, max_output_tokens):
            self.calls.append(
                (medicine_name, question, passages, max_output_tokens)
            )
            return ProviderGeneration(
                answer=(
                    "This product contains an NSAID, which may cause severe "
                    "stomach bleeding."
                ),
                cited_passage_ids=(passages[0]["passage_id"],),
                insufficient_evidence=False,
                usage=ProviderUsage(input_tokens=200, output_tokens=3000),
            )

    provider = ExcessUsageProvider()
    settings = enabled_settings(
        ai_monthly_spend_ceiling_usd=Decimal("0.0014"),
    )
    spend = InMemoryAISpendStore(ceiling_usd=Decimal("0.0014"))
    with create_client(
        provider=provider,
        settings=settings,
        spend_store=spend,
    ) as client:
        first = answer(client)
        second = answer(client)

    assert first.status_code == 502
    assert first.json() == {"error": "provider_invalid_response"}
    assert second.status_code == 429
    assert second.json() == {"error": "ai_spending_limit_reached"}
    assert len(provider.calls) == 1
    month_ledger = next(iter(spend._months.values()))
    assert month_ledger["spent_microusd"] == 1520
    assert month_ledger["over_budget"] is True


def test_unavailable_spend_ledger_fails_closed_before_provider_call():
    class UnavailableSpendStore(InMemoryAISpendStore):
        def reserve(self, maximum_cost_usd, now=None):
            raise RuntimeError("ledger detail")

    provider = StubProvider()
    with create_client(
        provider=provider,
        spend_store=UnavailableSpendStore(),
    ) as client:
        response = answer(client)

    assert response.status_code == 503
    assert response.json() == {"error": "ai_budget_unavailable"}
    assert provider.calls == []


def test_settings_never_allow_ai_outside_the_local_emulator_project():
    with pytest.raises(ValueError):
        enabled_settings(firebase_project_id="medicine-mate")
    with pytest.raises(ValueError):
        enabled_settings(ai_monthly_spend_ceiling_usd=Decimal("5.01"))


def test_settings_repr_does_not_expose_provider_api_key():
    settings = Settings(
        firebase_project_id=LOCAL_EMULATOR_PROJECT_ID,
        auth_emulator_host="127.0.0.1:9099",
        firestore_emulator_host="127.0.0.1:8080",
        ai_api_key="test-key-must-not-appear",
    )

    assert "test-key-must-not-appear" not in repr(settings)


def test_environment_configuration_requires_explicit_ai_selection(monkeypatch):
    monkeypatch.setattr("app.config.load_backend_env", lambda: None)
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("FIREBASE_PROJECT_ID", LOCAL_EMULATOR_PROJECT_ID)
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
    monkeypatch.setenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
    monkeypatch.delenv("MEDICINE_AI_ENABLED", raising=False)
    monkeypatch.delenv("OPENAI_CHAT_MODEL", raising=False)
    disabled = Settings.from_env()
    assert disabled.ai_enabled is False

    monkeypatch.setenv("MEDICINE_AI_ENABLED", "true")
    monkeypatch.setenv("MEDICINE_AI_PROVIDER", "openai")
    monkeypatch.setenv("MEDICINE_AI_MODEL", "gpt-6-luna")
    enabled = Settings.from_env()
    assert enabled.ai_enabled is True
    assert enabled.ai_model == "gpt-6-luna"
    assert enabled.ai_api_key is None

    monkeypatch.setenv("MEDICINE_AI_MODEL", "unverified-model")
    with pytest.raises(ValueError):
        Settings.from_env()
