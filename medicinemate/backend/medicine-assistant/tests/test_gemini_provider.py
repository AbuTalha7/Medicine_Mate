import json
import sys
from types import ModuleType, SimpleNamespace

import httpx
import pytest

from app.providers import (
    GeminiProvider,
    ProviderMalformedResponse,
    ProviderRateLimited,
    ProviderTimeout,
    ProviderUnavailable,
    _gemini_generation_config,
    _gemini_image_generation_config,
)


class FakeModels:
    def __init__(self, response=None, error=None):
        self.response = response
        self.error = error
        self.call = None
        self.calls = 0

    def generate_content(self, **kwargs):
        self.calls += 1
        self.call = kwargs
        if self.error:
            raise self.error
        return self.response


class StatusError(Exception):
    def __init__(self, message, *, code):
        super().__init__(message)
        self.code = code


def _response(
    text,
    *,
    finish_reason="STOP",
    usage=None,
):
    return SimpleNamespace(
        candidates=[
            SimpleNamespace(finish_reason=SimpleNamespace(name=finish_reason))
        ],
        text=text,
        usage_metadata=usage,
    )


def _provider(monkeypatch, response=None, error=None):
    models = FakeModels(response=response, error=error)
    monkeypatch.setattr(
        "app.providers._gemini_generation_config",
        lambda *, max_output_tokens: {"max_output_tokens": max_output_tokens},
    )
    return GeminiProvider(
        api_key="gemini-test-secret",
        model="models/gemini-3.8-flash",
        client=SimpleNamespace(models=models),
    ), models


def test_gemini_maps_structured_answer_usage_and_approved_input(monkeypatch):
    provider, models = _provider(
        monkeypatch,
        _response(
            json.dumps(
                {
                    "answer": "The label lists stomach bleeding.",
                    "cited_passage_ids": ["doc-1#warnings"],
                    "insufficient_evidence": False,
                }
            ),
            usage=SimpleNamespace(
                prompt_token_count=120,
                candidates_token_count=30,
                thoughts_token_count=5,
            ),
        ),
    )

    generation = provider.generate(
        "Low Dose Aspirin 81 mg",
        "What warnings are listed?",
        (
            {
                "passage_id": "doc-1#warnings",
                "section": "warnings",
                "text": "The label lists stomach bleeding.",
            },
        ),
        max_output_tokens=80,
    )

    assert models.call["model"] == "gemini-3.8-flash"
    request_data = json.loads(models.call["contents"])
    assert request_data == {
        "medicine_name": "Low Dose Aspirin 81 mg",
        "question": "What warnings are listed?",
        "passages": [
            {
                "passage_id": "doc-1#warnings",
                "section": "warnings",
                "text": "The label lists stomach bleeding.",
            }
        ],
    }
    assert "gemini-test-secret" not in repr(models.call)
    assert generation.answer == "The label lists stomach bleeding."
    assert generation.cited_passage_ids == ("doc-1#warnings",)
    assert generation.insufficient_evidence is False
    assert generation.usage.input_tokens == 120
    assert generation.usage.output_tokens == 35


def test_gemini_generation_config_uses_minimal_json_schema():
    from google.genai import types

    config = _gemini_generation_config(max_output_tokens=128)
    assert isinstance(config, types.GenerateContentConfig)
    assert config.response_schema is None
    assert config.response_json_schema is not None
    assert config.response_mime_type == "application/json"
    assert config.temperature == 0
    assert config.thinking_config.thinking_level == "LOW"
    assert config.max_output_tokens == 128


@pytest.mark.parametrize(
    ("text", "finish_reason", "diagnostic_category"),
    [
        ("not json", "STOP", "malformed_json"),
        ('{"answer":"', "STOP", "incomplete_json"),
        (
            '{"answer":"missing required fields"}',
            "STOP",
            "invalid_response_schema",
        ),
        ('{"answer":"partial"}', "MAX_TOKENS", "truncated_output"),
    ],
)
def test_gemini_rejects_malformed_or_incomplete_responses(
    monkeypatch,
    text,
    finish_reason,
    diagnostic_category,
):
    provider, _ = _provider(
        monkeypatch,
        _response(text, finish_reason=finish_reason),
    )

    with pytest.raises(ProviderMalformedResponse) as caught:
        provider.generate("Medicine", "What warnings are listed?", (), max_output_tokens=80)
    assert caught.value.diagnostic_category == diagnostic_category


