"""Stage 4: Gmail and Telegram — reading, summaries, drafts, confirmations."""

from __future__ import annotations

import base64
import email
import email.policy
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List

import pytest

from openjarvis.assistant.comms_watch import CommsWatcher
from openjarvis.assistant.gmail import (
    Gmail,
    MailError,
    MailMessage,
    build_reply,
    extract_text,
)
from openjarvis.assistant.intents import parse
from openjarvis.assistant.secrets import SecretStore
from openjarvis.assistant.telegram_user import (
    SECRET_API,
    SECRET_SESSION,
    TelegramUser,
    TgChat,
    TgMessage,
    name_matches,
)

from .test_router import make_router
from .test_scheduler import MemoryKeyring, Response


@pytest.fixture(autouse=True)
def _no_network(monkeypatch):
    import httpx

    def blocked(*a, **k):
        raise AssertionError("network used in test")

    monkeypatch.setattr(httpx, "get", blocked)
    monkeypatch.setattr(httpx, "post", blocked)


# -- intents -------------------------------------------------------------------


@pytest.mark.parametrize(
    "text,name,args",
    [
        ("проверь почту", "mail_check", {}),
        ("Джарвис, есть новые письма?", "mail_check", {}),
        ("что на почте", "mail_check", {}),
        ("прочитай второе письмо", "mail_read", {"n": 2, "who": None}),
        ("прочитай письмо от ани", "mail_read", {"n": None, "who": "ани"}),
        ("кратко письмо 1", "mail_summary", {"n": 1, "who": None}),
        (
            "ответь на письмо 2 спасибо, буду в пять",
            "mail_reply",
            {"n": 2, "body": "спасибо буду в пять"},
        ),
        ("подготовь ответ на первое письмо", "mail_reply", {"n": 1, "body": None}),
        ("проверь телеграм", "tg_check", {}),
        ("кто мне писал", "tg_check", {}),
        ("что пишет мама", "tg_read", {"n": None, "who": "мама"}),
        ("прочитай чат 2", "tg_read", {"n": 2, "who": None}),
        ("о чем пишут в чате 1", "tg_summary", {"n": 1, "who": None}),
        (
            "ответь ане в телеграме буду через час",
            "tg_reply",
            {"n": None, "who": "ане", "body": "буду через час"},
        ),
        ("подготовь ответ в чат 2", "tg_reply", {"n": 2, "who": None, "body": None}),
    ],
)
def test_comms_phrases(text, name, args):
    intent = parse(text)
    assert intent is not None and intent.name == name
    assert intent.args == args


def test_open_mail_still_opens_the_site():
    assert parse("открой почту").name == "open"
    assert parse("открой телеграм").name == "open"


def test_name_matching():
    assert name_matches("ане", "Аня")
    assert name_matches("маме", "Мама ❤️")
    assert name_matches("арсену", "Arsen Ts")
    assert not name_matches("ане", "Андрей")


# -- Gmail ---------------------------------------------------------------------


def _b64(text: str) -> str:
    return base64.urlsafe_b64encode(text.encode()).decode().rstrip("=")


LETTER = {
    "id": "m1",
    "threadId": "t1",
    "internalDate": "1797760800000",  # 2026-12-20 10:00 UTC
    "snippet": "Привет! Встречаемся завтра?",
    "payload": {
        "mimeType": "multipart/alternative",
        "headers": [
            {"name": "From", "value": '"Аня Петрова" <anya@example.com>'},
            {"name": "Subject", "value": "Встреча"},
            {"name": "Message-ID", "value": "<abc@example.com>"},
        ],
        "parts": [
            {
                "mimeType": "text/plain",
                "body": {"data": _b64("Привет! Встречаемся завтра в 15:00?\n> old")},
            },
            {"mimeType": "text/html", "body": {"data": _b64("<b>html</b>")}},
        ],
    },
}


class FakeGmailHttp:
    def __init__(self, status: int = 200) -> None:
        self.status = status
        self.gets: List[str] = []
        self.posts: List[Dict[str, Any]] = []

    def get(self, url, headers=None, params=None, timeout=None):
        self.gets.append(url)
        if self.status != 200:
            return Response(self.status, {})
        if url.endswith("/messages"):
            return Response(200, {"messages": [{"id": "m1"}]})
        if url.endswith("/profile"):
            return Response(200, {"emailAddress": "me@example.com"})
        return Response(200, LETTER)

    def post(self, url, data=None, json=None, headers=None, timeout=None):
        self.posts.append({"url": url, "data": data, "json": json})
        if "oauth2" in url:
            return Response(200, {"access_token": "A", "expires_in": 3600})
        return Response(200, {"id": "d1"})


