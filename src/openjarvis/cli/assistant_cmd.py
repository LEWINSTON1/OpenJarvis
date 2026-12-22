"""``jarvis assistant`` — run commands, inspect apps, aliases and the action log."""

from __future__ import annotations

from typing import Optional

import click
from rich.console import Console
from rich.markup import escape
from rich.table import Table


def _router(confirm_with_prompt: bool = True):
    from openjarvis.assistant.db import AssistantDB
    from openjarvis.assistant.router import CommandRouter
    from openjarvis.core.config import load_config

    config = load_config()
    db = AssistantDB(getattr(config.assistant, "db_path", "") or None)

    def ask(question: str) -> Optional[str]:
        return click.prompt(question, default="", show_default=False)

    router = CommandRouter(
        db,
        confirm=ask if confirm_with_prompt else None,
        source="cli",
        tz=getattr(config.assistant, "timezone", "") or "Asia/Yerevan",
        mail_allow_send=bool(getattr(config.assistant, "mail_allow_send", False)),
        telegram_allow_send=bool(
            getattr(config.assistant, "telegram_allow_send", False)
        ),
    )
    try:
        mail = _mail()
        if mail.connected:
            router.mail = mail
    except Exception:  # noqa: BLE001 - no keyring: commands say "not connected"
        pass
    try:
        tg = _telegram()
        if tg.connected:
            router.telegram = tg
    except Exception:  # noqa: BLE001
        pass
    return router


def _tz() -> str:
    from openjarvis.core.config import load_config

    return getattr(load_config().assistant, "timezone", "") or "Asia/Yerevan"


def _mail():
    from openjarvis.assistant.gmail import Gmail

    return Gmail(tz=_tz())


def _telegram():
    from openjarvis.assistant.telegram_user import TelegramUser
    from openjarvis.core.config import load_config

    tg = TelegramUser(tz=_tz())
    tg.include_bots = bool(
        getattr(load_config().assistant, "telegram_include_bots", False)
    )
    return tg


@click.group()
def assistant() -> None:
    """Personal assistant: commands, programs, aliases, action log."""


@assistant.command("do")
@click.argument("text", nargs=-1, required=True)
def do_cmd(text: tuple[str, ...]) -> None:
    """Run a spoken-style command, e.g.: jarvis assistant do открой стим"""
    router = _router()
    try:
        from openjarvis.assistant.pipeline import handle_utterance

        reply = handle_utterance(router, " ".join(text))
    finally:
        router.db.close()
    if reply is None:
        click.echo("Это не команда — такие фразы отвечает модель в jarvis chat.")
        raise SystemExit(1)
    click.echo(reply)


@assistant.command("apps")
@click.option("--refresh", is_flag=True, help="Rescan installed programs and games.")
@click.option("--games", "only_games", is_flag=True, help="Show games only.")
def apps_cmd(refresh: bool, only_games: bool) -> None:
    """List the programs and games Jarvis can open."""
    router = _router(False)
    try:
        if refresh:
            click.echo(f"Found: {router.registry.refresh()}")
        records = router.registry.all("game" if only_games else None)
    finally:
        router.db.close()
    table = Table("Name", "Kind", "Source", "Launch target")
    for r in records:
        table.add_row(escape(r.name), r.kind, r.source, escape(r.target))
    Console().print(table)


@assistant.group("alias")
def alias_group() -> None:
    """Your own names for programs ("кска" → Counter-Strike 2)."""


@alias_group.command("add")
@click.argument("alias")
@click.argument("program")
def alias_add(alias: str, program: str) -> None:
    router = _router(False)
    try:
        record = router.registry.add_alias(alias, program)
    finally:
        router.db.close()
    if record is None:
        raise click.ClickException(f"Program not found: {program}")
    click.echo(f"{alias} → {record.name}")


@alias_group.command("remove")
@click.argument("alias")
def alias_remove(alias: str) -> None:
    router = _router(False)
    try:
        removed = router.registry.remove_alias(alias)
    finally:
        router.db.close()
    click.echo("Removed." if removed else "No such alias.")


