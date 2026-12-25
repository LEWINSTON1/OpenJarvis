"""«Перекинь мне отчёт», «сверни все экраны на рабочий стол», quiet notices."""

from __future__ import annotations

import sys
import types
from datetime import date
from pathlib import Path

import pytest

from openjarvis.assistant.intents import parse


@pytest.mark.parametrize(
    "said",
    [
        "сверни все экраны на рабочий стол",
        "сверни все экраны, все приложения, которые у меня на экране, "
        "и поставь рабочий стол",
        "покажи рабочий стол",
        "открой рабочий стол",
        "сверни все окна",
    ],
)
def test_desktop(said: str) -> None:
    assert parse(said).name == "minimize_all"


def test_desktop_folder_still_opens() -> None:
    assert parse("открой папку рабочий стол").name == "open_folder"


def test_report_phrases() -> None:
    assert parse("перекинь мне отчет").args == {"when": "сегодня", "telegram": False}
    assert parse("отправь мне отчет в телеграм").args["telegram"] is True
    assert parse("скинь вчерашний отчет по инстаграму").args["when"] == "вчера"


def test_notices_are_off_by_default() -> None:
    from openjarvis.core.config import AssistantConfig

    cfg = AssistantConfig()
    assert cfg.mail_notify is False and cfg.telegram_notify is False


@pytest.fixture
def router(tmp_path: Path, monkeypatch):
    from openjarvis.assistant import share_commands
    from openjarvis.assistant import system as system_mod
    from openjarvis.assistant.db import AssistantDB
    from openjarvis.assistant.router import CommandRouter

    fake = types.ModuleType("openjarvis.assistant.reels")

    class ReelsUnavailable(Exception):
        pass

    class Client:
        def report(self, day, refresh=True):
            return types.SimpleNamespace(text=f"Reels {day}: 3 ролика", spoken="x")

    fake.ReelsClient, fake.ReelsUnavailable = Client, ReelsUnavailable
    monkeypatch.setitem(sys.modules, "openjarvis.assistant.reels", fake)
    monkeypatch.setattr(system_mod, "known_folder", lambda key: tmp_path)
    clips = []
    monkeypatch.setattr(
        share_commands, "set_clipboard", lambda t: clips.append(t) or True
    )
    monkeypatch.setattr(share_commands.os, "startfile", lambda p: None, raising=False)
    answers = []
    r = CommandRouter(AssistantDB(tmp_path / "t.db"), confirm=lambda q: answers.pop(0))
    r._now = lambda: __import__("datetime").datetime(2026, 12, 25, 21, 0)
    r.clips, r.answers = clips, answers
    return r


def test_report_is_saved_opened_and_copied(router, tmp_path: Path) -> None:
    reply = router.handle("перекинь мне отчет")
    saved = tmp_path / "Jarvis" / "Отчёты" / f"Reels {date(2026, 12, 25)}.txt"
    assert saved.read_text(encoding="utf-8").startswith("Reels 2026-12-25")
    assert router.clips == ["Reels 2026-12-25: 3 ролика"]
    assert "скопировал" in reply


def test_report_to_telegram_asks_and_goes_only_to_saved(router) -> None:
    sent = []
    router.telegram = types.SimpleNamespace(
        connected=True, send_saved=sent.append, send=lambda *a: sent.append(a)
    )
    router.answers.append("нет")
    router.handle("перекинь мне отчет в телеграм")
    assert sent == []
    router.answers.append("да")
    assert "Избранном" in router.handle("перекинь мне отчет в телеграм")
    assert sent == ["Reels 2026-12-25: 3 ролика"]


@pytest.mark.parametrize(
    "said", ["перейти меня на рабочий стол", "переведи меня на рабочий стол"]
)
def test_go_to_desktop(said: str) -> None:
    assert parse(said).name == "minimize_all"


def test_the_model_never_claims_it_did_something() -> None:
    from openjarvis.assistant.app.core import NOT_A_COMMAND, claims_an_action

    assert claims_an_action(
        "переведи программу на рабочий стол",
        "Я перевёл вашу рабочую программу на рабочий стол, сэр.",
    )
    assert claims_an_action("открой мне таблицу", "Готово, открыл таблицу.")
    assert not claims_an_action("как дела", "Отлично, сэр, я сделал зарядку.")
    assert not claims_an_action("открой стим", "Скажите проще, сэр.")
    assert "ничего не сделал" in NOT_A_COMMAND
