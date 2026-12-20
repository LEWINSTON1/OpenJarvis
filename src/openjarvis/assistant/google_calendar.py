"""Read-only Google Calendar for the assistant (OAuth 2.0, desktop flow).

Setup is described in ``docs/assistant.md`` (section "Google Calendar") and
printed by ``jarvis assistant calendar connect``. In short: create an OAuth
client of type "Desktop app" in Google Cloud, then run the command and sign
in in the browser.

Security:
- the only scope is ``calendar.readonly``: Jarvis can read events but cannot
  change or delete them;
- PKCE and a random ``state`` protect the local sign-in redirect;
- the client secret, refresh token and access token are kept in the Windows
  Credential Manager (:mod:`openjarvis.assistant.secrets`), never in a file;
- ``disconnect`` revokes the token at Google and removes it locally.
"""

from __future__ import annotations

import logging
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, Optional, Tuple
from zoneinfo import ZoneInfo

from openjarvis.assistant.google_auth import (
    GoogleAccount,
    GoogleAuthError,
    Http,
    find_client_file,
    read_client_file,
)
from openjarvis.assistant.secrets import SecretStore

logger = logging.getLogger(__name__)

SCOPES = ["https://www.googleapis.com/auth/calendar.readonly"]
SECRET_NAME = "google-calendar"
EVENTS_URL = "https://www.googleapis.com/calendar/v3/calendars/primary/events"

SETUP_HELP = """\
Подключение Google Календаря (один раз, ~10 минут):

1. Откройте https://console.cloud.google.com/ и создайте проект (например, «Jarvis»).
2. «APIs & Services» → «Library» → найдите «Google Calendar API» → «Enable».
3. «APIs & Services» → «OAuth consent screen»:
   тип «External», название «Jarvis», ваша почта; в «Test users» добавьте
   свой Gmail. Публиковать приложение не нужно.
4. «Clients» → «Create client» → тип «Desktop app» → «Create».
   В окне с ключами нажмите «Download JSON» (скачать JSON): файл
   client_secret_….json попадёт в «Загрузки».
5. Выполните: uv run jarvis assistant calendar connect
   Jarvis сам найдёт файл в «Загрузках», в браузере войдите в Google и
   разрешите «просмотр календаря». Потом Jarvis предложит удалить файл.

Jarvis получает только чтение календаря. Ключи хранятся в «Диспетчере учётных
данных Windows», а не в файлах. Отключить: uv run jarvis assistant calendar disconnect

Пока приложение в режиме «Testing», Google требует входить заново раз в 7 дней.
Чтобы не входить заново, на шаге 3 нажмите «Publish app»: появится
предупреждение «приложение не проверено», для личного использования это нормально.
"""


class CalendarError(GoogleAuthError):
    pass


@dataclass
class CalendarEvent:
    id: str
    title: str
    start: datetime  # aware
    all_day: bool = False
    location: str = ""


class GoogleCalendar(GoogleAccount):
    SCOPES = SCOPES
    SECRET_NAME = SECRET_NAME
    LABEL = "Google Календарю"
    CONNECT_COMMAND = "jarvis assistant calendar connect"
    ERROR = CalendarError

    def __init__(
        self,
        store: Optional[SecretStore] = None,
        *,
        http: Optional[Http] = None,
        tz: str | ZoneInfo = "Asia/Yerevan",
        cache_seconds: float = 300.0,
        clock: Callable[[], float] = time.time,
    ) -> None:
        super().__init__(store, http=http, clock=clock)
        self.tz = tz if isinstance(tz, ZoneInfo) else ZoneInfo(tz)
        self._cache_seconds = cache_seconds
        self._cache: Dict[Tuple[str, str], Tuple[float, List[CalendarEvent]]] = {}

    def _on_connected(self) -> None:
        self._cache.clear()

    # -- events ----------------------------------------------------------

    def events(self, start: datetime, end: datetime) -> List[CalendarEvent]:
        """Events of the primary calendar between *start* and *end*.

        Returns ``[]`` when not connected or on errors (see ``last_error``),
        so a network problem never breaks the chat.
        """
        if not self.connected:
            return []
        key = (start.isoformat(), end.isoformat())
        cached = self._cache.get(key)
        if cached and self._clock() - cached[0] < self._cache_seconds:
            return cached[1]
        try:
            events = self._fetch(start, end)
        except Exception as exc:  # noqa: BLE001
            self.last_error = str(exc)
            logger.warning("Google Calendar unavailable: %s", exc)
            return cached[1] if cached else []
        self.last_error = None
        self._cache[key] = (self._clock(), events)
        return events

    def _fetch(self, start: datetime, end: datetime) -> List[CalendarEvent]:
        params = {
            "timeMin": start.astimezone(timezone.utc).isoformat(),
            "timeMax": end.astimezone(timezone.utc).isoformat(),
            "singleEvents": "true",
            "orderBy": "startTime",
            "maxResults": 100,
        }
        response = self._request("get", EVENTS_URL, params=params)
        if response.status_code != 200:
            raise CalendarError(f"Calendar API {response.status_code}")
        return [
            event
            for event in (
                self._event(item) for item in response.json().get("items", [])
            )
            if event is not None
        ]

    def _event(self, item: Dict[str, Any]) -> Optional[CalendarEvent]:
        if item.get("status") == "cancelled":
            return None
        start = item.get("start") or {}
        title = item.get("summary") or "(без названия)"
        if "dateTime" in start:
            at = datetime.fromisoformat(start["dateTime"].replace("Z", "+00:00"))
            return CalendarEvent(
                item.get("id", ""),
                title,
                at.astimezone(self.tz),
                False,
                item.get("location", ""),
            )
        if "date" in start:
            day = datetime.fromisoformat(start["date"]).replace(tzinfo=self.tz)
            return CalendarEvent(
                item.get("id", ""), title, day, True, item.get("location", "")
            )
        return None


__all__ = [
    "CalendarEvent",
    "CalendarError",
    "GoogleCalendar",
    "SCOPES",
    "SETUP_HELP",
    "GoogleAuthError",
    "find_client_file",
    "read_client_file",
]
