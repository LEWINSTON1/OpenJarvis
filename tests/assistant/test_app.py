"""The J.A.R.V.I.S. app: core turns, wake word, activity, web API."""

from __future__ import annotations

import threading
from pathlib import Path
from typing import List

import pytest

from openjarvis.assistant.app.activity import (
    ActivityMonitor,
    ActivitySettings,
    Sample,
    say_minutes,
)
from openjarvis.assistant.app.core import JarvisCore, clean_for_speech, split_wake
from openjarvis.assistant.app.wake import PhraseDetector
from openjarvis.speech.interrupt import SPEECH_STOP
from tests.assistant.test_router import make_router


class Clock:
    def __init__(self, start: float = 1_797_494_400.0) -> None:  # 12:00 in Yerevan
        self.t = start

    def __call__(self) -> float:
        return self.t


def make_core(tmp_path: Path, *, generate=None, answers=None, clock=None):
    env = make_router(tmp_path, answers)
    spoken: List[str] = []
    core = JarvisCore(
        env.router,
        generate=generate,
        speaker=spoken.append,
        clock=clock or Clock(),
    )
    return core, env, spoken


def drain(core: JarvisCore) -> None:
    while core.run_once():
        pass


# -- wake word --------------------


@pytest.mark.parametrize(
    "text, expected",
    [
        ("Джарвис, открой стим", (True, "открой стим")),
        ("джарвис", (True, "")),
        ("Эй, Джарвис, громкость 30", (True, "громкость 30")),
        ("Jarvis pause", (True, "pause")),
        ("Жарвис включи музыку", (True, "включи музыку")),
        ("Джервис, пауза", (True, "пауза")),
        ("открой стим", (False, "открой стим")),
        ("я сказал другу привет", (False, "я сказал другу привет")),
    ],
)
def test_split_wake(text, expected) -> None:
    assert split_wake(text) == expected


def test_clean_for_speech_drops_markdown_and_thinking() -> None:
    assert clean_for_speech("<think>hm</think>**Готово**, сэр.") == "Готово , сэр."


# -- core turns --------------------


def test_commands_run_before_the_model(tmp_path: Path) -> None:
    calls = []
    core, env, spoken = make_core(tmp_path, generate=lambda m: calls.append(m) or "?")
    core.submit("громкость 30")
    drain(core)
    assert env.system.volume.level == 30
    assert calls == []
    assert spoken and "30" in spoken[-1]
    assert [e["who"] for e in core.entries()] == ["user", "jarvis"]


def test_questions_go_to_the_model_with_history(tmp_path: Path) -> None:
    seen = []

    def generate(messages):
        seen.append([m.content for m in messages])
        return "<think>…</think>Всё отлично, сэр."

    core, _, spoken = make_core(tmp_path, generate=generate)
    core.system_prompt = "Ты Джарвис."
    core.submit("как дела")
    drain(core)
    core.submit("а у тебя")
    drain(core)
    assert spoken == ["Всё отлично, сэр.", "Всё отлично, сэр."]
    assert seen[1][0] == "Ты Джарвис."
    assert seen[1][1:] == ["как дела", "Всё отлично, сэр.", "а у тебя"]


def test_model_down_is_reported_not_raised(tmp_path: Path) -> None:
    def broken(messages):
        raise ConnectionError("refused")

    core, _, spoken = make_core(tmp_path, generate=broken)
    core.submit("расскажи анекдот")
    drain(core)
    assert "Ollama" in spoken[-1]


def test_wake_word_alone_then_command_without_name(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock=clock)
    core.heard("Джарвис")
    drain(core)
    assert spoken == ["Слушаю, сэр."]
    clock.t += 3
    core.heard("громкость 55", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 55


def test_unaddressed_speech_is_ignored(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock=clock)
    core.heard("громкость 10")
    drain(core)
    assert env.system.volume.level == 40 and spoken == []
    core.heard("Джарвис, громкость 10")
    drain(core)
    assert env.system.volume.level == 10


def test_follow_up_window_expires(tmp_path: Path) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock=clock)
    core.heard("джарвис")
    drain(core)
    clock.t += 30
    core.heard("громкость 70")
    drain(core)
    assert env.system.volume.level == 40


