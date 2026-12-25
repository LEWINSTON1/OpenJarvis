"""English commands become the Russian ones they mean."""

from __future__ import annotations

import pytest

from openjarvis.assistant.intents import parse
from openjarvis.assistant.intents_en import is_english, number, to_russian


@pytest.mark.parametrize(
    "said, intent, args",
    [
        ("Jarvis, open Discord", "open", {"name": "discord"}),
        ("close it", "close_app", {"name": "его"}),
        ("switch to chrome", "switch_window", {"name": "chrome"}),
        ("set volume to thirty", "volume_set", {"percent": 30}),
        ("volume up by ten", "volume_change", {"delta": 10}),
        ("next track", "media", {"command": "next"}),
        ("play numb on youtube", "youtube_play", {"query": "numb"}),
        ("play numb", "yandex_play", {"query": "numb"}),
        ("check my computer", "system_status", {}),
        ("take a screenshot", "screenshot", {"window": False}),
        ("shut down the computer", "shutdown", {"restart": False}),
        ("restart the computer", "shutdown", {"restart": True}),
        ("restart discord", "restart_app", {"name": "discord"}),
        ("open task manager", "open_tool", {"tool": "task_manager"}),
        ("open my downloads", "open_folder", {"folder": "downloads"}),
        ("type hello into the search box", "ui_type", {"field": "поиск"}),
        ("click library in steam", "ui_click", {"name": "library", "app": "steam"}),
        ("select the second tab", "ui_click", {"index": 2}),
        ("what's on the screen", "screen_text", {}),
        ("latest news about nvidia", "web_news", {"query": "nvidia"}),
        ("check my email", "mail_check", {}),
        ("what do I have tomorrow", "agenda", {"span": "tomorrow"}),
    ],
)
def test_english_commands(said: str, intent: str, args: dict) -> None:
    got = parse(said)
    assert got is not None and got.name == intent, (said, got)
    for key, value in args.items():
        assert got.args.get(key) == value, (said, got)


def test_reminders_get_russian_grammar() -> None:
    assert to_russian("remind me in two hours to call mom") == (
        "напомни через 2 часа call mom"
    )
    assert (
        to_russian("remind me in a minute to check") == "напомни через 1 минуту check"
    )
    assert to_russian("remind me at 9 pm to sleep") == "напомни в 21:00 sleep"


def test_numbers_and_detection() -> None:
    assert number("twenty five") == 25 and number("30") == 30 and number("x") is None
    assert is_english("open discord") and not is_english("открой discord")
    assert to_russian("how are you") is None  # small talk goes to the model


def test_russian_still_wins() -> None:
    assert parse("открой дискорд").args["name"] == "дискорд"


def test_russian_wins_close_calls(monkeypatch) -> None:
    import sys
    import types

    from openjarvis.speech.faster_whisper import FasterWhisperBackend

    fake = types.ModuleType("faster_whisper")
    fake.decode_audio = lambda path: path
    monkeypatch.setitem(sys.modules, "faster_whisper", fake)

    class Model:
        def __init__(self, probs):
            self.probs = probs

        def detect_language(self, audio):
            return "x", 0.0, self.probs

    pick = FasterWhisperBackend._pick_language
    assert pick(Model([("en", 0.9), ("ru", 0.05)]), "a.wav", ["ru", "en"]) == "en"
    assert pick(Model([("en", 0.5), ("ru", 0.4)]), "a.wav", ["ru", "en"]) == "ru"
    assert pick(Model([("uk", 0.9), ("ru", 0.05)]), "a.wav", ["ru", "en"]) == "ru"