@alias_group.command("list")
def alias_list() -> None:
    router = _router(False)
    try:
        aliases = router.registry.aliases()
    finally:
        router.db.close()
    for alias, name in sorted(aliases.items()):
        click.echo(f"{alias} → {name}")


@assistant.command("log")
@click.option("-n", "limit", default=20, show_default=True)
def log_cmd(limit: int) -> None:
    """Show the action log (every command, confirmation and result)."""
    router = _router(False)
    try:
        rows = router.db.recent_actions(limit)
    finally:
        router.db.close()
    table = Table("Time (UTC)", "Action", "Level", "Decision", "OK", "Result")
    for r in reversed(rows):
        table.add_row(
            r["ts"],
            r["action"],
            r["level"],
            r["decision"],
            "yes" if r["success"] else "no",
            escape(r["result"]),
        )
    Console().print(table)


@assistant.command("permissions")
@click.option("--reset", is_flag=True, help="Forget every 'always' answer.")
def permissions_cmd(reset: bool) -> None:
    """Show or reset the actions you allowed with 'всегда'."""
    router = _router(False)
    try:
        if reset:
            router.db.clear_grants()
            click.echo("All remembered permissions were reset.")
            return
        rows = router.db.query("SELECT * FROM permission_grants ORDER BY action")
    finally:
        router.db.close()
    for r in rows:
        click.echo(f"{r['action']} [{r['target']}] = {r['decision']}")
    if not rows:
        click.echo("No remembered permissions.")


__all__ = ["assistant"]


@assistant.group()
def memory() -> None:
    """Reminders, birthdays, events, tasks, notes and preferences."""


_KIND_CHOICE = click.Choice(["reminder", "birthday", "event", "task", "note"])


@memory.command("list")
@click.option("--kind", type=_KIND_CHOICE, default=None)
@click.option("--all", "show_all", is_flag=True, help="Include done and cancelled.")
def memory_list(kind: Optional[str], show_all: bool) -> None:
    """List saved items."""
    router = _router(confirm_with_prompt=False)
    try:
        items = router.personal.list(kind, status=None if show_all else "active")
        table = Table()
        for col in ("ID", "Kind", "Item", "Status"):
            table.add_column(col)
        for item in items:
            table.add_row(
                str(item.id),
                item.kind,
                escape(router.personal.describe(item)),
                item.status,
            )
        Console().print(table)
    finally:
        router.db.close()


@memory.command("add")
@click.argument("kind", type=_KIND_CHOICE)
@click.argument("text", nargs=-1, required=True)
def memory_add(kind: str, text: tuple) -> None:
    """Add an item from a phrase: KIND "завтра в 9 позвонить маме"."""
    phrase = " ".join(text)
    command = {
        "reminder": "напомни ",
        "birthday": "запомни ",
        "event": "добавь событие ",
        "task": "добавь задачу ",
        "note": "запомни ",
    }[kind] + phrase
    if kind == "birthday" and "день рождения" not in phrase:
        command = "день рождения " + phrase
    router = _router()
    try:
        click.echo(router.handle(command) or "Не понял.")
    finally:
        router.db.close()


@memory.command("done")
@click.argument("item_id", type=int)
def memory_done(item_id: int) -> None:
    """Mark an item as done."""
    router = _router(confirm_with_prompt=False)
    try:
        item = router.personal.complete(item_id)
        click.echo(f"Done: {item.title}" if item else "No such item.")
    finally:
        router.db.close()


@memory.command("delete")
@click.argument("item_id", type=int)
@click.option("--yes", is_flag=True, help="Do not ask for confirmation.")
def memory_delete(item_id: int, yes: bool) -> None:
    """Delete an item (asks first)."""
    router = _router(confirm_with_prompt=False)
    try:
        item = router.personal.get(item_id)
        if item is None:
            click.echo("No such item.")
            return
        if not yes and not click.confirm(f"Delete {item.kind} «{item.title}»?"):
            return
        router.personal.delete(item_id)
        router.db.log_action(
            source="cli",
            utterance=f"memory delete {item_id}",
            action="delete_item",
            params={"id": item_id, "title": item.title},
            level="confirm",
            decision="allowed",
            success=True,
            result=f"Deleted {item.title}",
        )
        click.echo(f"Deleted: {item.title}")
    finally:
        router.db.close()


