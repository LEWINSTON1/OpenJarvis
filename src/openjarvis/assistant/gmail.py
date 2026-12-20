"""Gmail for the assistant: new letters, short summaries, reply drafts.

Scopes (nothing else is asked for):
- ``gmail.readonly`` — read letters; Jarvis cannot delete, archive or mark
  them read, so reading in Jarvis leaves them unread in Gmail;
- ``gmail.compose`` — create drafts. Google bundles "send" into this scope,
  so Jarvis itself refuses to send unless ``[assistant] mail_allow_send`` is
  on, and even then asks every time (see ``CommandRouter``).

Tokens live in the Windows Credential Manager (secret ``google-gmail``).
"""

from __future__ import annotations

import base64
import html
import logging
import re
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from email.message import EmailMessage
from email.utils import parseaddr, parsedate_to_datetime
from typing import Any, Callable, Dict, List, Optional
from zoneinfo import ZoneInfo

from openjarvis.assistant.google_auth import GoogleAccount, GoogleAuthError, Http
from openjarvis.assistant.secrets import SecretStore

logger = logging.getLogger(__name__)

SCOPES = [
    "https://www.googleapis.com/auth/gmail.readonly",
    "https://www.googleapis.com/auth/gmail.compose",
]
SECRET_NAME = "google-gmail"
API = "https://gmail.googleapis.com/gmail/v1/users/me"
UNREAD_QUERY = "is:unread in:inbox newer_than:7d"
BODY_LIMIT = 6000

SETUP_HELP = """\
Подключение Gmail (один раз, ~3 минуты; проект Google Cloud тот же, что для календаря):

1. Откройте https://console.cloud.google.com/apis/library/gmail.googleapis.com
   (вверху должен быть выбран ваш проект «Jarvis») и нажмите «Enable».
2. Выполните: uv run jarvis assistant mail connect
   Если календарь уже подключён, ключи возьмутся из хранилища; иначе Jarvis
   найдёт файл client_secret_….json в «Загрузках», как для календаря.
3. В браузере войдите в Google и разрешите оба пункта: «просмотр писем» и
   «создание черновиков».

Jarvis читает письма и готовит черновики ответов. Он не удаляет и не
архивирует письма и не отмечает их прочитанными. Отправлять сам он не будет:
черновик вы отправляете в Gmail. Отключить: uv run jarvis assistant mail disconnect
"""


class MailError(GoogleAuthError):
    pass


@dataclass
class MailMessage:
    id: str
    thread_id: str
    sender_name: str
    sender_email: str
    subject: str
    snippet: str
    date: Optional[datetime] = None
    body: str = ""
    message_id: str = ""
    references: str = ""

    @property
    def sender(self) -> str:
        return self.sender_name or self.sender_email or "неизвестного отправителя"


def _header(headers: List[Dict[str, str]], name: str) -> str:
    for item in headers or []:
        if item.get("name", "").lower() == name.lower():
            return item.get("value", "")
    return ""


def _decode(data: str) -> str:
    raw = base64.urlsafe_b64decode(data + "=" * (-len(data) % 4))
    return raw.decode("utf-8", errors="replace")


_TAGS = re.compile(r"<(script|style)\b.*?</\1>|<[^>]+>", re.S | re.I)


def html_to_text(text: str) -> str:
    text = re.sub(r"<br\s*/?>|</p>|</div>", "\n", text, flags=re.I)
    text = html.unescape(_TAGS.sub(" ", text))
    lines = [" ".join(line.split()) for line in text.splitlines()]
    return "\n".join(line for line in lines if line)


def extract_text(payload: Dict[str, Any]) -> str:
    """Plain text of a Gmail message payload (prefers text/plain)."""
    plain: List[str] = []
    rich: List[str] = []

    def walk(part: Dict[str, Any]) -> None:
        mime = part.get("mimeType", "")
        data = (part.get("body") or {}).get("data")
        if data and mime == "text/plain":
            plain.append(_decode(data))
        elif data and mime == "text/html":
            rich.append(html_to_text(_decode(data)))
        for child in part.get("parts") or []:
            walk(child)

    walk(payload or {})
    text = "\n".join(plain) if plain else "\n".join(rich)
    # Drop the quoted history of a reply ("> ..." lines).
    lines = [line for line in text.splitlines() if not line.lstrip().startswith(">")]
    return "\n".join(lines).strip()[:BODY_LIMIT]


