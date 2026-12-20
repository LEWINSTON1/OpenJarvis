"""Personal memory: reminders, birthdays, events, tasks, notes, preferences.

Everything lives in the assistant's SQLite file (``~/.openjarvis/assistant.db``)
so it survives restarts. Dates are stored in UTC and shown in the user's time
zone (``assistant.timezone``, Asia/Yerevan by default). The history of
executed commands is the router's ``action_log`` in the same file.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
from zoneinfo import ZoneInfo

from openjarvis.assistant.db import AssistantDB, utc_now

KINDS = ("reminder", "birthday", "event", "task", "note")
RECURRENCES = ("", "daily", "weekly", "monthly", "yearly")
STATUSES = ("active", "done", "cancelled")

KIND_NAMES = {
    "reminder": "напоминание",
    "birthday": "день рождения",
    "event": "событие",
    "task": "задача",
    "note": "заметка",
}

DEFAULT_TZ = "Asia/Yerevan"

_EDITABLE = {
    "title",
    "details",
    "due_at",
    "all_day",
    "recurrence",
    "advance_minutes",
    "status",
    "notified_for",
    "kind",
}


@dataclass
class Item:
    id: int
    kind: str
    title: str
    details: str = ""
    due_at: Optional[datetime] = None  # aware, UTC
    all_day: bool = False
    recurrence: str = ""
    advance_minutes: int = 0
    status: str = "active"
    notified_for: Optional[str] = None
    source: str = ""
    created_at: str = ""
    updated_at: str = ""

    @classmethod
    def from_row(cls, row: Dict[str, Any]) -> "Item":
        due = row.get("due_at")
        return cls(
            id=int(row["id"]),
            kind=row["kind"],
            title=row["title"],
            details=row.get("details") or "",
            due_at=_parse_utc(due) if due else None,
            all_day=bool(row.get("all_day")),
            recurrence=row.get("recurrence") or "",
            advance_minutes=int(row.get("advance_minutes") or 0),
            status=row.get("status") or "active",
            notified_for=row.get("notified_for"),
            source=row.get("source") or "",
            created_at=row.get("created_at") or "",
            updated_at=row.get("updated_at") or "",
        )

    def local_due(self, tz: ZoneInfo) -> Optional[datetime]:
        return self.due_at.astimezone(tz) if self.due_at else None


def _parse_utc(value: str) -> datetime:
    dt = datetime.fromisoformat(value)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _to_utc_text(value: Optional[datetime]) -> Optional[str]:
    if value is None:
        return None
    if value.tzinfo is None:
        raise ValueError("due date must be timezone-aware")
    return value.astimezone(timezone.utc).isoformat(timespec="seconds")


def _fold(text: str) -> str:
    return text.casefold().replace("ё", "е")


def _tokens(text: str) -> List[str]:
    return [t for t in re.findall(r"[\w-]+", _fold(text)) if len(t) > 1]


def _stem(token: str) -> str:
    # Crude Russian stemming: "маме"/"мамы"/"мама" all match on "мам".
    return token[: max(3, len(token) - 2)] if len(token) > 4 else token


class PersonalMemory:
    """CRUD and search over the user's personal items and preferences."""

    def __init__(self, db: AssistantDB, tz: str | ZoneInfo = DEFAULT_TZ) -> None:
        self.db = db
        self.tz = tz if isinstance(tz, ZoneInfo) else ZoneInfo(tz or DEFAULT_TZ)

    # -- items -----------------------------------------------------------

    def add(
        self,
        kind: str,
        title: str,
        *,
        details: str = "",
        due_at: Optional[datetime] = None,
        all_day: bool = False,
        recurrence: str = "",
        advance_minutes: int = 0,
        source: str = "",
    ) -> Item:
        if kind not in KINDS:
            raise ValueError(f"unknown kind: {kind}")
        if recurrence not in RECURRENCES:
            raise ValueError(f"unknown recurrence: {recurrence}")
        title = title.strip()
        if not title:
            raise ValueError("title is empty")
        now = utc_now()
        cursor = self.db.execute(
            "INSERT INTO items (kind, title, details, due_at, all_day, recurrence,"
            " advance_minutes, source, created_at, updated_at)"
            " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                kind,
                title,
                details,
                _to_utc_text(due_at),
                int(all_day),
                recurrence,
                int(advance_minutes),
                source,
                now,
                now,
            ),
        )
        item = self.get(int(cursor.lastrowid))
        assert item is not None
        return item

    def get(self, item_id: int) -> Optional[Item]:
        rows = self.db.query("SELECT * FROM items WHERE id = ?", (item_id,))
        return Item.from_row(rows[0]) if rows else None

    def update(self, item_id: int, **fields: Any) -> Optional[Item]:
        unknown = set(fields) - _EDITABLE
        if unknown:
            raise ValueError(f"cannot edit: {', '.join(sorted(unknown))}")
        if "due_at" in fields and isinstance(fields["due_at"], datetime):
            fields["due_at"] = _to_utc_text(fields["due_at"])
            fields.setdefault("notified_for", None)  # new date: announce again
        if "status" in fields and fields["status"] not in STATUSES:
            raise ValueError(f"unknown status: {fields['status']}")
        if "recurrence" in fields and fields["recurrence"] not in RECURRENCES:
            raise ValueError(f"unknown recurrence: {fields['recurrence']}")
        if "kind" in fields and fields["kind"] not in KINDS:
            raise ValueError(f"unknown kind: {fields['kind']}")
        if not fields:
            return self.get(item_id)
        columns = ", ".join(f"{name} = ?" for name in fields)
        self.db.execute(
            f"UPDATE items SET {columns}, updated_at = ? WHERE id = ?",  # noqa: S608
            (*fields.values(), utc_now(), item_id),
        )
        return self.get(item_id)

    def delete(self, item_id: int) -> bool:
        cursor = self.db.execute("DELETE FROM items WHERE id = ?", (item_id,))
        return cursor.rowcount > 0

    def complete(self, item_id: int) -> Optional[Item]:
        return self.update(item_id, status="done")

    def list(
        self,
        kind: Optional[str] = None,
        *,
        status: Optional[str] = "active",
        limit: int = 200,
    ) -> List[Item]:
        sql = "SELECT * FROM items WHERE 1=1"
        params: List[Any] = []
        if kind:
            sql += " AND kind = ?"
            params.append(kind)
        if status:
            sql += " AND status = ?"
            params.append(status)
        sql += " ORDER BY due_at IS NULL, due_at, id LIMIT ?"
        params.append(limit)
        return [Item.from_row(r) for r in self.db.query(sql, params)]

    def search(
        self,
        query: str,
        kind: Optional[str] = None,
        *,
        include_closed: bool = False,
        limit: int = 20,
    ) -> List[Item]:
        """Items whose title or details match the words of *query*."""
        words = [_stem(t) for t in _tokens(query)]
        candidates = self.list(
            kind, status=None if include_closed else "active", limit=5000
        )
        if not words:
            return candidates[:limit]
        scored = []
        for item in candidates:
            haystack = _fold(f"{item.title} {item.details}")
            hits = sum(1 for w in words if w in haystack)
            if hits:
                scored.append((hits / len(words), item))
        scored.sort(key=lambda pair: (-pair[0], pair[1].id))
        return [item for score, item in scored if score >= 0.5][:limit]

    def find_one(self, query: str, kind: Optional[str] = None) -> Optional[Item]:
        found = self.search(query, kind)
        return found[0] if found else None

    # -- preferences -----------------------------------------------------

    def set_pref(self, key: str, value: str) -> None:
        key = _fold(key).strip()
        if not key:
            raise ValueError("preference key is empty")
        self.db.execute(
            "INSERT INTO preferences (key, value, updated_at) VALUES (?, ?, ?)"
            " ON CONFLICT(key) DO UPDATE SET value = excluded.value,"
            " updated_at = excluded.updated_at",
            (key, value.strip(), utc_now()),
        )

    def get_pref(self, key: str) -> Optional[str]:
        rows = self.db.query(
            "SELECT value FROM preferences WHERE key = ?", (_fold(key).strip(),)
        )
        return rows[0]["value"] if rows else None

    def prefs(self) -> Dict[str, str]:
        rows = self.db.query("SELECT key, value FROM preferences ORDER BY key")
        return {r["key"]: r["value"] for r in rows}

    def delete_pref(self, key: str) -> bool:
        cursor = self.db.execute(
            "DELETE FROM preferences WHERE key = ?", (_fold(key).strip(),)
        )
        return cursor.rowcount > 0

    # -- history -----------------------------------------------------------

    def history(self, limit: int = 20) -> List[Dict[str, Any]]:
        return self.db.recent_actions(limit)

    # -- formatting --------------------------------------------------------

    def describe(self, item: Item, *, with_kind: bool = False) -> str:
        parts = []
        if with_kind:
            parts.append(KIND_NAMES.get(item.kind, item.kind) + ":")
        parts.append(item.title)
        due = item.local_due(self.tz)
        if due is not None:
            if item.all_day or item.kind == "birthday":
                parts.append(f"— {due:%d.%m.%Y}")
            else:
                parts.append(f"— {due:%d.%m.%Y %H:%M}")
        if item.recurrence:
            parts.append(f"({RECURRENCE_NAMES[item.recurrence]})")
        if item.status == "done":
            parts.append("[выполнено]")
        return " ".join(parts)


RECURRENCE_NAMES = {
    "daily": "каждый день",
    "weekly": "каждую неделю",
    "monthly": "каждый месяц",
    "yearly": "каждый год",
}


__all__ = [
    "DEFAULT_TZ",
    "Item",
    "KINDS",
    "KIND_NAMES",
    "PersonalMemory",
    "RECURRENCES",
    "RECURRENCE_NAMES",
]