def connected_gmail(http=None) -> Gmail:
    store = SecretStore(MemoryKeyring())
    store.set_json(
        "google-gmail",
        {
            "client_id": "cid",
            "client_secret": "s",
            "refresh_token": "R",
            "access_token": "A",
            "expires_at": 10**12,
        },
    )
    return Gmail(store, http=http or FakeGmailHttp())


def test_gmail_reads_unread_and_body():
    mail = connected_gmail()
    letters = mail.unread()
    assert [(m.sender, m.subject) for m in letters] == [("Аня Петрова", "Встреча")]
    assert letters[0].date.hour == 14  # 10:00 UTC -> 14:00 Yerevan
    full = mail.message("m1")
    assert full.body == "Привет! Встречаемся завтра в 15:00?"  # quote dropped


def test_gmail_disabled_api_explains_how_to_enable():
    mail = connected_gmail(FakeGmailHttp(status=403))
    with pytest.raises(MailError, match="gmail.googleapis.com"):
        mail.unread()


def test_reply_is_threaded_and_addressed():
    original = MailMessage(
        "m1", "t1", "Аня", "anya@example.com", "Встреча", "", message_id="<abc@x>"
    )
    raw = base64.urlsafe_b64decode(build_reply(original, "Да, буду.", "me@x.com"))
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    assert msg["Subject"] == "Re: Встреча"
    assert "anya@example.com" in msg["To"]
    assert msg["In-Reply-To"] == "<abc@x>"
    assert "Да, буду." in msg.get_content()


def test_html_only_letter():
    payload = {"mimeType": "text/html", "body": {"data": _b64("<p>Счёт</p><p>№5</p>")}}
    assert extract_text(payload) == "Счёт\n№5"


def test_mail_connect_reuses_calendar_keys_and_checks_scopes():
    store = SecretStore(MemoryKeyring())
    store.set_json(
        "google-calendar",
        {"client_id": "CID", "client_secret": "SEC", "refresh_token": "R"},
    )
    http = FakeGmailHttp()
    mail = Gmail(store, http=http)
    assert mail.known_client() == ("CID", "SEC")

    def token_post(url, data=None, timeout=None, **kw):
        # the user unticked "create drafts" in Google's consent screen
        return Response(
            200,
            {
                "access_token": "A",
                "refresh_token": "R2",
                "scope": "https://www.googleapis.com/auth/gmail.readonly",
            },
        )

    http.post = token_post
    with pytest.raises(MailError, match="не все пункты"):
        mail.connect(
            "CID",
            "SEC",
            open_browser=lambda url: None,
            wait_for_code=lambda state: {
                "redirect": "http://x/",
                "result": {"code": "C"},
            },
        )
    assert not mail.connected


# -- router: mail ----------------------------------------------------------------


class FakeMail:
    connected = True

    def __init__(self) -> None:
        self.drafts: List[tuple] = []
        self.sent: List[str] = []
        self.letters = [
            MailMessage("m1", "t1", "Аня", "anya@x.com", "Встреча", "Завтра?"),
            MailMessage("m2", "t2", "", "bank@x.com", "Выписка", "Ваша выписка"),
        ]

    def unread(self, limit=10):
        return list(self.letters)

    def message(self, message_id):
        letter = next(m for m in self.letters if m.id == message_id)
        letter.body = f"Текст письма {message_id}"
        return letter

    def create_draft(self, original, body):
        self.drafts.append((original.id, body))
        return "d1"

    def send_draft(self, draft_id):
        self.sent.append(draft_id)


def mail_router(tmp_path: Path, answers=None, allow_send=False):
    env = make_router(tmp_path, answers)
    env.router.mail = FakeMail()
    env.router.mail_allow_send = allow_send
    env.router.complete = lambda system, user: "Аня спрашивает про встречу завтра."
    return env


def test_mail_check_read_summary(tmp_path: Path):
    env = mail_router(tmp_path)
    reply = env.router.handle("проверь почту")
    assert reply.startswith("2 новых письма: 1) от Аня — «Встреча»; 2) от bank@x.com")
    assert "Текст письма m2" in env.router.handle("прочитай второе письмо")
    assert env.router.handle("кратко письмо 1") == (
        "Письмо от Аня: Аня спрашивает про встречу завтра."
    )
    assert "Текст письма m1" in env.router.handle("прочитай письмо от ани")


