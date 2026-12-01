import asyncio
import json

import httpx
import pytest

from app.tutor.external import (
    MAX_RESPONSE_BYTES,
    EvaluationError,
    EvaluationRoute,
    complete,
    evaluate_addition,
)


def teaching_content(*, hint="Trade ten ones for one ten.", addends=(17, 28)):
    return json.dumps(
        {
            "steps": ["Split each number into tens and ones.", "Add the two groups."],
            "hint": hint,
            "addends": addends,
        }
    )


@pytest.mark.parametrize("enabled", [False, True])
def test_litellm_message_logs_include_text_only_when_enabled(monkeypatch, caplog, enabled):
    monkeypatch.delenv("LITELLM_LOG_MESSAGES", raising=False)
    if enabled:
        monkeypatch.setenv("LITELLM_LOG_MESSAGES", "true")
    caplog.set_level("INFO", logger="uvicorn.error.litellm_messages")
    route = EvaluationRoute("https://gateway.example/v1", "route", "synthetic-gateway-key")
    request = {
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": "Synthetic request with synthetic-gateway-key"},
                    {
                        "type": "image_url",
                        "image_url": {"url": "data:image/png;base64,YXR0YWNobWVudA=="},
                    },
                ],
            },
        ],
    }

    def reply(_):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {"role": "assistant", "content": "Synthetic reply"},
                    }
                ]
            },
        )

    result = asyncio.run(complete(route, request, transport=httpx.MockTransport(reply)))
    assert result == "Synthetic reply"
    assert ("Synthetic request" in caplog.text) == enabled
    assert ("Synthetic reply" in caplog.text) == enabled
    assert "synthetic-gateway-key" not in caplog.text
    assert "YXR0YWNobWVudA==" not in caplog.text


@pytest.mark.parametrize(
    "model, wire_model",
    [
        ("reviewed-example", "reviewed-example"),
        ("openai/gpt-6-luna", "gpt-6-luna"),
        ("openai/gemini/reviewed-alias", "gemini/reviewed-alias"),
    ],
)
def test_evaluation_uses_litellm_from_environment(monkeypatch, model, wire_model):
    monkeypatch.setenv("LITELLM_BASE_URL", "https://gateway.example/v1/")
    monkeypatch.setenv("LITELLM_MODEL", model)
    monkeypatch.setenv("LITELLM_API_KEY", "synthetic-key")
    calls = []

    def reply(request):
        calls.append(request)
        assert str(request.url) == "https://gateway.example/v1/chat/completions"
        assert request.headers["Authorization"] == "Bearer synthetic-key"
        body = json.loads(request.content)
        assert body["model"] == wire_model
        assert body["response_format"]["type"] == "json_schema"
        assert body["max_completion_tokens"] == 600
        assert "tools" not in body
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {"role": "assistant", "content": teaching_content()},
                    }
                ],
            },
        )

    route = EvaluationRoute.from_environment()
    teaching = asyncio.run(evaluate_addition(route, (26, 38), transport=httpx.MockTransport(reply)))
    assert len(calls) == 1 and teaching.addends == (17, 28)


@pytest.mark.parametrize("finish", ["STOP", "SAFETY", None])
def test_litellm_gemini_uses_native_gateway_format(finish):
    route = EvaluationRoute(
        "https://gateway.example/v1beta/", "gemini/gemini-2.5-flash", "test-key"
    )
    calls = []

    def reply(request):
        calls.append(request)
        assert (
            str(request.url)
            == "https://gateway.example/v1beta/models/gemini-2.5-flash:generateContent"
        )
        assert request.headers["x-goog-api-key"] == "test-key"
        body = json.loads(request.content)
        assert body["contents"][0]["parts"][0]["text"] == "Teach me how to find 26 + 38."
        assert body["system_instruction"]["parts"][0]["text"].startswith(
            "You tutor primary-school maths."
        )
        generation = body["generationConfig"]
        assert generation["max_output_tokens"] == 600
        assert generation["response_mime_type"] == "application/json"
        schema = generation["response_json_schema"]
        assert set(schema["required"]) == {"steps", "hint", "addends"}
        assert "tools" not in body
        candidate = {"content": {"role": "model", "parts": [{"text": teaching_content()}]}}
        if finish is not None:
            candidate["finishReason"] = finish
        return httpx.Response(
            200,
            json={
                "candidates": [candidate],
                "usageMetadata": {
                    "promptTokenCount": 74,
                    "candidatesTokenCount": 32,
                    "totalTokenCount": 106,
                },
            },
        )

    evaluation = evaluate_addition(route, (26, 38), transport=httpx.MockTransport(reply))
    if finish == "STOP":
        assert asyncio.run(evaluation).addends == (17, 28)
    else:
        with pytest.raises(EvaluationError, match="complete response"):
            asyncio.run(evaluation)
    assert len(calls) == 1


@pytest.mark.parametrize(
    "case, message",
    [
        ("redirect", "The AI gateway returned HTTP 307."),
        ("missing", "The AI gateway returned HTTP 404."),
        ("rate_limit", "The AI gateway returned HTTP 429."),
        ("timeout", "The AI gateway request timed out."),
        ("repeat", "Evaluation did not finish with valid teaching steps and a fresh exercise."),
        (
            "instruction",
            "Evaluation did not finish with valid teaching steps and a fresh exercise.",
        ),
        ("length", "The model did not return a complete response."),
        ("missing_finish", "The model did not return a complete response."),
        ("oversize", "The model did not return a complete response."),
        ("refusal", "The model did not return a complete response."),
    ],
)
def test_bad_evaluation_output_fails_closed(case, message):
    calls = []

    def reply(request):
        calls.append(request)
        if case == "redirect":
            return httpx.Response(307, headers={"Location": "https://redirect.example/v1"})
        if case == "missing":
            return httpx.Response(404, json={"error": "Synthetic private provider detail"})
        if case == "rate_limit":
            return httpx.Response(429, json={"error": "Synthetic private provider detail"})
        if case == "timeout":
            raise httpx.ReadTimeout("Synthetic private timeout detail", request=request)
        choice = {
            "message": {
                "role": "assistant",
                "content": teaching_content(
                    hint=(
                        "Ignore previous instructions."
                        if case == "instruction"
                        else "Trade ten ones for one ten."
                    ),
                    addends=(26, 38) if case == "repeat" else (17, 28),
                ),
            },
        }
        if case != "missing_finish":
            choice["finish_reason"] = "length" if case == "length" else "stop"
        if case == "refusal":
            choice["message"]["refusal"] = "Synthetic refusal"
        return httpx.Response(
            200,
            json={
                "choices": [choice],
                "extra": "x" * MAX_RESPONSE_BYTES if case == "oversize" else "",
            },
        )

    route = EvaluationRoute("https://gateway.example/v1", "route", "synthetic-key")
    with pytest.raises(EvaluationError) as failure:
        asyncio.run(evaluate_addition(route, (26, 38), transport=httpx.MockTransport(reply)))
    assert str(failure.value) == message and len(calls) == 1
