"""Stage 3: the native window (closing hides it; quitting really quits)."""

from __future__ import annotations

from pathlib import Path
from typing import List

from openjarvis.assistant.app.window import NativeWindow


class FakeWebviewWindow:
    def __init__(self) -> None:
        self.calls: List[str] = []
        self.on_top = False

    def show(self) -> None:
        self.calls.append("show")

    def restore(self) -> None:
        self.calls.append("restore")

    def hide(self) -> None:
        self.calls.append("hide")

    def destroy(self) -> None:
        self.calls.append("destroy")


def make(tmp_path: Path, tray: bool = True):
    quits: List[int] = []
    win = NativeWindow(
        "http://127.0.0.1:1/#t=x",
        storage=tmp_path,
        close_to_tray=lambda: tray,
        on_quit=lambda: quits.append(1),
    )
    win.window = FakeWebviewWindow()
    win._ready.set()
    return win, quits


def test_cross_hides_the_window_in_background_mode(tmp_path: Path) -> None:
    win, quits = make(tmp_path, tray=True)
    win.visible = True
    assert win._on_closing() is False  # the close is cancelled
    assert win.window.calls == ["hide"] and not win.visible and quits == []


def test_cross_quits_when_background_mode_is_off(tmp_path: Path) -> None:
    win, quits = make(tmp_path, tray=False)
    assert win._on_closing() is True
    import time

    for _ in range(50):
        if quits:
            break
        time.sleep(0.01)
    assert quits == [1]


def test_quit_from_the_tray_closes_for_real(tmp_path: Path) -> None:
    win, quits = make(tmp_path, tray=True)
    win.destroy()
    assert win.window.calls == ["destroy"]
    assert win._on_closing() is True  # not cancelled while quitting
    assert quits == []


def test_show_brings_the_window_back(tmp_path: Path) -> None:
    win, _ = make(tmp_path)
    win.show()
    # off Windows there is no handle: pywebview's own show is the fallback
    assert win.window.calls == ["show"] and win.visible
    win.toggle()
    assert win.window.calls[-1] == "hide"


def test_show_and_hide_by_handle_do_not_touch_pywebview(tmp_path: Path, monkeypatch):
    """pywebview's show() from another thread froze the whole app."""
    from openjarvis.assistant.app import window as w

    calls = []
    monkeypatch.setattr(w, "find_own_window", lambda title: 4242)
    monkeypatch.setattr(w, "_win32_show", lambda h: calls.append(("show", h)) or True)
    monkeypatch.setattr(w, "_win32_hide", lambda h: calls.append(("hide", h)) or True)
    win, _ = make(tmp_path)
    win.show()
    win.hide()
    assert calls == [("show", 4242), ("hide", 4242)]
    assert win.window.calls == [] and not win.visible


def test_show_endpoint(tmp_path: Path) -> None:
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    from .test_router import make_router

    env = make_router(tmp_path)
    shown: List[int] = []
    services = Services(core=JarvisCore(env.router), router=env.router)
    client = TestClient(
        create_app(services, "t"),
        base_url="http://127.0.0.1",
        headers={"X-Jarvis-Token": "t"},
    )
    assert client.post("/api/show").json() == {"ok": False}
    services.show_window = lambda: shown.append(1)
    assert client.post("/api/show").json() == {"ok": True}
    import time

    time.sleep(0.2)  # shown from its own thread, not inside the request
    assert shown == [1]
    assert (
        client.post("/api/show", headers={"X-Jarvis-Token": "bad"}).status_code == 401
    )


def test_second_start_asks_the_running_jarvis(monkeypatch) -> None:
    from openjarvis.assistant.app import launcher

    posted = []

    class Resp:
        status_code = 200

        def json(self):
            return {"ok": True}

    import httpx

    monkeypatch.setattr(httpx, "post", lambda url, **kw: posted.append(url) or Resp())
    assert launcher.show_running({"port": 8765, "token": "t"})
    assert posted == ["http://127.0.0.1:8765/api/show"]
