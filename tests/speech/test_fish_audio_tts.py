"""Tests for the Fish Audio TTS backend."""

from __future__ import annotations

import httpx
import pytest

from openjarvis.speech import fish_audio_tts
from openjarvis.speech.fish_audio_tts import FishAudioTTSBackend, extract_voice_id

VOICE = "4c3eaacc1a0545cdb0295bfddf3e3785"


def test_extract_voice_id_from_url():
    assert extract_voice_id(f"https://fish.audio/ru/m/{VOICE}/") == VOICE
    assert extract_voice_id(VOICE) == VOICE


def test_health_requires_key(monkeypatch):
    monkeypatch.delenv("FISH_AUDIO_API_KEY", raising=False)
    assert FishAudioTTSBackend().health() is False
    assert FishAudioTTSBackend(api_key="k").health() is True


def test_synthesize_request(monkeypatch):
    seen = {}

    def fake_post(url, headers, json, timeout):
        seen.update(url=url, headers=headers, json=json)
        return httpx.Response(
            200, content=b"ID3audio", request=httpx.Request("POST", url)
        )

    monkeypatch.setattr(fish_audio_tts.httpx, "post", fake_post)
    backend = FishAudioTTSBackend(api_key="secret", voice_id=VOICE)
    result = backend.synthesize("Привет", voice_id="bm_george", speed=1.2)

    assert result.audio == b"ID3audio"
    assert result.voice_id == VOICE
    assert seen["url"] == "https://api.fish.audio/v1/tts"
    assert seen["headers"]["Authorization"] == "Bearer secret"
    assert seen["headers"]["model"] == "s3-pro"
    assert seen["json"]["reference_id"] == VOICE
    assert seen["json"]["prosody"] == {"speed": 1.2}


def test_error_hides_key(monkeypatch):
    def fake_post(url, headers, json, timeout):
        return httpx.Response(401, request=httpx.Request("POST", url, headers=headers))

    monkeypatch.setattr(fish_audio_tts.httpx, "post", fake_post)
    with pytest.raises(RuntimeError) as exc:
        FishAudioTTSBackend(api_key="secret").synthesize("hi")
    assert "401" in str(exc.value)
    assert "secret" not in str(exc.value)


def test_registered():
    from openjarvis.core.registry import TTSRegistry

    TTSRegistry.register_value("fish_audio", FishAudioTTSBackend)
    assert TTSRegistry.contains("fish_audio")
