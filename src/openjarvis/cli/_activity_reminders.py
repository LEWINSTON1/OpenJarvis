"""Break reminders for ``jarvis chat``: long gaming or video sessions.

A background thread samples what is running once a minute:

* a **game** is any process started from an installed Steam or Epic game's
  folder (found from the launchers' manifests);
* a **video** is a foreground media player, or a foreground browser window
  whose title names a video site (YouTube, Кинопоиск, Netflix, ...).

After ``game_minutes`` / ``video_minutes`` of continuous activity it delivers
a reminder, then repeats every ``repeat_minutes``. A pause of
``break_minutes`` resets the timer. Reminders are only delivered while the
chat is idle (waiting at its prompt), never while recording or answering.
"""

from __future__ import annotations

import logging
import os
import re
import sys
import threading
import time
from dataclasses import dataclass
from typing import Callable, Dict, List, Optional, Tuple

logger = logging.getLogger(__name__)

_PLAYERS = {
    "vlc.exe",
    "mpc-hc.exe",
    "mpc-hc64.exe",
    "mpc-be.exe",
    "mpc-be64.exe",
    "potplayer.exe",
    "potplayermini.exe",
    "potplayermini64.exe",
    "wmplayer.exe",
    "video.ui.exe",
    "microsoft.media.player.exe",
    "mpv.exe",
    "kmplayer.exe",
    "kmplayer64x.exe",
    "gom.exe",
}
_BROWSERS = {
    "chrome.exe",
    "msedge.exe",
    "firefox.exe",
    "opera.exe",
    "opera_gx.exe",
    "browser.exe",  # Yandex Browser
    "brave.exe",
    "vivaldi.exe",
}
_VIDEO_TITLES = re.compile(
    r"youtube|netflix|кинопоиск|kinopoisk|\bivi\b|okko|\bwink\b|twitch|"
    r"prime video|disney\+|hdrezka|rezka|смотреть онлайн|vk видео|vk video|"
    r"rutube|кино|сериал|фильм",
    re.IGNORECASE,
)


@dataclass(frozen=True, slots=True)
class Activity:
    game: Optional[str] = None  # name of the running game
    video: bool = False


# ---------------------------------------------------------------------------
# Messages
# ---------------------------------------------------------------------------


def _plural_ru(n: int, one: str, few: str, many: str) -> str:
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


def format_duration(minutes: int, language: str = "ru") -> str:
    hours, mins = divmod(max(0, int(minutes)), 60)
    parts: List[str] = []
    if language.startswith("ru"):
        if hours:
            parts.append(f"{hours} {_plural_ru(hours, 'час', 'часа', 'часов')}")
        if mins or not hours:
            parts.append(f"{mins} {_plural_ru(mins, 'минуту', 'минуты', 'минут')}")
    else:
        if hours:
            parts.append(f"{hours} hour{'s' if hours != 1 else ''}")
        if mins or not hours:
            parts.append(f"{mins} minute{'s' if mins != 1 else ''}")
    return " ".join(parts)


def reminder_text(kind: str, label: str, minutes: int, language: str = "ru") -> str:
    duration = format_duration(minutes, language)
    if language.startswith("ru"):
        if kind == "game":
            return (
                f"Вы играете в {label} уже {duration}. Может, сделаете перерыв? "
                "Встаньте, разомнитесь и дайте глазам отдохнуть."
            )
        return f"Вы смотрите видео уже {duration}. Может, пора сделать перерыв?"
    if kind == "game":
        return (
            f"You've been playing {label} for {duration}. Maybe take a break? "
            "Stand up, stretch and rest your eyes."
        )
    return f"You've been watching videos for {duration}. Maybe it's time for a break?"


# ---------------------------------------------------------------------------
# Session tracking (pure logic, clock injected)
# ---------------------------------------------------------------------------


@dataclass(slots=True)
class _Session:
    start: float
    last_seen: float
    last_reminded: Optional[float] = None
    label: str = ""


