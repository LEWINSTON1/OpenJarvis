"""Personal memory: storage, Russian dates, voice commands."""

from __future__ import annotations

from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import pytest

from openjarvis.assistant import intents
from openjarvis.assistant.db import AssistantDB
from openjarvis.assistant.personal import PersonalMemory
from openjarvis.assistant.when import next_occurrence, parse_when

from .test_router import make_router

TZ = ZoneInfo("Asia/Yerevan")
NOW = datetime(2026, 12, 20, 10, 15, tzinfo=TZ)  # Sunday


# -- dates -------------------------------------------------------------------


@pytest.mark.parametrize(
    "text,expected,recurrence,advance,rest",
    [
        ("завтра в 9 вечера позвонить маме", "21.12 21:00", "", 0, "позвонить маме"),
        ("через полчаса выключить духовку", "20.12 10:45", "", 0, "выключить духовку"),
        ("через 2 часа", "20.12 12:15", "", 0, ""),
        ("25 декабря в 18:30 ужин", "25.12 18:30", "", 0, "ужин"),
        ("в пятницу в 7 утра", "25.12 07:00", "", 0, ""),
        ("каждый понедельник в 10 планерка", "21.12 10:00", "weekly", 0, "планерка"),
        ("каждый день в 8 таблетки", "21.12 08:00", "daily", 0, "таблетки"),
        (
            "каждое 5 число оплатить интернет",
            "05.01 09:00",
            "monthly",
            0,
            "оплатить интернет",
        ),
        ("за час до этого завтра в 15 встреча", "21.12 15:00", "", 60, "встреча"),
        ("в девять вечера сериал", "20.12 21:00", "", 0, "сериал"),
        ("в 22:00 спать", "20.12 22:00", "", 0, "спать"),
        ("15.03 зубной", "15.03 09:00", "", 0, "зубной"),
    ],
)
def test_parse_when(text, expected, recurrence, advance, rest):
    when = parse_when(text, NOW)
    assert when.at.strftime("%d.%m %H:%M") == expected
    assert when.recurrence == recurrence
    assert when.advance_minutes == advance
    assert when.rest == rest


def test_parse_when_without_date():
    when = parse_when("купить хлеб", NOW)
    assert not when.found and when.rest == "купить хлеб"


def test_next_occurrence():
    start = datetime(2026, 1, 31, 9, 0, tzinfo=TZ)
    assert next_occurrence(start, "monthly", start) == datetime(
        2026, 2, 28, 9, tzinfo=TZ
    )
    born = datetime(1995, 3, 15, 9, tzinfo=TZ)
    assert next_occurrence(born, "yearly", NOW) == datetime(2027, 3, 15, 9, tzinfo=TZ)
    daily = datetime(2026, 12, 1, 8, tzinfo=TZ)
    assert next_occurrence(daily, "daily", NOW) == datetime(2026, 12, 21, 8, tzinfo=TZ)


# -- storage -----------------------------------------------------------------


def test_store_crud_search_and_persistence(tmp_path: Path):
    path = tmp_path / "a.db"
    db = AssistantDB(path)
    mem = PersonalMemory(db)
    item = mem.add("task", "Купить молоко")
    mem.add("note", "Любимая группа — Linkin Park")
    mem.set_pref("любимый жанр", "рок")
    assert mem.search("молока")[0].id == item.id
    mem.update(item.id, title="Купить молоко и хлеб")
    mem.complete(item.id)
    assert mem.list("task") == []
    db.close()

    # after a restart everything is still there
    mem2 = PersonalMemory(AssistantDB(path))
    assert mem2.get(item.id).status == "done"
    assert mem2.get_pref("Любимый жанр") == "рок"
    assert mem2.search("linkin")[0].kind == "note"
    assert mem2.delete(item.id) and mem2.get(item.id) is None


def test_store_rejects_naive_dates(tmp_path: Path):
    mem = PersonalMemory(AssistantDB(tmp_path / "a.db"))
    with pytest.raises(ValueError):
        mem.add("event", "x", due_at=datetime(2026, 1, 1))


# -- voice -------------------------------------------------------------------