def test_gemini_reports_empty_response_text_separately(monkeypatch):
    provider, _ = _provider(monkeypatch, _response(None))

    with pytest.raises(ProviderMalformedResponse) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert caught.value.diagnostic_category == "missing_response_text"


@pytest.mark.parametrize(
    "answer_data",
    [
        {
            "answer": "A" * 3001,
            "cited_passage_ids": [],
            "insufficient_evidence": True,
        },
        {
            "answer": "An answer.",
            "cited_passage_ids": [f"doc-{index}" for index in range(6)],
            "insufficient_evidence": False,
        },
        {
            "answer": "An answer.",
            "cited_passage_ids": [],
            "insufficient_evidence": True,
            "unexpected": "field",
        },
    ],
)
def test_gemini_still_rejects_responses_violating_local_pydantic_schema(
    monkeypatch,
    answer_data,
):
    provider, _ = _provider(monkeypatch, _response(json.dumps(answer_data)))

    with pytest.raises(ProviderMalformedResponse) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )
    assert caught.value.diagnostic_category == "invalid_response_schema"


def test_gemini_maps_abstention_and_missing_usage(monkeypatch):
    provider, _ = _provider(
        monkeypatch,
        _response(
            json.dumps(
                {
                    "answer": "Evidence is insufficient.",
                    "cited_passage_ids": [],
                    "insufficient_evidence": True,
                }
            ),
        ),
    )

    generation = provider.generate(
        "Medicine",
        "What warnings are listed?",
        (),
        max_output_tokens=80,
    )

    assert generation.insufficient_evidence is True
    assert generation.usage is None


@pytest.mark.parametrize(
    "usage",
    [
        SimpleNamespace(prompt_token_count=None, candidates_token_count=1),
        SimpleNamespace(prompt_token_count=-1, candidates_token_count=1),
        SimpleNamespace(prompt_token_count=1, candidates_token_count="2"),
        SimpleNamespace(
            prompt_token_count=1,
            candidates_token_count=2,
            thoughts_token_count=-1,
        ),
    ],
)
def test_gemini_rejects_missing_or_invalid_usage_metadata(monkeypatch, usage):
    provider, _ = _provider(
        monkeypatch,
        _response(
            json.dumps(
                {
                    "answer": "A label statement.",
                    "cited_passage_ids": ["doc-1#warnings"],
                    "insufficient_evidence": False,
                }
            ),
            usage=usage,
        ),
    )

    with pytest.raises(ProviderMalformedResponse):
        provider.generate("Medicine", "What warnings are listed?", (), max_output_tokens=80)


@pytest.mark.parametrize(
    ("error", "error_type"),
    [
        (StatusError("rate limit details", code=429), ProviderRateLimited),
        (TimeoutError("private provider response"), ProviderTimeout),
        (RuntimeError("provider response includes private details"), ProviderUnavailable),
    ],
)
def test_gemini_maps_provider_failures_without_leaking_details(
    monkeypatch,
    error,
    error_type,
):
    provider, _ = _provider(monkeypatch, error=error)

    with pytest.raises(error_type) as caught:
        provider.generate("Medicine", "What warnings are listed?", (), max_output_tokens=80)

    assert "private" not in str(caught.value)


class StatusAttributeError(Exception):
    def __init__(self, message, *, status_code):
        super().__init__(message)
        self.status_code = status_code


class ResponseStatusError(Exception):
    def __init__(self, message, *, status_code):
        super().__init__(message)
        self.response = SimpleNamespace(status_code=status_code)


class ApiStatusError(StatusError):
    def __init__(self, message, *, code, status):
        super().__init__(message, code=code)
        self.status = status
        self.message = message
        self.details = {"message": "private provider detail"}


@pytest.mark.parametrize(
    "api_status",
    [
        "INVALID_ARGUMENT",
        "NOT_FOUND",
        "FAILED_PRECONDITION",
        "PERMISSION_DENIED",
        "UNAUTHENTICATED",
        "RESOURCE_EXHAUSTED",
        "UNAVAILABLE",
        "INTERNAL",
    ],
)
def test_gemini_preserves_allowlisted_api_error_status(monkeypatch, api_status):
    provider, _ = _provider(
        monkeypatch,
        error=ApiStatusError("private API message", code=400, status=api_status),
    )

    with pytest.raises(ProviderUnavailable) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert caught.value.diagnostic.api_status == api_status
    assert caught.value.diagnostic.category == "request_rejected"
    assert caught.value.diagnostic.status_code == 400
    assert "private" not in str(caught.value)


