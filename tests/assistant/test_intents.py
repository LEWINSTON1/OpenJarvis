"""Russian/English command parsing."""

from __future__ import annotations

import pytest

from openjarvis.assistant.intents import (
    Intent,
    normalize_utterance,
    parse,
    parse_number,
)


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("Открой Стим", Intent("open", {"name": "стим", "strict": False})),
        (
            "Джарвис, запусти кс пожалуйста",
            Intent("open", {"name": "кс", "strict": False}),
        ),
        ("включи музыку", Intent("open", {"name": "музыку", "strict": False})),
        ("открой vk.com", Intent("open", {"name": "vk.com", "strict": False})),
        ("закрой дискорд", Intent("close_app", {"name": "дискорд", "force": False})),
        (
            "закрой принудительно гта 5",
            Intent("close_app", {"name": "гта 5", "force": True}),
        ),
        ("установи игру Rust", Intent("install_game", {"name": "rust"})),
        ("громкость 30", Intent("volume_set", {"percent": 30})),
        ("Лярвись громкость на максимум 100%", Intent("volume_set", {"percent": 100})),
        ("Джервис, громкость 20", Intent("volume_set", {"percent": 20})),
        ("громкость на 100%", Intent("volume_set", {"percent": 100})),
        ("громкость на пятьдесят процентов", Intent("volume_set", {"percent": 50})),
        ("сделай громче", Intent("volume_change", {"delta": 10})),
        ("сделай звук тише на 20", Intent("volume_change", {"delta": -20})),
        ("выключи звук", Intent("mute", {"mute": True})),
        ("включи звук", Intent("mute", {"mute": False})),
        ("пауза", Intent("media", {"command": "play_pause"})),
        ("следующий трек", Intent("media", {"command": "next"})),
        ("предыдущая песня", Intent("media", {"command": "previous"})),
        ("выключи компьютер", Intent("shutdown", {"restart": False})),
        ("перезагрузи пк", Intent("shutdown", {"restart": True})),
        ("отмени выключение", Intent("cancel_shutdown")),
        ("заблокируй компьютер", Intent("lock")),
        ("переведи компьютер в спящий режим", Intent("sleep")),
        ("который час", Intent("time")),
        ("открой загрузки", Intent("open_folder", {"folder": "downloads"})),
        ("открой папку музыка", Intent("open_folder", {"folder": "music"})),
        (
            "создай папку Проекты в документах",
            Intent("create_folder", {"name": "проекты", "folder": "documents"}),
        ),
        ("найди файл отчет", Intent("find_file", {"query": "отчет"})),
        ("открой второй", Intent("open_result", {"index": 2})),
        ("удали файл старый отчет", Intent("delete_file", {"query": "старый отчет"})),
        (
            "найди на ютубе lofi music",
            Intent("web_search", {"engine": "youtube", "query": "lofi music"}),
        ),
        (
            "загугли погода в ереване",
            Intent("web_search", {"engine": "google", "query": "погода в ереване"}),
        ),
        (
            "запомни что кска это Counter-Strike 2",
            Intent("add_alias", {"alias": "кска", "target": "counter-strike 2"}),
        ),
        ("какие у меня есть игры", Intent("list_games")),
        ("обнови список программ", Intent("refresh_apps")),
    ],
)
def test_commands(text: str, expected: Intent) -> None:
    assert parse(text) == expected


@pytest.mark.parametrize(
    "text",
    [
        "как открыть файл в питоне?",
        "У тебя арбуз?",
        "расскажи анекдот",
        "почему небо голубое",
        "что такое стим",
        "Лярвись, как дела?",
        "run tool",
        "start the server please",
        "",
    ],
)
def test_non_commands_go_to_the_model(text: str) -> None:
    assert parse(text) is None


def test_normalize_keeps_domains_and_drops_wake_word() -> None:
    assert normalize_utterance("Джарвис, открой ya.ru.") == "открой ya.ru"
    assert normalize_utterance("Эй Джарвис, пожалуйста, пауза!") == "пауза"


def test_parse_number() -> None:
    assert parse_number("двадцать пять") == 25
    assert parse_number("70 %") == 70
    assert parse_number("максимум") == 100
    assert parse_number("чуть-чуть") is None
    assert parse_number("максимум 100") == 100
    assert parse_number("тише на 20") is None
    assert parse_number("10 20") is None


@pytest.mark.parametrize(
    "text,query",
    [
        ("включи что-нибудь на ютубе про космос", "космос"),
        ("включи котиков на ютубе", "котиков"),
        ("поставь мне на ютубе лофи", "лофи"),
    ],
)
def test_youtube_free_phrasing(text, query):
    intent = parse(text)
    assert intent.name == "web_search"
    assert intent.args == {"engine": "youtube", "query": query}


def test_open_skips_filler_pronoun():
    assert parse("открой мне браузер").args["name"] == "браузер"
    assert parse("поставь музыку").args["name"] == "музыку"
