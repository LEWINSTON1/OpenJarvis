"""Stage 3: reminders on time, no repeats, startup summary, Google Calendar."""

from __future__ import annotations

from datetime import datetime, timedelta
from pathlib import Path
from typing import Any, Dict, List
from zoneinfo import ZoneInfo

import pytest

from openjarvis.assistant.db import AssistantDB
from openjarvis.assistant.google_calendar import (
    SCOPES,
    CalendarEvent,
    GoogleCalendar,
)
from openjarvis.assistant.personal import PersonalMemory
from openjarvis.assistant.scheduler import ReminderScheduler
from openjarvis.assistant.secrets import SecretStore

TZ = ZoneInfo("Asia/Yerevan")


class Clock:
    def __init__(self, at: datetime) -> None:
        self.at = at

    def __call__(self) -> datetime:
        return self.at

    def advance(self, **kw) -> None:
        self.at += timedelta(**kw)


def _setup(tmp_path: Path, start=datetime(2026, 12, 20, 10, 0, tzinfo=TZ)):
    db = AssistantDB(tmp_path / "a.db")
    mem = PersonalMemory(db)
    clock = Clock(start)
    return mem, clock, ReminderScheduler(mem, now=clock)


def texts(notices) -> List[str]:
    return [n.text for n in notices]