def test_echo_of_own_voice_is_ignored(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock=clock)
    core.greet("План на сегодня пуст.")
    drain(core)
    assert spoken[-1].endswith("Чем займёмся?")
    # The tail of his own greeting, picked up by the microphone:
    core.heard("чем займемся", started_at=clock.t - 0.5)
    drain(core)
    assert [e["who"] for e in core.entries()] == ["jarvis"]
    # A real answer just after:
    core.heard("громкость 20", started_at=clock.t + 1)
    drain(core)
    assert env.system.volume.level == 20


def test_whisper_hallucinations_are_dropped(tmp_path: Path) -> None:
    core, _, _ = make_core(tmp_path)
    core._follow_up_until = core._clock() + 10
    core.heard("Субтитры сделал DimaTorzok")
    core.heard("Продолжение следует...")
    assert not core.run_once()


def test_stop_while_speaking(tmp_path: Path) -> None:
    core, _, _ = make_core(tmp_path)
    SPEECH_STOP.clear()
    SPEECH_STOP.speaking.set()
    try:
        core.heard("какой-то разговор")
        assert not SPEECH_STOP.is_set()
        core.heard("Стоп")
        assert SPEECH_STOP.is_set()
        SPEECH_STOP.clear()
        core.heard("Джарвис, открой стим")
        assert SPEECH_STOP.is_set()
        assert SPEECH_STOP.take_command() == "открой стим"
    finally:
        SPEECH_STOP.speaking.clear()
        SPEECH_STOP.clear()


def test_confirmation_answered_by_voice(tmp_path: Path) -> None:
    core, env, spoken = make_core(tmp_path)
    core.start()
    try:
        core.submit("выключи компьютер")
        for _ in range(200):
            if core.state()["question"]:
                break
            threading.Event().wait(0.01)
        assert core.state()["question"] is not None
        core.heard("нет")
        for _ in range(200):
            if not core.busy and not core.state()["question"]:
                break
            threading.Event().wait(0.01)
    finally:
        core.shutdown()
    assert env.commands == []  # nothing was shut down
    assert any("не буду" in s.lower() for s in spoken)


def test_confirmation_answered_in_window(tmp_path: Path) -> None:
    core, env, _ = make_core(tmp_path)
    core.start()
    try:
        core.submit("выключи компьютер")
        for _ in range(200):
            if core.state()["question"]:
                break
            threading.Event().wait(0.01)
        assert core.answer("да")
        for _ in range(300):
            if env.commands:
                break
            threading.Event().wait(0.01)
    finally:
        core.shutdown()
    assert env.commands and "shutdown" in env.commands[0][0]


def test_voice_off_still_logs(tmp_path: Path) -> None:
    core, _, spoken = make_core(tmp_path)
    core.voice_enabled = False
    core.announce("Напоминаю: позвонить маме", toast=False)
    drain(core)
    assert spoken == []
    assert core.entries()[-1]["text"] == "Напоминаю: позвонить маме"


# -- phrase detection --------------------


def test_phrase_detector_cuts_phrases() -> None:
    det = PhraseDetector(block_seconds=0.032)
    quiet, loud = b"\x00" * 1024, b"\x01" * 1024
    out = []
    for _ in range(30):
        assert det.feed(quiet, 50.0) is None
    for _ in range(25):  # 0.8 s of speech
        assert det.feed(loud, 3000.0) is None
    for _ in range(25):
        phrase = det.feed(quiet, 50.0)
        if phrase:
            out.append(phrase)
    assert len(out) == 1
    assert len(out[0]) >= 25


