"""LiteLLM gateway calls and the operator's fixed synthetic evaluation."""

import asyncio
import json
import logging
import os
import re
from dataclasses import dataclass, field
from functools import cache
from typing import Annotated, Self
from urllib.parse import urlsplit

import httpx
from openai import APIError, AsyncOpenAI
from pydantic import BaseModel, ConfigDict, Field, StringConstraints

MAX_RESPONSE_BYTES = 32_768
INVALID_RESPONSE = "The model did not return a complete response."
REQUEST_TIMEOUT = "The AI gateway request timed out."
REQUEST_FAILED = "The HTTPS request to the AI gateway failed."
message_logger = logging.getLogger("uvicorn.error.litellm_messages")


@dataclass(frozen=True)
class EvaluationRoute:
    base_url: str
    model: str
    api_key: str = field(repr=False)

    @property
    def provider(self) -> str:
        return "gemini" if self.model.startswith("gemini/") else "openai"

    @property
    def model_id(self) -> str:
        return self.model.removeprefix(f"{self.provider}/")

    @property
    def completion_endpoint(self) -> str:
        base = self.base_url.rstrip("/")
        if self.provider == "gemini":
            return f"{base}/models/{self.model_id}:generateContent"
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
            or not self.model_id.strip()
            or len(self.model) > 160
            or not self.api_key.strip()
        ):
            raise ValueError("Configure a LiteLLM HTTPS base URL, model and API key.")
        if self.provider == "gemini" and not re.fullmatch(
            r"[A-Za-z0-9][A-Za-z0-9._-]*", self.model_id
        ):
            raise ValueError("Configure one Gemini model ID after the gemini/ prefix.")

    @classmethod
    def from_environment(cls) -> Self:
        return cls(
            base_url=os.getenv("LITELLM_BASE_URL", ""),
            model=os.getenv("LITELLM_MODEL", ""),
            api_key=os.getenv("LITELLM_API_KEY", ""),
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


@cache
def load_sdk():
    # Use bundled model metadata and keep application configuration explicit.
    os.environ["LITELLM_OFFLINE_MODE"] = "true"
    os.environ["LITELLM_MODE"] = "PRODUCTION"
    import litellm
    from litellm.llms.custom_httpx.http_handler import AsyncHTTPHandler

    litellm.suppress_debug_info = True
    litellm.turn_off_message_logging = not _message_logging_enabled()
    logging.getLogger("LiteLLM").disabled = True
    logging.getLogger("openai._base_client").disabled = True
    return litellm, AsyncHTTPHandler


def _message_logging_enabled() -> bool:
    return os.getenv("LITELLM_LOG_MESSAGES", "").lower() == "true"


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
        "litellm_messages model=%s messages=%s",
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
    log_messages = _message_logging_enabled()
    sdk, handler_type = load_sdk()
    gateway = _GatewayTransport(route, transport)
    handler = handler_type(timeout=timeout, transport=gateway, follow_redirects=False)
    base = route.base_url.rstrip("/")
    try:
        async with asyncio.timeout(timeout + 5), handler.client as http_client:
            client = handler
            if route.provider == "openai":
                client = AsyncOpenAI(
                    api_key=route.api_key,
                    base_url=base,
                    http_client=http_client,
                    timeout=timeout,
                    max_retries=0,
                )
            if log_messages:
                _log_messages(route, request["messages"])
            result = await sdk.acompletion(
                model=f"{route.provider}/{route.model_id}",
                api_base=base,
                api_key=route.api_key,
                client=client,
                timeout=timeout,
                num_retries=0,
                **{"no-log": not log_messages},
                **request,
            )
        if not isinstance(result, sdk.ModelResponse) or len(result.choices) != 1:
            raise gateway._failed(INVALID_RESPONSE, "invalid_sdk_response")
        (choice,) = result.choices
        message = choice.message
        if choice.finish_reason != "stop":
            raise gateway._failed(INVALID_RESPONSE, "unexpected_finish_reason")
        if getattr(message, "refusal", None):
            raise gateway._failed(INVALID_RESPONSE, "model_refusal")
        if getattr(message, "tool_calls", None):
            raise gateway._failed(INVALID_RESPONSE, "unexpected_tool_call")
        if not isinstance(message.content, str) or not message.content.strip():
            raise gateway._failed(INVALID_RESPONSE, "empty_model_content")
        if log_messages:
            _log_messages(route, [{"role": "assistant", "content": message.content}])
        return message.content
    except TimeoutError:
        raise EvaluationError(
            REQUEST_TIMEOUT, reason="timeout", http_status=gateway.http_status
        ) from None
    except (APIError, EvaluationError, ValueError):
        raise gateway._failed(INVALID_RESPONSE, "invalid_sdk_response") from None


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
            and json.loads(request.content).get("model") != self._route.model_id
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
        # LiteLLM normalizes an absent finish reason to "stop".
        match envelope:
            case {"choices": [dict() as choice]} if self._route.provider == "openai":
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
