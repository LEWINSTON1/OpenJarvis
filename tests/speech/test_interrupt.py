"""Stopping Jarvis while he speaks: stop words, hotkeys, cut-off playback."""

from __future__ import annotations

from dataclasses import dataclass

import pytest

from openjarvis.cli._voice_chat import (
    VoiceSession,
    _limit_spoken,
    read_voice_input,
    speak,
)
from openjarvis.speech.interrupt import (
    SPEECH_STOP,
    classify,
    interruptible,
    parse_hotkey,
)
from openjarvis.speech.tts import TTSResult


@pytest.mark.parametrize(
    "heard,expected",
    [
        ("Стоп!", (True, None)),
        ("хватит", (True, None)),
        ("Джарвис, замолчи", (True, None)),
        ("Джарвис", (True, None)),
        ("Джарвис, открой стим", (True, "открой стим")),
        ("ну всё, достаточно", (True, None)),
        ("", (False, None)),
        # Jarvis hearing his own long sentence must not stop him
        ("на улице сегодня тихо и спокойно, сэр, погода хорошая", (False, None)),
        ("я думаю что это интересно", (False, None)),
    ],
)
def test_classify(heard, expected):
    assert classify(heard) == expected


def test_parse_hotkey():
    assert parse_hotkey("ctrl+alt+s") == (0x0002 | 0x0001, ord("S"))
    assert parse_hotkey("Ctrl+Shift+F9") == (0x0002 | 0x0004, 0x78)
    assert parse_hotkey("pause") == (0, 0x13)
    assert parse_hotkey("ctrl+alt") is None
    assert parse_hotkey("ctrl+что") is None


def test_long_replies_are_cut_for_speech():
    text = "Один. Два. Три. Четыре. Пять. Шесть."
    assert _limit_spoken(text, 4) == "Один. Два. Три. Четыре. Остальное — на экране."
    assert _limit_spoken(text, 0) == text
    assert _limit_spoken("Коротко.", 4) == "Коротко."


@dataclass
class _Speech:
    tts_backend: str = "fish_audio"
    voice_id: str = "v"
    voice_speed: float = 1.0
    max_spoken_sentences: int = 0
    barge_in: bool = False


@dataclass
class _Config:
    speech: _Speech


class _Console:
    def __init__(self) -> None:
        self.messages: list[str] = []

    def print(self, message, **kwargs) -> None:
        self.messages.append(str(message))


class _Backend:
    backend_id = "fish_audio"

    def synthesize(self, text, **kwargs):
        return TTSResult(audio=text.encode(), sample_rate=24000, format="wav")


def test_stop_request_cuts_the_reply(monkeypatch):
    session = VoiceSession(config=_Config(speech=_Speech()))
    monkeypatch.setattr(session, "get_tts_backend", lambda: _Backend())
    played: list[bytes] = []

    def play_wav(audio, sample_rate=24000, stop_event=None):
        played.append(audio)
        assert stop_event is SPEECH_STOP  # playback can be cut mid-sentence
        SPEECH_STOP.request("keyboard")  # the user presses a key

    monkeypatch.setattr("openjarvis.speech.voice_io.play_wav", play_wav)
    console = _Console()
    text = (
        "Первое длинное предложение для озвучки. Второе длинное предложение "
        "для озвучки. Третье длинное предложение для озвучки."
    )
    speak(text, console, session)
    assert played == [b"\xd0\x9f" + "ервое длинное предложение для озвучки.".encode()]
    assert any("Остановлено" in m for m in console.messages)


def test_interruptible_clears_previous_stop():
    SPEECH_STOP.request("old")
    with interruptible(SPEECH_STOP, keyboard=False) as stop:
        assert not stop.is_set()
        assert stop.speaking.is_set()
    assert not SPEECH_STOP.speaking.is_set()


def test_command_said_over_speech_runs_next(monkeypatch):
    SPEECH_STOP.request("voice", "открой стим")
    monkeypatch.setattr(
        "builtins.input", lambda prompt="": pytest.fail("should not prompt")
    )
    submitted = []
    result = read_voice_input(
        _Console(), VoiceSession(), on_submit=lambda: submitted.append(1)
    )
    assert result == "открой стим" and SPEECH_STOP.take_command() is None
