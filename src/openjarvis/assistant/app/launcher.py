"""Start the J.A.R.V.I.S. app: brain, ears, window, tray icon, autostart.

``python -m openjarvis.assistant.app.launcher`` (or ``jarvis app``) starts
everything in one process. A second start does not start a second Jarvis: it
just opens the window of the one already running.

Autostart uses the per-user ``Run`` key (HKCU), so it needs no admin rights
and only starts Jarvis for this Windows user.
"""

from __future__ import annotations

import json
import logging
import os
import re
import secrets
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any, Callable, List, Optional

from openjarvis.core.paths import get_config_dir

logger = logging.getLogger(__name__)

RUN_KEY = r"Software\Microsoft\Windows\CurrentVersion\Run"
RUN_NAME = "JarvisAssistant"
_GREETING = re.compile(r"^(Доброе утро|Добрый день|Добрый вечер|Доброй ночи)!\s*")


def app_dir() -> Path:
    path = get_config_dir()
    path.mkdir(parents=True, exist_ok=True)
    return path


def instance_file() -> Path:
    return app_dir() / "app.json"


# -- single instance --------------------


def running_instance() -> Optional[dict]:
    """The Jarvis already running for this user, if any."""
    try:
        info = json.loads(instance_file().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    try:
        import httpx

        response = httpx.get(
            f"http://127.0.0.1:{info['port']}/api/state?after=999999999",
            headers={"X-Jarvis-Token": info["token"]},
            timeout=1.5,
        )
        if response.status_code == 200:
            return info
    except Exception:  # noqa: BLE001
        pass
    return None


def show_running(info: dict) -> bool:
    """Ask the running Jarvis to show its native window."""
    try:
        import httpx

        response = httpx.post(
            f"http://127.0.0.1:{info['port']}/api/show",
            headers={"X-Jarvis-Token": info["token"]},
            timeout=3,
        )
        return response.status_code == 200 and bool(response.json().get("ok"))
    except Exception:  # noqa: BLE001
        return False


def stop_instance(timeout: float = 10.0) -> bool:
    """Ask the running Jarvis to quit; True once it is gone."""
    info = running_instance()
    if info is None:
        return True
    import httpx

    try:
        httpx.post(
            f"http://127.0.0.1:{info['port']}/api/quit",
            headers={"X-Jarvis-Token": info["token"]},
            timeout=3.0,
        )
    except Exception:  # noqa: BLE001
        return False
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if running_instance() is None:
            return True
        time.sleep(0.3)
    return False


def free_port(preferred: int = 8765) -> int:
    for port in (preferred, 0):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            try:
                sock.bind(("127.0.0.1", port))
            except OSError:
                continue
            return sock.getsockname()[1]
    raise RuntimeError("no free port")


# -- window --------------------


def find_browser() -> Optional[str]:
    """Edge ships with Windows 11; Chrome as a fallback."""
    candidates = []
    for base in (
        os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)"),
        os.environ.get("PROGRAMFILES", r"C:\Program Files"),
        os.environ.get("LOCALAPPDATA", ""),
    ):
        if not base:
            continue
        candidates += [
            Path(base) / "Microsoft" / "Edge" / "Application" / "msedge.exe",
            Path(base) / "Google" / "Chrome" / "Application" / "chrome.exe",
        ]
    for path in candidates:
        if path.is_file():
            return str(path)
    return None


def open_window(port: int, token: str) -> bool:
    url = f"http://127.0.0.1:{port}/#t={token}"
    browser = find_browser()
    if browser is None:
        import webbrowser

        return webbrowser.open(url)
    profile = app_dir() / "app-window"
    try:
        subprocess.Popen(  # noqa: S603 - fixed program, our own URL
            [
                browser,
                f"--app={url}",
                f"--user-data-dir={profile}",
                "--window-size=1200,800",
                "--no-first-run",
                "--no-default-browser-check",
                "--disable-extensions",
                "--disable-features=Translate",
            ],
            close_fds=True,
        )
        return True
    except OSError:
        logger.warning("Could not open the window", exc_info=True)
        return False


# -- icon, shortcuts, autostart --------------------


