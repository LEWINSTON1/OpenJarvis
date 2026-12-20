"""Voice commands for personal memory, mixed into :class:`CommandRouter`.

"напомни завтра в 9 позвонить маме", "у Ани день рождения 1 января",
"добавь задачу купить хлеб", "что у меня завтра", "я сделал купить хлеб",
"удали напоминание про маму", "перенеси встречу на пятницу в 15",
"запомни что я люблю рок", "что ты знаешь обо мне".
"""

from __future__ import annotations

import re
from datetime import datetime, timedelta
from typing import List, Optional, Tuple

from openjarvis.assistant.actions import ActionResult, Level
from openjarvis.assistant.personal import KIND_NAMES, Item, PersonalMemory
from openjarvis.assistant.when import next_occurrence, parse_when

_WEEKDAY_NAMES = (
    "понедельник", "вторник", "среду", "четверг", "пятницу", "субботу",
    "воскресенье",
)  # fmt: skip
_MONTH_NAMES = (
    "января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа",
    "сентября", "октября", "ноября", "декабря",
)  # fmt: skip

_LEADING_FILLER = re.compile(
    r"^(?:мне|нам|пожалуйста|о\s+том\s+что|о\s+том\s+чтобы|о\s+том|что|чтобы|"
    r"про|о|об|насчет|на|в|и)\s+"
)
_BIRTHDAY_WORDS = re.compile(
    r"\b(?:запомни|запиши|добавь|что|у|день\s+рождения|др|будет|это|родил\w*|"
    r"мой|моей|моего|моя|мою)\b"
)
_ITEM_WORDS = re.compile(
    r"^(?:напоминание|задачу|задача|событие|встречу|встреча|заметку|дело)\s+"
    r"(?:про\s+|о\s+|об\s+)?"
)


_ACCUSATIVE = {
    "reminder": "напоминание",
    "birthday": "день рождения",
    "event": "событие",
    "task": "задачу",
    "note": "заметку",
}


def _clean_title(text: str) -> str:
    text = " ".join(text.split())
    for _ in range(4):
        before = text
        text = _LEADING_FILLER.sub("", text)
        if text == before:
            break
    return text.strip(" ,.-")


def _plural(n: int, one: str, few: str, many: str) -> str:
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


def say_when(at: datetime, now: datetime, *, with_time: bool = True) -> str:
    """ "сегодня в 21:00", "завтра в 9:00", "в пятницу, 25 декабря, в 18:30"."""
    days = (at.date() - now.date()).days
    if days == 0:
        day = "сегодня"
    elif days == 1:
        day = "завтра"
    elif days == 2:
        day = "послезавтра"
    elif 2 < days < 7:
        day = f"в {_WEEKDAY_NAMES[at.weekday()]}, {at.day} {_MONTH_NAMES[at.month - 1]}"
    else:
        day = f"{at.day} {_MONTH_NAMES[at.month - 1]}"
        if at.year != now.year:
            day += f" {at.year} года"
    if with_time:
        return f"{day} в {at:%H:%M}"
    return day


