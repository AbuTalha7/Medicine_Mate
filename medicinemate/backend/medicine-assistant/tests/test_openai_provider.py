import json

import httpx
import pytest
from openai import OpenAI

from app.providers import (
    OpenAIProvider,
    ProviderRateLimited,
    ProviderTimeout,
    ProviderUnavailable,
)


def _client(handler):
    transport = httpx.MockTransport(handler)
    http_client = httpx.Client(transport=transport)
    return OpenAI(api_key="unit-test-key-not-valid", http_client=http_client)


def test_provider_disables_sdk_retries_and_uses_official_endpoint(monkeypatch):
    captured = {}

    def mock_openai(**kwargs):
        captured.update(kwargs)
        return object()

    monkeypatch.setattr("app.providers.OpenAI", mock_openai)

    OpenAIProvider(api_key="mock-test-key", model="configured-test-model")

    assert captured["max_retries"] == 0
    assert captured["base_url"] == "https://api.openai.com/v1"
    assert captured["api_key"] == "mock-test-key"
    assert isinstance(captured["timeout"], httpx.Timeout)
    assert captured["timeout"].connect == 3.0
    assert captured["timeout"].read == 20
    assert captured["timeout"].write == 10.0
    assert captured["timeout"].pool == 5.0


def test_provider_uses_configured_model_and_sends_only_question_and_passages():
    captured: dict[str, object] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured["path"] = request.url.path
        captured["body"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={
                "id": "resp_mock",
                "object": "response",
                "created_at": 1,
                "status": "completed",
                "model": "configured-test-model",
                "output": [
                    {
                        "id": "msg_mock",
                        "type": "message",
                        "role": "assistant",
                        "status": "completed",
                        "content": [
                            {
                                "type": "output_text",
                                "text": (
                                    '{"answer":"The label lists stomach bleeding.",'
                                    '"cited_passage_ids":["doc-1#warnings"],'
                                    '"insufficient_evidence":false}'
                                ),
                                "annotations": [],
                            }
                        ],
                    }
                ],
                "usage": {
                    "input_tokens": 120,
                    "input_tokens_details": {"cached_tokens": 0},
                    "output_tokens": 30,
                    "output_tokens_details": {"reasoning_tokens": 0},
                    "total_tokens": 150,
                },
            },
        )

    client = _client(handler)
    provider = OpenAIProvider(
        api_key="unused-test-key",
        model="configured-test-model",
        client=client,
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

    assert captured["path"] == "/v1/responses"
    body = captured["body"]
    assert body["model"] == "configured-test-model"
    assert body["max_output_tokens"] == 80
    assert body["store"] is False
    assert "unit-test-key-not-valid" not in repr(body)
    user_message = body["input"][1]["content"]
    provider_input = json.loads(user_message)
    assert provider_input["medicine_name"] == "Low Dose Aspirin 81 mg"
    assert provider_input["question"] == "What warnings are listed?"
    assert provider_input["passages"] == [
        {
            "passage_id": "doc-1#warnings",
            "section": "warnings",
            "text": "The label lists stomach bleeding.",
        }
    ]
    assert "uid" not in repr(body).lower()
    assert generation.answer == "The label lists stomach bleeding."
    assert generation.cited_passage_ids == ("doc-1#warnings",)
    assert generation.usage.input_tokens == 120
    client.close()


@pytest.mark.parametrize(
    ("status_code", "error_type"),
    [
        (429, ProviderRateLimited),
        (503, ProviderUnavailable),
    ],
)
def test_provider_maps_http_failures_without_leaking_provider_response(
    status_code,
    error_type,
):
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            status_code,
            json={
                "error": {
                    "message": "provider internal detail",
                    "type": "service_error",
                    "code": "internal",
                }
            },
        )

    client = _client(handler)
    provider = OpenAIProvider(
        api_key="unused-test-key",
        model="configured-test-model",
        client=client,
    )
    with pytest.raises(error_type):
        provider.generate(
            "Example medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )
    client.close()


def test_provider_maps_timeout_to_safe_typed_error():
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("internal timeout detail", request=request)

    client = _client(handler)
    provider = OpenAIProvider(
        api_key="unused-test-key",
        model="configured-test-model",
        client=client,
    )
    with pytest.raises(ProviderTimeout):
        provider.generate(
            "Example medicine",
            "What warnings are listed?",
            (),
            max_output_tokens=80,
        )
    client.close()