@memory.command("search")
@click.argument("query", nargs=-1, required=True)
def memory_search(query: tuple) -> None:
    """Search saved items and preferences."""
    router = _router(confirm_with_prompt=False)
    try:
        click.echo(router.handle("что ты знаешь про " + " ".join(query)))
    finally:
        router.db.close()


@memory.command("prefs")
@click.option("--set", "pair", nargs=2, default=None, metavar="KEY VALUE")
@click.option("--delete", "delete_key", default=None, metavar="KEY")
def memory_prefs(pair: Optional[tuple], delete_key: Optional[str]) -> None:
    """Show, set or delete preferences."""
    router = _router(confirm_with_prompt=False)
    try:
        if pair:
            router.personal.set_pref(pair[0], pair[1])
        if delete_key:
            router.personal.delete_pref(delete_key)
        for key, value in router.personal.prefs().items():
            click.echo(f"{key}: {value}")
    finally:
        router.db.close()


@assistant.group()
def calendar() -> None:
    """Google Calendar (read-only): connect, status, events, disconnect."""


def _calendar():
    from openjarvis.assistant.google_calendar import GoogleCalendar
    from openjarvis.core.config import load_config

    config = load_config()
    return GoogleCalendar(
        tz=getattr(config.assistant, "timezone", "") or "Asia/Yerevan"
    )


@calendar.command("connect")
@click.option(
    "--client-file",
    type=click.Path(exists=True, dir_okay=False),
    default=None,
    help="client_secret_*.json downloaded from Google (default: newest in Downloads).",
)
@click.option(
    "--manual", is_flag=True, help="Type Client ID and secret instead of a file."
)
def calendar_connect(client_file: Optional[str], manual: bool) -> None:
    """Sign in to Google and allow Jarvis to read your calendar."""
    from pathlib import Path

    from openjarvis.assistant.google_calendar import (
        SETUP_HELP,
        CalendarError,
        GoogleAuthError,
        find_client_file,
        read_client_file,
    )

    path: Optional[Path] = Path(client_file) if client_file else None
    if path is None and not manual:
        home = Path.home()
        path = find_client_file([home / "Downloads", home / "Загрузки", Path.cwd()])
    if path is not None:
        click.echo(f"Беру ключи из файла: {path}")
        try:
            client_id, client_secret = read_client_file(path)
        except (GoogleAuthError, ValueError, OSError) as exc:
            raise click.ClickException(f"Не удалось прочитать файл: {exc}") from exc
    else:
        click.echo(SETUP_HELP)
        if not manual:
            click.echo(
                "Файл client_secret_….json в «Загрузках» не найден. Скачайте его "
                "(шаг 4) и запустите команду снова, или введите ключи вручную."
            )
        client_id = click.prompt("Client ID").strip()
        # Visible on purpose: a hidden prompt confused users when pasting.
        client_secret = click.prompt("Client secret").strip()
    click.echo("Открываю браузер для входа в Google…")
    try:
        _calendar().connect(client_id, client_secret)
    except CalendarError as exc:
        raise click.ClickException(str(exc)) from exc
    click.echo("Готово: Google Календарь подключён (только чтение).")
    click.echo("Ключи сохранены в «Диспетчере учётных данных Windows».")
    if path is not None and click.confirm(
        f"Удалить файл {path.name}? Ключи из него больше не нужны", default=True
    ):
        try:
            path.unlink()
            click.echo("Файл удалён.")
        except OSError as exc:
            click.echo(f"Не удалось удалить файл: {exc}")


@calendar.command("status")
def calendar_status() -> None:
    """Show whether the calendar is connected."""
    cal = _calendar()
    if cal.connected:
        click.echo("Google Календарь подключён (только чтение).")
    else:
        click.echo("Не подключён. Запустите: jarvis assistant calendar connect")
        if cal.last_error:
            click.echo(f"Ошибка хранилища: {cal.last_error}")


