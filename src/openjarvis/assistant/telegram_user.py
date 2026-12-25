"""Personal Telegram account for the assistant (via Telethon, MTProto).

Why Telethon and not TDLib: TDLib needs a native ``tdjson.dll`` build for
Windows and keeps its own on-disk database; Telethon is pure Python, installs
with ``uv sync`` and lets the whole session live in one string, which we keep
in the Windows Credential Manager instead of a ``.session`` file.

What Jarvis does with the account:
- reads chats with unread messages (sender, text), without marking them read;
- saves a reply as a **draft** in the chat: it appears in the input field of
  your Telegram apps, and you send it yourself;
- sends a message only if ``[assistant] telegram_allow_send`` is on, and
  even then asks every time.
It never deletes, forwards or edits messages.

Setup: ``jarvis assistant telegram connect`` (api_id/api_hash from
https://my.telegram.org → «API development tools», then the login code).
"""

from __future__ import annotations

import asyncio
import logging
import threading
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Awaitable, Callable, Dict, List, Optional, TypeVar
from zoneinfo import ZoneInfo

from openjarvis.assistant.secrets import SecretStore

logger = logging.getLogger(__name__)

SECRET_API = "telegram-api"
SECRET_SESSION = "telegram-session"

SETUP_HELP = """\
Подключение Telegram (один раз, ~5 минут):

1. Откройте https://my.telegram.org и войдите по номеру телефона (код придёт
   в Telegram).
2. «API development tools» → заполните App title: Jarvis, Short name: jarvis,
   Platform: Desktop → «Create application».
3. Появятся «App api_id» (число) и «App api_hash» (строка). Их нужно ввести
   ниже, в это окно. В чат и в файлы их не вставляйте.
4. Потом Jarvis попросит номер телефона и код, который придёт в Telegram,
   и, если он включён, облачный пароль (двухэтапная проверка).

Всё хранится в «Диспетчере учётных данных Windows». Jarvis читает сообщения,
не отмечая их прочитанными, и готовит черновики ответов. Отправляете вы сами.
Отключить: uv run jarvis assistant telegram disconnect
"""


class TelegramError(RuntimeError):
    pass


@dataclass
class TgMessage:
    sender: str
    text: str
    date: Optional[datetime] = None
    outgoing: bool = False


@dataclass
class TgChat:
    id: int
    title: str
    unread: int
    is_user: bool = False
    is_group: bool = False
    messages: List[TgMessage] = field(default_factory=list)  # oldest first


T = TypeVar("T")


def _run(factory: Callable[[], Awaitable[T]]) -> T:
    """Run a coroutine to completion in its own thread and event loop, so it
    works from the chat thread, a background thread or a click command."""
    box: Dict[str, Any] = {}

    def target() -> None:
        try:
            box["value"] = asyncio.run(factory())
        except BaseException as exc:  # noqa: BLE001 - re-raised below
            box["error"] = exc

    thread = threading.Thread(target=target, name="jarvis-telegram", daemon=True)
    thread.start()
    thread.join()
    if "error" in box:
        raise box["error"]
    return box["value"]


def _sender_name(entity: Any) -> str:
    if entity is None:
        return ""
    title = getattr(entity, "title", None)
    if title:
        return str(title)
    first = getattr(entity, "first_name", "") or ""
    last = getattr(entity, "last_name", "") or ""
    name = f"{first} {last}".strip()
    return name or (getattr(entity, "username", "") or "")


