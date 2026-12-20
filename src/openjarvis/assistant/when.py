"""Parse Russian date/time phrases: "завтра в 9 вечера", "через полчаса".

``parse_when(text, now)`` finds the date, time, repetition and advance notice
in a phrase and returns them together with the text that is left, which is
what the reminder is about::

    >>> parse_when("напомни завтра в 9 вечера позвонить маме", now)
    When(at=<tomorrow 21:00>, has_time=True, recurrence='', advance=0,
         rest='напомни позвонить маме')

All results are timezone-aware in the zone of *now* (the user's zone).
"""

from __future__ import annotations

import calendar
import re
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta
from typing import List, Optional, Tuple

MONTHS = {
    "январ": 1, "феврал": 2, "март": 3, "апрел": 4, "ма": 5, "июн": 6,
    "июл": 7, "август": 8, "сентябр": 9, "октябр": 10, "ноябр": 11, "декабр": 12,
}  # fmt: skip
_MONTH_RE = (
    r"(январ[ья]|феврал[ья]|марта?|апрел[ья]|ма[йя]|июн[ья]|июл[ья]|"
    r"августа?|сентябр[ья]|октябр[ья]|ноябр[ья]|декабр[ья])"
)

WEEKDAYS = {
    "понедельник": 0, "вторник": 1, "сред": 2, "четверг": 3,
    "пятниц": 4, "суббот": 5, "воскресень": 6,
}  # fmt: skip
_WEEKDAY_RE = (
    r"(понедельник|вторник|сред[ау]|четверг|пятниц[ау]|суббот[ау]|"
    r"воскресенье)"
)

_NUMBER_WORDS = {
    "ноль": 0, "один": 1, "одну": 1, "одна": 1, "одного": 1, "два": 2, "две": 2,
    "двух": 2, "три": 3, "трех": 3, "четыре": 4, "четырех": 4, "пять": 5,
    "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10,
    "одиннадцать": 11, "двенадцать": 12, "тринадцать": 13, "четырнадцать": 14,
    "пятнадцать": 15, "шестнадцать": 16, "семнадцать": 17, "восемнадцать": 18,
    "девятнадцать": 19, "двадцать": 20, "тридцать": 30, "сорок": 40,
    "сорока": 40, "пятьдесят": 50, "пол": 0.5, "полтора": 1.5, "полторы": 1.5,
}  # fmt: skip
_NUM = r"(\d+|" + "|".join(sorted(_NUMBER_WORDS, key=len, reverse=True)) + r")"

_UNIT_MINUTES = {"минут": 1, "мин": 1, "час": 60, "дн": 1440, "день": 1440,
                 "сутк": 1440, "недел": 10080}  # fmt: skip
_UNIT_RE = r"(минут[уы]?|мин|час(?:а|ов)?|дн(?:я|ей)|день|сутки|суток|недел[июь])"

PARTS_OF_DAY = {"утром": 9, "днем": 13, "вечером": 19, "ночью": 23}


@dataclass
class When:
    at: Optional[datetime] = None
    has_time: bool = False
    recurrence: str = ""
    advance_minutes: int = 0
    rest: str = ""

    @property
    def found(self) -> bool:
        return self.at is not None or bool(self.recurrence)


def _num(token: str) -> Optional[float]:
    if token.isdigit():
        return float(token)
    return _NUMBER_WORDS.get(token)


def _unit_minutes(unit: str) -> int:
    for stem, minutes in _UNIT_MINUTES.items():
        if unit.startswith(stem):
            return minutes
    return 1


def _month(word: str) -> int:
    for stem, number in sorted(MONTHS.items(), key=lambda kv: -len(kv[0])):
        if word.startswith(stem):
            return number
    raise ValueError(word)


def _weekday(word: str) -> int:
    for stem, number in WEEKDAYS.items():
        if word.startswith(stem):
            return number
    raise ValueError(word)


def add_months(day: date, months: int) -> date:
    month = day.month - 1 + months
    year = day.year + month // 12
    month = month % 12 + 1
    last = calendar.monthrange(year, month)[1]
    return day.replace(year=year, month=month, day=min(day.day, last))