@calendar.command("events")
@click.option("--days", default=7, show_default=True, help="How many days ahead.")
def calendar_events(days: int) -> None:
    """List upcoming events."""
    from datetime import datetime, timedelta

    cal = _calendar()
    if not cal.connected:
        raise click.ClickException("Не подключён: jarvis assistant calendar connect")
    now = datetime.now(cal.tz)
    events = cal.events(now, now + timedelta(days=days))
    if cal.last_error:
        raise click.ClickException(cal.last_error)
    if not events:
        click.echo("Событий нет.")
    for event in events:
        when = f"{event.start:%d.%m}" if event.all_day else f"{event.start:%d.%m %H:%M}"
        click.echo(f"{when}  {event.title}")


@calendar.command("disconnect")
def calendar_disconnect() -> None:
    """Revoke access and delete the stored token."""
    _calendar().disconnect()
    click.echo("Google Календарь отключён, токен удалён.")


@assistant.command("agenda")
@click.option(
    "--span",
    type=click.Choice(["today", "tomorrow", "week"]),
    default="today",
    show_default=True,
)
def agenda_cmd(span: str) -> None:
    """Print the schedule (reminders, events, birthdays, calendar)."""
    router = _router(confirm_with_prompt=False)
    try:
        cal = _calendar()
        if cal.connected:
            router.calendar = cal
        click.echo(
            router.handle(
                {
                    "today": "что у меня сегодня",
                    "tomorrow": "что у меня завтра",
                    "week": "что у меня на неделе",
                }[span]
            )
        )
    finally:
        router.db.close()


# -- Gmail (stage 4) -----------------------------------------------------------


@assistant.group()
def mail() -> None:
    """Gmail: connect, status, check, disconnect (read + drafts only)."""


@mail.command("connect")
@click.option(
    "--client-file",
    type=click.Path(exists=True, dir_okay=False),
    default=None,
    help="client_secret_*.json from Google (default: reuse the calendar's keys).",
)
def mail_connect(client_file: Optional[str]) -> None:
    """Sign in to Google and allow Jarvis to read mail and create drafts."""
    from pathlib import Path

    from openjarvis.assistant.gmail import SETUP_HELP, MailError
    from openjarvis.assistant.google_auth import (
        GoogleAuthError,
        find_client_file,
        read_client_file,
    )

    account = _mail()
    path: Optional[Path] = Path(client_file) if client_file else None
    keys = None if path else account.known_client()
    if keys is None and path is None:
        home = Path.home()
        path = find_client_file([home / "Downloads", home / "Загрузки", Path.cwd()])
    if keys is None and path is None:
        click.echo(SETUP_HELP)
        raise click.ClickException(
            "Нет ключей Google: подключите сначала календарь "
            "(jarvis assistant calendar connect) или положите client_secret_….json "
            "в «Загрузки»."
        )
    if keys is None:
        click.echo(f"Беру ключи из файла: {path}")
        try:
            keys = read_client_file(path)
        except (GoogleAuthError, ValueError, OSError) as exc:
            raise click.ClickException(f"Не удалось прочитать файл: {exc}") from exc
    else:
        click.echo("Беру ключи Google из хранилища (те же, что для календаря).")
    click.echo(
        "Важно: в проекте Google Cloud должен быть включён Gmail API:\n"
        "https://console.cloud.google.com/apis/library/gmail.googleapis.com"
    )
    click.echo("Открываю браузер для входа в Google…")
    try:
        account.connect(*keys)
    except MailError as exc:
        raise click.ClickException(str(exc)) from exc
    click.echo("Готово: Gmail подключён (чтение и черновики, без отправки).")
    click.echo("Проверка: uv run jarvis assistant mail check")


@mail.command("status")
def mail_status() -> None:
    """Show whether Gmail is connected."""
    account = _mail()
    if account.connected:
        click.echo("Gmail подключён (чтение и черновики).")
    else:
        click.echo("Не подключён. Запустите: jarvis assistant mail connect")