def test_mail_reply_saved_as_draft_never_sent_by_default(tmp_path: Path):
    env = mail_router(tmp_path, answers=["да"])
    reply = env.router.handle("ответь на письмо 1 буду в пять")
    assert env.router.mail.drafts == [("m1", "Буду в пять")]
    assert env.router.mail.sent == []
    assert "Черновик сохранён в Gmail" in reply
    assert "«Буду в пять»" in env.asked[0]


def test_mail_reply_declined_creates_nothing(tmp_path: Path):
    env = mail_router(tmp_path, answers=["нет"])
    assert env.router.handle("ответь на письмо 1 ок") == "Хорошо, не буду."
    assert env.router.mail.drafts == []


def test_mail_send_needs_setting_and_its_own_yes(tmp_path: Path):
    env = mail_router(tmp_path, answers=["да", "нет"], allow_send=True)
    reply = env.router.handle("ответь на письмо 1 ок")
    assert env.router.mail.drafts and env.router.mail.sent == []
    assert "Черновик остался" in reply
    env = mail_router(tmp_path / "b", answers=["да", "да"], allow_send=True)
    assert env.router.handle("ответь на письмо 1 ок") == "Письмо отправлено: Аня."
    assert env.router.mail.sent == ["d1"]
    rows = env.db.query(
        "SELECT action, level FROM action_log WHERE action LIKE 'mail_%'"
    )
    assert ("mail_send", "dangerous") in [(r["action"], r["level"]) for r in rows]


def test_mail_reply_text_from_model(tmp_path: Path):
    env = mail_router(tmp_path, answers=["да"])
    env.router.complete = lambda system, user: "Ответ: Спасибо, буду!"
    env.router.handle("подготовь ответ на первое письмо")
    assert env.router.mail.drafts == [("m1", "Спасибо, буду!")]


def test_mail_not_connected(tmp_path: Path):
    env = make_router(tmp_path)
    assert "jarvis assistant mail connect" in env.router.handle("проверь почту")


# -- Telegram ------------------------------------------------------------------


class FakeBackend:
    """Async backend double shared by the TelegramUser tests."""

    chats = [
        TgChat(
            101,
            "Аня",
            2,
            True,
            False,
            [
                TgMessage(
                    "Аня", "Привет", datetime(2026, 12, 20, 9, tzinfo=timezone.utc)
                )
            ],
        ),
        TgChat(
            202,
            "Работа",
            1,
            False,
            True,
            [
                TgMessage(
                    "Сергей",
                    "Созвон в 5",
                    datetime(2026, 12, 20, 9, tzinfo=timezone.utc),
                )
            ],
        ),
    ]
    log: List[tuple] = []

    def __init__(self, api_id, api_hash, session):
        self.session = session

    async def __aenter__(self):
        return self

    async def __aexit__(self, *exc):
        return None

    async def authorized(self):
        return True

    async def login(self, phone, code, password):
        assert phone() == "+37400000000" and code() == "12345"
        return "Арсен"

    def session_string(self):
        return "SESSION"

    async def unread_chats(self, limit, per_chat, include_muted, include_bots=False):
        return list(self.chats)

    async def list_chats(self, limit):
        return [
            TgChat(c.id, c.title, c.unread, c.is_user, c.is_group) for c in self.chats
        ]

    async def history(self, chat_id, limit):
        chat = next(c for c in self.chats if c.id == chat_id)
        return list(chat.messages)

    async def save_draft(self, chat_id, text):
        FakeBackend.log.append(("draft", chat_id, text))

    async def send(self, chat_id, text):
        FakeBackend.log.append(("send", chat_id, text))


def telegram_user() -> TelegramUser:
    store = SecretStore(MemoryKeyring())
    tg = TelegramUser(store, backend_factory=FakeBackend)
    name = tg.connect(
        12345, "hash", phone=lambda: "+37400000000", code=lambda: "12345",
        password=lambda: "",
    )  # fmt: skip
    assert name == "Арсен"
    return tg


def test_telegram_connect_stores_session_in_credential_store():
    store = SecretStore(MemoryKeyring())
    tg = TelegramUser(store, backend_factory=FakeBackend)
    assert not tg.connected
    tg.connect(1, "h", phone=lambda: "+37400000000", code=lambda: "12345",
               password=lambda: "")  # fmt: skip
    assert tg.connected
    assert store.get(SECRET_SESSION) == "SESSION"
    assert store.get_json(SECRET_API) == {"api_id": 1, "api_hash": "h"}
    tg.disconnect()
    assert not tg.connected


def tg_router(tmp_path: Path, answers=None, allow_send=False):
    FakeBackend.log = []
    env = make_router(tmp_path, answers)
    env.router.telegram = telegram_user()
    env.router.telegram_allow_send = allow_send
    env.router.complete = lambda system, user: "Аня здоровается."
    return env


