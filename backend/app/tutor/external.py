"""OpenAI and Gemini gateway calls and the operator's fixed synthetic evaluation."""

import asyncio
import json
import logging
import os
import re
from dataclasses import dataclass, field
from typing import Annotated, Self
from urllib.parse import urlsplit

import httpx
from openai import APIError, AsyncOpenAI
from openai.types.chat import ChatCompletion
from pydantic import BaseModel, ConfigDict, Field, StringConstraints

MAX_RESPONSE_BYTES = 32_768
INVALID_RESPONSE = "The model did not return a complete response."
REQUEST_TIMEOUT = "The AI gateway request timed out."
REQUEST_FAILED = "The HTTPS request to the AI gateway failed."
message_logger = logging.getLogger("uvicorn.error.ai_messages")
# Keep SDK debug logging from bypassing the message log opt-in.
logging.getLogger("openai._base_client").disabled = True


@dataclass(frozen=True)
class EvaluationRoute:
    base_url: str
    model: str
    api_key: str = field(repr=False)
    provider: str = "openai"

    @property
    def completion_endpoint(self) -> str:
        base = self.base_url.rstrip("/")
        if self.provider == "gemini":
            return f"{base}/models/{self.model}:generateContent"
        return f"{base}/chat/completions"

    def __post_init__(self) -> None:
        url = urlsplit(self.base_url)
        if (
            url.scheme != "https"
            or not url.hostname
            or url.username is not None
            or url.password is not None
            or url.query
            or url.fragment
            or not self.model.strip()
            or len(self.model) > 160
            or not self.api_key.strip()
        ):
            raise ValueError("Configure an AI HTTPS base URL, model and API key.")
        if self.provider not in {"openai", "gemini"}:
            raise ValueError("Set AI_PROVIDER to openai or gemini.")
        if self.provider == "gemini" and not re.fullmatch(
            r"[A-Za-z0-9][A-Za-z0-9._-]*", self.model
        ):
            raise ValueError("Set AI_MODEL to the Gemini model ID.")

    @classmethod
    def from_environment(cls) -> Self:
        return cls(
            base_url=os.getenv("AI_BASE_URL", ""),
            model=os.getenv("AI_MODEL", ""),
            api_key=os.getenv("AI_API_KEY", ""),
            provider=os.getenv("AI_PROVIDER", "openai"),
        )


class EvaluationError(Exception):
    """The selected route could not produce a usable teaching response."""

    def __init__(
        self, message: str, *, reason: str = "provider_error", http_status: int | None = None
    ) -> None:
        super().__init__(message)
        self.reason = reason
        self.http_status = http_status


Copy = Annotated[str, StringConstraints(strip_whitespace=True, min_length=8, max_length=220)]