@pytest.mark.parametrize(
    "text,name",
    [
        ("напомни завтра в 9 позвонить маме", "add_reminder"),
        ("у Ани день рождения 1 января", "add_birthday"),
        ("запомни что 5 мая день рождения у мамы", "add_birthday"),
        ("добавь задачу купить хлеб", "add_task"),
        ("добавь событие стоматолог в пятницу в 15", "add_event"),
        ("какие у меня задачи", "list_items"),
        ("мои напоминания", "list_items"),
        ("что у меня завтра", "agenda"),
        ("мое расписание", "agenda"),
        ("я сделал купить хлеб", "complete_item"),
        ("удали задачу купить хлеб", "delete_item"),
        ("забудь про маму", "delete_item"),
        ("перенеси стоматолог на понедельник в 10", "reschedule"),
        ("запомни что я люблю рок", "add_note"),
        ("что ты знаешь обо мне", "recall"),
        ("когда день рождения у Ани", "find_birthday"),
        ("ближайшие дни рождения", "list_items"),
    ],
)
def test_personal_intents(text, name):
    assert intents.parse(text).name == name


def _env(tmp_path: Path, answers=None):
    env = make_router(tmp_path, answers=answers)
    env.router._now = lambda: datetime(2026, 12, 20, 10, 15)
    return env


def test_reminder_flow(tmp_path: Path):
    env = _env(tmp_path)
    reply = env.router.handle("Джарвис, напомни завтра в 9 вечера позвонить маме")
    assert reply == "Напомню: позвонить маме — завтра в 21:00."
    item = env.router.personal.list("reminder")[0]
    assert item.due_at.astimezone(TZ).hour == 21
    assert "позвонить маме" in env.router.handle("что у меня завтра")
    assert env.router.handle("напомни позвонить").startswith("Когда напомнить")


def test_birthday_flow(tmp_path: Path):
    env = _env(tmp_path)
    reply = env.router.handle("у Ани день рождения 1 января")
    assert reply.startswith("Запомнил день рождения: Ани — 1 января 2027 года")
    item = env.router.personal.list("birthday")[0]
    assert item.recurrence == "yearly" and item.advance_minutes == 1440
    assert "Ани" in env.router.handle("когда день рождения у Ани")
    # with birth year: age is announced
    env.router.handle("день рождения у Саши 15 марта 1995")
    assert "исполнится 32 года" in env.router.handle("ближайшие дни рождения")


def test_task_complete_and_delete_with_confirmation(tmp_path: Path):
    env = _env(tmp_path, answers=["нет", "да"])
    assert env.router.handle("добавь задачу купить хлеб") == (
        "Добавил задачу: купить хлеб."
    )
    assert "купить хлеб" in env.router.handle("какие у меня задачи")
    env.router.handle("добавь задачу позвонить в банк")
    assert env.router.handle("я сделал позвонить в банк") == (
        "Отметил выполненным: позвонить в банк."
    )
    env.router.handle("удали задачу купить хлеб")  # "нет"
    assert len(env.router.personal.list("task")) == 1
    assert env.router.handle("удали задачу купить хлеб") == (
        "Удалил задачу: купить хлеб."
    )
    assert env.asked[0] == "Удалить задачу «купить хлеб»?"
    assert env.router.personal.list("task") == []
    assert len(env.asked) == 2


def test_reschedule_and_recurring(tmp_path: Path):
    env = _env(tmp_path)
    env.router.handle("добавь событие стоматолог в пятницу в 15")
    reply = env.router.handle("перенеси стоматолог на понедельник в 10")
    assert reply == "Перенёс: стоматолог — завтра в 10:00."
    reply = env.router.handle("напомни каждый день в 8 выпить таблетки")
    assert reply == "Напомню: выпить таблетки — завтра в 08:00, каждый день."


def test_notes_and_preferences(tmp_path: Path):
    env = _env(tmp_path, answers=["да"])
    assert env.router.handle("запомни что я люблю рок") == "Запомнил: я люблю рок."
    assert env.router.handle("запомни что мой любимый напиток это чай") == (
        "Запомнил: мой любимый напиток — чай."
    )
    recall = env.router.handle("что ты знаешь обо мне")
    assert "я люблю рок" in recall and "чай" in recall
    assert "чай" in env.router.handle("что ты знаешь про напиток")
    assert env.router.handle("забудь мой любимый напиток") == (
        "Забыл: мой любимый напиток."
    )


def test_existing_v1_database_is_upgraded(tmp_path: Path):
    import sqlite3

    from openjarvis.assistant.db import MIGRATIONS

    path = tmp_path / "old.db"
    conn = sqlite3.connect(path)
    conn.executescript(MIGRATIONS[0])
    conn.execute("PRAGMA user_version = 1")
    conn.execute(
        "INSERT INTO app_aliases (alias, app_key, created_at) VALUES ('кска', 'k', 'x')"
    )
    conn.commit()
    conn.close()

    db = AssistantDB(path)
    assert db.schema_version == len(MIGRATIONS)
    assert db.query("SELECT alias FROM app_aliases")[0]["alias"] == "кска"
    PersonalMemory(db).add("note", "работает")
