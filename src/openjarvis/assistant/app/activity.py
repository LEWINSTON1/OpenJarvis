"""Activity monitor (stage 6): what is in front of the user, for how long.

Every few seconds it looks at the foreground window, whether a game is
running and how long the keyboard and mouse have been idle. From that:

- time per program per day (``activity_daily``) and game / video sessions
  (``activity_sessions``) — program names and durations only; window titles
  are used in memory to spot videos and are never stored;
- **away / back**: idle for ``away_minutes`` → away; the first input after
  that → "returned" (the app greets the user);
- **break reminders**: after ``game_minutes`` of play (``video_minutes`` of
  video) a break is due. For games it is delivered at a natural pause — the
  game is not in front (menu, alt-tab, launcher) or there has been no input
  for ``pause_seconds`` (between rounds, loading) — never in the middle of
  active play. If no pause comes for ``hard_minutes``, a silent toast is
  shown instead of speaking.

No screenshots, no audio, no keystrokes: only "seconds since last input"
from Windows (``GetLastInputInfo``).
"""

from __future__ import annotations

import logging
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, Optional
from zoneinfo import ZoneInfo

from openjarvis.assistant.db import AssistantDB

logger = logging.getLogger(__name__)


@dataclass
class Sample:
    process: str = ""  # foreground process, e.g. "chrome.exe"
    title: str = ""  # foreground window title (memory only)
    idle: float = 0.0  # seconds since the last keyboard/mouse input
    game: Optional[str] = None  # a running game, foreground or not
    game_foreground: bool = False
    video: bool = False


@dataclass
class ActivityEvent:
    kind: str  # break | break_silent | returned | away
    text: str
    minutes: int = 0


@dataclass
class _Session:
    kind: str
    app: str
    started: float
    last_seen: float
    reminded_at: Optional[float] = None
    due_since: Optional[float] = None


@dataclass
class ActivitySettings:
    game_minutes: int = 120
    video_minutes: int = 150
    repeat_minutes: int = 30
    break_minutes: int = 10
    away_minutes: int = 10
    pause_seconds: int = 20
    hard_minutes: int = 45
    present_idle_seconds: int = 120


def _plural(n: int, one: str, few: str, many: str) -> str:
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


def say_minutes(minutes: int) -> str:
    hours, mins = divmod(max(0, int(minutes)), 60)
    parts = []
    if hours:
        parts.append(f"{hours} {_plural(hours, 'час', 'часа', 'часов')}")
    if mins or not hours:
        parts.append(f"{mins} {_plural(mins, 'минуту', 'минуты', 'минут')}")
    return " ".join(parts)


