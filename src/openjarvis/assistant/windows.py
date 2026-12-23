"""Stage 5: the windows on the desktop — list, switch to, minimize, maximize,
close politely (WM_CLOSE, the same as the cross: unsaved work still asks).

Plain Win32 through ctypes; process names through psutil. Only top-level,
visible, titled windows that appear in Alt+Tab are listed (no tool windows,
no cloaked UWP shells, not Jarvis's own window).
"""

from __future__ import annotations

import ctypes
import logging
import sys
import time
from dataclasses import dataclass
from typing import Callable, Dict, Iterable, List, Optional

logger = logging.getLogger(__name__)

IS_WINDOWS = sys.platform == "win32"

SW_MAXIMIZE = 3
SW_MINIMIZE = 6
SW_RESTORE = 9
WM_CLOSE = 0x0010
GWL_EXSTYLE = -20
WS_EX_TOOLWINDOW = 0x00000080
WS_EX_APPWINDOW = 0x00040000
GW_OWNER = 4
DWMWA_CLOAKED = 14

#: Never offered for «закрой все лишние»: the shell, Jarvis, system tools.
KEEP_PROCESSES = {
    "explorer.exe", "pythonw.exe", "python.exe", "jarvis.exe", "taskmgr.exe",
    "textinputhost.exe", "shellexperiencehost.exe", "searchhost.exe",
    "startmenuexperiencehost.exe", "lockapp.exe", "claude.exe",
    # Jarvis's own model: closing its window would stop Ollama.
    "ollama app.exe", "ollama.exe",
}  # fmt: skip
KEEP_TITLES = ("J.A.R.V.I.S.",)


@dataclass
class Window:
    handle: int
    title: str
    process: str  # "chrome.exe"
    pid: int
    minimized: bool = False

    @property
    def app(self) -> str:
        """A readable program name: "chrome" from chrome.exe."""
        return self.process.rsplit(".", 1)[0]


class WindowControl:
    def __init__(
        self,
        lister: Optional[Callable[[], List[Window]]] = None,
        api: Optional["_Win32"] = None,
    ) -> None:
        self._api = api or (_Win32() if IS_WINDOWS else None)
        self._lister = lister or self._list_system

    # -- listing ---------------------------------------------------------------

    def windows(self) -> List[Window]:
        try:
            return self._lister()
        except Exception:  # noqa: BLE001
            logger.debug("Listing windows failed", exc_info=True)
            return []

    def _list_system(self) -> List[Window]:
        if self._api is None:
            return []
        return self._api.list_windows()

    def foreground(self) -> Optional[int]:
        return self._api.foreground() if self._api else None

    def find(self, query: str, names: Iterable[str] = ()) -> List[Window]:
        """Windows of the program the user named: by process, title or the
        registry's names for it (``names``)."""
        from openjarvis.tools import _windows_apps as wa

        terms = set(wa.search_terms(query)) | set(wa.family_of(query))
        terms |= {wa.normalize(n) for n in names if n}
        terms.discard("")
        found = []
        for w in self.windows():
            proc = wa.normalize(w.app)
            title = wa.normalize(w.title)
            for term in terms:
                compact = term.replace(" ", "")
                if (
                    term == proc
                    or compact == proc
                    or f" {term} " in f" {title} "
                    or (len(compact) >= 4 and compact in proc)
                ):
                    found.append(w)
                    break
        return found

    # -- actions ---------------------------------------------------------------

    def activate(self, window: Window) -> bool:
        return bool(self._api and self._api.activate(window.handle))

    def minimize(self, window: Window) -> None:
        if self._api:
            self._api.show(window.handle, SW_MINIMIZE)

    def maximize(self, window: Window) -> None:
        if self._api:
            self._api.show(window.handle, SW_MAXIMIZE)
            self._api.activate(window.handle)

    def close(self, window: Window) -> None:
        if self._api:
            self._api.post(window.handle, WM_CLOSE)

    def minimize_all(self) -> int:
        count = 0
        for w in self.windows():
            if not w.minimized and not _is_kept(w):
                self.minimize(w)
                count += 1
        return count

    def extra(self, keep_handle: Optional[int] = None) -> List[Window]:
        """Windows that «закрой все лишние» would close: everything but the
        one you work in, Jarvis and the shell."""
        return [
            w for w in self.windows() if w.handle != keep_handle and not _is_kept(w)
        ]

    def still_open(self, windows: List[Window], wait: float = 2.0) -> List[Window]:
        """Which of these windows did not close (checked, not assumed)."""
        deadline = time.monotonic() + wait
        handles = {w.handle for w in windows}
        while True:
            left = [w for w in self.windows() if w.handle in handles]
            if not left or time.monotonic() >= deadline:
                return left
            time.sleep(0.25)