def build_reply(original: MailMessage, body: str, my_address: str = "") -> str:
    """RFC 2822 reply to *original*, base64url-encoded for the Gmail API."""
    message = EmailMessage()
    message["To"] = (
        f"{original.sender_name} <{original.sender_email}>"
        if original.sender_name
        else original.sender_email
    )
    if my_address:
        message["From"] = my_address
    subject = original.subject or ""
    if not subject.lower().startswith("re:"):
        subject = f"Re: {subject}".strip()
    message["Subject"] = subject
    if original.message_id:
        message["In-Reply-To"] = original.message_id
        message["References"] = f"{original.references} {original.message_id}".strip()
    message.set_content(body)
    return base64.urlsafe_b64encode(message.as_bytes()).decode()


class Gmail(GoogleAccount):
    SCOPES = SCOPES
    SECRET_NAME = SECRET_NAME
    LABEL = "Gmail"
    CONNECT_COMMAND = "jarvis assistant mail connect"
    ERROR = MailError

    def __init__(
        self,
        store: Optional[SecretStore] = None,
        *,
        http: Optional[Http] = None,
        tz: str | ZoneInfo = "Asia/Yerevan",
        clock: Callable[[], float] = time.time,
    ) -> None:
        super().__init__(store, http=http, clock=clock)
        self.tz = tz if isinstance(tz, ZoneInfo) else ZoneInfo(tz)

    def _get(self, path: str, params: Any = None) -> Dict[str, Any]:
        response = self._request("get", f"{API}/{path}", params=params or {})
        if response.status_code == 403:
            raise MailError(
                "Gmail API выключен в проекте Google Cloud. Включите его: "
                "https://console.cloud.google.com/apis/library/gmail.googleapis.com"
            )
        if response.status_code != 200:
            raise MailError(f"Gmail API {response.status_code}")
        return response.json()

    def _post(self, path: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        response = self._request("post", f"{API}/{path}", json=payload)
        if response.status_code not in (200, 201):
            raise MailError(f"Gmail API {response.status_code}")
        return response.json()

    def _message(self, item: Dict[str, Any], *, with_body: bool) -> MailMessage:
        payload = item.get("payload") or {}
        headers = payload.get("headers") or []
        name, email = parseaddr(_header(headers, "From"))
        date: Optional[datetime] = None
        try:
            if item.get("internalDate"):
                date = datetime.fromtimestamp(
                    int(item["internalDate"]) / 1000, timezone.utc
                ).astimezone(self.tz)
            elif _header(headers, "Date"):
                date = parsedate_to_datetime(_header(headers, "Date")).astimezone(
                    self.tz
                )
        except (ValueError, TypeError):
            date = None
        return MailMessage(
            id=item.get("id", ""),
            thread_id=item.get("threadId", ""),
            sender_name=name.strip('"'),
            sender_email=email,
            subject=_header(headers, "Subject") or "(без темы)",
            snippet=html.unescape(item.get("snippet", "")),
            date=date,
            body=extract_text(payload) if with_body else "",
            message_id=_header(headers, "Message-ID") or _header(headers, "Message-Id"),
            references=_header(headers, "References"),
        )

    def unread(self, limit: int = 10, query: str = UNREAD_QUERY) -> List[MailMessage]:
        """Unread letters in the inbox, newest first (headers + snippet)."""
        listing = self._get("messages", {"q": query, "maxResults": limit})
        letters: List[MailMessage] = []
        for ref in listing.get("messages") or []:
            item = self._get(
                f"messages/{ref['id']}",
                [
                    ("format", "metadata"),
                    ("metadataHeaders", "From"),
                    ("metadataHeaders", "Subject"),
                    ("metadataHeaders", "Date"),
                    ("metadataHeaders", "Message-ID"),
                    ("metadataHeaders", "References"),
                ],
            )
            letters.append(self._message(item, with_body=False))
        return letters

    def message(self, message_id: str) -> MailMessage:
        """One letter with its text."""
        item = self._get(f"messages/{message_id}", {"format": "full"})
        return self._message(item, with_body=True)

    def my_address(self) -> str:
        try:
            return self._get("profile").get("emailAddress", "")
        except MailError:
            return ""

    def create_draft(self, original: MailMessage, body: str) -> str:
        """Save a reply as a Gmail draft (not sent). Returns the draft id."""
        raw = build_reply(original, body, self.my_address())
        message: Dict[str, Any] = {"raw": raw}
        if original.thread_id:
            message["threadId"] = original.thread_id
        return self._post("drafts", {"message": message}).get("id", "")

    def send_draft(self, draft_id: str) -> None:
        """Send a draft. The router calls this only when sending is enabled
        in the settings and the user confirmed this very letter."""
        self._post("drafts/send", {"id": draft_id})


__all__ = [
    "Gmail",
    "MailError",
    "MailMessage",
    "SCOPES",
    "SETUP_HELP",
    "build_reply",
    "extract_text",
    "html_to_text",
]
