"""Fish Audio text-to-speech backend.

Uses the Fish Audio REST API (https://fish.audio) to speak with any voice from
the Fish Audio voice library. The voice is the model ID shown in the voice's
URL, e.g. ``https://fish.audio/m/<voice-id>/``.

Requires an API key: the ``fish-audio`` entry of the OS credential store
(``jarvis assistant secrets fish-import`` puts it there) or, for
compatibility, the FISH_AUDIO_API_KEY environment variable. Optional:
FISH_AUDIO_VOICE_ID (default voice), FISH_AUDIO_MODEL (default ``s3-pro``),
FISH_AUDIO_LANGUAGE (BCP-47 tag).
"""

from __future__ import annotations

import os
import re
from typing import List

import httpx

from openjarvis.core.registry import TTSRegistry
from openjarvis.speech.tts import TTSBackend, TTSResult

_FISH_API_BASE = "https://api.fish.audio"
_DEFAULT_MODEL = "s3-pro"

# Fish Audio voice IDs are 32 hex characters.
_FISH_VOICE_RE = re.compile(r"^[0-9a-f]{32}$")

_FORMATS = {"mp3": 44100, "wav": 44100, "pcm": 44100, "opus": 48000}


def _normalize_api_key(value: str) -> str:
    key = value.strip()
    if any(not 33 <= ord(char) <= 126 for char in key):
        raise ValueError("Fish Audio API key contains unsupported characters")
    return key


SECRET_NAME = "fish-audio"


def stored_api_key() -> str:
    """The key from the OS credential store, or "" (never raises)."""
    try:
        from openjarvis.assistant.secrets import SecretStore

        return SecretStore().get(SECRET_NAME) or ""
    except Exception:  # noqa: BLE001 - no keyring, locked store, ...
        return ""


def extract_voice_id(value: str) -> str:
    """Accept a bare voice ID or a fish.audio voice URL and return the ID."""
    value = value.strip()
    match = re.search(r"/m/([0-9a-fA-F]{32})", value)
    if match:
        return match.group(1).lower()
    return value


def _fish_synthesize(
    api_key: str,
    text: str,
    voice_id: str,
    model: str = _DEFAULT_MODEL,
    output_format: str = "mp3",
    speed: float = 1.0,
    language: str = "",
) -> bytes:
    """Call the Fish Audio TTS API and return raw audio bytes."""
    key = _normalize_api_key(api_key)
    if not key:
        raise RuntimeError("FISH_AUDIO_API_KEY not set")
    payload: dict = {
        "text": text,
        "format": output_format,
        "normalize": True,
        "latency": "balanced",
    }
    if voice_id:
        payload["reference_id"] = voice_id
    if output_format == "mp3":
        payload["mp3_bitrate"] = 128
    if speed != 1.0:
        payload["prosody"] = {"speed": max(0.5, min(2.0, speed))}
    if language:
        payload["language"] = language
    try:
        response = httpx.post(
            f"{_FISH_API_BASE}/v1/tts",
            headers={"Authorization": f"Bearer {key}", "model": model},
            json=payload,
            timeout=120.0,
        )
        response.raise_for_status()
        return response.content
    except httpx.HTTPStatusError as exc:
        raise RuntimeError(
            f"Fish Audio request failed (HTTP {exc.response.status_code})"
        ) from None
    except Exception as exc:
        # Never surface headers (they carry the API key).
        raise RuntimeError(
            f"Fish Audio request failed ({type(exc).__name__})"
        ) from None


@TTSRegistry.register("fish_audio")
class FishAudioTTSBackend(TTSBackend):
    """Fish Audio TTS backend — voice-library and cloned voices."""

    backend_id = "fish_audio"

    def __init__(
        self,
        *,
        api_key: str = "",
        model: str = "",
        voice_id: str = "",
        language: str = "",
    ) -> None:
        self._api_key = _normalize_api_key(
            api_key or os.environ.get("FISH_AUDIO_API_KEY", "") or stored_api_key()
        )
        self._model = model or os.environ.get("FISH_AUDIO_MODEL", "") or _DEFAULT_MODEL
        self._voice_id = extract_voice_id(
            voice_id or os.environ.get("FISH_AUDIO_VOICE_ID", "")
        )
        self._language = language or os.environ.get("FISH_AUDIO_LANGUAGE", "")

    def synthesize(
        self,
        text: str,
        *,
        voice_id: str = "",
        speed: float = 1.0,
        output_format: str = "mp3",
    ) -> TTSResult:
        if not self._api_key:
            raise RuntimeError("FISH_AUDIO_API_KEY not set")

        voice_id = extract_voice_id(voice_id)
        # Voice IDs from other backends (e.g. Kokoro "bm_george") are not
        # Fish Audio voices; fall back to the configured one.
        if voice_id and not _FISH_VOICE_RE.match(voice_id):
            voice_id = ""
        voice_id = voice_id or self._voice_id
        fmt = output_format if output_format in _FORMATS else "mp3"

        audio = _fish_synthesize(
            self._api_key,
            text,
            voice_id=voice_id,
            model=self._model,
            output_format=fmt,
            speed=speed,
            language=self._language,
        )
        return TTSResult(
            audio=audio,
            format=fmt,
            voice_id=voice_id,
            sample_rate=_FORMATS[fmt],
            metadata={"backend": "fish_audio", "model": self._model},
        )

    def available_voices(self) -> List[str]:
        return [self._voice_id] if self._voice_id else []

    def health(self) -> bool:
        return bool(self._api_key)
