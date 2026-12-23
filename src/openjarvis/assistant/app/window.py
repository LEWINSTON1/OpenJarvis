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
        import webview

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

    def show(self) -> None:
        if self.window is None:
            return
        self._ready.wait(10)
        try:
            self.window.show()
            self.window.restore()
            # Bring it in front of the game or browser that has focus.
            self.window.on_top = True
            self.window.on_top = False
            self.visible = True
        except Exception:  # noqa: BLE001
            logger.debug("Showing the window failed", exc_info=True)

    def hide(self) -> None:
        if self.window is None:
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
