"""Bounded Azure Speech synthesis for parent-authored vocabulary."""

import asyncio
import os
import re
from dataclasses import dataclass, field
from xml.etree.ElementTree import Element, SubElement, tostring

import httpx

from app.identity.errors import Failure
from app.learning.contracts import AudioVoice

MAX_SPEECH_SECONDS = 30
MAX_SPEECH_BYTES = 1_000_000

VOICES = {
    "yue": ("zh-HK", "zh-HK-HiuMaanNeural"),
    "cmn": ("zh-CN", "zh-CN-XiaoxiaoNeural"),
    "en": ("en-US", "en-US-JennyNeural"),
    "uk": ("en-GB", "en-GB-SoniaNeural"),
}

PUNCTUATION = re.compile(r"\.{3}|[!?;。！？；、…()（）]|(?<!\d)[,.:，．：]|[,.:，．：](?!\d)")
PUNCTUATION_NAMES = {
    mark: names
    for marks, names in (
        ((",", "，"), ("comma", "逗號")),
        ((".", "。", "．"), ("full stop", "句號")),
        (("?", "？"), ("question mark", "問號")),
        (("!", "！"), ("exclamation mark", "感嘆號")),
        ((":", "："), ("colon", "冒號")),
        ((";", "；"), ("semicolon", "分號")),
        (("、",), ("enumeration comma", "頓號")),
        (("...", "…"), ("ellipsis", "省略號")),
        (("(", "（"), ("open parenthesis", "左括號")),
        ((")", "）"), ("close parenthesis", "右括號")),
    )
    for mark in marks
}


def speak_punctuation(voice: AudioVoice, word: str) -> str:
    language = 0 if voice in ("en", "uk") else 1
    return " ".join(
        PUNCTUATION.sub(
            lambda mark: f"{mark[0]} {PUNCTUATION_NAMES[mark[0]][language]} ", word
        ).split()
    )


@dataclass(frozen=True)
class AzureSpeech:
    region: str
    key: str = field(repr=False)

    @classmethod
    def configured(cls):
        region, key = os.getenv("AZURE_TTS_REGION", ""), os.getenv("AZURE_TTS_KEY", "")
        return cls(region, key) if re.fullmatch(r"[a-z0-9]{2,35}", region) and key else None

    async def synthesize(self, voice: AudioVoice, word: str, *, transport=None) -> bytes:
        locale, name = VOICES[voice]
        ssml = Element(
            "speak",
            {"version": "1.0", "xml:lang": locale, "xmlns": "http://www.w3.org/2001/10/synthesis"},
        )
        SubElement(ssml, "voice", {"name": name}).text = word
        headers = {
            "Ocp-Apim-Subscription-Key": self.key,
            "Content-Type": "application/ssml+xml",
            "X-Microsoft-OutputFormat": "riff-16khz-16bit-mono-pcm",
            "User-Agent": "AI Tutor",
        }
        try:
            async with (
                asyncio.timeout(10),
                httpx.AsyncClient(
                    transport=transport, trust_env=False, follow_redirects=False, timeout=8
                ) as client,
                client.stream(
                    "POST",
                    f"https://{self.region}.tts.speech.microsoft.com/cognitiveservices/v1",
                    content=tostring(ssml, encoding="utf-8"),
                    headers=headers,
                ) as reply,
            ):
                reply.raise_for_status()
                audio = bytearray()
                async for chunk in reply.aiter_bytes():
                    if len(audio) + len(chunk) > MAX_SPEECH_BYTES:
                        raise ValueError("Speech audio exceeded its size budget.")
                    audio.extend(chunk)
                if audio[:4] != b"RIFF" or audio[8:12] != b"WAVE":
                    raise ValueError("Speech audio was not wave audio.")
                return bytes(audio)
        except (ValueError, TimeoutError, httpx.HTTPError):
            raise Failure.SPEECH_UNAVAILABLE.error() from None