class PersonalCommands:
    """Handlers ``_do_<intent>`` for the personal-memory intents."""

    personal: PersonalMemory

    # helpers -------------------------------------------------------------

    def _local_now(self) -> datetime:
        now = self._now()  # type: ignore[attr-defined]
        if now.tzinfo is None:
            return now.replace(tzinfo=self.personal.tz)
        return now.astimezone(self.personal.tz)

    def _next_due(self, item: Item, now: datetime) -> Optional[datetime]:
        due = item.local_due(self.personal.tz)
        if due is None:
            return None
        if item.recurrence:
            start = now.replace(hour=0, minute=0, second=0, microsecond=0)
            return next_occurrence(due, item.recurrence, start - timedelta(seconds=1))
        return due

    def _describe(self, item: Item, now: datetime) -> str:
        due = self._next_due(item, now)
        if item.kind == "birthday":
            if due is None:
                return f"{item.title}"
            age = ""
            born = item.local_due(self.personal.tz)
            if born is not None and born.year < now.year - 1:
                years = due.year - born.year
                age = f", исполнится {years} {_plural(years, 'год', 'года', 'лет')}"
            return f"{item.title} — {say_when(due, now, with_time=False)}{age}"
        if due is None:
            return item.title
        when = say_when(due, now, with_time=not item.all_day)
        repeat = {
            "daily": ", каждый день",
            "weekly": ", каждую неделю",
            "monthly": ", каждый месяц",
            "yearly": ", каждый год",
        }.get(item.recurrence, "")
        return f"{item.title} — {when}{repeat}"

    def _find_item(self, query: str, kind: Optional[str]) -> Optional[Item]:
        query = _ITEM_WORDS.sub("", query.strip())
        return self.personal.find_one(query, kind)

    # add -----------------------------------------------------------------

    def _add_dated(self, text: str, body: str, kind: str) -> ActionResult:
        now = self._local_now()
        when = parse_when(body, now)
        title = _clean_title(when.rest)
        if kind == "reminder" and not when.found:
            return ActionResult(
                False,
                "Когда напомнить? Скажите, например: «напомни завтра в 9 позвонить "
                "маме» или «напомни через 20 минут проверить духовку».",
            )
        if not title:
            what = "О чём напомнить?" if kind == "reminder" else "Что записать?"
            return ActionResult(False, what)
        due = when.at
        if due is None and when.recurrence:
            due = (now + timedelta(days=1)).replace(
                hour=9, minute=0, second=0, microsecond=0
            )

        def go() -> ActionResult:
            item = self.personal.add(
                kind,
                title,
                due_at=due,
                all_day=bool(due is not None and not when.has_time and kind == "event"),
                recurrence=when.recurrence,
                advance_minutes=when.advance_minutes,
                source="voice",
            )
            described = self._describe(item, now)
            if kind == "reminder":
                reply = f"Напомню: {described}."
            elif kind == "task":
                reply = f"Добавил задачу: {described}."
            else:
                reply = f"Записал событие: {described}."
            if when.advance_minutes:
                reply += f" Предупрежу за {_say_minutes(when.advance_minutes)}."
            return ActionResult(True, reply)

        return self._run(  # type: ignore[attr-defined]
            text, f"add_{kind}", Level.SAFE, {"title": title}, go
        )

    def _do_add_reminder(self, text: str, body: str) -> ActionResult:
        return self._add_dated(text, body, "reminder")

    def _do_add_task(self, text: str, body: str) -> ActionResult:
        return self._add_dated(text, body, "task")

    def _do_add_event(self, text: str, body: str) -> ActionResult:
        return self._add_dated(text, body, "event")

    def _do_add_birthday(self, text: str, body: str) -> ActionResult:
        now = self._local_now()
        when = parse_when(body, now)
        if when.at is None:
            return ActionResult(
                False,
                "Не расслышал дату. Скажите, например: «у Ани день рождения 1 января».",
            )
        name = " ".join(_BIRTHDAY_WORDS.sub(" ", when.rest).split()).strip(" ,.-")
        if not name:
            return ActionResult(False, "Чей это день рождения?")
        name = " ".join(w[:1].upper() + w[1:] for w in name.split())
        at = when.at.replace(hour=9, minute=0)

        def go() -> ActionResult:
            existing = self.personal.find_one(name, "birthday")
            if existing is not None and existing.title.casefold() == name.casefold():
                item = self.personal.update(existing.id, due_at=at)
            else:
                item = self.personal.add(
                    "birthday",
                    name,
                    due_at=at,
                    all_day=True,
                    recurrence="yearly",
                    advance_minutes=when.advance_minutes or 1440,
                    source="voice",
                )
            assert item is not None
            return ActionResult(
                True,
                f"Запомнил день рождения: {self._describe(item, now)}. "
                "Напомню накануне и в сам день.",
            )

        return self._run(  # type: ignore[attr-defined]
            text, "add_birthday", Level.SAFE, {"name": name}, go
        )

    def _do_add_note(self, text: str, body: str) -> ActionResult:
        body = _clean_title(body)
        if not body:
            return ActionResult(False, "Что запомнить?")

        def go() -> ActionResult:
            self.personal.add("note", body, source="voice")
            return ActionResult(True, f"Запомнил: {body}.")

        return self._run(  # type: ignore[attr-defined]
            text, "add_note", Level.SAFE, {"title": body}, go
        )

    # read ----------------------------------------------------------------

    def _do_list_items(self, text: str, kind: Optional[str]) -> str:
        now = self._local_now()
        items = self.personal.list(kind)
        if kind == "birthday":
            items.sort(key=lambda i: self._next_due(i, now) or now)
        if not items:
            return {
                "task": "Задач нет.",
                "reminder": "Напоминаний нет.",
                "event": "Событий нет.",
                "note": "Заметок нет.",
                "birthday": "Дней рождения пока не знаю.",
            }.get(kind or "", "Ничего нет.")
        title = {
            "task": "Задачи",
            "reminder": "Напоминания",
            "event": "События",
            "note": "Заметки",
            "birthday": "Дни рождения",
        }.get(kind or "", "Записи")
        shown = items[:10]
        lines = [f"{n}) {self._describe(i, now)}" for n, i in enumerate(shown, 1)]
        more = f" И ещё {len(items) - 10}." if len(items) > 10 else ""
        return f"{title}: " + "; ".join(lines) + "." + more

    def _agenda_items(
        self, start: datetime, end: datetime
    ) -> List[Tuple[datetime, Item]]:
        found: List[Tuple[datetime, Item]] = []
        for item in self.personal.list(None):
            due = item.local_due(self.personal.tz)
            if due is None or item.kind == "note":
                continue
            if item.recurrence:
                due = next_occurrence(
                    due, item.recurrence, start - timedelta(seconds=1)
                )
            if start <= due < end:
                found.append((due, item))
        found.sort(key=lambda pair: pair[0])
        return found

    def _do_agenda(self, text: str, span: str = "today") -> str:
        now = self._local_now()
        midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
        start, label = {
            "today": (midnight, "Сегодня"),
            "tomorrow": (midnight + timedelta(days=1), "Завтра"),
            "after_tomorrow": (midnight + timedelta(days=2), "Послезавтра"),
            "week": (midnight, "На этой неделе"),
        }[span]
        end = start + timedelta(days=7 if span == "week" else 1)
        rows: List[Tuple[datetime, int, str]] = []
        for due, item in self._agenda_items(start, end):
            if item.kind == "birthday":
                rows.append((due, 0, f"день рождения у {item.title}"))
            else:
                rows.append((due, 1 if not item.all_day else 0, item.title))
        calendar = getattr(self, "calendar", None)
        if calendar is not None:
            for event in calendar.events(start, end):
                rows.append((event.start, 0 if event.all_day else 1, event.title))
        rows.sort(key=lambda row: (row[0], row[1]))
        parts = []
        for due, timed, title in rows:
            if not timed:
                parts.append(title)
            elif span == "week":
                parts.append(f"{say_when(due, now)} — {title}")
            else:
                parts.append(f"в {due:%H:%M} — {title}")
        tasks = [i for i in self.personal.list("task") if i.due_at is None]
        if not parts and not tasks:
            return f"{label} ничего не запланировано."
        reply = (
            f"{label}: " + "; ".join(parts) + "."
            if parts
            else (f"{label} ничего не запланировано.")
        )
        if tasks and span in ("today", "week"):
            n = len(tasks)
            reply += (
                f" И {n} {_plural(n, 'задача', 'задачи', 'задач')} без срока: "
                + ", ".join(t.title for t in tasks[:5])
                + "."
            )
        return reply

    def _do_find_birthday(self, text: str, name: str) -> str:
        item = self.personal.find_one(name, "birthday")
        if item is None:
            return (
                f"Не знаю, когда день рождения у {name}. Скажите: «у {name} день "
                "рождения …», и я запомню."
            )
        return f"День рождения: {self._describe(item, self._local_now())}."

    def _do_recall(self, text: str, query: str = "") -> str:
        prefs = self.personal.prefs()
        if query:
            items = self.personal.search(query)
            q = query.casefold()
            pref_hits = {k: v for k, v in prefs.items() if q in k or q in v.casefold()}
        else:
            items = self.personal.list("note")[-10:]
            pref_hits = prefs
        parts = [f"{k} — {v}" for k, v in list(pref_hits.items())[:10]]
        now = self._local_now()
        parts += [
            (
                i.title
                if i.kind == "note"
                else f"{KIND_NAMES[i.kind]}: {self._describe(i, now)}"
            )
            for i in items[:10]
        ]
        if not parts:
            return "Ничего такого не помню." if query else "Пока ничего не запомнил."
        return "Помню: " + "; ".join(parts) + "."

    # change --------------------------------------------------------------

    def _do_complete_item(self, text: str, query: str) -> ActionResult:
        item = self._find_item(query, "task") or self._find_item(query, None)
        if item is None:
            return ActionResult(False, f"Не нашёл задачу «{query}».")

        def go() -> ActionResult:
            self.personal.complete(item.id)
            return ActionResult(True, f"Отметил выполненным: {item.title}.")

        return self._run(  # type: ignore[attr-defined]
            text, "complete_item", Level.SAFE, {"id": item.id, "title": item.title}, go
        )

    def _do_cancel_item(
        self, text: str, kind: Optional[str], query: str
    ) -> ActionResult:
        item = self._find_item(query, kind)
        if item is None:
            return ActionResult(False, f"Не нашёл «{query}».")

        def go() -> ActionResult:
            self.personal.update(item.id, status="cancelled")
            return ActionResult(True, f"Отменил: {item.title}.")

        return self._run(  # type: ignore[attr-defined]
            text, "cancel_item", Level.SAFE, {"id": item.id, "title": item.title}, go
        )

    def _do_delete_item(self, text: str, kind: Optional[str], query: str):
        item = self._find_item(query, kind)
        if item is None:
            pref = self.personal.get_pref(query)
            if pref is not None and kind is None:
                return self._run(  # type: ignore[attr-defined]
                    text,
                    "delete_preference",
                    Level.CONFIRM,
                    {"key": query},
                    lambda: ActionResult(
                        self.personal.delete_pref(query), f"Забыл: {query}."
                    ),
                    question=f"Забыть «{query} — {pref}»?",
                    target=query,
                )
            return ActionResult(False, f"Не нашёл «{query}».")
        name = _ACCUSATIVE.get(item.kind, item.kind)

        def go() -> ActionResult:
            self.personal.delete(item.id)
            return ActionResult(True, f"Удалил {name}: {item.title}.")

        return self._run(  # type: ignore[attr-defined]
            text,
            "delete_item",
            Level.CONFIRM,
            {"id": item.id, "title": item.title},
            go,
            question=f"Удалить {name} «{item.title}»?",
            target=f"item:{item.id}",
        )

    def _do_reschedule(self, text: str, body: str) -> ActionResult:
        now = self._local_now()
        when = parse_when(body, now)
        if when.at is None:
            return ActionResult(False, "На когда перенести?")
        query = _clean_title(re.sub(r"\s(?:на|в)$", "", " " + when.rest).strip())
        item = self._find_item(query, None)
        if item is None:
            return ActionResult(False, f"Не нашёл «{query}».")

        def go() -> ActionResult:
            updated = self.personal.update(item.id, due_at=when.at)
            assert updated is not None
            return ActionResult(True, f"Перенёс: {self._describe(updated, now)}.")

        return self._run(  # type: ignore[attr-defined]
            text, "reschedule", Level.SAFE, {"id": item.id, "title": item.title}, go
        )


def _say_minutes(minutes: int) -> str:
    if minutes % 1440 == 0:
        days = minutes // 1440
        return "день" if days == 1 else f"{days} {_plural(days, 'день', 'дня', 'дней')}"
    if minutes % 60 == 0:
        hours = minutes // 60
        return (
            "час" if hours == 1 else f"{hours} {_plural(hours, 'час', 'часа', 'часов')}"
        )
    return f"{minutes} {_plural(minutes, 'минуту', 'минуты', 'минут')}"


__all__ = ["PersonalCommands", "say_when"]
