"""Google sign-in shared by the assistant's Google services (OAuth 2.0).

One "Desktop app" OAuth client in Google Cloud serves every service; each
service asks for its own narrow scopes and keeps its own tokens:

- Google Calendar: ``calendar.readonly`` (secret ``google-calendar``);
- Gmail: ``gmail.readonly`` + ``gmail.compose`` (secret ``google-gmail``).

Security:
- PKCE and a random ``state`` protect the local sign-in redirect;
- the client secret, refresh token and access token are kept in the Windows
  Credential Manager (:mod:`openjarvis.assistant.secrets`), never in a file;
- ``disconnect`` revokes the token at Google and removes it locally.
"""

from __future__ import annotations

import base64
import hashlib
import json
import logging
import secrets as _random
import threading
import time
import urllib.parse
import webbrowser
from pathlib import Path
from typing import Any, Callable, ClassVar, Dict, List, Optional, Tuple

from openjarvis.assistant.secrets import SecretStore

logger = logging.getLogger(__name__)

AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
REVOKE_URL = "https://oauth2.googleapis.com/revoke"

Http = Any  # httpx-like: .get(url, headers=, params=, timeout=), .post(url, ...)


class GoogleAuthError(RuntimeError):
    pass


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


def _wait_for_code(
    state: str,
    port: int = 0,
    timeout: int = 180,
    label: str = "Google",
) -> Dict[str, Any]:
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
                f"Готово. Jarvis подключён к {label}, вкладку можно закрыть."
                if ok
                else f"Не удалось подключить {label}. Вернитесь в окно Jarvis."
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


def _result_of(waiter: Dict[str, Any], error: type = GoogleAuthError) -> str:
    server_result = waiter.get("result") or {}
    if "code" in server_result:
        return server_result["code"]
    raise error(f"Вход не завершён: {server_result.get('error', 'нет ответа')}")


def read_client_file(path: str | Path) -> Tuple[str, str]:
    """Client ID and secret from the JSON file Google lets you download."""
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    section = data.get("installed") or data.get("web") or data
    client_id = section.get("client_id", "")
    client_secret = section.get("client_secret", "")
    if not client_id or not client_secret:
        raise GoogleAuthError(f"В файле {path} нет client_id / client_secret.")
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


class GoogleAccount:
    """Sign-in, token storage and authorised requests for one Google service.

    Subclasses set :attr:`SCOPES`, :attr:`SECRET_NAME`, :attr:`LABEL` and
    :attr:`ERROR`.
    """

    SCOPES: ClassVar[List[str]] = []
    SECRET_NAME: ClassVar[str] = ""
    LABEL: ClassVar[str] = "Google"
    CONNECT_COMMAND: ClassVar[str] = ""
    ERROR: ClassVar[type] = GoogleAuthError

    # Other services whose stored client ID/secret may be reused, so the
    # user signs in once per service without downloading the file again.
    SIBLING_SECRETS: ClassVar[Tuple[str, ...]] = ("google-calendar", "google-gmail")

    def __init__(
        self,
        store: Optional[SecretStore] = None,
        *,
        http: Optional[Http] = None,
        clock: Callable[[], float] = time.time,
    ) -> None:
        self._store = store or SecretStore()
        self._http = http
        self._clock = clock
        self.last_error: Optional[str] = None

    @property
    def http(self):
        if self._http is None:
            self._http = _default_http()
        return self._http

    # -- connection ------------------------------------------------------

    def _tokens(self) -> Optional[Dict[str, Any]]:
        try:
            return self._store.get_json(self.SECRET_NAME)
        except Exception as exc:  # noqa: BLE001 - no keyring, corrupt entry
            self.last_error = str(exc)
            return None

    @property
    def connected(self) -> bool:
        tokens = self._tokens()
        return bool(tokens and tokens.get("refresh_token"))

    def known_client(self) -> Optional[Tuple[str, str]]:
        """Client ID/secret already stored for this or a sibling service."""
        for name in (self.SECRET_NAME, *self.SIBLING_SECRETS):
            try:
                data = self._store.get_json(name)
            except Exception:  # noqa: BLE001
                continue
            if data and data.get("client_id") and data.get("client_secret"):
                return data["client_id"], data["client_secret"]
        return None

    def connect(
        self,
        client_id: str,
        client_secret: str,
        *,
        open_browser: Callable[[str], Any] = webbrowser.open,
        wait_for_code: Optional[Callable[..., Any]] = None,
    ) -> None:
        """Run the browser sign-in and store the tokens securely."""
        state = _random.token_urlsafe(24)
        verifier, challenge = _pkce()
        if wait_for_code is None:
            waiter = _wait_for_code(state, label=self.LABEL)
        else:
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
                    "scope": " ".join(self.SCOPES),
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
        code = _result_of(waiter, self.ERROR)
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
            raise self.ERROR(f"Google отклонил вход: {response.text[:200]}")
        tokens = response.json()
        if not tokens.get("refresh_token"):
            raise self.ERROR("Google не выдал refresh token; попробуйте ещё раз.")
        granted = set(str(tokens.get("scope", " ".join(self.SCOPES))).split())
        missing = [s for s in self.SCOPES if s not in granted]
        if missing:
            raise self.ERROR(
                "В окне Google разрешены не все пункты. Подключите заново и "
                "поставьте все галочки."
            )
        self._store.set_json(
            self.SECRET_NAME,
            {
                "client_id": client_id,
                "client_secret": client_secret,
                "refresh_token": tokens["refresh_token"],
                "access_token": tokens.get("access_token", ""),
                "expires_at": self._clock() + float(tokens.get("expires_in", 3600)),
            },
        )
        self._on_connected()

    def _on_connected(self) -> None:
        """Hook for subclasses (drop caches)."""

    def disconnect(self) -> None:
        tokens = self._tokens()
        if tokens and tokens.get("refresh_token"):
            try:
                self.http.post(
                    REVOKE_URL, data={"token": tokens["refresh_token"]}, timeout=15.0
                )
            except Exception:  # noqa: BLE001 - still remove locally
                logger.debug("Token revoke failed", exc_info=True)
        self._store.delete(self.SECRET_NAME)
        self._on_connected()

    def _access_token(self, *, force_refresh: bool = False) -> str:
        tokens = self._tokens()
        if not tokens or not tokens.get("refresh_token"):
            raise self.ERROR(f"{self.LABEL} не подключён.")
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
            raise self.ERROR(
                f"Доступ к {self.LABEL} истёк. Подключите заново: "
                f"{self.CONNECT_COMMAND}"
            )
        fresh = response.json()
        tokens["access_token"] = fresh["access_token"]
        tokens["expires_at"] = self._clock() + float(fresh.get("expires_in", 3600))
        self._store.set_json(self.SECRET_NAME, tokens)
        return tokens["access_token"]

    def _request(self, method: str, url: str, **kwargs: Any):
        """Authorised request; refreshes the token once on 401."""
        response = None
        for attempt in (0, 1):
            token = self._access_token(force_refresh=attempt == 1)
            headers = {"Authorization": f"Bearer {token}"}
            call = getattr(self.http, method)
            response = call(url, headers=headers, timeout=20.0, **kwargs)
            if response.status_code == 401 and attempt == 0:
                continue
            return response
        return response


__all__ = [
    "AUTH_URL",
    "GoogleAccount",
    "GoogleAuthError",
    "REVOKE_URL",
    "TOKEN_URL",
    "find_client_file",
    "read_client_file",
]