@mail.command("check")
@click.option("--limit", default=10, show_default=True)
def mail_check(limit: int) -> None:
    """List unread letters (Jarvis does not mark them read)."""
    from openjarvis.assistant.gmail import MailError

    account = _mail()
    if not account.connected:
        raise click.ClickException("Не подключён: jarvis assistant mail connect")
    try:
        letters = account.unread(limit=limit)
    except MailError as exc:
        raise click.ClickException(str(exc)) from exc
    if not letters:
        click.echo("Новых писем нет.")
    for i, letter in enumerate(letters, 1):
        when = f"{letter.date:%d.%m %H:%M}" if letter.date else ""
        click.echo(f"{i}. {when}  {letter.sender} — {letter.subject}")


@mail.command("disconnect")
def mail_disconnect() -> None:
    """Revoke access and delete the stored token."""
    _mail().disconnect()
    click.echo("Gmail отключён, токен удалён.")


# -- Telegram (stage 4) --------------------------------------------------------


@assistant.group()
def telegram() -> None:
    """Telegram: connect, status, check, disconnect (read + drafts only)."""


@telegram.command("connect")
def telegram_connect() -> None:
    """Log in to your Telegram account (api_id/api_hash + login code)."""
    from openjarvis.assistant.telegram_user import SETUP_HELP

    click.echo(SETUP_HELP)
    api_id = click.prompt("App api_id", type=int)
    # Visible on purpose: hidden prompts confused users when pasting.
    api_hash = click.prompt("App api_hash").strip()
    phone = click.prompt("Номер телефона с кодом страны (например +374…)").strip()
    phone = phone.replace(" ", "").replace("-", "").replace("(", "").replace(")", "")
    if not phone.startswith("+"):
        raise click.ClickException(
            "Номер нужен с кодом страны и знаком +, например +37477123456. "
            "Запустите команду ещё раз."
        )

    def code() -> str:
        return click.prompt("Код из Telegram").strip()

    def password() -> str:
        # Visible on purpose: in a Windows console a hidden prompt turns
        # Ctrl+V into a control character, so a pasted password fails.
        # The screen is cleared after the login.
        click.echo(
            "Включена двухэтапная проверка. Введите облачный пароль Telegram "
            "(его можно вставить; после входа экран очистится)."
        )
        return click.prompt("Облачный пароль").strip()

    try:
        name = _telegram().connect(
            api_id, api_hash, phone=lambda: phone, code=code, password=password
        )
    except ImportError as exc:
        raise click.ClickException(
            "Не установлен Telethon: uv sync --extra desktop --extra assistant"
        ) from exc
    except Exception as exc:  # noqa: BLE001 - wrong code, flood wait
        raise click.ClickException(f"Не удалось войти: {exc}") from exc
    click.clear()  # do not leave the cloud password on the screen
    click.echo(f"Готово: Telegram подключён ({name}).")
    click.echo("Сеанс сохранён в «Диспетчере учётных данных Windows».")
    click.echo("Проверка: uv run jarvis assistant telegram check")


@telegram.command("status")
def telegram_status() -> None:
    """Show whether Telegram is connected."""
    if _telegram().connected:
        click.echo("Telegram подключён (чтение и черновики).")
    else:
        click.echo("Не подключён. Запустите: jarvis assistant telegram connect")


@telegram.command("check")
def telegram_check() -> None:
    """List chats with unread messages (they stay unread)."""
    from openjarvis.assistant.telegram_user import TelegramError

    tg = _telegram()
    if not tg.connected:
        raise click.ClickException("Не подключён: jarvis assistant telegram connect")
    try:
        chats = tg.unread(per_chat=1)
    except TelegramError as exc:
        raise click.ClickException(str(exc)) from exc
    if not chats:
        click.echo("Новых сообщений нет.")
    for i, chat in enumerate(chats, 1):
        last = chat.messages[-1].text if chat.messages else ""
        last = " ".join(last.split())  # one line per chat
        if len(last) > 80:
            last = last[:79].rstrip() + "…"
        click.echo(f"{i}. {chat.title} ({chat.unread}): {last}")