def make_icon_image(size: int = 64, active: bool = True):
    from PIL import Image, ImageDraw

    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    cyan = (56, 214, 255, 255) if active else (110, 130, 150, 255)
    pad = size // 16
    draw.ellipse([pad, pad, size - pad, size - pad], fill=(5, 20, 36, 255))
    draw.ellipse(
        [pad, pad, size - pad, size - pad], outline=cyan, width=max(2, size // 14)
    )
    inner = size // 3
    draw.ellipse([inner, inner, size - inner, size - inner], fill=cyan)
    mid = size // 5
    draw.ellipse(
        [mid, mid, size - mid, size - mid], outline=cyan, width=max(1, size // 32)
    )
    return image


def icon_file() -> Path:
    path = app_dir() / "jarvis.ico"
    if not path.exists():
        make_icon_image(256).save(
            path, sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (256, 256)]
        )
    return path


def gui_command() -> List[str]:
    """How to start the app without a console window."""
    exe = Path(sys.executable)
    pythonw = exe.with_name("pythonw.exe")
    python = str(pythonw if pythonw.exists() else exe)
    return [python, "-m", "openjarvis.assistant.app.launcher"]


def start_detached(flags: Optional[List[str]] = None) -> None:
    """Start the app in its own process that outlives this console.

    Leaves the console's job object where allowed, so closing the terminal
    (or the tool that started it) does not take Jarvis down with it."""
    command = gui_command() + list(flags or [])
    if sys.platform != "win32":
        subprocess.Popen(command, close_fds=True, start_new_session=True)  # noqa: S603
        return
    detached, new_group, breakaway = 0x00000008, 0x00000200, 0x01000000
    try:
        subprocess.Popen(  # noqa: S603
            command, close_fds=True, creationflags=detached | new_group | breakaway
        )
    except OSError:  # the job does not allow breaking away
        subprocess.Popen(  # noqa: S603
            command, close_fds=True, creationflags=detached | new_group
        )


def _quote(parts: List[str]) -> str:
    return subprocess.list2cmdline(parts)


def set_autostart(enabled: bool) -> None:
    if sys.platform != "win32":
        raise RuntimeError("Автозапуск настраивается только в Windows.")
    import winreg

    with winreg.OpenKey(
        winreg.HKEY_CURRENT_USER, RUN_KEY, 0, winreg.KEY_SET_VALUE
    ) as key:
        if enabled:
            command = _quote(gui_command() + ["--autostart"])
            winreg.SetValueEx(key, RUN_NAME, 0, winreg.REG_SZ, command)
        else:
            try:
                winreg.DeleteValue(key, RUN_NAME)
            except FileNotFoundError:
                pass
    try:
        _logon_task(enabled)
    except Exception:  # noqa: BLE001 - the Run entry alone still works
        logger.warning("Logon task could not be changed", exc_info=True)


TASK_NAME = "JarvisAssistant"


def logon_task_script(enabled: bool, command: List[str]) -> str:
    """PowerShell for the backup start at logon: a Task Scheduler task for
    this user (no admin rights), 45 s after logon, started again if it
    fails. It does nothing when the Run entry already started Jarvis."""
    if not enabled:
        return (
            f"Unregister-ScheduledTask -TaskName '{TASK_NAME}' -Confirm:$false "
            "-ErrorAction SilentlyContinue"
        )

    def ps(text: str) -> str:
        return "'" + text.replace("'", "''") + "'"

    exe, args = command[0], _quote(command[1:])
    return "; ".join(
        [
            f"$a = New-ScheduledTaskAction -Execute {ps(exe)} -Argument {ps(args)}",
            "$t = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME",
            "$t.Delay = 'PT45S'",
            "$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries "
            "-DontStopIfGoingOnBatteries -RestartCount 3 "
            "-RestartInterval (New-TimeSpan -Minutes 1) "
            "-ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable "
            "-MultipleInstances IgnoreNew",
            f"Register-ScheduledTask -TaskName '{TASK_NAME}' -Action $a -Trigger $t "
            "-Settings $s -Description 'J.A.R.V.I.S. (backup start at logon)' "
            "-Force | Out-Null",
        ]
    )


def _logon_task(enabled: bool) -> None:
    import base64

    script = logon_task_script(enabled, gui_command() + ["--autostart"])
    encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
    subprocess.run(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-EncodedCommand", encoded],
        capture_output=True,
        timeout=60,
        check=True,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )


def autostart_enabled() -> bool:
    if sys.platform != "win32":
        return False
    import winreg

    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, RUN_KEY) as key:
            winreg.QueryValueEx(key, RUN_NAME)
            return True
    except OSError:
        return False


def _shortcut_dirs() -> List[Path]:
    appdata = os.environ.get("APPDATA", "")
    dirs = []
    if appdata:
        dirs.append(Path(appdata) / "Microsoft" / "Windows" / "Start Menu" / "Programs")
    desktop = Path(os.environ.get("USERPROFILE", str(Path.home()))) / "Desktop"
    if desktop.is_dir():
        dirs.append(desktop)
    return dirs


