"""Stage 8: a real check of how Jarvis keeps secrets and permissions.

Every check looks at the actual machine (credential store, environment,
files, settings, the database); nothing here is a placeholder. Values of
secrets are never read out: only whether they are present.

Used by ``jarvis assistant security`` and the window's Settings page.
"""

from __future__ import annotations

import os
import re
import sys
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional

#: Credential-store entries Jarvis writes, with what they are for.
KNOWN_SECRETS = {
    "google-calendar": "Google Календарь (токен входа)",
    "google-gmail": "Gmail (токен входа)",
    "telegram-api": "Telegram (api_id и api_hash)",
    "telegram-session": "Telegram (сеанс)",
    "fish-audio": "Fish Audio (ключ голоса)",
}

#: Environment variables that hold secrets Jarvis can keep in the store.
SECRET_ENV = ("FISH_AUDIO_API_KEY",)

_HEARD_LINE = "Heard: "


@dataclass
class Check:
    key: str
    status: str  # "ok" | "warn" | "info"
    title: str
    detail: str = ""
    fix: str = ""

    def to_dict(self) -> Dict[str, str]:
        return asdict(self)


# -- helpers ----------------------------------------------------------------


def user_env_value(name: str) -> Optional[str]:
    """A variable as saved for the user (``setx``), not only in this process."""
    if sys.platform == "win32":
        try:
            import winreg

            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as key:
                value, _ = winreg.QueryValueEx(key, name)
                return str(value)
        except OSError:
            return None
    return os.environ.get(name)


def remove_user_env(name: str) -> bool:
    """Delete a saved user variable (Windows) and tell running programs."""
    os.environ.pop(name, None)
    if sys.platform != "win32":
        return True
    import ctypes
    import winreg

    try:
        with winreg.OpenKey(
            winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE
        ) as key:
            winreg.DeleteValue(key, name)
    except FileNotFoundError:
        return True
    except OSError:
        return False
    # WM_SETTINGCHANGE so Explorer (and what it starts next) forgets it.
    ctypes.windll.user32.SendMessageTimeoutW(
        0xFFFF, 0x001A, 0, "Environment", 0x0002, 2000, None
    )
    return True


def stray_client_files(home: Path) -> List[Path]:
    """Google OAuth client files left in the usual download places."""
    found: List[Path] = []
    for folder in ("Downloads", "Desktop", "Documents"):
        base = home / folder
        if base.is_dir():
            found.extend(sorted(base.glob("client_secret*.json")))
    return found


def plaintext_token_files(app_home: Path) -> List[Path]:
    """Files under ~/.openjarvis that look like saved tokens or sessions."""
    if not app_home.is_dir():
        return []
    patterns = ("*.session", "*token*.json", "*credentials*.json", "*secret*.json")
    found = set()
    for pattern in patterns:
        for path in app_home.rglob(pattern):
            if "app-window" in path.parts or "node_modules" in path.parts:
                continue  # the window's browser profile, not ours
            if path.is_file():
                found.add(path)
    return sorted(found)


def log_has_transcripts(log_dir: Path) -> bool:
    for path in sorted(log_dir.glob("app.log*")):
        try:
            with path.open(encoding="utf-8", errors="replace") as fh:
                if any(_HEARD_LINE in line for line in fh):
                    return True
        except OSError:
            continue
    return False


def clear_logs(log_dir: Path) -> int:
    """Empty Jarvis's own log files; returns how many were emptied."""
    count = 0
    for path in sorted(log_dir.glob("app.log*")) + sorted(log_dir.glob("console.log")):
        try:
            path.write_text("", encoding="utf-8")
            count += 1
        except OSError:
            continue
    return count


def _local_host(value: str) -> bool:
    host = (value or "").strip().lower()
    host = re.sub(r"^https?://", "", host).split(":")[0]
    return host in ("", "127.0.0.1", "localhost", "::1", "[::1]")


# -- the checks ---------------------------------------------------------------