class TelethonBackend:
    """Thin async layer over Telethon; everything Telethon-specific is here."""

    def __init__(self, api_id: int, api_hash: str, session: str = "") -> None:
        from telethon import TelegramClient
        from telethon.sessions import StringSession

        self.client = TelegramClient(StringSession(session or None), api_id, api_hash)

    async def __aenter__(self) -> "TelethonBackend":
        await self.client.connect()
        return self

    async def __aexit__(self, *exc: Any) -> None:
        await self.client.disconnect()

    def session_string(self) -> str:
        return self.client.session.save()

    async def authorized(self) -> bool:
        return await self.client.is_user_authorized()

    async def login(
        self,
        phone: Callable[[], str],
        code: Callable[[], str],
        password: Callable[[], str],
    ) -> str:
        await self.client.start(phone=phone, code_callback=code, password=password)
        me = await self.client.get_me()
        return _sender_name(me)

    async def unread_chats(
        self, limit: int, per_chat: int, include_muted: bool, include_bots: bool = False
    ) -> List[TgChat]:
        chats: List[TgChat] = []
        async for dialog in self.client.iter_dialogs(limit=100, archived=False):
            if dialog.unread_count <= 0 or skip_dialog(
                dialog, include_muted=include_muted, include_bots=include_bots
            ):
                continue
            count = min(dialog.unread_count, per_chat)
            messages = await self.client.get_messages(dialog.entity, limit=count)
            items = []
            for msg in reversed(list(messages)):
                sender = _sender_name(getattr(msg, "sender", None)) or dialog.name
                text = msg.message or ("[вложение]" if msg.media else "")
                items.append(TgMessage(sender, text, msg.date, bool(msg.out)))
            chats.append(
                TgChat(
                    dialog.id,
                    dialog.name,
                    dialog.unread_count,
                    bool(dialog.is_user),
                    bool(dialog.is_group),
                    items,
                )
            )
            if len(chats) >= limit:
                break
        return chats

    async def _entity(self, chat_id: int) -> Any:
        # A string session keeps no entity cache: load the dialogs first.
        await self.client.get_dialogs(limit=200)
        return await self.client.get_input_entity(chat_id)

    async def list_chats(self, limit: int) -> List[TgChat]:
        chats = []
        async for dialog in self.client.iter_dialogs(limit=limit, archived=False):
            if dialog.is_channel and not dialog.is_group:
                continue
            chats.append(
                TgChat(
                    dialog.id,
                    dialog.name or "",
                    dialog.unread_count,
                    bool(dialog.is_user),
                    bool(dialog.is_group),
                )
            )
        return chats

    async def history(self, chat_id: int, limit: int) -> List[TgMessage]:
        entity = await self._entity(chat_id)
        messages = await self.client.get_messages(entity, limit=limit)
        out = []
        for msg in reversed(list(messages)):
            sender = "Вы" if msg.out else _sender_name(getattr(msg, "sender", None))
            out.append(TgMessage(sender, msg.message or "", msg.date, bool(msg.out)))
        return out

    async def save_draft(self, chat_id: int, text: str) -> None:
        from telethon.tl.functions.messages import SaveDraftRequest

        entity = await self._entity(chat_id)
        await self.client(SaveDraftRequest(peer=entity, message=text))

    async def send(self, chat_id: int, text: str) -> None:
        entity = await self._entity(chat_id)
        await self.client.send_message(entity, text)

    async def send_saved(self, text: str) -> None:
        await self.client.send_message("me", text)  # «Избранное»: only you


def _forms(text: str) -> List[str]:
    from openjarvis.tools import _windows_apps as wa

    norm = wa.normalize(text)
    stem = wa._stem_phrase(norm)
    forms = {stem, wa.transliterate(stem)}
    return [f for f in forms if f]


def name_matches(spoken: str, title: str) -> bool:
    """ "ане" ~ "Аня", "маме" ~ "Мама ❤️", "арсену" ~ "Arsen Ts"."""
    spoken_forms = _forms(spoken)
    for title_form in _forms(title):
        words = title_form.split()
        for form in spoken_forms:
            if form == title_form or (words and form == words[0]):
                return True
            if len(form) >= 4 and title_form.startswith(form):
                return True
    return False


def skip_dialog(
    dialog: Any,
    *,
    include_muted: bool = False,
    include_bots: bool = False,
    now: Optional[datetime] = None,
) -> bool:
    """Leave out broadcast channels, bots (they are mostly ads and
    notifications) and muted chats, unless asked to include them."""
    if dialog.is_channel and not dialog.is_group:
        return True
    if not include_bots and getattr(dialog.entity, "bot", False):
        return True
    if not include_muted:
        settings = getattr(dialog.dialog, "notify_settings", None)
        until = getattr(settings, "mute_until", None)
        if isinstance(until, datetime):
            current = now or datetime.now(timezone.utc)
            if until.tzinfo is None:
                until = until.replace(tzinfo=timezone.utc)
            if until > current:
                return True
        elif until:  # an int timestamp in older layers
            return True
    return False


BackendFactory = Callable[[int, str, str], Any]