@telegram.command("disconnect")
def telegram_disconnect() -> None:
    """Forget the Telegram session on this computer."""
    _telegram().disconnect()
    click.echo(
        "Telegram отключён на этом компьютере. Чтобы завершить сеанс и на "
        "стороне Telegram: Настройки → Устройства → завершите сеанс «Jarvis»."
    )


# -- stage 8: security --------------------------------------------------------

_MARK = {
    "ok": "[green]✓[/green]",
    "warn": "[yellow]![/yellow]",
    "info": "[cyan]i[/cyan]",
}


@assistant.command("security")
@click.option(
    "--clear-logs",
    is_flag=True,
    help="Empty Jarvis's own log files (old versions wrote what was heard there).",
)
def security_cmd(clear_logs: bool) -> None:
    """Check how keys, permissions and logs are kept."""
    from openjarvis.assistant import security_check
    from openjarvis.core.config import DEFAULT_CONFIG_DIR, load_config

    if clear_logs:
        count = security_check.clear_logs(DEFAULT_CONFIG_DIR / "logs")
        click.echo(f"Очищено файлов журнала: {count}.")
    config = load_config()
    router = _router(False)
    try:
        checks = security_check.run_checks(config=config, db=router.db)
    finally:
        router.db.close()
    console = Console()
    for c in checks:
        console.print(f"{_MARK[c.status]} {escape(c.title)}")
        if c.detail:
            console.print(f"    {escape(c.detail)}", style="dim")
        if c.fix and c.status != "ok":
            console.print(f"    → {escape(c.fix)}")
    warnings = sum(c.status == "warn" for c in checks)
    console.print("\nЗамечаний нет." if not warnings else f"\nЗамечаний: {warnings}.")


@assistant.group()
def secrets() -> None:
    """Keys in the Windows credential store (values are never shown)."""


@secrets.command("status")
def secrets_status() -> None:
    """Which keys are saved (yes / no)."""
    from openjarvis.assistant import security_check
    from openjarvis.assistant.secrets import SecretStore

    store = SecretStore()
    for name, label in security_check.KNOWN_SECRETS.items():
        click.echo(f"{label}: {'сохранён' if store.get(name) else 'нет'}")
    for name in security_check.SECRET_ENV:
        if security_check.user_env_value(name):
            click.echo(f"Внимание: {name} есть в переменных среды (открытый вид).")


@secrets.command("fish-import")
def secrets_fish_import() -> None:
    """Move the Fish Audio key from FISH_AUDIO_API_KEY into the credential store.

    The key is copied, read back to make sure it is stored, and only then is
    the environment variable removed. The key itself is never printed.
    """
    import os

    from openjarvis.assistant import security_check
    from openjarvis.assistant.secrets import SecretStore
    from openjarvis.speech.fish_audio_tts import SECRET_NAME

    value = security_check.user_env_value("FISH_AUDIO_API_KEY") or os.environ.get(
        "FISH_AUDIO_API_KEY", ""
    )
    store = SecretStore()
    if not value:
        if store.get(SECRET_NAME):
            click.echo("Ключ Fish Audio уже в защищённом хранилище.")
            return
        raise click.ClickException(
            "Переменной FISH_AUDIO_API_KEY нет, и в хранилище ключа тоже нет."
        )
    store.set(SECRET_NAME, value.strip())
    if store.get(SECRET_NAME) != value.strip():
        raise click.ClickException(
            "Не удалось сохранить ключ в хранилище; переменная не тронута."
        )
    if not security_check.remove_user_env("FISH_AUDIO_API_KEY"):
        raise click.ClickException(
            "Ключ сохранён в хранилище, но переменную удалить не удалось. "
            "Удалите её вручную: [Environment]::SetEnvironmentVariable("
            "'FISH_AUDIO_API_KEY', $null, 'User')"
        )
    click.echo(
        "Готово: ключ Fish Audio перенесён в Диспетчер учётных данных Windows, "
        "переменная FISH_AUDIO_API_KEY удалена. Перезапустите Jarvis "
        "(uv run jarvis app restart), а открытые окна PowerShell закройте."
    )