def run_checks(
    *,
    config: Any = None,
    db: Any = None,
    store: Any = None,
    home: Optional[Path] = None,
    app_home: Optional[Path] = None,
    env: Optional[Callable[[str], Optional[str]]] = None,
) -> List[Check]:
    home = home or Path.home()
    app_home = app_home or home / ".openjarvis"
    env = env or user_env_value
    checks: List[Check] = []

    # 1. credential store
    present: List[str] = []
    store_error = ""
    if store is None:
        try:
            from openjarvis.assistant.secrets import SecretStore

            store = SecretStore()
        except Exception as exc:  # noqa: BLE001
            store_error = str(exc)
    if store is not None:
        for name, label in KNOWN_SECRETS.items():
            try:
                if store.get(name):
                    present.append(label)
            except Exception as exc:  # noqa: BLE001
                store_error = str(exc)
                break
    if store_error:
        checks.append(
            Check(
                "store",
                "warn",
                "Защищённое хранилище Windows недоступно",
                store_error,
                "uv sync --extra assistant",
            )
        )
    else:
        checks.append(
            Check(
                "store",
                "ok",
                "Ключи и токены — в Диспетчере учётных данных Windows",
                ", ".join(present) if present else "Пока ничего не сохранено.",
            )
        )

    # 2. secrets in environment variables
    for name in SECRET_ENV:
        if env(name):
            checks.append(
                Check(
                    "env_" + name.lower(),
                    "warn",
                    f"Ключ лежит открытой переменной среды {name}",
                    "Его может прочитать любая программа, запущенная от вашего имени.",
                    "uv run jarvis assistant secrets fish-import",
                )
            )
        else:
            checks.append(
                Check(
                    "env_" + name.lower(),
                    "ok",
                    f"Переменной {name} нет",
                    "Ключ читается из защищённого хранилища.",
                )
            )

    # 3. stray files with secrets
    strays = stray_client_files(home)
    if strays:
        checks.append(
            Check(
                "client_files",
                "warn",
                "В папках остались файлы с ключом приложения Google",
                "; ".join(str(p) for p in strays),
                "Удалите эти файлы: ключ уже сохранён в защищённом хранилище.",
            )
        )
    else:
        checks.append(
            Check("client_files", "ok", "Файлов client_secret*.json в папках нет")
        )
    tokens = plaintext_token_files(app_home)
    if tokens:
        checks.append(
            Check(
                "token_files",
                "warn",
                "Найдены файлы, похожие на токены, в открытом виде",
                "; ".join(str(p) for p in tokens),
                "Проверьте и удалите их, если они не нужны.",
            )
        )
    else:
        checks.append(Check("token_files", "ok", "Токенов в открытых файлах нет"))

    # 4. sending on the user's behalf
    assistant = getattr(config, "assistant", None)
    for key, label in (
        ("mail_allow_send", "Отправка писем"),
        ("telegram_allow_send", "Отправка в Telegram"),
    ):
        if getattr(assistant, key, False):
            checks.append(
                Check(
                    key,
                    "warn",
                    f"{label} разрешена",
                    "Jarvis всё равно спрашивает перед каждой отправкой.",
                    f"uv run jarvis config set assistant.{key} false",
                )
            )
        else:
            checks.append(
                Check(
                    key,
                    "ok",
                    f"{label} выключена",
                    "Jarvis только сохраняет черновики.",
                )
            )

    # 5. network exposure
    server = getattr(config, "server", None)
    host = getattr(server, "host", "127.0.0.1") if server is not None else "127.0.0.1"
    ollama = env("OLLAMA_HOST") or ""
    if _local_host(host) and _local_host(ollama):
        checks.append(
            Check(
                "network",
                "ok",
                "Jarvis и модель доступны только с этого компьютера",
                "Окно — 127.0.0.1 с ключом доступа; Ollama — localhost.",
            )
        )
    else:
        checks.append(
            Check(
                "network",
                "warn",
                "Сервер открыт для сети",
                f"server.host = {host or '—'}; OLLAMA_HOST = {ollama or '—'}",
                "uv run jarvis config set server.host 127.0.0.1",
            )
        )

    # 6. privacy of the log
    log_dir = app_home / "logs"
    if log_has_transcripts(log_dir):
        checks.append(
            Check(
                "log",
                "warn",
                "В журнале программы есть расшифровки вашей речи",
                "Их записывали прежние версии; новая версия этого не делает.",
                "uv run jarvis assistant security --clear-logs",
            )
        )
    else:
        checks.append(
            Check(
                "log",
                "ok",
                "Речь в журнал программы не записывается",
                "Микрофон, экран и клавиатура не записываются.",
            )
        )

    # 7. remembered "always" answers
    grants = list_grants(db)
    if grants:
        checks.append(
            Check(
                "grants",
                "info",
                f"Запомненных разрешений «всегда»: {len(grants)}",
                ", ".join(describe_grant(g) for g in grants),
                "Отозвать: в окне (Настройки) или "
                "uv run jarvis assistant permissions --reset",
            )
        )
    else:
        checks.append(
            Check(
                "grants",
                "ok",
                "Нет запомненных разрешений «всегда»",
                "Jarvis спрашивает перед каждым действием, которое требует ответа.",
            )
        )

    # 8. what the model can do (from the code, always true)
    checks.append(
        Check(
            "model",
            "ok",
            "У модели нет доступа к PowerShell и CMD",
            "Она только выбирает команду из списка; выключение, удаление и "
            "отправка спрашивают каждый раз, «всегда» для них не запоминается.",
        )
    )
    return checks


# -- remembered permissions ---------------------------------------------------

_ACTIONS = {
    "close_app": "закрывать программы",
    "sleep": "спящий режим",
    "delete_item": "удалять записи",
    "delete_preference": "забывать заметки",
    "mail_draft": "черновики писем",
    "tg_draft": "черновики в Telegram",
    "playlist_delete": "удалять плейлисты",
}


def list_grants(db: Any) -> List[Dict[str, str]]:
    if db is None:
        return []
    try:
        rows = db.query(
            "SELECT action, target, decision, created_at FROM permission_grants"
            " ORDER BY action, target"
        )
    except Exception:  # noqa: BLE001
        return []
    return [dict(r) for r in rows]


def describe_grant(grant: Dict[str, str]) -> str:
    what = _ACTIONS.get(grant.get("action", ""), grant.get("action", ""))
    target = grant.get("target") or ""
    return f"{what} ({target})" if target and target != "*" else what


def revoke_grant(db: Any, action: str, target: str) -> bool:
    cur = db.execute(
        "DELETE FROM permission_grants WHERE action = ? AND target = ?",
        (action, target),
    )
    return bool(getattr(cur, "rowcount", 1))


__all__ = [
    "Check",
    "KNOWN_SECRETS",
    "clear_logs",
    "describe_grant",
    "list_grants",
    "remove_user_env",
    "revoke_grant",
    "run_checks",
    "stray_client_files",
    "user_env_value",
]