class _Text:
    """The phrase with matched fragments cut out as we go."""

    def __init__(self, text: str) -> None:
        self.text = " " + " ".join(text.lower().replace("ё", "е").split()) + " "

    def take(self, pattern: str) -> Optional[re.Match]:
        match = re.search(pattern, self.text)
        if match:
            self.text = self.text[: match.start()] + " " + self.text[match.end() :]
        return match

    @property
    def rest(self) -> str:
        return " ".join(self.text.split())


def _parse_clock(t: _Text) -> Optional[Tuple[int, int]]:
    if t.take(r"\sв\s+полдень\s"):
        return 12, 0
    if t.take(r"\sв\s+полночь\s"):
        return 0, 0
    m = t.take(
        r"\s(?:в|к|на)\s+(\d{1,2})(?:[:.](\d{2})|\s+(\d{2})(?=\s))?"
        r"(?:\s+час(?:а|ов)?)?(?:\s+(?:минут[уы]?))?"
        r"(?:\s+(утра|дня|вечера|ночи))?\s"
    )
    if m is None:
        m = t.take(
            r"\s(?:в|к)\s+" + _NUM + r"(?:\s+час(?:а|ов)?)?()()"
            r"(?:\s+(утра|дня|вечера|ночи))?\s"
        )
        if m is None:
            return None
        value = _num(m.group(1))
        if value is None or value != int(value):
            return None
        hour, minute, period = int(value), 0, m.group(4)
    else:
        hour = int(m.group(1))
        minute = int(m.group(2) or m.group(3) or 0)
        period = m.group(4)
    if period in ("вечера", "дня") and hour < 12:
        hour += 12
    elif period == "ночи" and hour == 12:
        hour = 0
    if hour > 23 or minute > 59:
        return None
    return hour, minute