def _is_kept(w: Window) -> bool:
    return w.process.lower() in KEEP_PROCESSES or w.title in KEEP_TITLES


def describe(windows: List[Window], limit: int = 10) -> str:
    """«Chrome — YouTube, Discord, Блокнот» (one entry per program)."""
    seen: Dict[str, str] = {}
    for w in windows:
        seen.setdefault(w.app.lower(), w.title)
    names = []
    for app, title in list(seen.items())[:limit]:
        short = title if len(title) <= 40 else title[:37] + "…"
        names.append(short if app in title.lower() else f"{app} ({short})")
    more = f" и ещё {len(seen) - limit}" if len(seen) > limit else ""
    return ", ".join(names) + more


class _Win32:  # pragma: no cover - needs Windows
    def __init__(self) -> None:
        from ctypes import wintypes

        self.w = wintypes
        self.user32 = ctypes.windll.user32
        self.dwm = ctypes.windll.dwmapi
        self.user32.GetWindowLongW.restype = ctypes.c_long

    def _cloaked(self, hwnd: int) -> bool:
        value = ctypes.c_int(0)
        self.dwm.DwmGetWindowAttribute(
            self.w.HWND(hwnd), DWMWA_CLOAKED, ctypes.byref(value), ctypes.sizeof(value)
        )
        return value.value != 0

    def list_windows(self) -> List[Window]:
        import psutil

        out: List[Window] = []
        names: Dict[int, str] = {}
        user32 = self.user32

        @ctypes.WINFUNCTYPE(ctypes.c_bool, self.w.HWND, self.w.LPARAM)
        def callback(hwnd, _lparam):  # noqa: ANN001
            if not user32.IsWindowVisible(hwnd):
                return True
            length = user32.GetWindowTextLengthW(hwnd)
            if length == 0:
                return True
            ex = user32.GetWindowLongW(hwnd, GWL_EXSTYLE)
            owner = user32.GetWindow(hwnd, GW_OWNER)
            if ex & WS_EX_TOOLWINDOW and not ex & WS_EX_APPWINDOW:
                return True
            if owner and not ex & WS_EX_APPWINDOW:
                return True
            if self._cloaked(hwnd):
                return True
            buf = ctypes.create_unicode_buffer(length + 1)
            user32.GetWindowTextW(hwnd, buf, length + 1)
            pid = self.w.DWORD()
            user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            if pid.value not in names:
                try:
                    names[pid.value] = psutil.Process(pid.value).name()
                except Exception:  # noqa: BLE001
                    names[pid.value] = "?"
            out.append(
                Window(
                    int(hwnd),
                    buf.value,
                    names[pid.value],
                    pid.value,
                    bool(user32.IsIconic(hwnd)),
                )
            )
            return True

        user32.EnumWindows(callback, 0)
        return out

    def foreground(self) -> int:
        return int(self.user32.GetForegroundWindow() or 0)

    def show(self, hwnd: int, cmd: int) -> None:
        self.user32.ShowWindow(self.w.HWND(hwnd), cmd)

    def post(self, hwnd: int, msg: int) -> None:
        self.user32.PostMessageW(self.w.HWND(hwnd), msg, 0, 0)

    def activate(self, hwnd: int) -> bool:
        """Bring a window to the front. Windows lets only the foreground
        program hand focus over, so several legal ways are tried in turn,
        and the result is checked each time."""
        user32 = self.user32
        kernel32 = ctypes.windll.kernel32
        handle = self.w.HWND(hwnd)
        if user32.IsIconic(handle):
            user32.ShowWindow(handle, SW_RESTORE)
        else:
            user32.ShowWindow(handle, 5)  # SW_SHOW

        def front() -> bool:
            return self.foreground() == hwnd

        # 1. Plain request (works when Jarvis's window or tray had the input).
        user32.SetForegroundWindow(handle)
        if front():
            return True
        # 2. Join the input queue of the window in front for a moment.
        fg = user32.GetForegroundWindow()
        fg_thread = user32.GetWindowThreadProcessId(fg, None) if fg else 0
        me = kernel32.GetCurrentThreadId()
        if fg_thread and fg_thread != me:
            user32.AttachThreadInput(me, fg_thread, True)
            try:
                user32.BringWindowToTop(handle)
                user32.SetForegroundWindow(handle)
            finally:
                user32.AttachThreadInput(me, fg_thread, False)
            if front():
                return True
        # 3. An Alt tap counts as our input; then the Alt+Tab switch call.
        user32.keybd_event(0x12, 0, 0, 0)
        user32.keybd_event(0x12, 0, 2, 0)
        user32.SetForegroundWindow(handle)
        if front():
            return True
        user32.SwitchToThisWindow(handle, True)
        time.sleep(0.15)
        return front()


__all__ = ["Window", "WindowControl", "describe", "KEEP_PROCESSES"]