def test_one_shot_reminder_fires_once_and_completes(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add("reminder", "позвонить маме", due_at=clock.at + timedelta(minutes=5))
    assert sched.check() == []
    clock.advance(minutes=5)
    assert texts(sched.check()) == ["Напоминаю: позвонить маме."]
    assert sched.check() == []
    assert mem.list("reminder") == []  # done


def test_advance_notice_then_main(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add(
        "event", "встреча", due_at=clock.at + timedelta(hours=2), advance_minutes=60
    )
    clock.advance(minutes=60)
    assert texts(sched.check()) == ["Через час: встреча."]
    assert sched.check() == []
    clock.advance(minutes=60)
    assert texts(sched.check()) == ["Сейчас: встреча."]


def test_no_repeat_after_restart(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add("event", "встреча", due_at=clock.at)
    assert len(sched.check()) == 1
    mem.db.close()
    mem2 = PersonalMemory(AssistantDB(tmp_path / "a.db"))
    assert ReminderScheduler(mem2, now=clock).check() == []


def test_daily_reminder_every_day(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add(
        "reminder",
        "таблетки",
        due_at=clock.at.replace(hour=8) + timedelta(days=1),
        recurrence="daily",
    )
    seen = []
    for _ in range(3 * 24 * 4):  # three days, every 15 minutes
        clock.advance(minutes=15)
        seen += texts(sched.check())
    assert seen == ["Напоминаю: таблетки."] * 3
    assert len(mem.list("reminder")) == 1  # repeating: stays active


def test_birthday_day_before_and_on_the_day(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path, datetime(2026, 12, 30, 8, 0, tzinfo=TZ))
    mem.add(
        "birthday",
        "Ани",
        due_at=datetime(1995, 12, 31, 9, 0, tzinfo=TZ),
        all_day=True,
        recurrence="yearly",
        advance_minutes=1440,
    )
    assert sched.check() == []
    clock.advance(hours=1)  # 30.12 09:00
    assert texts(sched.check()) == ["Завтра день рождения у Ани."]
    clock.advance(days=1)  # 31.12 09:00
    assert texts(sched.check()) == [
        "Сегодня день рождения у Ани, исполняется 31 год. Не забудьте поздравить!"
    ]
    assert sched.check() == []


def test_missed_reminder_announced_once(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add("reminder", "вынести мусор", due_at=clock.at - timedelta(hours=3))
    assert texts(sched.check()) == [
        "Пропущенное напоминание (сегодня в 07:00): вынести мусор."
    ]
    assert sched.check() == []


def test_very_old_missed_reminder_is_dropped_silently(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add("reminder", "старое", due_at=clock.at - timedelta(days=10))
    assert sched.check() == []


def test_startup_summary_once_a_day(tmp_path: Path):
    mem, clock, sched = _setup(tmp_path)
    mem.add(
        "birthday",
        "Саши",
        due_at=datetime(2000, 12, 22, 9, tzinfo=TZ),
        recurrence="yearly",
        advance_minutes=1440,
    )
    summary = sched.startup_summary(lambda span: "Сегодня ничего не запланировано.")
    assert summary.startswith("Доброе утро! Сегодня ничего не запланировано.")
    assert "Скоро: в вторник" in summary or "послезавтра" in summary
    assert sched.startup_summary(lambda span: "x") is None
    clock.advance(days=1)
    assert sched.startup_summary(lambda span: "x") is not None


class FakeCalendar:
    def __init__(self, events: List[CalendarEvent]) -> None:
        self._events = events

    def events(self, start, end):
        return [e for e in self._events if start <= e.start < end]


def test_calendar_event_announced_before_start(tmp_path: Path):
    mem, clock, _ = _setup(tmp_path)
    event = CalendarEvent(
        "e1", "Созвон", clock.at + timedelta(minutes=30), False, "Zoom"
    )
    sched = ReminderScheduler(mem, calendar=FakeCalendar([event]), now=clock)
    assert sched.check() == []
    clock.advance(minutes=16)
    notices = sched.check()
    assert texts(notices) == ["Через 14 минут: Созвон (Zoom)."]
    assert notices[0].title == "Календарь"
    clock.advance(minutes=5)
    assert sched.check() == []


# -- secrets -----------------------------------------------------------------


class MemoryKeyring:
    def __init__(self) -> None:
        self.data: Dict[tuple, str] = {}

    def set_password(self, service, name, value):
        assert len(value) <= 1000  # Windows credential limit
        self.data[(service, name)] = value

    def get_password(self, service, name):
        return self.data.get((service, name))

    def delete_password(self, service, name):
        self.data.pop((service, name), None)


def test_secret_store_splits_long_values():
    ring = MemoryKeyring()
    store = SecretStore(ring)
    long_value = "x" * 2500
    store.set("token", long_value)
    assert store.get("token") == long_value
    assert len(ring.data) == 4  # pointer + 3 parts
    store.set("token", "short")
    assert store.get("token") == "short" and len(ring.data) == 1
    store.delete("token")
    assert ring.data == {} and store.get("token") is None


# -- Google Calendar -----------------------------------------------------------


class Response:
    def __init__(self, status: int, data: Any) -> None:
        self.status_code = status
        self._data = data
        self.text = str(data)

    def json(self):
        return self._data


class FakeGoogle:
    def __init__(self) -> None:
        self.posts: List[Dict[str, Any]] = []
        self.gets: List[Dict[str, Any]] = []
        self.expired_once = False

    def post(self, url, data=None, timeout=None):
        self.posts.append({"url": url, **(data or {})})
        if "revoke" in url:
            return Response(200, {})
        if data.get("grant_type") == "authorization_code":
            assert data["code"] == "CODE" and data["code_verifier"]
            return Response(
                200, {"access_token": "A1", "refresh_token": "R1", "expires_in": 3600}
            )
        return Response(200, {"access_token": "A2", "expires_in": 3600})

    def get(self, url, headers=None, params=None, timeout=None):
        self.gets.append({"auth": headers["Authorization"], **params})
        if self.expired_once is False:
            self.expired_once = True
            return Response(401, {})
        return Response(
            200,
            {
                "items": [
                    {
                        "id": "1",
                        "summary": "Стоматолог",
                        "start": {"dateTime": "2026-12-21T11:00:00Z"},
                    },
                    {"id": "2", "summary": "Отпуск", "start": {"date": "2026-12-22"}},
                    {"id": "3", "status": "cancelled", "start": {"date": "2026-12-22"}},
                ]
            },
        )


def test_google_calendar_connect_read_refresh_disconnect():
    ring = MemoryKeyring()
    google = FakeGoogle()
    cal = GoogleCalendar(SecretStore(ring), http=google, clock=lambda: 1000.0)
    opened: List[str] = []

    def wait_for_code(state):
        return {"redirect": "http://127.0.0.1:5555/", "result": {"code": "CODE"}}

    assert not cal.connected
    cal.connect(
        "cid", "secret", open_browser=opened.append, wait_for_code=wait_for_code
    )
    assert cal.connected
    url = opened[0]
    assert "code_challenge_method=S256" in url and "state=" in url
    assert "calendar.readonly" in url and SCOPES == [
        "https://www.googleapis.com/auth/calendar.readonly"
    ]
    # the token is in the credential store, not in a file
    assert any("R1" in v for v in ring.data.values())

    start = datetime(2026, 12, 21, tzinfo=TZ)
    events = cal.events(start, start + timedelta(days=2))
    assert [e.title for e in events] == ["Стоматолог", "Отпуск"]
    assert events[0].start.hour == 15  # 11:00 UTC -> 15:00 Yerevan
    assert events[1].all_day
    # first call got 401 -> refreshed -> retried with the new token
    assert [g["auth"] for g in google.gets] == ["Bearer A1", "Bearer A2"]

    cal.disconnect()
    assert not cal.connected and ring.data == {}
    assert google.posts[-1]["url"].endswith("/revoke")


def test_google_calendar_not_connected_is_quiet():
    cal = GoogleCalendar(SecretStore(MemoryKeyring()), http=FakeGoogle())
    assert cal.events(datetime.now(TZ), datetime.now(TZ) + timedelta(days=1)) == []


def test_agenda_includes_calendar(tmp_path: Path):
    from .test_router import make_router

    env = make_router(tmp_path)
    env.router._now = lambda: datetime(2026, 12, 20, 10, 15)
    env.router.calendar = FakeCalendar(
        [CalendarEvent("1", "Созвон", datetime(2026, 12, 20, 18, 0, tzinfo=TZ))]
    )
    env.router.handle("напомни сегодня в 12 обед")
    assert env.router.handle("что у меня сегодня") == (
        "Сегодня: в 12:00 — обед; в 18:00 — Созвон."
    )


@pytest.fixture(autouse=True)
def _no_network(monkeypatch):
    import httpx

    def blocked(*a, **k):
        raise AssertionError("network used in test")

    monkeypatch.setattr(httpx, "get", blocked)
    monkeypatch.setattr(httpx, "post", blocked)


def test_client_file_is_found_and_read(tmp_path: Path):
    import json
    import os

    from openjarvis.assistant.google_calendar import find_client_file, read_client_file

    downloads = tmp_path / "Downloads"
    downloads.mkdir()
    old = downloads / "client_secret_old.apps.googleusercontent.com.json"
    new = downloads / "client_secret_new.apps.googleusercontent.com.json"
    old.write_text(
        json.dumps({"installed": {"client_id": "OLD", "client_secret": "x"}})
    )
    new.write_text(
        json.dumps({"installed": {"client_id": "ID", "client_secret": "GOCSPX-1"}})
    )
    os.utime(old, (1, 1))
    assert find_client_file([downloads, tmp_path / "missing"]) == new
    assert read_client_file(new) == ("ID", "GOCSPX-1")
    assert find_client_file([tmp_path / "missing"]) is None


def test_calendar_connect_cli_uses_downloaded_file(tmp_path: Path, monkeypatch):
    import json

    from click.testing import CliRunner

    from openjarvis.cli import assistant_cmd

    downloads = tmp_path / "Downloads"
    downloads.mkdir()
    secret_file = downloads / "client_secret_1.json"
    secret_file.write_text(
        json.dumps({"installed": {"client_id": "ID", "client_secret": "S"}})
    )
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: tmp_path))
    calls = []

    class FakeCal:
        def connect(self, client_id, client_secret):
            calls.append((client_id, client_secret))

    monkeypatch.setattr(assistant_cmd, "_calendar", lambda: FakeCal())
    result = CliRunner().invoke(
        assistant_cmd.assistant, ["calendar", "connect"], input="y\n"
    )
    assert result.exit_code == 0, result.output
    assert calls == [("ID", "S")]
    assert "Google Календарь подключён" in result.output
    assert not secret_file.exists()  # removed after confirmation
