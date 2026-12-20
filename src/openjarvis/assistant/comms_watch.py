"""Announce new letters and Telegram messages (who and subject, not the text).

Checked every few minutes from the chat's scheduler thread. Each letter or
chat update is announced once: its key goes to the ``notifications`` table.
On the very first check the current unread items are only recorded, so
Jarvis does not read out a backlog of old mail at startup.
"""

from __future__ import annotations

import logging
import time
from typing import Any, Callable, List, Optional

from openjarvis.assistant.db import AssistantDB, utc_now
from openjarvis.assistant.scheduler import Notice

logger = logging.getLogger(__name__)


class CommsWatcher:
    def __init__(
        self,
        db: AssistantDB,
        *,
        mail: Any = None,
        telegram: Any = None,
        every_minutes: float = 5.0,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.db = db
        self.mail = mail
        self.telegram = telegram
        self._every = max(1.0, every_minutes) * 60
        self._clock = clock
        self._next = 0.0

    def _shown(self, key: str) -> bool:
        return bool(self.db.query("SELECT 1 FROM notifications WHERE key = ?", (key,)))

    def _mark(self, key: str, text: str = "") -> None:
        self.db.execute(
            "INSERT OR IGNORE INTO notifications (key, shown_at, text)"
            " VALUES (?, ?, ?)",
            (key, utc_now(), text),
        )

    def _collect(self, source: str, items: List[tuple]) -> List[Notice]:
        """*items*: (key, text). The first run for *source* only records."""
        baseline = f"comms-baseline:{source}"
        first_run = not self._shown(baseline)
        notices = []
        for key, text in items:
            if self._shown(key):
                continue
            self._mark(key, text)
            if not first_run:
                notices.append(Notice(key, text, "Jarvis"))
        if first_run:
            self._mark(baseline)
        return notices

    def check(self, *, force: bool = False) -> List[Notice]:
        now = self._clock()
        if not force and now < self._next:
            return []
        self._next = now + self._every
        notices: List[Notice] = []
        if self.mail is not None:
            notices += self._check_mail()
        if self.telegram is not None:
            notices += self._check_telegram()
        return notices

    def _check_mail(self) -> List[Notice]:
        try:
            if not self.mail.connected:
                return []
            letters = self.mail.unread(limit=10)
        except Exception as exc:  # noqa: BLE001 - offline, expired token
            logger.debug("Mail check failed: %s", exc)
            return []
        return self._collect(
            "mail",
            [
                (f"mail:{m.id}", f"Новое письмо от {m.sender}: «{m.subject}».")
                for m in letters
            ],
        )

    def _check_telegram(self) -> List[Notice]:
        try:
            if not self.telegram.connected:
                return []
            chats = self.telegram.unread(limit=10, per_chat=1)
        except Exception as exc:  # noqa: BLE001
            logger.debug("Telegram check failed: %s", exc)
            return []
        items = []
        for chat in chats:
            last: Optional[Any] = chat.messages[-1] if chat.messages else None
            stamp = last.date.isoformat() if last and last.date else str(chat.unread)
            who = chat.title
            if chat.is_group and last and last.sender:
                text = f"Новое сообщение в «{chat.title}» от {last.sender}."
            else:
                text = f"Новое сообщение в Telegram от {who}."
            items.append((f"tg:{chat.id}:{stamp}", text))
        return self._collect("telegram", items)


__all__ = ["CommsWatcher"]