@pytest.mark.parametrize(
    "api_status",
    [
        "UNKNOWN_STATUS",
        "invalid_argument",
        "INVALID-ARGUMENT",
        "INVALID_ARGUMENT\n",
    ],
)
def test_gemini_discards_unknown_or_malformed_api_status(
    monkeypatch,
    api_status,
):
    provider, _ = _provider(
        monkeypatch,
        error=ApiStatusError("private API message", code=400, status=api_status),
    )

    with pytest.raises(ProviderUnavailable) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert caught.value.diagnostic.api_status is None
    assert caught.value.diagnostic.status_code == 400


def test_gemini_discards_missing_api_status(monkeypatch):
    provider, _ = _provider(
        monkeypatch,
        error=StatusError("private API message", code=400),
    )

    with pytest.raises(ProviderUnavailable) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert caught.value.diagnostic.api_status is None


@pytest.mark.parametrize(
    ("error", "category", "status_code", "error_type"),
    [
        (
            StatusError("secret auth response", code=401),
            "authentication_failed",
            401,
            ProviderUnavailable,
        ),
        (
            StatusAttributeError("secret permission response", status_code=403),
            "permission_denied",
            403,
            ProviderUnavailable,
        ),
        (
            ResponseStatusError("secret model response", status_code=404),
            "model_not_found",
            404,
            ProviderUnavailable,
        ),
        (
            StatusError("secret rate-limit response", code=429),
            "rate_limited",
            429,
            ProviderRateLimited,
        ),
        (
            TimeoutError("secret timeout response"),
            "timeout",
            None,
            ProviderTimeout,
        ),
        (
            httpx.ConnectError("secret network response"),
            "network_error",
            None,
            ProviderUnavailable,
        ),
        (
            StatusError("secret provider response", code=503),
            "provider_server_error",
            503,
            ProviderUnavailable,
        ),
        (
            StatusError("secret rejected request", code=400),
            "request_rejected",
            400,
            ProviderUnavailable,
        ),
        (
            RuntimeError("secret unavailable response"),
            "provider_unavailable",
            None,
            ProviderUnavailable,
        ),
    ],
)
def test_gemini_classifies_failures_with_only_safe_diagnostic_metadata(
    monkeypatch,
    error,
    category,
    status_code,
    error_type,
):
    provider, _ = _provider(monkeypatch, error=error)

    with pytest.raises(error_type) as caught:
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert caught.value.diagnostic.category == category
    assert caught.value.diagnostic.status_code == status_code
    assert str(caught.value) == ""
    assert "secret" not in str(caught.value)