def parse_when(text: str, now: datetime) -> When:
    """Find when something should happen in *text* (see module doc)."""
    if now.tzinfo is None:
        raise ValueError("now must be timezone-aware")
    t = _Text(text)
    result = When()
    today = now.date()
    day: Optional[date] = None

    # advance notice: "за 10 минут", "за час", "за день"
    m = t.take(r"\sза\s+(?:" + _NUM + r"\s+)?" + _UNIT_RE + r"(?:\s+до\s+этого)?\s")
    if m:
        amount = _num(m.group(1)) if m.group(1) else 1
        result.advance_minutes = int((amount or 1) * _unit_minutes(m.group(2)))

    # repetition
    if t.take(r"\s(?:каждый\s+день|ежедневно|каждое\s+утро|каждый\s+вечер)\s"):
        result.recurrence = "daily"
    elif m := t.take(r"\s(?:каждую|каждый|каждое|по)\s+" + _WEEKDAY_RE + r"[ауи]?\s"):
        result.recurrence = "weekly"
        target = _weekday(m.group(1))
        day = today + timedelta(days=(target - today.weekday()) % 7)
    elif t.take(r"\s(?:каждую\s+неделю|еженедельно|раз\s+в\s+неделю)\s"):
        result.recurrence = "weekly"
    elif m := t.take(
        r"\s(?:каждое|каждого)\s+(\d{1,2})(?:-?е|-?го)?(?:\s+числ[оа])?\s"
    ):
        result.recurrence = "monthly"
        number = int(m.group(1))
        candidate = today.replace(
            day=min(number, calendar.monthrange(today.year, today.month)[1])
        )
        day = candidate if candidate >= today else add_months(candidate, 1)
    elif t.take(r"\s(?:каждый\s+месяц|ежемесячно|раз\s+в\s+месяц)\s"):
        result.recurrence = "monthly"
    elif t.take(r"\s(?:каждый\s+год|ежегодно|раз\s+в\s+год)\s"):
        result.recurrence = "yearly"

    # relative: "через 10 минут", "через полчаса", "через час"
    m = t.take(r"\sчерез\s+(?:" + _NUM + r"\s*)?" + _UNIT_RE + r"\s")
    if m is None:
        m = t.take(r"\sчерез\s+(пол)(час)а?\s")
    if m:
        amount = _num(m.group(1)) if m.group(1) else 1
        minutes = (amount if amount is not None else 1) * _unit_minutes(m.group(2))
        result.at = (now + timedelta(minutes=minutes)).replace(second=0, microsecond=0)
        result.has_time = minutes < 1440
        result.rest = t.rest
        return result

    # explicit dates
    if t.take(r"\sпослезавтра\s"):
        day = today + timedelta(days=2)
    elif t.take(r"\sзавтра\s"):
        day = today + timedelta(days=1)
    elif t.take(r"\sсегодня\s"):
        day = today
    elif m := t.take(r"\s(\d{1,2})[./](\d{1,2})(?:[./](\d{2,4}))?\s"):
        year = int(m.group(3)) if m.group(3) else None
        if year is not None and year < 100:
            year += 2000
        day = _make_date(int(m.group(1)), int(m.group(2)), year, today)
    elif m := t.take(
        r"\s(\d{1,2})(?:-?го)?\s+" + _MONTH_RE + r"(?:\s+(\d{4})(?:\s+года?)?)?\s"
    ):
        year = int(m.group(3)) if m.group(3) else None
        day = _make_date(int(m.group(1)), _month(m.group(2)), year, today)
    elif m := t.take(
        r"\s(?:в|во|на|к)\s+(?:(эт[уо]т?|следующ\w+)\s+)?" + _WEEKDAY_RE + r"\s"
    ):
        target = _weekday(m.group(2))
        ahead = (target - today.weekday()) % 7
        if ahead == 0 or (m.group(1) or "").startswith("следующ"):
            ahead = ahead or 7
        day = today + timedelta(days=ahead)

    clock = _parse_clock(t)
    if clock is None:
        for word, hour in PARTS_OF_DAY.items():
            if t.take(r"\s" + word + r"\s"):
                clock = (hour, 0)
                break

    if day is None and clock is None:
        result.rest = t.rest
        return result

    if day is None:
        day = today
    hour, minute = clock if clock else (9, 0)
    at = datetime.combine(day, time(hour, minute), tzinfo=now.tzinfo)
    if clock is not None and at <= now and not result.recurrence:
        # "в 9" said at 10:00 means tomorrow; "в 9" in the evening, 21:00
        if hour < 12 and at.replace(hour=hour + 12) > now and day == today:
            at = at.replace(hour=hour + 12)
        elif day == today:
            at += timedelta(days=1)
    if clock is not None and at <= now and result.recurrence == "daily":
        at += timedelta(days=1)
    result.at = at
    result.has_time = clock is not None
    result.rest = t.rest
    return result


def _make_date(day: int, month: int, year: Optional[int], today: date) -> date:
    if year is not None:
        return date(year, month, day)
    candidate = date(
        today.year, month, min(day, calendar.monthrange(today.year, month)[1])
    )
    if candidate < today:
        last = calendar.monthrange(today.year + 1, month)[1]
        candidate = date(today.year + 1, month, min(day, last))
    return candidate


def next_occurrence(at: datetime, recurrence: str, after: datetime) -> datetime:
    """The first occurrence of a repeating item strictly after *after*."""
    if not recurrence:
        return at
    step = {"daily": timedelta(days=1), "weekly": timedelta(weeks=1)}.get(recurrence)
    current = at
    if step is not None:
        if current <= after:
            periods = int((after - current) / step) + 1
            current = current + periods * step
        return current
    months = 12 if recurrence == "yearly" else 1
    n = 0
    while current <= after:
        n += months
        current = at.replace(**_date_parts(add_months(at.date(), n)))
    return current


def _date_parts(day: date) -> dict:
    return {"year": day.year, "month": day.month, "day": day.day}


def strip_words(text: str, words: List[str]) -> str:
    out = " " + text + " "
    for w in words:
        out = re.sub(r"\s" + w + r"\s", " ", out)
    return " ".join(out.split())


__all__ = ["When", "add_months", "next_occurrence", "parse_when", "strip_words"]