class ActivityMonitor:
    def __init__(
        self,
        db: AssistantDB,
        *,
        sample: Optional[Callable[[], Sample]] = None,
        settings: Optional[ActivitySettings] = None,
        tz: str = "Asia/Yerevan",
        clock: Callable[[], float] = time.time,
    ) -> None:
        self.db = db
        self._sample = sample or WindowsSampler()
        self.settings = settings or ActivitySettings()
        self.tz = ZoneInfo(tz)
        self._clock = clock
        self._last_tick: Optional[float] = None
        self._sessions: Dict[str, _Session] = {}
        self._pending: Dict[tuple, float] = {}
        self._last_flush = clock()
        self.away = False
        self._away_since: Optional[float] = None
        self.current: Sample = Sample()

    # -- storage -------------------------------------------------------------

    def _day(self, at: float) -> str:
        return datetime.fromtimestamp(at, self.tz).strftime("%Y-%m-%d")

    def _add(self, at: float, app: str, kind: str, seconds: float) -> None:
        key = (self._day(at), app, kind)
        self._pending[key] = self._pending.get(key, 0.0) + seconds

    def flush(self) -> None:
        pending, self._pending = self._pending, {}
        for (day, app, kind), seconds in pending.items():
            whole = int(round(seconds))
            if whole <= 0:
                continue
            self.db.execute(
                "INSERT INTO activity_daily (day, app, kind, seconds) VALUES (?,?,?,?)"
                " ON CONFLICT(day, app) DO UPDATE SET seconds = seconds + ?,"
                " kind = excluded.kind",
                (day, app, kind, whole, whole),
            )
        self._last_flush = self._clock()

    def _close_session(self, session: _Session) -> None:
        seconds = int(session.last_seen - session.started)
        if seconds < 60:
            return
        iso = lambda t: datetime.fromtimestamp(t, timezone.utc).isoformat(  # noqa: E731
            timespec="seconds"
        )
        self.db.execute(
            "INSERT INTO activity_sessions (kind, app, started_at, ended_at, seconds)"
            " VALUES (?,?,?,?,?)",
            (session.kind, session.app, iso(session.started), iso(session.last_seen),
             seconds),
        )  # fmt: skip

    # -- the tick ------------------------------------------------------------

    def tick(self) -> List[ActivityEvent]:
        now = self._clock()
        try:
            sample = self._sample()
        except Exception:  # noqa: BLE001
            logger.debug("Activity sample failed", exc_info=True)
            return []
        self.current = sample
        dt = 0.0 if self._last_tick is None else min(now - self._last_tick, 60.0)
        self._last_tick = now
        s = self.settings
        events: List[ActivityEvent] = []

        watching = sample.video or (sample.game is not None and sample.game_foreground)
        present = sample.idle < s.present_idle_seconds or watching

        # away / back
        if not self.away and sample.idle >= s.away_minutes * 60 and not watching:
            self.away = True
            self._away_since = now - sample.idle
            events.append(ActivityEvent("away", ""))
        elif self.away and sample.idle < 5:
            self.away = False
            minutes = int((now - (self._away_since or now)) // 60)
            self._away_since = None
            events.append(ActivityEvent("returned", "", minutes))

        # time per program
        if present and dt:
            if sample.game and sample.game_foreground:
                self._add(now, sample.game, "game", dt)
            elif sample.process:
                kind = "video" if sample.video else "app"
                self._add(now, _app_name(sample.process), kind, dt)

        # sessions
        active: Dict[str, str] = {}
        if sample.game:
            active["game"] = sample.game
        if sample.video:
            active["video"] = "video"
        for kind in ("game", "video"):
            session = self._sessions.get(kind)
            app = active.get(kind)
            if app and (session is None or session.app != app):
                if session is not None:
                    self._close_session(session)
                session = _Session(kind, app, now, now)
                self._sessions[kind] = session
            elif app and session is not None:
                session.last_seen = now
            elif (
                session is not None and now - session.last_seen >= s.break_minutes * 60
            ):
                self._close_session(session)
                del self._sessions[kind]

        events += self._breaks(now, sample)
        if now - self._last_flush >= 60:
            self.flush()
        return events

    def _breaks(self, now: float, sample: Sample) -> List[ActivityEvent]:
        s = self.settings
        events: List[ActivityEvent] = []
        for kind, limit in (("game", s.game_minutes), ("video", s.video_minutes)):
            session = self._sessions.get(kind)
            if session is None or session.last_seen < now - 30:
                continue
            played = (now - session.started) / 60
            since = (
                (now - session.reminded_at) / 60
                if session.reminded_at is not None
                else None
            )
            due = played >= limit and (since is None or since >= s.repeat_minutes)
            if not due:
                session.due_since = None
                continue
            if session.due_since is None:
                session.due_since = now
            minutes = int(played)
            text = self._break_text(kind, session.app, minutes)
            if kind == "video":
                good = True
            else:
                good = (not sample.game_foreground) or sample.idle >= s.pause_seconds
            if good:
                events.append(ActivityEvent("break", text, minutes))
                session.reminded_at = now
                session.due_since = None
            elif now - session.due_since >= s.hard_minutes * 60:
                events.append(ActivityEvent("break_silent", text, minutes))
                session.reminded_at = now
                session.due_since = None
        return events

    @staticmethod
    def _break_text(kind: str, app: str, minutes: int) -> str:
        if kind == "game":
            return (
                f"Сэр, вы играете в {app} уже {say_minutes(minutes)}. "
                "Может, сделаем перерыв минут на десять?"
            )
        return (
            f"Сэр, вы смотрите видео уже {say_minutes(minutes)}. "
            "Глазам не помешает отдых."
        )

    # -- reports -------------------------------------------------------------

    def today(self) -> Dict[str, Any]:
        self.flush()
        day = self._day(self._clock())
        rows = self.db.query(
            "SELECT app, kind, seconds FROM activity_daily WHERE day = ?"
            " ORDER BY seconds DESC",
            (day,),
        )
        total = sum(r["seconds"] for r in rows)
        games = sum(r["seconds"] for r in rows if r["kind"] == "game")
        video = sum(r["seconds"] for r in rows if r["kind"] == "video")
        sessions = {
            kind: {
                "app": sess.app,
                "minutes": int((self._clock() - sess.started) // 60),
            }
            for kind, sess in self._sessions.items()
        }
        return {
            "day": day,
            "total_minutes": total // 60,
            "game_minutes": games // 60,
            "video_minutes": video // 60,
            "apps": [
                {"app": r["app"], "kind": r["kind"], "minutes": r["seconds"] // 60}
                for r in rows[:12]
            ],
            "sessions": sessions,
            "idle_seconds": int(self.current.idle),
            "away": self.away,
            "foreground": _app_name(self.current.process)
            if self.current.process
            else "",
            "uptime_minutes": uptime_minutes(),
        }

    def week(self) -> List[Dict[str, Any]]:
        rows = self.db.query(
            "SELECT day, SUM(seconds) AS total,"
            " SUM(CASE WHEN kind = 'game' THEN seconds ELSE 0 END) AS games"
            " FROM activity_daily GROUP BY day ORDER BY day DESC LIMIT 7"
        )
        return [
            {"day": r["day"], "total_minutes": r["total"] // 60,
             "game_minutes": r["games"] // 60}
            for r in rows
        ]  # fmt: skip

    def describe_today(self) -> str:
        data = self.today()
        text = f"Сегодня вы за компьютером {say_minutes(data['total_minutes'])}"
        if data["game_minutes"]:
            text += f", из них в играх {say_minutes(data['game_minutes'])}"
        return text + "."


# -- Windows sampling --------------------

_FRIENDLY = {
    "chrome.exe": "Google Chrome",
    "msedge.exe": "Microsoft Edge",
    "firefox.exe": "Firefox",
    "browser.exe": "Яндекс Браузер",
    "discord.exe": "Discord",
    "telegram.exe": "Telegram",
    "steam.exe": "Steam",
    "steamwebhelper.exe": "Steam",
    "explorer.exe": "Проводник",
    "code.exe": "VS Code",
    "windowsterminal.exe": "Терминал",
    "powershell.exe": "PowerShell",
    "y.music.exe": "Яндекс Музыка",
    "yandex music.exe": "Яндекс Музыка",
}


def _app_name(process: str) -> str:
    name = (process or "").lower()
    if name in _FRIENDLY:
        return _FRIENDLY[name]
    return name[:-4] if name.endswith(".exe") else name


def idle_seconds() -> float:
    if sys.platform != "win32":
        return 0.0
    import ctypes
    from ctypes import wintypes

    class LASTINPUTINFO(ctypes.Structure):
        _fields_ = [("cbSize", wintypes.UINT), ("dwTime", wintypes.DWORD)]

    info = LASTINPUTINFO()
    info.cbSize = ctypes.sizeof(LASTINPUTINFO)
    if not ctypes.windll.user32.GetLastInputInfo(ctypes.byref(info)):
        return 0.0
    millis = ctypes.windll.kernel32.GetTickCount() - info.dwTime
    return max(0.0, (millis & 0xFFFFFFFF) / 1000.0)


def uptime_minutes() -> int:
    try:
        import psutil

        return int((time.time() - psutil.boot_time()) // 60)
    except Exception:  # noqa: BLE001
        return 0


@dataclass
class WindowsSampler:
    """Foreground window, running game and idle time on Windows."""

    games: Any = None
    _game: Optional[str] = None
    _game_checked: float = 0.0
    _game_exes: Dict[int, str] = field(default_factory=dict)

    def __call__(self) -> Sample:
        from openjarvis.cli._activity_reminders import (
            SystemSampler,
            _foreground_window,
            is_video,
        )

        if self.games is None:
            self.games = SystemSampler()
        process, title = _foreground_window()
        now = time.monotonic()
        if now - self._game_checked > 30:  # scanning processes is not free
            self._game = self.games.running_game()
            self._game_checked = now
        game_fg = False
        if self._game:
            game_fg = self._foreground_is_game(process)
        return Sample(
            process=process,
            title=title,
            idle=idle_seconds(),
            game=self._game,
            game_foreground=game_fg,
            video=is_video(process, title),
        )

    def _foreground_is_game(self, process: str) -> bool:
        """The foreground process lives in a game folder."""
        try:
            import ctypes
            from ctypes import wintypes

            import psutil

            hwnd = ctypes.windll.user32.GetForegroundWindow()
            pid = wintypes.DWORD()
            ctypes.windll.user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            exe = psutil.Process(pid.value).exe()
        except Exception:  # noqa: BLE001
            return False
        import os

        path = os.path.normcase(exe)
        return any(path.startswith(folder) for folder, _ in self.games._game_dirs)


__all__ = [
    "ActivityEvent",
    "ActivityMonitor",
    "ActivitySettings",
    "Sample",
    "WindowsSampler",
    "idle_seconds",
    "say_minutes",
]
