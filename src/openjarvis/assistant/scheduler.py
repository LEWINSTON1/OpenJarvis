"""Announce reminders, events, tasks and birthdays at the right time.

``ReminderScheduler.check()`` is called every few seconds by a background
thread. It returns the notices that are due now:

- the main notice at an item's time ("Напоминаю: позвонить маме");
- an advance notice ``advance_minutes`` earlier ("Через 15 минут: встреча",
  "Завтра день рождения у Ани");
- Google Calendar events, ``calendar_advance`` minutes before they start;
- reminders missed while the computer was off, once, marked as missed.

Every notice has a key stored in the ``notifications`` table, so it is never
announced twice, even across restarts. Repeating items (daily, weekly,
monthly, yearly) get a notice for each occurrence.

All times are computed in the user's time zone (Asia/Yerevan by default).
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Callable, List, Optional

from openjarvis.assistant.db import utc_now
from openjarvis.assistant.personal import Item, PersonalMemory
from openjarvis.assistant.personal_commands import _plural, say_when
from openjarvis.assistant.when import next_occurrence

logger = logging.getLogger(__name__)

# How long after its time a missed one-shot reminder is still announced.
MISSED_WINDOW = timedelta(days=3)
# Repeating items: occurrences older than this are skipped, not announced.
REPEAT_GRACE = timedelta(hours=6)


@dataclass
class Notice:
    key: str
    text: str
    title: str = "Jarvis"


def _say_delta(minutes: int) -> str:
    if minutes >= 1440 and minutes % 1440 == 0:
        days = minutes // 1440
        return (
            "завтра"
            if days == 1
            else f"через {days} {_plural(days, 'день', 'дня', 'дней')}"
        )
    if minutes >= 60:
        hours, rest = divmod(minutes, 60)
        text = (
            "час" if hours == 1 else f"{hours} {_plural(hours, 'час', 'часа', 'часов')}"
        )
        if rest:
            text += f" {rest} {_plural(rest, 'минуту', 'минуты', 'минут')}"
        return f"через {text}"
    minutes = max(1, minutes)
    return f"через {minutes} {_plural(minutes, 'минуту', 'минуты', 'минут')}"


class ReminderScheduler:
    def __init__(
        self,
        personal: PersonalMemory,
        *,
        calendar: Optional[object] = None,
        calendar_advance: int = 15,
        now: Optional[Callable[[], datetime]] = None,
    ) -> None:
        self.personal = personal
        self.db = personal.db
        self.tz = personal.tz
        self.calendar = calendar
        self.calendar_advance = timedelta(minutes=calendar_advance)
        self._now = now or (lambda: datetime.now(self.tz))

    # -- bookkeeping -----------------------------------------------------

    def now(self) -> datetime:
        now = self._now()
        return (
            now.replace(tzinfo=self.tz)
            if now.tzinfo is None
            else now.astimezone(self.tz)
        )

    def shown(self, key: str) -> bool:
        return bool(self.db.query("SELECT 1 FROM notifications WHERE key = ?", (key,)))

    def mark(self, key: str, text: str = "") -> None:
        self.db.execute(
            "INSERT OR IGNORE INTO notifications (key, shown_at, text)"
            " VALUES (?, ?, ?)",
            (key, utc_now(), text),
        )

    # -- items -----------------------------------------------------------

    def _occurrence(self, item: Item, now: datetime) -> Optional[datetime]:
        due = item.local_due(self.tz)
        if due is None:
            return None
        if not item.recurrence:
            return due
        return next_occurrence(due, item.recurrence, now - REPEAT_GRACE)

    def _main_text(self, item: Item, occ: datetime, now: datetime) -> str:
        late = now - occ
        if item.kind == "birthday":
            born = item.local_due(self.tz)
            age = ""
            if born is not None and born.year < occ.year - 1:
                years = occ.year - born.year
                age = f", исполняется {years} {_plural(years, 'год', 'года', 'лет')}"
            return f"Сегодня день рождения у {item.title}{age}. Не забудьте поздравить!"
        if late > timedelta(minutes=10):
            return f"Пропущенное напоминание ({say_when(occ, now)}): {item.title}."
        if item.kind == "event":
            return (
                f"Сегодня: {item.title}." if item.all_day else f"Сейчас: {item.title}."
            )
        if item.kind == "task":
            return f"Срок задачи: {item.title}."
        return f"Напоминаю: {item.title}."

    def _advance_text(self, item: Item, occ: datetime, now: datetime) -> str:
        if item.kind == "birthday":
            days = (occ.date() - now.date()).days
            when = (
                "Завтра"
                if days == 1
                else f"Через {days} {_plural(days, 'день', 'дня', 'дней')}"
            )
            return f"{when} день рождения у {item.title}."
        minutes = int((occ - now).total_seconds() // 60)
        if minutes >= 1440:
            return f"{say_when(occ, now).capitalize()}: {item.title}."
        return f"{_say_delta(minutes).capitalize()}: {item.title}."

    def _item_notices(self, now: datetime) -> List[Notice]:
        notices: List[Notice] = []
        for item in self.personal.list(None):
            if item.kind == "note":
                continue
            occ = self._occurrence(item, now)
            if occ is None:
                continue
            main_key = f"item:{item.id}:{occ.isoformat()}"
            if now >= occ:
                if self.shown(main_key):
                    continue
                if not item.recurrence and now - occ > MISSED_WINDOW:
                    self.mark(main_key, "expired")
                    continue
                notices.append(Notice(main_key, self._main_text(item, occ, now)))
                if item.kind == "reminder" and not item.recurrence:
                    self.personal.complete(item.id)
                continue
            if item.advance_minutes:
                adv_key = main_key + ":adv"
                start = occ - timedelta(minutes=item.advance_minutes)
                if item.kind == "birthday":
                    start = start.replace(hour=9, minute=0)
                if now >= start and not self.shown(adv_key):
                    notices.append(Notice(adv_key, self._advance_text(item, occ, now)))
        return notices

    # -- calendar --------------------------------------------------------

    def _calendar_notices(self, now: datetime) -> List[Notice]:
        if self.calendar is None:
            return []
        try:
            events = self.calendar.events(
                now - timedelta(minutes=5), now + timedelta(days=1)
            )
        except Exception:  # noqa: BLE001
            logger.debug("Calendar check failed", exc_info=True)
            return []
        notices = []
        for event in events:
            if event.all_day:
                continue
            key = f"gcal:{event.id}:{event.start.isoformat()}"
            if self.shown(key):
                continue
            if (
                event.start - self.calendar_advance
                <= now
                < event.start + timedelta(minutes=5)
            ):
                minutes = int((event.start - now).total_seconds() // 60)
                when = "Сейчас" if minutes <= 0 else _say_delta(minutes).capitalize()
                where = f" ({event.location})" if event.location else ""
                notices.append(
                    Notice(key, f"{when}: {event.title}{where}.", "Календарь")
                )
        return notices

    # -- public ----------------------------------------------------------

    def check(self) -> List[Notice]:
        """Notices due now, already marked as shown."""
        now = self.now()
        notices = self._item_notices(now) + self._calendar_notices(now)
        for notice in notices:
            self.mark(notice.key, notice.text)
        return notices

    def startup_summary(self, agenda: Callable[[str], str]) -> Optional[str]:
        """What to say when Jarvis starts. Spoken once a day; ``None`` after.

        *agenda* is the router's agenda for a span ("today").
        """
        now = self.now()
        key = f"startup:{now.date().isoformat()}"
        if self.shown(key):
            return None
        hour = now.hour
        greeting = (
            "Доброе утро"
            if 5 <= hour < 12
            else "Добрый день"
            if hour < 18
            else "Добрый вечер"
            if hour < 23
            else "Доброй ночи"
        )
        parts = [f"{greeting}!", agenda("today")]
        upcoming = []
        for item in self.personal.list("birthday"):
            occ = self._occurrence(item, now)
            if occ is None:
                continue
            days = (occ.date() - now.date()).days
            if 1 <= days <= 3:
                upcoming.append(
                    f"{'завтра' if days == 1 else say_when(occ, now, with_time=False)} "
                    f"день рождения у {item.title}"
                )
        if upcoming:
            parts.append("Скоро: " + "; ".join(upcoming) + ".")
        self.mark(key, " ".join(parts))
        return " ".join(parts)


__all__ = ["Notice", "ReminderScheduler"]