class TelegramUser:
    """Synchronous facade: secrets, connection per call, friendly errors."""

    def __init__(
        self,
        store: Optional[SecretStore] = None,
        *,
        backend_factory: Optional[BackendFactory] = None,
        tz: str | ZoneInfo = "Asia/Yerevan",
    ) -> None:
        self._store = store or SecretStore()
        self._factory = backend_factory or TelethonBackend
        self.tz = tz if isinstance(tz, ZoneInfo) else ZoneInfo(tz)
        self.last_error: Optional[str] = None
        self.include_bots = False  # [assistant] telegram_include_bots

    # -- secrets ---------------------------------------------------------

    def _api(self) -> Optional[Dict[str, Any]]:
        try:
            return self._store.get_json(SECRET_API)
        except Exception as exc:  # noqa: BLE001
            self.last_error = str(exc)
            return None

    def _session(self) -> str:
        try:
            return self._store.get(SECRET_SESSION) or ""
        except Exception as exc:  # noqa: BLE001
            self.last_error = str(exc)
            return ""

    @property
    def connected(self) -> bool:
        return bool(self._api() and self._session())

    def _backend(self):
        api = self._api()
        session = self._session()
        if not api or not session:
            raise TelegramError(
                "Telegram не подключён. Выполните: jarvis assistant telegram connect"
            )
        return self._factory(int(api["api_id"]), api["api_hash"], session)

    def _call(self, method: str, *args: Any) -> Any:
        backend = self._backend()

        async def go():
            async with backend as client:
                if not await client.authorized():
                    raise TelegramError(
                        "Вход в Telegram больше не действует (сеанс завершён в "
                        "настройках Telegram). Подключите заново: "
                        "jarvis assistant telegram connect"
                    )
                return await getattr(client, method)(*args)

        try:
            return _run(go)
        except TelegramError:
            raise
        except ImportError as exc:
            raise TelegramError(
                "Не установлен Telethon: uv sync --extra desktop --extra assistant"
            ) from exc
        except Exception as exc:  # noqa: BLE001 - network, flood wait...
            logger.warning("Telegram request failed: %s", exc)
            raise TelegramError(f"Telegram недоступен: {exc}") from exc

    # -- connection ------------------------------------------------------

    def connect(
        self,
        api_id: int,
        api_hash: str,
        *,
        phone: Callable[[], str],
        code: Callable[[], str],
        password: Callable[[], str],
    ) -> str:
        """Log in and store the session. Returns the account's name."""
        backend = self._factory(int(api_id), api_hash, "")

        async def go():
            async with backend as client:
                name = await client.login(phone, code, password)
                return name, client.session_string()

        name, session = _run(go)
        self._store.set_json(SECRET_API, {"api_id": int(api_id), "api_hash": api_hash})
        self._store.set(SECRET_SESSION, session)
        return name

    def disconnect(self) -> None:
        """Forget the session locally. (To end it on Telegram's side too:
        Settings → Devices → end the "Jarvis" session.)"""
        self._store.delete(SECRET_SESSION)
        self._store.delete(SECRET_API)

    # -- reading and replying -------------------------------------------

    def unread(
        self,
        limit: int = 10,
        per_chat: int = 5,
        include_muted: bool = False,
        include_bots: Optional[bool] = None,
    ) -> List[TgChat]:
        bots = self.include_bots if include_bots is None else include_bots
        return self._call("unread_chats", limit, per_chat, include_muted, bots)

    def find_chat(
        self, name: str, among: Optional[List[TgChat]] = None
    ) -> Optional[TgChat]:
        """The chat whose title matches a spoken name ("ане" → "Аня")."""
        for chat in among or []:
            if name_matches(name, chat.title):
                return chat
        for chat in self._call("list_chats", 200):
            if name_matches(name, chat.title):
                return chat
        return None

    def history(self, chat_id: int, limit: int = 10) -> List[TgMessage]:
        return self._call("history", chat_id, limit)

    def save_draft(self, chat_id: int, text: str) -> None:
        self._call("save_draft", chat_id, text)

    def send(self, chat_id: int, text: str) -> None:
        """Send *text*. The router calls this only when sending is enabled in
        the settings and the user confirmed this very message."""
        self._call("send", chat_id, text)

    def send_saved(self, text: str) -> None:
        """Put *text* into your own «Избранное» (Saved Messages); nobody else
        sees it. The router asks first."""
        self._call("send_saved", text)


__all__ = [
    "SETUP_HELP",
    "TelegramError",
    "TelegramUser",
    "TelethonBackend",
    "TgChat",
    "TgMessage",
    "name_matches",
    "skip_dialog",
]