class ReminderTracker:
    """Turn periodic activity samples into reminder messages."""

    def __init__(
        self,
        *,
        game_minutes: int = 120,
        video_minutes: int = 150,
        repeat_minutes: int = 30,
        break_minutes: int = 10,
        language: str = "ru",
    ) -> None:
        self._threshold = {"game": game_minutes * 60, "video": video_minutes * 60}
        self._repeat = max(1, repeat_minutes) * 60
        self._gap = max(1, break_minutes) * 60
        self._language = language
        self._sessions: Dict[str, Optional[_Session]] = {"game": None, "video": None}

    def update(self, now: float, activity: Activity) -> List[str]:
        messages: List[str] = []
        current = {
            "game": activity.game,
            "video": "video" if activity.video else None,
        }
        for kind, label in current.items():
            session = self._sessions[kind]
            if session is not None and now - session.last_seen > self._gap:
                session = None  # took a long enough break
            if label is None:
                self._sessions[kind] = session
                continue
            if session is None:
                session = _Session(start=now, last_seen=now, label=label)
            session.last_seen = now
            session.label = label
            self._sessions[kind] = session
            threshold = self._threshold[kind]
            if threshold <= 0:
                continue
            elapsed = now - session.start
            due = elapsed >= threshold and (
                session.last_reminded is None
                or now - session.last_reminded >= self._repeat
            )
            if due:
                session.last_reminded = now
                messages.append(
                    reminder_text(kind, label, int(elapsed // 60), self._language)
                )
        return messages


# ---------------------------------------------------------------------------
# Sampling the real machine
# ---------------------------------------------------------------------------


def _foreground_window() -> Tuple[str, str]:
    """Return ``(process name, window title)`` of the foreground window."""
    if sys.platform != "win32":
        return "", ""
    try:
        import ctypes
        from ctypes import wintypes

        import psutil

        user32 = ctypes.windll.user32  # type: ignore[attr-defined]
        hwnd = user32.GetForegroundWindow()
        if not hwnd:
            return "", ""
        length = user32.GetWindowTextLengthW(hwnd)
        buffer = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buffer, length + 1)
        pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        name = psutil.Process(pid.value).name().lower() if pid.value else ""
        return name, buffer.value
    except Exception:
        logger.debug("Foreground window lookup failed", exc_info=True)
        return "", ""


def is_video(process_name: str, title: str) -> bool:
    name = process_name.lower()
    if name in _PLAYERS:
        return True
    return name in _BROWSERS and bool(_VIDEO_TITLES.search(title or ""))


class SystemSampler:
    """Sample running games and the foreground window."""

    _REFRESH_SECONDS = 600

    def __init__(self) -> None:
        self._game_dirs: List[Tuple[str, str]] = []
        self._refreshed = 0.0

    def _refresh_games(self) -> None:
        from openjarvis.tools._windows_apps import installed_games

        dirs = []
        for game in installed_games():
            if game.install_dir:
                folder = os.path.normcase(os.path.abspath(game.install_dir))
                dirs.append((folder.rstrip("\\/") + os.sep, game.name))
        self._game_dirs = dirs
        self._refreshed = time.monotonic()

    def running_game(self) -> Optional[str]:
        if (
            not self._game_dirs
            or time.monotonic() - self._refreshed > self._REFRESH_SECONDS
        ):
            try:
                self._refresh_games()
            except Exception:
                logger.debug("Game discovery failed", exc_info=True)
        if not self._game_dirs:
            return None
        try:
            import psutil
        except ImportError:
            return None
        for proc in psutil.process_iter(["exe"]):
            exe = proc.info.get("exe")
            if not exe:
                continue
            path = os.path.normcase(exe)
            for folder, name in self._game_dirs:
                if path.startswith(folder):
                    return name
        return None

    def __call__(self) -> Activity:
        name, title = _foreground_window()
        return Activity(game=self.running_game(), video=is_video(name, title))


# ---------------------------------------------------------------------------
# Background thread with chat-turn gating
# ---------------------------------------------------------------------------


class ActivityReminders:
    """Sample activity in the background; deliver reminders between turns."""

    _POLL_SECONDS = 2.0

    def __init__(
        self,
        deliver: Callable[[str], None],
        *,
        tracker: Optional[ReminderTracker] = None,
        sampler: Optional[Callable[[], Activity]] = None,
        check_seconds: float = 60.0,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._deliver = deliver
        self._tracker = tracker or ReminderTracker()
        self._sampler = sampler or SystemSampler()
        self._check = max(1.0, float(check_seconds))
        self._clock = clock
        self._pending: List[str] = []
        self._idle = False
        self._state = threading.Lock()
        # Held while the chat records/answers, or while a reminder is spoken.
        self._voice = threading.Lock()
        self._turn_holds_voice = False
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._tracking = True

    @classmethod
    def from_config(
        cls, config: object, deliver: Callable[[str], None]
    ) -> Optional["ActivityReminders"]:
        cfg = getattr(config, "reminders", None)
        if cfg is None or not getattr(cfg, "enabled", False):
            return None
        speech = getattr(config, "speech", None)
        language = (getattr(speech, "language", "") or "ru").lower()
        tracker = ReminderTracker(
            game_minutes=cfg.game_minutes,
            video_minutes=cfg.video_minutes,
            repeat_minutes=cfg.repeat_minutes,
            break_minutes=cfg.break_minutes,
            language=language,
        )
        return cls(deliver, tracker=tracker, check_seconds=cfg.check_seconds)

    @classmethod
    def gate_only(cls, deliver: Callable[[str], None]) -> "ActivityReminders":
        """Queue + turn gating only, without activity tracking.

        Used to deliver scheduled reminders when break reminders are off.
        """
        gate = cls(deliver, sampler=lambda: None)  # type: ignore[arg-type]
        gate._tracking = False
        return gate

    def queue(self, messages: List[str]) -> None:
        """Deliver *messages* at the next idle moment (thread-safe)."""
        if messages:
            with self._state:
                self._pending.extend(messages)

    # -- chat turn gating ---------------------------------------------------

    def begin_turn(self) -> None:
        """The user submitted input: stop delivering until the turn ends."""
        with self._state:
            self._idle = False
        if not self._turn_holds_voice:
            self._voice.acquire()  # waits for a reminder being spoken
            self._turn_holds_voice = True

    def end_turn(self) -> None:
        """The chat is back at its prompt: reminders may be delivered."""
        if self._turn_holds_voice:
            self._turn_holds_voice = False
            self._voice.release()
        with self._state:
            self._idle = True

    # -- lifecycle ------------------------------------------------------------

    def start(self) -> None:
        if self._thread is not None:
            return
        self._thread = threading.Thread(
            target=self._run, name="jarvis-reminders", daemon=True
        )
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=5)

    def tick(self) -> None:
        """Take one sample and queue any reminders (also used by tests)."""
        if not self._tracking:
            return
        try:
            activity = self._sampler()
        except Exception:
            logger.debug("Activity sampling failed", exc_info=True)
            return
        messages = self._tracker.update(self._clock(), activity)
        if messages:
            with self._state:
                self._pending.extend(messages)

    def flush(self) -> None:
        """Deliver queued reminders if the chat is idle."""
        with self._state:
            if not self._idle or not self._pending:
                return
        if not self._voice.acquire(blocking=False):
            return
        try:
            with self._state:
                if not self._idle:
                    return
                messages, self._pending = self._pending, []
            for text in messages:
                try:
                    self._deliver(text)
                except Exception:
                    logger.debug("Reminder delivery failed", exc_info=True)
        finally:
            self._voice.release()

    def _run(self) -> None:
        next_check = 0.0
        while not self._stop.is_set():
            now = time.monotonic()
            if now >= next_check:
                self.tick()
                next_check = now + self._check
            self.flush()
            self._stop.wait(self._POLL_SECONDS)


__all__ = [
    "Activity",
    "ActivityReminders",
    "ReminderTracker",
    "SystemSampler",
    "format_duration",
    "is_video",
    "reminder_text",
]