def test_phrase_detector_ignores_clicks_and_follows_noise() -> None:
    det = PhraseDetector(block_seconds=0.032)
    block = b"\x00" * 1024
    for _ in range(3):  # a 0.1 s click
        det.feed(block, 5000.0)
    for _ in range(30):
        assert det.feed(block, 50.0) is None
    for _ in range(500):  # a loud fan
        det.feed(block, 400.0)
    assert det.threshold > 1000


# -- activity --------------------


class Machine:
    def __init__(self) -> None:
        self.sample = Sample(process="chrome.exe", idle=1.0)

    def __call__(self) -> Sample:
        return self.sample


def make_monitor(tmp_path: Path, **settings):
    from openjarvis.assistant.db import AssistantDB

    clock = Clock()
    machine = Machine()
    monitor = ActivityMonitor(
        AssistantDB(tmp_path / "act.db"),
        sample=machine,
        settings=ActivitySettings(**settings),
        clock=clock,
    )
    return monitor, machine, clock


def run_for(monitor, clock, seconds: int, step: int = 5):
    events = []
    for _ in range(seconds // step):
        clock.t += step
        events += monitor.tick()
    return events


def test_time_per_program(tmp_path: Path) -> None:
    monitor, machine, clock = make_monitor(tmp_path)
    run_for(monitor, clock, 600)
    machine.sample = Sample(process="discord.exe", idle=2)
    run_for(monitor, clock, 300)
    today = monitor.today()
    apps = {a["app"]: a["minutes"] for a in today["apps"]}
    assert apps["Google Chrome"] in (9, 10)  # the first sample has no length
    assert apps["Discord"] == 5
    assert today["total_minutes"] in (14, 15)


def test_idle_time_is_not_counted_and_return_is_noticed(tmp_path: Path) -> None:
    monitor, machine, clock = make_monitor(tmp_path, away_minutes=10)
    run_for(monitor, clock, 60)
    machine.sample = Sample(process="chrome.exe", idle=0)
    events = []
    for _ in range(150):  # 12.5 minutes without input
        clock.t += 5
        machine.sample = Sample(process="chrome.exe", idle=machine.sample.idle + 5)
        events += monitor.tick()
    assert [e.kind for e in events] == ["away"]
    machine.sample = Sample(process="chrome.exe", idle=1)
    clock.t += 5
    back = monitor.tick()
    assert [e.kind for e in back] == ["returned"]
    assert back[0].minutes >= 12
    assert monitor.today()["total_minutes"] <= 4


def test_break_waits_for_a_pause_in_the_game(tmp_path: Path) -> None:
    monitor, machine, clock = make_monitor(
        tmp_path, game_minutes=60, pause_seconds=20, hard_minutes=45
    )
    machine.sample = Sample(
        process="cs2.exe", idle=0.5, game="Counter-Strike 2", game_foreground=True
    )
    events = run_for(monitor, clock, 61 * 60)
    assert not [e for e in events if e.kind.startswith("break")]  # mid-match
    machine.sample = Sample(
        process="cs2.exe", idle=25, game="Counter-Strike 2", game_foreground=True
    )
    clock.t += 5
    events = monitor.tick()
    assert [e.kind for e in events] == ["break"]
    assert "Counter-Strike 2" in events[0].text and "1 час" in events[0].text
    # no repeat right away
    assert not [e for e in run_for(monitor, clock, 600) if e.kind.startswith("break")]


def test_break_on_alt_tab_and_silent_fallback(tmp_path: Path) -> None:
    monitor, machine, clock = make_monitor(
        tmp_path, game_minutes=30, repeat_minutes=30, hard_minutes=10
    )
    playing = Sample(process="gta5.exe", idle=0.3, game="GTA V", game_foreground=True)
    machine.sample = playing
    run_for(monitor, clock, 31 * 60)
    machine.sample = Sample(process="discord.exe", idle=1, game="GTA V")
    clock.t += 5
    assert [e.kind for e in monitor.tick()] == ["break"]
    machine.sample = playing
    events = run_for(monitor, clock, 31 * 60 + 11 * 60)
    assert [e.kind for e in events if e.kind.startswith("break")] == ["break_silent"]


def test_game_sessions_are_stored(tmp_path: Path) -> None:
    monitor, machine, clock = make_monitor(tmp_path, break_minutes=10)
    machine.sample = Sample(process="cs2.exe", idle=1, game="CS2", game_foreground=True)
    run_for(monitor, clock, 1800)
    machine.sample = Sample(process="chrome.exe", idle=1)
    run_for(monitor, clock, 700)
    rows = monitor.db.query("SELECT app, seconds FROM activity_sessions")
    assert rows and rows[0]["app"] == "CS2" and rows[0]["seconds"] >= 1790
    assert monitor.today()["game_minutes"] in (29, 30)


def test_say_minutes() -> None:
    assert say_minutes(1) == "1 минуту"
    assert say_minutes(125) == "2 часа 5 минут"
    assert say_minutes(60) == "1 час"


# -- web API --------------------


@pytest.fixture()
def web(tmp_path: Path):
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.server import Services, create_app

    core, env, _ = make_core(tmp_path)
    config_path = tmp_path / "config.toml"
    services = Services(core=core, router=env.router, config_path=config_path)
    client = TestClient(
        create_app(services, "secret-token"), base_url="http://127.0.0.1"
    )
    client.headers["X-Jarvis-Token"] = "secret-token"
    return client, core, env, config_path


def test_api_needs_the_token(web) -> None:
    client, *_ = web
    assert (
        client.get("/api/state", headers={"X-Jarvis-Token": "wrong"}).status_code == 401
    )
    assert client.get("/api/state").status_code == 200
    assert client.get("/").status_code == 200  # the page itself is public


def test_api_rejects_foreign_hosts(web) -> None:
    client, *_ = web
    response = client.get("/api/state", headers={"Host": "evil.example"})
    assert response.status_code == 403


def test_api_say_and_stop(web) -> None:
    client, core, env, _ = web
    assert client.post("/api/say", json={"text": "громкость 35"}).json()["ok"]
    drain(core)
    assert env.system.volume.level == 35
    state = client.get("/api/state").json()
    assert [e["who"] for e in state["log"]] == ["user", "jarvis"]
    assert client.get(f"/api/state?after={state['log'][-1]['id']}").json()["log"] == []
    SPEECH_STOP.clear()
    client.post("/api/stop")
    assert SPEECH_STOP.is_set()
    SPEECH_STOP.clear()


def test_api_agenda_and_items(web) -> None:
    client, core, env, _ = web
    item = env.router.personal.add("task", "купить хлеб")
    data = client.get("/api/agenda").json()
    assert data["groups"]["task"][0]["title"] == "купить хлеб"
    assert client.post(f"/api/items/{item.id}/done").json()["ok"]
    assert "task" not in client.get("/api/agenda").json()["groups"]
    actions = client.get("/api/log").json()["actions"]
    assert actions[0]["action"] == "complete_item"


def test_api_settings_cannot_unlock_sending(web) -> None:
    client, _, _, config_path = web
    ok = client.post("/api/settings", json={"reminders.game_minutes": 90})
    assert ok.status_code == 200
    assert "game_minutes = 90" in config_path.read_text(encoding="utf-8")
    for key in ("assistant.mail_allow_send", "assistant.telegram_allow_send"):
        bad = client.post("/api/settings", json={key: True})
        assert bad.status_code == 400
    assert "allow_send" not in config_path.read_text(encoding="utf-8")
    assert (
        client.post("/api/settings", json={"reminders.game_minutes": 1}).status_code
        == 400
    )


def test_api_mail_when_not_connected(web) -> None:
    client, *_ = web
    assert client.get("/api/mail").json() == {"connected": False, "letters": []}
    assert client.get("/api/telegram").json() == {"connected": False, "chats": []}


def test_api_quit(web) -> None:
    client, core, env, _ = web
    from openjarvis.assistant.app.server import Services  # noqa: F401

    assert client.post("/api/quit").status_code == 400  # not wired in tests