class TeachingReply(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    steps: list[Copy] = Field(min_length=2, max_length=4)
    hint: Copy
    # A model can propose two operands. Python owns the final wording and answer.
    addends: tuple[int, int]


def _validate_teaching(content: str, original: tuple[int, int]) -> TeachingReply:
    from app.tutor.homework import contains_url_or_contact
    from app.tutor.service import reject_instruction

    value = TeachingReply.model_validate_json(content)
    a, b = value.addends
    if (
        not (12 <= a <= 89 and 12 <= b <= 89 and a % 10 + b % 10 >= 10)
        or {a, b} & set(original)
        or a + b == sum(original)
        or any(
            reject_instruction(text) or contains_url_or_contact(text)
            for text in (*value.steps, value.hint)
        )
    ):
        raise ValueError("Practice item or guidance is outside the evaluation scope.")
    return value


async def evaluate_addition(
    route: EvaluationRoute, original: tuple[int, int], *, transport=None
) -> TeachingReply:
    """Evaluate one fixed addition case. Callers must keep this outside child routes."""
    a, b = original
    schema = {
        "type": "object",
        "properties": {
            "steps": {"type": "array", "items": {"type": "string"}},
            "hint": {"type": "string"},
            "addends": {"type": "array", "items": {"type": "integer"}},
        },
        "required": ["steps", "hint", "addends"],
        "additionalProperties": False,
    }
    request = {
        "messages": [
            {
                "role": "system",
                "content": (
                    "You tutor primary-school maths. Explain the method in two to four short "
                    "steps and give a brief place-value hint. Leave the final answer for the "
                    "child. Propose two different two-digit operands from 12 to 89 that "
                    "require carrying, do not reuse the originals, and have a different sum. "
                    "Use only plain text for guidance and leave the practice answer out."
                ),
            },
            {"role": "user", "content": f"Teach me how to find {a} + {b}."},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {"name": "teaching_reply", "strict": True, "schema": schema},
        },
        "max_completion_tokens": 600,
    }
    content = await complete(route, request, transport=transport)
    try:
        return _validate_teaching(content, original)
    except ValueError:
        raise EvaluationError(
            "Evaluation did not finish with valid teaching steps and a fresh exercise."
        ) from None


def _log_messages(route: EvaluationRoute, messages: list[dict]) -> None:
    entries = []
    for message in messages:
        content = message["content"]
        if isinstance(content, list):
            content = "\n".join(
                part["text"] if part["type"] == "text" else "[attachment]" for part in content
            )
        entries.append(
            {"role": message["role"], "content": content.replace(route.api_key, "[redacted]")}
        )
    message_logger.info(
        "ai_messages provider=%s model=%s messages=%s",
        route.provider,
        route.model,
        json.dumps(entries, ensure_ascii=False),
    )


async def complete(
    route: EvaluationRoute,
    request: dict,
    *,
    transport: httpx.AsyncBaseTransport | None = None,
    timeout: int = 15,
) -> str:
    log_messages = os.getenv("AI_LOG_MESSAGES", "").lower() == "true"
    gateway = _GatewayTransport(route, transport)
    try:
        async with (
            asyncio.timeout(timeout + 5),
            httpx.AsyncClient(transport=gateway, timeout=timeout, trust_env=False) as http_client,
        ):
            if log_messages:
                _log_messages(route, request["messages"])
            if route.provider == "gemini":
                response = await http_client.post(
                    route.completion_endpoint,
                    headers={"x-goog-api-key": route.api_key},
                    json=_gemini_request(request),
                )
                content = _gemini_text(response.json()["candidates"][0], gateway)
            else:
                client = AsyncOpenAI(
                    api_key=route.api_key,
                    base_url=route.base_url,
                    http_client=http_client,
                    timeout=timeout,
                    max_retries=0,
                )
                result = await client.chat.completions.create(model=route.model, **request)
                if not isinstance(result, ChatCompletion):
                    raise gateway._failed(INVALID_RESPONSE, "invalid_sdk_response")
                message = result.choices[0].message
                if getattr(message, "refusal", None):
                    raise gateway._failed(INVALID_RESPONSE, "model_refusal")
                if getattr(message, "tool_calls", None) or getattr(message, "function_call", None):
                    raise gateway._failed(INVALID_RESPONSE, "unexpected_tool_call")
                content = getattr(message, "content", None)
        if not isinstance(content, str) or not content.strip():
            raise gateway._failed(INVALID_RESPONSE, "empty_model_content")
        if log_messages:
            _log_messages(route, [{"role": "assistant", "content": content}])
        return content
    except TimeoutError:
        raise EvaluationError(
            REQUEST_TIMEOUT, reason="timeout", http_status=gateway.http_status
        ) from None
    except (APIError, ValueError):
        raise gateway._failed(INVALID_RESPONSE, "invalid_sdk_response") from None


def _gemini_request(request: dict) -> dict:
    contents = []
    system_parts = []
    for message in request["messages"]:
        parts = _gemini_parts(message["content"])
        match message["role"]:
            case "system":
                system_parts.extend(parts)
            case "user":
                contents.append({"role": "user", "parts": parts})
            case "assistant":
                contents.append({"role": "model", "parts": parts})
            case _:
                raise EvaluationError(REQUEST_FAILED, reason="invalid_message_role")
    generation = {
        "maxOutputTokens": request["max_completion_tokens"],
        "responseMimeType": "application/json",
    }
    if request["response_format"]["type"] == "json_schema":
        generation["responseJsonSchema"] = request["response_format"]["json_schema"]["schema"]
    body = {"contents": contents, "generationConfig": generation}
    if system_parts:
        body["systemInstruction"] = {"parts": system_parts}
    return body


def _gemini_parts(content: str | list[dict]) -> list[dict]:
    if isinstance(content, str):
        return [{"text": content}]
    parts = []
    for item in content:
        match item:
            case {"type": "text", "text": str() as text}:
                parts.append({"text": text})
                continue
            case {"type": "image_url", "image_url": {"url": str() as data_url}} | {
                "type": "file",
                "file": {"file_data": str() as data_url},
            }:
                prefix, separator, data = data_url.partition(",")
                if separator and prefix.startswith("data:") and prefix.endswith(";base64") and data:
                    mime = prefix.removeprefix("data:").removesuffix(";base64")
                    parts.append({"inlineData": {"mimeType": mime, "data": data}})
                    continue
        raise EvaluationError(REQUEST_FAILED, reason="invalid_attachment")
    return parts


def _gemini_text(candidate: dict, gateway: "_GatewayTransport") -> str:
    match candidate:
        case {"content": {"parts": list() as parts}}:
            text = []
            for part in parts:
                match part:
                    case {"functionCall": _}:
                        raise gateway._failed(INVALID_RESPONSE, "unexpected_tool_call")
                    case {"thought": True}:
                        continue
                    case {"text": str() as value}:
                        text.append(value)
                    case _:
                        raise gateway._failed(INVALID_RESPONSE, "invalid_gateway_envelope")
            return "".join(text)
        case _:
            raise gateway._failed(INVALID_RESPONSE, "invalid_gateway_envelope")


class _GatewayTransport(httpx.AsyncBaseTransport):
    """Bound the wire request and response before the SDK can normalize them."""

    def __init__(self, route: EvaluationRoute, transport: httpx.AsyncBaseTransport | None):
        self._route = route
        self._endpoint = httpx.URL(route.completion_endpoint)
        self._transport = (
            transport if transport is not None else httpx.AsyncHTTPTransport(trust_env=False)
        )
        self._sent = False
        self.failure: EvaluationError | None = None
        self.http_status: int | None = None

    def _failed(self, message: str, reason: str) -> EvaluationError:
        self.failure = self.failure or EvaluationError(
            message, reason=reason, http_status=self.http_status
        )
        return self.failure

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        if self._sent or request.method != "POST" or request.url != self._endpoint:
            raise self._failed(REQUEST_FAILED, "request_mismatch")
        if (
            self._route.provider == "openai"
            and json.loads(request.content).get("model") != self._route.model
        ):
            raise self._failed(REQUEST_FAILED, "request_mismatch")
        self._sent = True
        try:
            response = await self._transport.handle_async_request(request)
            self.http_status = response.status_code
            try:
                if not response.is_success:
                    raise self._failed(
                        f"The AI gateway returned HTTP {response.status_code}.", "http_error"
                    )
                payload = await self._read_reply(response)
            finally:
                await response.aclose()
        except httpx.TimeoutException:
            raise self._failed(REQUEST_TIMEOUT, "timeout") from None
        except httpx.RequestError:
            raise self._failed(REQUEST_FAILED, "transport_error") from None
        except ValueError:
            raise self._failed(INVALID_RESPONSE, "invalid_gateway_response") from None
        return httpx.Response(
            response.status_code, content=payload, headers={"Content-Type": "application/json"}
        )

    async def _read_reply(self, response: httpx.Response) -> bytes:
        payload = bytearray()
        async for block in response.aiter_bytes():
            if len(payload) + len(block) > MAX_RESPONSE_BYTES:
                raise self._failed(INVALID_RESPONSE, "response_too_large")
            payload.extend(block)
        try:
            envelope = json.loads(payload)
        except ValueError:
            raise self._failed(INVALID_RESPONSE, "invalid_gateway_json") from None
        match envelope:
            case {"choices": [{"message": dict()} as choice]} if self._route.provider == "openai":
                finish, expected = choice.get("finish_reason"), "stop"
            case {"candidates": [dict() as candidate]} if self._route.provider == "gemini":
                finish, expected = candidate.get("finishReason"), "STOP"
            case _:
                raise self._failed(INVALID_RESPONSE, "invalid_gateway_envelope")
        if finish == expected:
            return bytes(payload)
        match finish:
            case "length" | "MAX_TOKENS":
                reason = "token_limit"
            case "content_filter" | "SAFETY":
                reason = "content_filtered"
            case None:
                reason = "missing_finish_reason"
            case _:
                reason = "unexpected_finish_reason"
        raise self._failed(INVALID_RESPONSE, reason)

    async def aclose(self) -> None:
        await self._transport.aclose()
