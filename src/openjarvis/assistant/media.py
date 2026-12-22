"""Media playback through Windows' System Media Transport Controls (SMTC).

Every modern player (Яндекс Музыка, Spotify, browsers playing YouTube,
Windows Media Player, VLC...) publishes a *media session* to Windows. Through
it Jarvis can see what is playing and press play / pause / next in a specific
app, instead of sending a global media key and hoping the right app reacts.

Needs the ``winrt-Windows.Media.Control`` package (``--extra assistant``).
Without it, or on other systems, :class:`MediaSessions` reports itself as
unavailable and the router falls back to media keys.
"""

from __future__ import annotations

import asyncio
import logging
import sys
import threading
import time
from dataclasses import dataclass
from typing import Any, Callable, List, Optional

logger = logging.getLogger(__name__)

# GlobalSystemMediaTransportControlsSessionPlaybackStatus
STATUS_NAMES = {
    0: "closed",
    1: "opened",
    2: "changing",
    3: "stopped",
    4: "playing",
    5: "paused",
}

YANDEX_MUSIC_HINT = "yandex.music"


@dataclass
class MediaSession:
    app_id: str
    status: str
    title: str = ""
    artist: str = ""
    position: float = 0.0  # seconds into the track (0 when unknown)
    duration: float = 0.0  # length of the track (0 when unknown)

    @property
    def playing(self) -> bool:
        return self.status == "playing"

    def describe(self) -> str:
        if self.title and self.artist:
            return f"{self.artist} — {self.title}"
        return self.title or self.artist or ""


def _seconds(value: Any) -> float:
    """A WinRT TimeSpan (timedelta, or 100-ns ticks) in seconds."""
    if value is None:
        return 0.0
    if hasattr(value, "total_seconds"):
        return float(value.total_seconds())
    duration = getattr(value, "duration", value)
    try:
        return float(duration) / 10_000_000
    except (TypeError, ValueError):
        return 0.0


def _run_async(coro_factory: Callable[[], Any], timeout: float = 5.0) -> Any:
    """Run a coroutine on a private event loop in a helper thread.

    The chat loop may already own an event loop (or none at all); a thread
    with its own ``asyncio.run`` works in both cases.
    """
    box: dict = {}

    def worker() -> None:
        try:
            box["value"] = asyncio.run(coro_factory())
        except BaseException as exc:  # noqa: BLE001 - re-raised below
            box["error"] = exc

    thread = threading.Thread(target=worker, name="jarvis-media", daemon=True)
    thread.start()
    thread.join(timeout)
    if thread.is_alive():
        raise TimeoutError("media session request timed out")
    if "error" in box:
        raise box["error"]
    return box.get("value")


class MediaSessions:
    """Thin synchronous wrapper over the SMTC session manager."""

    def __init__(self, manager_factory: Optional[Callable[[], Any]] = None) -> None:
        self._factory = manager_factory
        if self._factory is None and sys.platform == "win32":
            try:
                from winrt.windows.media.control import (
                    GlobalSystemMediaTransportControlsSessionManager as Manager,
                )

                self._factory = Manager.request_async
            except Exception:  # noqa: BLE001 - optional dependency
                logger.debug("winrt media control unavailable", exc_info=True)

    @property
    def available(self) -> bool:
        return self._factory is not None

    # -- reading ---------------------------------------------------------

    async def _sessions_async(self) -> List[MediaSession]:
        manager = await self._factory()
        result: List[MediaSession] = []
        for session in manager.get_sessions():
            status = STATUS_NAMES.get(
                int(session.get_playback_info().playback_status), "unknown"
            )
            title = artist = ""
            try:
                props = await session.try_get_media_properties_async()
                title, artist = props.title or "", props.artist or ""
            except Exception:  # noqa: BLE001 - some players expose no metadata
                pass
            position = duration = 0.0
            try:
                timeline = session.get_timeline_properties()
                position = _seconds(timeline.position)
                duration = _seconds(timeline.end_time) - _seconds(timeline.start_time)
            except Exception:  # noqa: BLE001 - not every player has a timeline
                pass
            app_id = session.source_app_user_model_id or ""
            result.append(
                MediaSession(app_id, status, title, artist, position, max(duration, 0))
            )
        return result

    def sessions(self) -> List[MediaSession]:
        if not self.available:
            return []
        try:
            return _run_async(self._sessions_async)
        except Exception:  # noqa: BLE001
            logger.debug("Could not read media sessions", exc_info=True)
            return []

    def find(self, hint: str = "") -> Optional[MediaSession]:
        """The session whose app id contains *hint*, else the playing one."""
        sessions = self.sessions()
        hint = hint.lower()
        if hint:
            for s in sessions:
                if hint in s.app_id.lower():
                    return s
            return None
        for s in sessions:
            if s.playing:
                return s
        return sessions[0] if sessions else None

    def now_playing(self) -> Optional[MediaSession]:
        for s in self.sessions():
            if s.playing:
                return s
        return None

    # -- control ---------------------------------------------------------

    async def _control_async(self, hint: str, command: str) -> bool:
        manager = await self._factory()
        target = None
        hint = hint.lower()
        for session in manager.get_sessions():
            app = (session.source_app_user_model_id or "").lower()
            if hint and hint in app:
                target = session
                break
        if target is None and not hint:
            target = manager.get_current_session()
        if target is None:
            return False
        method = {
            "play": "try_play_async",
            "pause": "try_pause_async",
            "play_pause": "try_toggle_play_pause_async",
            "next": "try_skip_next_async",
            "previous": "try_skip_previous_async",
            "stop": "try_stop_async",
        }[command]
        return bool(await getattr(target, method)())

    def control(self, command: str, hint: str = "") -> bool:
        """Send *command* to the app matching *hint* (or the current one)."""
        if not self.available:
            return False
        try:
            return bool(_run_async(lambda: self._control_async(hint, command)))
        except Exception:  # noqa: BLE001
            logger.debug("Media command %s failed", command, exc_info=True)
            return False

    def wait_for(
        self,
        hint: str,
        timeout: float = 20.0,
        interval: float = 1.0,
        sleep: Callable[[float], None] = time.sleep,
    ) -> Optional[MediaSession]:
        """Wait until an app matching *hint* publishes a media session."""
        deadline = time.monotonic() + timeout
        while True:
            session = self.find(hint)
            if session is not None:
                return session
            if time.monotonic() >= deadline:
                return None
            sleep(interval)


__all__ = ["MediaSession", "MediaSessions", "YANDEX_MUSIC_HINT"]