def test_telegram_check_read_summary(tmp_path: Path):
    env = tg_router(tmp_path)
    reply = env.router.handle("проверь телеграм")
    assert reply.startswith(
        "Новые сообщения в Telegram: 1) Аня — 2 сообщения: «Привет»; "
        "2) Работа — 1 сообщение: «Созвон в 5»."
    )
    assert env.router.handle("что пишет аня") == "Аня. Привет"
    assert env.router.handle("прочитай чат 2") == "Работа. Сергей: Созвон в 5"
    assert env.router.handle("кратко чат с аней") == "Аня: Аня здоровается."


def test_telegram_reply_is_a_draft_by_default(tmp_path: Path):
    env = tg_router(tmp_path, answers=["да"])
    reply = env.router.handle("ответь ане в телеграме буду через час")
    assert FakeBackend.log == [("draft", 101, "Буду через час")]
    assert "отправьте сами" in reply


def test_telegram_send_only_with_setting_and_confirmation(tmp_path: Path):
    env = tg_router(tmp_path, answers=["да", "да"], allow_send=True)
    assert env.router.handle("ответь в чат 2 ок") == "Отправил в «Работа»."
    assert ("send", 202, "Ок") in FakeBackend.log
    env = tg_router(tmp_path / "b", answers=["да", "нет"], allow_send=True)
    env.router.handle("ответь в чат 2 ок")
    assert not any(entry[0] == "send" for entry in FakeBackend.log)


def test_telegram_unknown_chat(tmp_path: Path):
    env = tg_router(tmp_path)
    assert "Не нашёл чат" in env.router.handle("ответь пете в телеграме привет")
    assert FakeBackend.log == []


# -- watcher ---------------------------------------------------------------------


def test_watcher_skips_backlog_then_announces_new_once(tmp_path: Path):
    env = make_router(tmp_path)
    mail = FakeMail()
    clock = [0.0]
    watcher = CommsWatcher(env.db, mail=mail, every_minutes=5, clock=lambda: clock[0])
    assert watcher.check() == []  # first run: backlog recorded silently
    mail.letters.insert(0, MailMessage("m3", "t3", "Шеф", "boss@x.com", "Отчёт", ""))
    assert watcher.check() == []  # not yet: checked less than 5 minutes ago
    clock[0] = 301
    notices = watcher.check()
    assert [n.text for n in notices] == ["Новое письмо от Шеф: «Отчёт»."]
    clock[0] = 700
    assert watcher.check() == []  # never twice


def test_watcher_telegram(tmp_path: Path):
    env = make_router(tmp_path)
    FakeBackend.log = []
    tg = telegram_user()
    watcher = CommsWatcher(env.db, telegram=tg, clock=lambda: 0.0)
    assert watcher.check(force=True) == []
    at = datetime(2026, 12, 20, 10, tzinfo=timezone.utc)
    mom = TgChat(303, "Мама", 1, True, False, [TgMessage("Мама", "Позвони", at)])
    FakeBackend.chats = FakeBackend.chats + [mom]
    try:
        assert [n.text for n in watcher.check(force=True)] == [
            "Новое сообщение в Telegram от Мама."
        ]
    finally:
        FakeBackend.chats = FakeBackend.chats[:2]


def test_bots_channels_and_muted_chats_are_skipped():
    from types import SimpleNamespace

    from openjarvis.assistant.telegram_user import skip_dialog

    now = datetime(2026, 12, 22, 12, tzinfo=timezone.utc)

    def dialog(channel=False, group=False, bot=False, mute=None):
        return SimpleNamespace(
            is_channel=channel,
            is_group=group,
            entity=SimpleNamespace(bot=bot),
            dialog=SimpleNamespace(notify_settings=SimpleNamespace(mute_until=mute)),
        )

    assert not skip_dialog(dialog(), now=now)  # a person
    assert not skip_dialog(dialog(channel=True, group=True), now=now)  # supergroup
    assert skip_dialog(dialog(channel=True), now=now)  # broadcast channel
    assert skip_dialog(dialog(bot=True), now=now)
    assert not skip_dialog(dialog(bot=True), include_bots=True, now=now)
    assert skip_dialog(dialog(mute=datetime(2027, 1, 1, tzinfo=timezone.utc)), now=now)
    # a mute that already ended does not hide the chat
    assert not skip_dialog(
        dialog(mute=datetime(2020, 1, 1, tzinfo=timezone.utc)), now=now
    )