@pytest.mark.parametrize(
    ("error", "error_type"),
    [
        (StatusError("secret gateway response", code=504), ProviderTimeout),
        (StatusError("secret server response", code=503), ProviderUnavailable),
    ],
)
def test_gemini_does_not_retry_ambiguous_billable_failures(
    monkeypatch,
    error,
    error_type,
):
    provider, models = _provider(monkeypatch, error=error)

    with pytest.raises(error_type):
        provider.generate(
            "Medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )

    assert models.calls == 1


def test_gemini_retries_explicit_rate_limit_once_with_backoff(monkeypatch):
    sleeps = []
    monkeypatch.setattr("app.providers.time.sleep", sleeps.append)
    monkeypatch.setattr(
        "app.providers._gemini_generation_config",
        lambda *, max_output_tokens: {"max_output_tokens": max_output_tokens},
    )

    class RetryAfterRateLimit:
        def __init__(self):
            self.calls = 0

        def generate_content(self, **kwargs):
            self.calls += 1
            if self.calls == 1:
                raise StatusError("rate limited", code=429)
            return _response(
                json.dumps(
                    {
                        "answer": "The label lists stomach bleeding.",
                        "cited_passage_ids": ["doc-1#warnings"],
                        "insufficient_evidence": False,
                    }
                )
            )

    models = RetryAfterRateLimit()
    provider = GeminiProvider(
        api_key="gemini-test-secret",
        model="gemini-3.8-flash",
        client=SimpleNamespace(models=models),
    )

    result = provider.generate(
        "Medicine",
        "What warnings are listed?",
        (
            {
                "passage_id": "doc-1#warnings",
                "section": "warnings",
                "text": "The label lists stomach bleeding.",
            },
        ),
        max_output_tokens=80,
    )

    assert result.cited_passage_ids == ("doc-1#warnings",)
    assert models.calls == 2
    assert sleeps == [0.25]


def test_gemini_image_errors_use_the_same_safe_classification(monkeypatch):
    provider, _ = _provider(
        monkeypatch,
        error=StatusError("secret image provider response", code=403),
    )
    monkeypatch.setattr(
        "app.providers._gemini_image_generation_config",
        lambda *, max_output_tokens: {"max_output_tokens": max_output_tokens},
    )

    with pytest.raises(ProviderUnavailable) as caught:
        provider.analyze_image(
            b"synthetic-image-bytes",
            "image/png",
            "package",
            max_output_tokens=80,
        )

    assert caught.value.diagnostic.category == "permission_denied"
    assert caught.value.diagnostic.status_code == 403
    assert str(caught.value) == ""


def test_gemini_client_explicitly_disables_retries_and_uses_timeout(monkeypatch):
    calls = {}

    class HttpOptions:
        def __init__(self, **kwargs):
            self.kwargs = kwargs

    class HttpRetryOptions:
        def __init__(self, **kwargs):
            self.attempts = kwargs["attempts"]

    class GenerateContentConfig:
        def __init__(self, **kwargs):
            self.kwargs = kwargs

    class ThinkingConfig:
        def __init__(self, **kwargs):
            self.kwargs = kwargs

    class FakeClient:
        def __init__(self, **kwargs):
            calls.update(kwargs)

    google_module = ModuleType("google")
    genai_module = ModuleType("google.genai")
    types_module = ModuleType("google.genai.types")
    genai_module.Client = FakeClient
    genai_module.types = types_module
    google_module.genai = genai_module
    types_module.HttpOptions = HttpOptions
    types_module.HttpRetryOptions = HttpRetryOptions
    types_module.GenerateContentConfig = GenerateContentConfig
    types_module.ThinkingConfig = ThinkingConfig
    monkeypatch.setitem(sys.modules, "google", google_module)
    monkeypatch.setitem(sys.modules, "google.genai", genai_module)
    monkeypatch.setitem(sys.modules, "google.genai.types", types_module)

    GeminiProvider(
        api_key="only-used-for-client-construction",
        model="gemini-3.8-flash",
        timeout_seconds=7,
    )

    assert calls["api_key"] == "only-used-for-client-construction"
    assert calls["http_options"].kwargs["timeout"] == 7000
    assert calls["http_options"].kwargs["retry_options"].attempts == 1
    generation_config = _gemini_generation_config(max_output_tokens=90)
    assert generation_config.kwargs["response_mime_type"] == "application/json"
    assert "response_schema" not in generation_config.kwargs
    assert "response_json_schema" in generation_config.kwargs
    assert generation_config.kwargs["max_output_tokens"] == 90


def test_gemini_rejects_missing_credentials_and_unsupported_models(monkeypatch):
    with pytest.raises(ValueError):
        GeminiProvider(api_key="", model="gemini-3.8-flash", client=object())
    with pytest.raises(ValueError):
        GeminiProvider(api_key="test-key", model="models/unknown", client=object())


def _image_response(
    *,
    fields=None,
    observations=None,
    uncertainty="Some text is difficult to read.",
    abstained=False,
    usage=None,
):
    return _response(
        json.dumps(
            {
                "fields": fields or [],
                "observations": observations or [],
                "uncertainty": uncertainty,
                "abstained": abstained,
            }
        ),
        usage=usage,
    )


def _image_provider(monkeypatch, response=None, error=None):
    models = FakeModels(response=response, error=error)
    monkeypatch.setattr(
        "app.providers._gemini_image_generation_config",
        lambda *, max_output_tokens: {"max_output_tokens": max_output_tokens},
    )
    monkeypatch.setattr(
        "app.providers._gemini_image_part",
        lambda data, mime_type: ("image-part", data, mime_type),
    )
    return GeminiProvider(
        api_key="gemini-test-secret",
        model="gemini-3.8-flash",
        client=SimpleNamespace(models=models),
    ), models


def test_gemini_image_analysis_maps_visible_fields_and_usage(monkeypatch):
    provider, models = _image_provider(
        monkeypatch,
        _image_response(
            fields=[
                {
                    "name": "brand_name",
                    "visible_text": "Example Relief",
                    "interpretation": "Example Relief",
                    "confidence": "high",
                },
                {
                    "name": "strength",
                    "visible_text": "500 mg",
                    "interpretation": "500 mg",
                    "confidence": "medium",
                },
            ],
            usage=SimpleNamespace(
                prompt_token_count=700,
                candidates_token_count=65,
                thoughts_token_count=10,
            ),
        ),
    )

    generation = provider.analyze_image(
        b"approved-test-image",
        "image/jpeg",
        "package",
        max_output_tokens=240,
    )

    assert models.call["model"] == "gemini-3.8-flash"
    assert models.call["contents"][0].startswith("Task: package.")
    assert models.call["contents"][1] == (
        "image-part",
        b"approved-test-image",
        "image/jpeg",
    )
    assert "gemini-test-secret" not in repr(models.call)
    assert generation.fields[0].visible_text == "Example Relief"
    assert generation.fields[1].interpretation == "500 mg"
    assert generation.usage.input_tokens == 700
    assert generation.usage.output_tokens == 75


def test_gemini_image_tablet_returns_observations_without_matches(monkeypatch):
    provider, _ = _image_provider(
        monkeypatch,
        _image_response(
            observations=[
                {
                    "feature": "shape",
                    "observation": "Round outline visible.",
                    "confidence": "medium",
                },
                {
                    "feature": "imprint",
                    "observation": "Imprint appears to read A 12.",
                    "confidence": "low",
                },
            ],
            abstained=True,
            usage=SimpleNamespace(
                prompt_token_count=500,
                candidates_token_count=30,
            ),
        ),
    )

    generation = provider.analyze_image(
        b"tablet-image",
        "image/jpeg",
        "tablet",
        max_output_tokens=180,
    )

    assert generation.fields == ()
    assert [item.feature for item in generation.observations] == [
        "shape",
        "imprint",
    ]
    assert generation.abstained is True


@pytest.mark.parametrize(
    "fields",
    [
        [
            {
                "name": "strength",
                "visible_text": "",
                "interpretation": "500 mg",
                "confidence": "high",
            }
        ],
        [
            {
                "name": "strength",
                "visible_text": "250 mg",
                "interpretation": "500 mg",
                "confidence": "high",
            }
        ],
    ],
)
def test_gemini_image_rejects_unreadable_or_unsupported_interpretations(
    monkeypatch,
    fields,
):
    provider, _ = _image_provider(
        monkeypatch,
        _image_response(fields=fields),
    )

    with pytest.raises(ProviderMalformedResponse):
        provider.analyze_image(
            b"image",
            "image/jpeg",
            "package",
            max_output_tokens=100,
        )


def test_gemini_image_rejects_missing_usage(monkeypatch):
    provider, _ = _image_provider(
        monkeypatch,
        _image_response(fields=[]),
    )

    generation = provider.analyze_image(
        b"image",
        "image/jpeg",
        "package",
        max_output_tokens=100,
    )

    assert generation.usage is None


def test_gemini_image_maps_rate_limit_and_timeout_without_details(monkeypatch):
    for error, expected in (
        (StatusError("secret response", code=429), ProviderRateLimited),
        (TimeoutError("secret response"), ProviderTimeout),
    ):
        provider, _ = _image_provider(monkeypatch, error=error)
        with pytest.raises(expected) as caught:
            provider.analyze_image(
                b"image",
                "image/jpeg",
                "package",
                max_output_tokens=100,
            )
        assert "secret" not in str(caught.value)


def test_gemini_image_generation_config_uses_structured_json():
    config = _gemini_image_generation_config(max_output_tokens=180)

    assert config.response_mime_type == "application/json"
    assert config.response_schema is None
    assert config.response_json_schema is not None
    assert config.max_output_tokens == 180
    assert config.temperature == 0
    assert config.thinking_config.thinking_level == "LOW"