def create_shortcuts() -> List[Path]:
    """J.A.R.V.I.S. in the Start menu and on the desktop."""
    if sys.platform != "win32":
        raise RuntimeError("Ярлыки создаются только в Windows.")
    command = gui_command()
    icon = icon_file()
    made = []
    for folder in _shortcut_dirs():
        link = folder / "J.A.R.V.I.S..lnk"
        # PowerShell's WScript.Shell is the stock way to write a .lnk.
        # Paths go in through environment variables, never into the script.
        script = (
            "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:J_LINK);"
            "$s.TargetPath=$env:J_TARGET;$s.Arguments=$env:J_ARGS;"
            "$s.WorkingDirectory=$env:J_DIR;$s.IconLocation=$env:J_ICON;"
            "$s.Description='J.A.R.V.I.S.';$s.Save()"
        )
        env = dict(
            os.environ,
            J_LINK=str(link),
            J_TARGET=command[0],
            J_ARGS=_quote(command[1:]),
            J_DIR=str(Path.cwd()),
            J_ICON=str(icon),
        )
        subprocess.run(  # noqa: S603
            ["powershell", "-NoProfile", "-NonInteractive", "-Command", script],
            env=env,
            check=True,
            capture_output=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        made.append(link)
    return made


def remove_shortcuts() -> None:
    for folder in _shortcut_dirs():
        link = folder / "J.A.R.V.I.S..lnk"
        if link.exists():
            link.unlink()


# -- tray --------------------


def run_tray(
    core: Any,
    open_win: Callable[[], None],
    quit_app: Callable[[], None],
    holder: Optional[List[Any]] = None,
    *,
    background: bool = False,
):
    """Tray icon with a menu; blocks until Выход. ``None`` if unavailable."""
    try:
        import pystray
    except Exception:  # noqa: BLE001
        return None

    def toggle_listen(icon, item):  # noqa: ANN001
        core.listening_enabled = not core.listening_enabled
        icon.icon = make_icon_image(64, core.listening_enabled)

    def toggle_voice(icon, item):  # noqa: ANN001
        core.voice_enabled = not core.voice_enabled

    def stop(icon, item):  # noqa: ANN001
        core.stop_speaking()

    def leave(icon, item):  # noqa: ANN001
        icon.stop()
        quit_app()

    menu = pystray.Menu(
        pystray.MenuItem("Открыть J.A.R.V.I.S.", lambda i, _: open_win(), default=True),
        pystray.MenuItem("Остановить речь", stop),
        pystray.MenuItem(
            "Слушать «Джарвис»", toggle_listen, checked=lambda _: core.listening_enabled
        ),
        pystray.MenuItem(
            "Отвечать голосом", toggle_voice, checked=lambda _: core.voice_enabled
        ),
        pystray.Menu.SEPARATOR,
        pystray.MenuItem("Выход", leave),
    )
    icon = pystray.Icon("jarvis", make_icon_image(64), "J.A.R.V.I.S.", menu)
    if holder is not None:
        holder[0] = icon
    if background:
        # The native window owns the main thread; the tray has its own.
        threading.Thread(target=icon.run, name="jarvis-tray", daemon=True).start()
    else:
        icon.run()
    return icon


# -- building the app --------------------


class _Quiet:
    """A console for speak(): the app shows everything in its window."""

    def print(self, *args: Any, **kwargs: Any) -> None:
        logger.debug("speech output (%d parts)", len(args))


def _local_engine(config: Any):
    """The configured local engine (Ollama) even while it is not answering.

    At logon Ollama often starts later than Jarvis, or is updating itself;
    picking «any engine that answers» then switched Jarvis to a cloud one
    with no key. The health check starts Ollama and the model comes back.
    """
    try:
        from openjarvis.core.registry import EngineRegistry
        from openjarvis.engine._discovery import _make_engine

        key = getattr(config.engine, "default", "") or ""
        if not key or not EngineRegistry.contains(key):
            return None
        if getattr(EngineRegistry.get(key), "is_cloud", False):
            return None
        return (key, _make_engine(key, config))
    except Exception:  # noqa: BLE001
        logger.debug("Local engine could not be made", exc_info=True)
        return None


def build(config: Any, *, voice: bool = True, listen: bool = True) -> dict:
    """Make every part; nothing is started yet."""
    from openjarvis.assistant.app.activity import ActivityMonitor, ActivitySettings
    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.db import AssistantDB
    from openjarvis.assistant.router import CommandRouter
    from openjarvis.cli.chat_cmd import ASSISTANT_NOTE

    tz = config.assistant.timezone or "Asia/Yerevan"
    router = CommandRouter(
        AssistantDB(config.assistant.db_path or None),
        confirm=lambda q: None,  # replaced by the core
        source="app",
        tz=tz,
    )
    acfg = config.assistant
    router.mail_allow_send = bool(getattr(acfg, "mail_allow_send", False))
    router.telegram_allow_send = bool(getattr(acfg, "telegram_allow_send", False))

    # the language model
    generate = None
    interpreter = None
    model = ""
    try:
        from openjarvis.engine import get_engine
        from openjarvis.intelligence import register_builtin_models

        register_builtin_models()
        resolved = _local_engine(config) or get_engine(config, None)
        if resolved is not None:
            engine_name, engine = resolved
            if hasattr(engine, "keep_alive"):
                # long in normal use (quick answers); short while a game runs
                engine.keep_alive = _keep_alive_rule(config, router)
            from openjarvis.cli._model_switch import variant_preset_model

            model = (
                variant_preset_model(config, "chat")
                or getattr(config.intelligence, "default_model", "")
                or ""
            ).strip()
            if model:
                from openjarvis.assistant.comms_commands import complete_with
                from openjarvis.assistant.interpreter import (
                    CommandInterpreter,
                    engine_generate,
                )

                def generate(messages, _engine=engine, _model=model):  # noqa: ANN001
                    result = _engine.generate(messages, model=_model)
                    return (
                        result.get("content", "")
                        if isinstance(result, dict)
                        else str(result)
                    )

                interpreter = CommandInterpreter(engine_generate(engine, model))
                router.complete = complete_with(engine, model)
    except Exception:  # noqa: BLE001
        logger.warning("Language model unavailable", exc_info=True)

    # voice
    session = None
    speaker = None
    if voice:
        from openjarvis.cli._voice_chat import VoiceSession, speak

        session = VoiceSession(config)
        quiet = _Quiet()

        def speaker(text: str) -> None:
            speak(text, quiet, session, listen=False, keyboard=False)

    from openjarvis.assistant.notify import toast

    core = JarvisCore(
        router,
        generate=generate,
        interpreter=interpreter,
        speaker=speaker,
        system_prompt=ASSISTANT_NOTE,
        tz=tz,
        toast=toast,
    )
    core.model_name = model
    quiet_notices = getattr(config.assistant, "quiet_notices", None)
    if isinstance(quiet_notices, (list, tuple)):
        core.quiet_titles = {str(t) for t in quiet_notices}
    core.listening_enabled = listen
    apply_listening_settings(core, None, config)
    router.player.on_finish = lambda name: core.announce(
        f"Плейлист «{name}» закончился, сэр.", toast=False
    )
    # A finished install or uninstall (they run in the background).
    router.announce = lambda text: core.announce(text, title="J.A.R.V.I.S.")
    # Multi-step tasks show their steps in the window; the interpreter sees
    # the last exchanges («закрой его», «а теперь громче»).
    router.progress = core.progress
    router.say_now = core.say  # «Ищу и читаю источники» before long tasks
    if core.interpreter is not None:
        core.interpreter.context = core.recent_context

    reminders = getattr(config, "reminders", None)
    settings = ActivitySettings()
    for name in ("game_minutes", "video_minutes", "repeat_minutes", "break_minutes"):
        value = getattr(reminders, name, None)
        if isinstance(value, (int, float)) and value > 0:
            setattr(settings, name, int(value))
    activity = ActivityMonitor(router.db, settings=settings, tz=tz)
    router.activity = activity  # the model's keep-alive asks: is a game on?
    breaks_on = bool(getattr(reminders, "enabled", True))
    return {
        "router": router,
        "core": core,
        "session": session,
        "activity": activity,
        "breaks_on": breaks_on,
        "interpreter": interpreter,
    }


def apply_listening_settings(core: Any, listener: Any, config: Any) -> None:
    """Speech settings that the window can change without a restart."""
    speech = getattr(config, "speech", None)
    if speech is None:
        return
    core.command_seconds = float(getattr(speech, "wake_command_seconds", 8) or 8)
    core.conversation_seconds = float(getattr(speech, "conversation_seconds", 15) or 0)
    core.wake_reply = getattr(speech, "wake_reply", "") or "Слушаю"
    if listener is not None:
        from openjarvis.assistant.app.wake import threshold_for

        listener.detector.min_threshold = threshold_for(
            getattr(speech, "mic_sensitivity", 5) or 5
        )
        listener.denoise = bool(getattr(speech, "noise_suppression", True))


def make_ack_player(session: Any, text: str):
    """Synthesize the wake reply once; return a player that starts it at once
    without blocking (or a short tone until the voice is ready)."""
    import io

    cache: dict = {}

    def prepare() -> None:
        cache["ok"] = None
        try:
            import soundfile as sf

            backend = session.get_tts_backend()
            if backend is None:
                return
            kwargs = session.synth_kwargs_for(backend, _Quiet())
            result = session._synthesize(backend, text, kwargs)
            data, rate = sf.read(io.BytesIO(result.audio), dtype="float32")
            cache["audio"] = (data, rate)
            cache["ok"] = True
        except Exception:  # noqa: BLE001 - the tone is used instead
            cache["ok"] = False
            logger.debug("Wake reply not cached", exc_info=True)

    def retry() -> None:
        threading.Thread(target=prepare, name="jarvis-ack-cache", daemon=True).start()

    retry()

    def tone():
        import numpy as np

        rate = 24000
        t = np.arange(int(rate * 0.14)) / rate
        wave = 0.25 * np.sin(2 * np.pi * 880 * t) * np.hanning(t.size)
        return wave.astype("float32"), rate

    def play() -> None:
        import sounddevice as sd

        data, rate = cache.get("audio") or tone()
        sd.play(data, rate)  # returns at once

    # For the health check: did the voice really synthesize? (None: not yet)
    play.voice_ok = lambda: cache.get("ok")  # type: ignore[attr-defined]
    play.retry = retry  # type: ignore[attr-defined]
    return play


def _connect_services(router: Any, config: Any) -> dict:
    out: dict = {"calendar": None, "watcher": None}
    acfg = config.assistant
    tz = router.personal.tz
    try:
        from openjarvis.assistant.google_calendar import GoogleCalendar

        calendar = GoogleCalendar(tz=tz)
        if calendar.connected:
            router.calendar = calendar
            out["calendar"] = calendar
    except Exception:  # noqa: BLE001
        logger.debug("Google Calendar unavailable", exc_info=True)
    try:
        from openjarvis.assistant.gmail import Gmail

        mail = Gmail(tz=tz)
        if mail.connected:
            router.mail = mail
    except Exception:  # noqa: BLE001
        logger.debug("Gmail unavailable", exc_info=True)
    try:
        from openjarvis.assistant.telegram_user import TelegramUser

        telegram = TelegramUser(tz=tz)
        telegram.include_bots = bool(getattr(acfg, "telegram_include_bots", False))
        if telegram.connected:
            router.telegram = telegram
    except Exception:  # noqa: BLE001
        logger.debug("Telegram unavailable", exc_info=True)
    if router.mail is not None or router.telegram is not None:
        from openjarvis.assistant.comms_watch import CommsWatcher

        out["watcher"] = CommsWatcher(
            router.db,
            mail=router.mail if getattr(acfg, "mail_notify", True) else None,
            telegram=router.telegram
            if getattr(acfg, "telegram_notify", True)
            else None,
            every_minutes=float(getattr(acfg, "comms_check_minutes", 5)),
        )
    return out


def _next_item(router: Any) -> str:
    from datetime import datetime

    tz = router.personal.tz
    now = datetime.now(tz)
    best = None
    for item in router.personal.list(limit=300):
        if item.kind == "note" or item.due_at is None:
            continue
        due = item.local_due(tz)
        if due < now and not item.recurrence:
            continue
        if due < now:
            continue
        if best is None or due < best[0]:
            best = (due, item.title)
    if best is None:
        return ""
    due, title = best
    when = (
        due.strftime("%H:%M")
        if due.date() == now.date()
        else due.strftime("%d.%m %H:%M")
    )
    return f"{when} {title}"


def run(
    *,
    window: bool = True,
    voice: bool = True,
    listen: bool = True,
    autostart: bool = False,
) -> int:
    from openjarvis.core.config import load_config

    existing = running_instance()
    if existing is not None:
        if autostart:
            return 0  # started twice at logon (Run entry and the backup task)
        if window and not show_running(existing):
            open_window(existing["port"], existing["token"])
        return 0

    config = load_config()
    parts = build(config, voice=voice, listen=listen)
    core = parts["core"]
    router = parts["router"]
    activity = parts["activity"]
    services = _connect_services(router, config)

    from openjarvis.assistant.scheduler import ReminderScheduler

    scheduler = ReminderScheduler(router.personal, calendar=services["calendar"])
    watcher = services["watcher"]
    counts = {"mail": 0, "telegram": 0}
    missed: List[str] = []  # notices that came while the user was away
    stop = threading.Event()

    # the window's live tiles
    from openjarvis.assistant.app.server import Services, create_app

    srv = Services(
        core=core,
        router=router,
        activity=activity,
        calendar=services["calendar"],
        config_path=_config_path(),
        load_config=load_config,
    )
    core.extra_state["activity"] = lambda: srv.cached("activity", 5, activity.today)
    core.extra_state["next"] = lambda: srv.cached(
        "next", 30, lambda: _next_item(router)
    )
    core.extra_state["counts"] = lambda: dict(counts)

    # background: programs list, speech models
    threading.Thread(
        target=router.registry.ensure_fresh, name="jarvis-apps", daemon=True
    ).start()
    if parts["session"] is not None:
        parts["session"].warm_up()
    if parts["interpreter"] is not None:
        threading.Thread(
            target=parts["interpreter"].warm_up, name="jarvis-warmup", daemon=True
        ).start()

    core.start()

    # greeting
    def greet_now(returning: bool = False) -> None:
        summary = None
        if not returning:
            try:
                summary = scheduler.startup_summary(
                    lambda span: router._do_agenda("", span)
                )
            except Exception:  # noqa: BLE001
                logger.debug("Startup summary failed", exc_info=True)
            if summary:
                summary = _GREETING.sub("", summary)
        elif missed:
            summary = "Пока вас не было: " + " ".join(missed)
            if len(summary) > 300:
                summary = f"Пока вас не было, пришло уведомлений: {len(missed)}."
                summary += " Они в окне Jarvis."
            missed.clear()
        core.greet(summary, returning=returning)

    greet_now()

    # reminders, mail, Telegram, activity
    def background() -> None:
        last_counts = 0.0
        while not stop.is_set():
            try:
                for notice in scheduler.check():
                    core.announce(notice.text, title=notice.title)
            except Exception:  # noqa: BLE001
                logger.debug("Reminder check failed", exc_info=True)
            if watcher is not None:
                try:
                    for notice in watcher.check():
                        if activity.away:
                            # Nobody to hear it: toast now, tell on return.
                            from openjarvis.assistant.notify import toast

                            toast(notice.title, notice.text)
                            core.log("notice", notice.text)
                            missed.append(notice.text)
                        else:
                            core.announce(notice.text, title=notice.title)
                except Exception:  # noqa: BLE001
                    logger.debug("Mail/Telegram check failed", exc_info=True)
            if time.monotonic() - last_counts > 180:
                last_counts = time.monotonic()
                _refresh_counts(router, counts)
            try:
                for event in activity.tick():
                    if event.kind == "returned" and event.minutes >= 1:
                        greet_now(returning=True)
                    elif event.kind == "break" and parts["breaks_on"]:
                        core.announce(event.text, title="Перерыв")
                    elif event.kind == "break_silent" and parts["breaks_on"]:
                        from openjarvis.assistant.notify import toast

                        toast("Перерыв", event.text)
                        core.log("notice", event.text)
            except Exception:  # noqa: BLE001
                logger.debug("Activity tick failed", exc_info=True)
            stop.wait(5)
        activity.flush()

    threading.Thread(target=background, name="jarvis-background", daemon=True).start()

    # ears
    listener = None
    if parts["session"] is not None:
        core.ack_player = make_ack_player(parts["session"], core.wake_reply)
        listener = _start_listener(core, parts["session"], config)
        apply_listening_settings(core, listener, config)
        core.extra_state["mic"] = lambda: {
            "error": listener.error,
            "level": round(listener.level),
            "restarts": listener.restarts,
        }

    def on_settings(saved: dict) -> None:
        if any(k.startswith("speech.") for k in saved):
            apply_listening_settings(core, listener, load_config())
        if "speech.voice_speed" in saved and parts["session"] is not None:
            parts["session"]._voice_prefs = None  # the next phrase uses the new speed

    srv.on_settings = on_settings

    # hotkeys from any program: stop speech (Ctrl+Alt+S), push-to-talk
    # (Ctrl+Alt+J: press, then say the command without «Джарвис»)
    try:
        from openjarvis.speech.interrupt import start_global_hotkey

        start_global_hotkey(getattr(config.speech, "stop_hotkey", "ctrl+alt+s"))
        ptt = getattr(config.speech, "push_to_talk_hotkey", "ctrl+alt+j")
        if ptt and listener is not None:
            start_global_hotkey(ptt, lambda: core.wake("hotkey"))
    except Exception:  # noqa: BLE001
        logger.debug("Hotkey unavailable", exc_info=True)

    # stage 4: health checks, repairs, «ready» notice
    from openjarvis.assistant.app.health import HealthMonitor, wait_until_ready
    from openjarvis.assistant.monitor import Alerts

    ack = core.ack_player
    health = HealthMonitor(
        listener=listener,
        model=core.model_name,
        voice=(getattr(ack, "voice_ok", None) or (lambda: None)),
        voice_enabled=lambda: core.voice_enabled,
        autostart=autostart_enabled,
    )
    core.extra_state["health"] = health.statuses

    def watch_health() -> None:
        ready = wait_until_ready(health, timeout=120)
        summary = health.summary()
        if ready:
            text = "Все системы в норме. Готов к работе."
            if summary != "Все системы в норме.":
                text = f"Готов к работе. {summary}"
        else:
            text = f"Запуск не завершён. {summary}"
        core.log("system", text)
        if autostart:
            _toast_ready(text)
        while not stop.wait(60):
            health.check()
            if getattr(ack, "voice_ok", lambda: None)() is False and core.voice_enabled:
                ack.retry()  # type: ignore[union-attr] - the voice may be back

    threading.Thread(target=watch_health, name="jarvis-health", daemon=True).start()

    # Stage 9: real problems are said once, then not again for a while.
    alerts = Alerts()

    def watch_system() -> None:
        from openjarvis.assistant import monitor

        while not stop.wait(30):
            if not bool(getattr(load_config().assistant, "system_alerts", True)):
                continue
            try:
                snap = monitor.snapshot(sample=0.3)
                for text in alerts.check(snap, _low_disk()):
                    core.announce(text, title="J.A.R.V.I.S. — система")
            except Exception:  # noqa: BLE001
                logger.debug("System check failed", exc_info=True)

    threading.Thread(target=watch_system, name="jarvis-system", daemon=True).start()

    # web server
    port = free_port()
    token = secrets.token_urlsafe(24)
    web = create_app(srv, token, port)
    server = _start_server(web, port)
    instance_file().write_text(
        json.dumps(
            {
                "port": port,
                "token": token,
                "pid": os.getpid(),
                # which copy of Jarvis this is (the installer stops only its own)
                "root": str(Path(__file__).resolve().parents[4]),
            }
        ),
        encoding="utf-8",
    )

    done = threading.Event()
    icon_ref: List[Any] = [None]
    native = None
    from openjarvis.assistant.app import window as native_window

    if native_window.available():
        native = native_window.NativeWindow(
            f"http://127.0.0.1:{port}/#t={token}",
            storage=app_dir() / "window",
            close_to_tray=lambda: bool(
                getattr(load_config().assistant, "close_to_tray", True)
            ),
        )

    window_lost = threading.Event()

    def open_win() -> None:
        if native is not None and not window_lost.is_set():
            native.show()
        else:
            open_window(port, token)

    def quit_app(reason: str = "Выход") -> None:
        if done.is_set():
            return
        logger.info("Quitting: %s", reason)
        stop.set()
        core.shutdown()
        if listener is not None:
            listener.stop()
        server.should_exit = True
        if icon_ref[0] is not None:
            try:
                icon_ref[0].stop()
            except Exception:  # noqa: BLE001
                pass
        done.set()
        if native is not None:
            native.destroy()

    srv.quit = lambda: quit_app("окно или команда")

    def restart_app() -> None:
        # A new Jarvis waits for this one to exit, then starts.
        start_detached(["--wait-pid", str(os.getpid())])
        quit_app("перезапуск")

    srv.restart = restart_app

    def selftest_context(live: bool):
        from openjarvis.assistant.selftest import Context

        session = parts["session"]

        def synth(text: str) -> bytes:
            backend = session.get_tts_backend()
            kwargs = session.synth_kwargs_for(backend, _Quiet())
            return session._synthesize(backend, text, kwargs).audio

        ears = listener
        hears = ears is not None and not getattr(ears, "stt_error", None)
        return Context(
            router=router,
            synth=synth if session is not None else None,
            # late-bound: the Whisper model may finish loading after start-up
            transcribe=(lambda wav: ears.transcribe(wav)) if hears else None,
            listener=ears,
            autostart=autostart_enabled,
            core=core,
            live=live,
            windows=getattr(router, "windows", None),
        )

    srv.selftest = selftest_context
    srv.show_window = open_win
    if native is not None:
        native.on_quit = lambda: quit_app("окно")
        run_tray(core, open_win, lambda: quit_app("трей"), icon_ref, background=True)
        try:
            # Blocks on the main thread until Выход (tray, window or API).
            native.run(hidden=not window or autostart)
        except Exception:  # noqa: BLE001 - no WebView2: fall back to Edge
            logger.exception("Native window failed; using the browser window")
            native = None
            if window:
                open_window(port, token)
            while not done.wait(1.0):
                pass
        if not done.is_set():
            # The window's loop ended without «Выход»: WebView2 crashed or
            # was closed by Windows (seen with a game on a full graphics
            # card). Jarvis keeps listening; the window opens in Edge.
            logger.warning("Native window ended; Jarvis keeps running")
            window_lost.set()
            try:
                while not done.wait(1.0):
                    pass
            except KeyboardInterrupt:
                quit_app("Ctrl+C")
    else:
        if window and not autostart:
            open_win()
        elif window and autostart:
            # At logon the desktop is still loading: open a bit later.
            threading.Timer(8.0, open_win).start()
        icon = run_tray(core, open_win, lambda: quit_app("трей"), icon_ref)
        if icon is None:
            try:
                while not done.wait(1.0):
                    pass
            except KeyboardInterrupt:
                quit_app()
    try:
        instance_file().unlink()
    except OSError:
        pass
    return 0


def _low_disk() -> Optional[str]:
    """«на диске C: осталось 4 ГБ», only when it is really low."""
    try:
        from openjarvis.assistant.system_tools import drives, human_size

        for mount, total, free in drives():
            if total and free < 5 << 30:
                disk = mount.rstrip(chr(92))
                return f"на диске {disk} осталось всего {human_size(free)}"
    except Exception:  # noqa: BLE001
        pass
    return None


def _toast_ready(status: str) -> None:
    """At logon Jarvis starts hidden: say in a notification that he is up."""
    try:
        from openjarvis.assistant.notify import toast

        toast(
            "J.A.R.V.I.S.",
            f"{status} Скажите «Джарвис» или нажмите Ctrl+Alt+J. "
            "Окно — значок у часов.",
        )
    except Exception:  # noqa: BLE001
        logger.debug("Ready notification failed", exc_info=True)


def _refresh_counts(router: Any, counts: dict) -> None:
    try:
        if router.mail is not None and router.mail.connected:
            letters = len(router.mail.unread(limit=50))
            counts["mail"] = "50+" if letters >= 50 else letters
    except Exception:  # noqa: BLE001
        logger.debug("Mail count failed", exc_info=True)
    try:
        if router.telegram is not None and router.telegram.connected:
            counts["telegram"] = len(router.telegram.unread(limit=50, per_chat=1))
    except Exception:  # noqa: BLE001
        logger.debug("Telegram count failed", exc_info=True)


def _keep_alive_rule(config: Any, router: Any):
    normal = getattr(config.assistant, "model_keep_alive", "30m") or None
    gaming = getattr(config.assistant, "model_keep_alive_gaming", "20s") or normal

    def rule() -> Optional[str]:
        activity = getattr(router, "activity", None)
        current = getattr(activity, "current", None)
        return gaming if getattr(current, "game", None) else normal

    return rule


def _quick_stt(backend: Any) -> Any:
    """A small Whisper on the CPU for the glance at every phrase («is it
    Джарвис?»), so background talk does not load the graphics card or a big
    model. ``None`` when the main backend is small already or not Whisper."""
    try:
        from openjarvis.speech.faster_whisper import FasterWhisperBackend

        if not isinstance(backend, FasterWhisperBackend):
            return None
        if getattr(backend, "_model_size", "") in ("tiny", "base"):
            return None
        if getattr(backend, "_device", "cpu") == "cpu":
            # The main model is on the CPU already: it glances at the first
            # seconds itself. A second model would only take memory and
            # hear the name worse (base missed «Джарвис» where small did not).
            return None
        quick = FasterWhisperBackend(
            model_size="base", device="cpu", compute_type="int8"
        )
        quick._ensure_model()
        return quick
    except Exception:  # noqa: BLE001 - the main model does the glance then
        logger.debug("Quick speech model unavailable", exc_info=True)
        return None


def _start_listener(core: Any, session: Any, config: Any = None):
    from openjarvis.assistant.app.wake import WakeListener, stt_transcriber

    def start() -> None:
        try:
            backend = session.get_stt_backend()
        except Exception:  # noqa: BLE001
            backend = None
        if backend is None:
            listener.stt_error = "модель распознавания не загрузилась"
            core.log("system", "Распознавание речи недоступно: команды только текстом.")
            return
        language = session.get_stt_language()
        if language == "ru" and getattr(
            getattr(config, "speech", None), "english_commands", True
        ):
            language = "ru+en"  # English commands too («Jarvis, open Discord»)
        listener.transcribe = stt_transcriber(
            backend, language, quick_backend=_quick_stt(backend)
        )
        listener.start()

    listener = WakeListener(core, transcribe=lambda wav: "")
    threading.Thread(target=start, name="jarvis-ears-start", daemon=True).start()
    return listener


def _start_server(web: Any, port: int):
    import uvicorn

    config = uvicorn.Config(
        web, host="127.0.0.1", port=port, log_level="warning", access_log=False
    )
    server = uvicorn.Server(config)
    server.install_signal_handlers = lambda: None  # not the main thread
    threading.Thread(target=server.run, name="jarvis-web", daemon=True).start()
    for _ in range(100):
        if server.started:
            break
        time.sleep(0.05)
    return server


def _config_path() -> Path:
    from openjarvis.core.config import DEFAULT_CONFIG_DIR

    return Path(os.environ.get("OPENJARVIS_CONFIG", DEFAULT_CONFIG_DIR / "config.toml"))


def _setup_logging() -> None:
    from logging.handlers import RotatingFileHandler

    folder = app_dir() / "logs"
    folder.mkdir(parents=True, exist_ok=True)
    handler = RotatingFileHandler(
        folder / "app.log", maxBytes=2_000_000, backupCount=3, encoding="utf-8"
    )
    handler.setFormatter(
        logging.Formatter("%(asctime)s %(levelname)s %(name)s: %(message)s")
    )
    root = logging.getLogger()
    root.addHandler(handler)
    root.setLevel(logging.INFO)
    logging.getLogger("openjarvis.assistant.app").setLevel(logging.DEBUG)
    # Request lines carry mail ids and search queries, Telethon's carry
    # connection details: keep only their warnings.
    for noisy in ("httpx", "httpcore", "telethon", "faster_whisper", "urllib3"):
        logging.getLogger(noisy).setLevel(logging.WARNING)


def _no_console_streams() -> None:
    """Under pythonw there is no console: sys.stdout/stderr are None and the
    first print (a progress bar, a warning) would kill the app. Send them to
    the log folder instead."""
    if sys.stdout is not None and sys.stderr is not None:
        return
    folder = app_dir() / "logs"
    folder.mkdir(parents=True, exist_ok=True)
    stream = open(  # noqa: SIM115 - lives as long as the process
        folder / "console.log", "a", encoding="utf-8", buffering=1
    )
    if sys.stdout is None:
        sys.stdout = stream
    if sys.stderr is None:
        sys.stderr = stream


def _wait_for_exit(pid_arg: List[str], seconds: float = 30.0) -> None:
    """After «Перезапустить»: let the old Jarvis close first."""
    try:
        import psutil

        proc = psutil.Process(int(pid_arg[0]))
        proc.wait(timeout=seconds)
    except Exception:  # noqa: BLE001 - already gone, or no such process
        pass


def main(argv: Optional[List[str]] = None) -> int:
    _no_console_streams()
    _setup_logging()
    args = list(sys.argv[1:] if argv is None else argv)
    logger.info(
        "Starting J.A.R.V.I.S. (pid %s%s)",
        os.getpid(),
        ", at logon" if "--autostart" in args else "",
    )
    if "--wait-pid" in args:
        _wait_for_exit(args[args.index("--wait-pid") + 1 :][:1])
    try:
        return run(
            window="--no-window" not in args,
            voice="--no-voice" not in args,
            listen="--no-listen" not in args,
            autostart="--autostart" in args,
        )
    except Exception:
        logger.exception("J.A.R.V.I.S. stopped with an error")
        raise


if __name__ == "__main__":
    sys.exit(main())
