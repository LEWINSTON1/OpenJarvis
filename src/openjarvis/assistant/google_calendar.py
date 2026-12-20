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

import base64
import hashlib
import logging
import secrets as _random
import threading
import time
import urllib.parse
import webbrowser
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple
from zoneinfo import ZoneInfo

from openjarvis.assistant.secrets import SecretStore

logger = logging.getLogger(__name__)

SCOPES = ["https://www.googleapis.com/auth/calendar.readonly"]
SECRET_NAME = "google-calendar"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
REVOKE_URL = "https://oauth2.googleapis.com/revoke"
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


class CalendarError(RuntimeError):
    pass


@dataclass
class CalendarEvent:
    id: str
    title: str
    start: datetime  # aware
    all_day: bool = False
    location: str = ""


Http = Any  # httpx-like: .get(url, headers=, params=, timeout=), .post(url, data=)


def _default_http():
    import httpx

    return httpx


def _pkce() -> Tuple[str, str]:
    verifier = _random.token_urlsafe(64)
    challenge = (
        base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest())
        .rstrip(b"=")
        .decode()
    )
    return verifier, challenge


def _wait_for_code(state: str, port: int = 0, timeout: int = 180) -> Dict[str, Any]:
    """Prepare a loopback server for the redirect.

    Returns ``{"redirect": uri, "thread": t, "result": {...}}``; start the
    thread, open the consent page, join the thread, then read ``result``.
    """
    from http.server import BaseHTTPRequestHandler, HTTPServer

    result: Dict[str, str] = {}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:  # noqa: N802
            query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if query.get("state", [""])[0] != state:
                result["error"] = "state mismatch"
            elif "code" in query:
                result["code"] = query["code"][0]
            else:
                result["error"] = query.get("error", ["unknown"])[0]
            ok = "code" in result
            self.send_response(200 if ok else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            message = (
                "Готово. Jarvis подключён к Google Календарю, вкладку можно закрыть."
                if ok
                else "Не удалось подключить календарь. Вернитесь в окно Jarvis."
            )
            self.wfile.write(f"<html><body><h2>{message}</h2></body></html>".encode())

        def log_message(self, *args: Any) -> None:
            pass

    server = HTTPServer(("127.0.0.1", port), Handler)
    server.timeout = 1
    redirect_uri = f"http://127.0.0.1:{server.server_address[1]}/"
    holder: Dict[str, Any] = {
        "server": server,
        "redirect": redirect_uri,
        "result": result,
    }

    def serve() -> None:
        deadline = time.monotonic() + timeout
        while "code" not in result and "error" not in result:
            if time.monotonic() > deadline:
                result["error"] = "timeout"
                break
            server.handle_request()
        server.server_close()

    holder["thread"] = threading.Thread(target=serve, daemon=True)
    return holder


class GoogleCalendar:
    def __init__(
        self,
        store: Optional[SecretStore] = None,
        *,
        http: Optional[Http] = None,
        tz: str | ZoneInfo = "Asia/Yerevan",
        cache_seconds: float = 300.0,
        clock: Callable[[], float] = time.time,
    ) -> None:
        self._store = store or SecretStore()
        self._http = http
        self.tz = tz if isinstance(tz, ZoneInfo) else ZoneInfo(tz)
        self._cache_seconds = cache_seconds
        self._clock = clock
        self._cache: Dict[Tuple[str, str], Tuple[float, List[CalendarEvent]]] = {}
        self.last_error: Optional[str] = None

    @property
    def http(self):
        if self._http is None:
            self._http = _default_http()
        return self._http

    # -- connection ------------------------------------------------------

    def _tokens(self) -> Optional[Dict[str, Any]]:
        try:
            return self._store.get_json(SECRET_NAME)
        except Exception as exc:  # noqa: BLE001 - no keyring, corrupt entry
            self.last_error = str(exc)
            return None

    @property
    def connected(self) -> bool:
        tokens = self._tokens()
        return bool(tokens and tokens.get("refresh_token"))

    def connect(
        self,
        client_id: str,
        client_secret: str,
        *,
        open_browser: Callable[[str], Any] = webbrowser.open,
        wait_for_code: Callable[..., Any] = _wait_for_code,
    ) -> None:
        """Run the browser sign-in and store the tokens securely."""
        state = _random.token_urlsafe(24)
        verifier, challenge = _pkce()
        waiter = wait_for_code(state)
        redirect_uri = waiter["redirect"]
        url = (
            AUTH_URL
            + "?"
            + urllib.parse.urlencode(
                {
                    "client_id": client_id,
                    "redirect_uri": redirect_uri,
                    "response_type": "code",
                    "scope": " ".join(SCOPES),
                    "access_type": "offline",
                    "prompt": "consent",
                    "state": state,
                    "code_challenge": challenge,
                    "code_challenge_method": "S256",
                }
            )
        )
        thread = waiter.get("thread")
        if thread is not None:
            thread.start()
        open_browser(url)
        if thread is not None:
            thread.join()
        code = _result_of(waiter)
        response = self.http.post(
            TOKEN_URL,
            data={
                "code": code,
                "client_id": client_id,
                "client_secret": client_secret,
                "redirect_uri": redirect_uri,
                "grant_type": "authorization_code",
                "code_verifier": verifier,
            },
            timeout=30.0,
        )
        if response.status_code != 200:
            raise CalendarError(f"Google отклонил вход: {response.text[:200]}")
        tokens = response.json()
        if not tokens.get("refresh_token"):
            raise CalendarError("Google не выдал refresh token; попробуйте ещё раз.")
        self._store.set_json(
            SECRET_NAME,
            {
                "client_id": client_id,
                "client_secret": client_secret,
                "refresh_token": tokens["refresh_token"],
                "access_token": tokens.get("access_token", ""),
                "expires_at": self._clock() + float(tokens.get("expires_in", 3600)),
            },
        )
        self._cache.clear()

    def disconnect(self) -> None:
        tokens = self._tokens()
        if tokens and tokens.get("refresh_token"):
            try:
                self.http.post(
                    REVOKE_URL, data={"token": tokens["refresh_token"]}, timeout=15.0
                )
            except Exception:  # noqa: BLE001 - still remove locally
                logger.debug("Token revoke failed", exc_info=True)
        self._store.delete(SECRET_NAME)
        self._cache.clear()

    def _access_token(self, *, force_refresh: bool = False) -> str:
        tokens = self._tokens()
        if not tokens or not tokens.get("refresh_token"):
            raise CalendarError("Google Календарь не подключён.")
        if (
            not force_refresh
            and tokens.get("access_token")
            and float(tokens.get("expires_at", 0)) - 60 > self._clock()
        ):
            return tokens["access_token"]
        response = self.http.post(
            TOKEN_URL,
            data={
                "client_id": tokens["client_id"],
                "client_secret": tokens["client_secret"],
                "refresh_token": tokens["refresh_token"],
                "grant_type": "refresh_token",
            },
            timeout=30.0,
        )
        if response.status_code != 200:
            raise CalendarError(
                "Доступ к Google Календарю истёк. Подключите заново: "
                "jarvis assistant calendar connect"
            )
        fresh = response.json()
        tokens["access_token"] = fresh["access_token"]
        tokens["expires_at"] = self._clock() + float(fresh.get("expires_in", 3600))
        self._store.set_json(SECRET_NAME, tokens)
        return tokens["access_token"]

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
        for attempt in (0, 1):
            token = self._access_token(force_refresh=attempt == 1)
            response = self.http.get(
                EVENTS_URL,
                headers={"Authorization": f"Bearer {token}"},
                params=params,
                timeout=20.0,
            )
            if response.status_code == 401 and attempt == 0:
                continue
            if response.status_code != 200:
                raise CalendarError(f"Calendar API {response.status_code}")
            return [
                event
                for event in (
                    self._event(item) for item in response.json().get("items", [])
                )
                if event is not None
            ]
        return []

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


def read_client_file(path: str | Path) -> Tuple[str, str]:
    """Client ID and secret from the JSON file Google lets you download."""
    import json

    data = json.loads(Path(path).read_text(encoding="utf-8"))
    section = data.get("installed") or data.get("web") or data
    client_id = section.get("client_id", "")
    client_secret = section.get("client_secret", "")
    if not client_id or not client_secret:
        raise CalendarError(f"В файле {path} нет client_id / client_secret.")
    return client_id, client_secret


def find_client_file(folders: List[Path]) -> Optional[Path]:
    """The newest ``client_secret_*.json`` in *folders* (e.g. Downloads)."""
    found: List[Path] = []
    for folder in folders:
        try:
            found += [p for p in folder.glob("client_secret*.json") if p.is_file()]
        except OSError:
            continue
    return max(found, key=lambda p: p.stat().st_mtime) if found else None


def _result_of(waiter: Dict[str, Any]) -> str:
    server_result = waiter.get("result") or {}
    if "code" in server_result:
        return server_result["code"]
    raise CalendarError(f"Вход не завершён: {server_result.get('error', 'нет ответа')}")


__all__ = [
    "CalendarEvent",
    "CalendarError",
    "GoogleCalendar",
    "SCOPES",
    "SETUP_HELP",
    "find_client_file",
    "read_client_file",
]
