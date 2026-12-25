"""The J.A.R.V.I.S. window: a real desktop window, not a browser.

pywebview draws the interface in a window of our own process through the
WebView2 component built into Windows 11 (no Edge window, no address bar,
nothing to do with an open browser). The window exists for the whole run:
closing it only hides it (background mode) unless background mode is off;
the tray icon, «Открыть J.A.R.V.I.S.» or a second start show it again.

pywebview must own the main thread; everything else (the core, the
microphone, the tray, the web server) runs in other threads.
"""

from __future__ import annotations

import logging
import threading
from pathlib import Path
from typing import Callable, Optional

logger = logging.getLogger(__name__)

TITLE = "J.A.R.V.I.S."


def available() -> bool:
    try:
        import webview  # noqa: F401
    except Exception:  # noqa: BLE001 - not installed, no .NET, ...
        return False
    return True


class NativeWindow:
    def __init__(
        self,
        url: str,
        *,
        storage: Path,
        close_to_tray: Callable[[], bool] = lambda: True,
        on_quit: Optional[Callable[[], None]] = None,
    ) -> None:
        self.url = url
        self.storage = storage
        self.close_to_tray = close_to_tray
        self.on_quit = on_quit
        self.window = None
        self.visible = False
        self._quitting = False
        self._ready = threading.Event()

    # -- runs on the main thread ------------------------------------------------

    def run(self, *, hidden: bool) -> None:
        """Create the window and run its loop; returns when the app quits."""
        import os

        import webview

        # Draw the window on the CPU: it is a few panels of text, and a game
        # needs the graphics card more (WebView2 reads this at start).
        os.environ.setdefault(
            "WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
            "--disable-gpu --disable-gpu-compositing",
        )

        self.window = webview.create_window(
            TITLE,
            self.url,
            width=1240,
            height=820,
            min_size=(960, 640),
            hidden=hidden,
            background_color="#050b14",
            text_select=True,
        )
        self.visible = not hidden
        self.window.events.closing += self._on_closing
        self.window.events.shown += self._on_shown
        self.storage.mkdir(parents=True, exist_ok=True)
        webview.start(
            self._ready.set,
            gui="edgechromium",
            private_mode=False,  # keep the window's settings between runs
            storage_path=str(self.storage),
            debug=False,
        )
        self.visible = False

    def _on_closing(self) -> bool:
        if self._quitting:
            return True
        if self.close_to_tray():
            # The cross hides the window; Jarvis keeps listening in the tray.
            self.hide()
            return False
        self._quitting = True
        if self.on_quit is not None:
            threading.Thread(target=self.on_quit, name="jarvis-quit").start()
        return True

    def _on_shown(self) -> None:
        self.visible = True

    # -- callable from any thread --------------------------------------------------
    #
    # Not through pywebview: its show()/hide() from another thread wait for
    # the window thread while holding Python's lock, and the window thread
    # needs that lock for our «shown»/«closing» handlers — the whole app
    # froze («Показать окно» from the tray or a second start). Plain Win32
    # calls release the lock and do not wait.

    def _hwnd(self) -> Optional[int]:
        if getattr(self, "_handle", None):
            return self._handle
        self._handle = find_own_window(TITLE)
        return self._handle

    def show(self) -> None:
        if self.window is None:
            return
        self._ready.wait(10)
        hwnd = self._hwnd()
        if hwnd and _win32_show(hwnd):
            self.visible = True
            return
        try:  # not on Windows, or the handle was not found
            self.window.show()
            self.visible = True
        except Exception:  # noqa: BLE001
            logger.debug("Showing the window failed", exc_info=True)

    def hide(self) -> None:
        if self.window is None:
            return
        hwnd = self._hwnd()
        if hwnd and _win32_hide(hwnd):
            self.visible = False
            return
        try:
            self.window.hide()
            self.visible = False
        except Exception:  # noqa: BLE001
            logger.debug("Hiding the window failed", exc_info=True)

    def toggle(self) -> None:
        if self.visible:
            self.hide()
        else:
            self.show()

    def destroy(self) -> None:
        self._quitting = True
        if self.window is None:
            return
        try:
            self.window.destroy()
        except Exception:  # noqa: BLE001
            logger.debug("Closing the window failed", exc_info=True)


__all__ = ["NativeWindow", "available", "TITLE"]


# -- Win32 --------------------------------------------------------------------

SW_HIDE, SW_SHOW, SW_RESTORE = 0, 5, 9
_TOPMOST, _NOTOPMOST = -1, -2
_FLAGS = 0x0001 | 0x0002 | 0x0010 | 0x4000  # no size/move/activate, async


def find_own_window(title: str) -> Optional[int]:
    """This process's top-level window with *title*, visible or hidden."""
    import os
    import sys

    if sys.platform != "win32":
        return None
    import ctypes
    from ctypes import wintypes

    user32 = ctypes.windll.user32
    found: list = []
    pid = os.getpid()

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def callback(hwnd, _lparam):  # noqa: ANN001
        owner = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid:
            buf = ctypes.create_unicode_buffer(256)
            user32.GetWindowTextW(hwnd, buf, 256)
            if buf.value == title:
                found.append(hwnd)
                return False
        return True

    user32.EnumWindows(callback, 0)
    return int(found[0]) if found else None


def _win32_show(hwnd: int) -> bool:
    try:
        import ctypes

        user32 = ctypes.windll.user32
        mode = SW_RESTORE if user32.IsIconic(hwnd) else SW_SHOW
        user32.ShowWindowAsync(hwnd, mode)
        # In front of a game or a browser, without waiting for anyone.
        user32.SetWindowPos(hwnd, _TOPMOST, 0, 0, 0, 0, _FLAGS)
        user32.SetWindowPos(hwnd, _NOTOPMOST, 0, 0, 0, 0, _FLAGS)
        user32.SetForegroundWindow(hwnd)
        return True
    except Exception:  # noqa: BLE001
        logger.debug("Win32 show failed", exc_info=True)
        return False


def _win32_hide(hwnd: int) -> bool:
    try:
        import ctypes

        ctypes.windll.user32.ShowWindowAsync(hwnd, SW_HIDE)
        return True
    except Exception:  # noqa: BLE001
        logger.debug("Win32 hide failed", exc_info=True)
        return False
