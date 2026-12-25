"""Stage 4: start-up checks and repairs."""

from __future__ import annotations

import threading
from types import SimpleNamespace
from typing import List, Optional

from openjarvis.assistant.app.health import HealthMonitor, model_matches


class Clock:
    def __init__(self) -> None:
        self.t = 100.0

    def __call__(self) -> float:
        return self.t


def alive_listener(error: Optional[str] = None):
    thread = threading.Thread(target=lambda: None)
    thread.is_alive = lambda: True  # type: ignore[method-assign]
    return SimpleNamespace(error=error, _thread=thread, stt_error=None)


def monitor(**kw) -> HealthMonitor:
    base = dict(
        listener=alive_listener(),
        model="qwen3.5:4b",
        voice=lambda: True,
        autostart=lambda: True,
        models=lambda: ["qwen3.5:4b"],
        start_model_server=lambda: True,
        clock=Clock(),
    )
    base.update(kw)
    return HealthMonitor(**base)


def by_key(m: HealthMonitor):
    return {s.key: s for s in m.check()}


def test_all_good() -> None:
    m = monitor()
    st = by_key(m)
    assert all(s.ok is True for s in st.values())
    assert m.ready() and m.summary() == "Все системы в норме."


def test_ollama_down_is_started_once_then_waited_for() -> None:
    started: List[int] = []
    clock = Clock()
    m = monitor(
        models=lambda: None,
        start_model_server=lambda: started.append(1) or True,
        clock=clock,
    )
    assert by_key(m)["model"].ok is None and started == [1]
    clock.t += 30
    assert by_key(m)["model"].detail == "Ollama запускается…" and started == [1]
    clock.t += 200  # still nothing: try again
    by_key(m)
    assert started == [1, 1]
    assert not m.ready()
    assert "Ollama запущена заново" in m.repairs


def test_ollama_not_installed() -> None:
    m = monitor(models=lambda: None, start_model_server=lambda: False)
    st = by_key(m)["model"]
    assert st.ok is False and "ollama.com" in st.detail


def test_missing_model_says_how_to_get_it() -> None:
    m = monitor(models=lambda: ["llama3:latest"])
    st = by_key(m)["model"]
    assert st.ok is False and "ollama pull qwen3.5:4b" in st.detail


def test_microphone_problems() -> None:
    m = monitor(listener=alive_listener("Микрофон недоступен: нет устройства"))
    st = by_key(m)["mic"]
    assert st.ok is False and "переподключаюсь" in st.detail
    assert not m.ready()
    m = monitor(listener=SimpleNamespace(error=None, _thread=None, stt_error=None))
    st = by_key(m)
    assert st["mic"].ok is None and st["stt"].ok is None  # still loading
    m = monitor(
        listener=SimpleNamespace(error=None, _thread=None, stt_error="не загрузилась")
    )
    assert by_key(m)["stt"].ok is False


def test_voice_and_autostart() -> None:
    m = monitor(voice=lambda: False, autostart=lambda: False)
    st = by_key(m)
    assert st["voice"].ok is False and st["autostart"].ok is False
    assert m.ready()  # the essentials still work: answers come as text
    assert "голос" in m.summary()
    m = monitor(voice_enabled=lambda: False)
    assert by_key(m)["voice"].ok is None


def test_a_crashing_check_does_not_stop_the_others() -> None:
    def boom():
        raise RuntimeError("registry locked")

    m = monitor(autostart=boom)
    st = by_key(m)
    assert st["autostart"].ok is False and st["model"].ok is True


def test_model_names() -> None:
    assert model_matches("qwen3.5:4b", ["qwen3.5:4b"])
    assert model_matches("llama3", ["llama3:latest"])
    assert not model_matches("qwen3.5:4b", ["qwen3.5:9b"])


def test_autostart_api(tmp_path, monkeypatch) -> None:
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app import launcher
    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    from .test_router import make_router

    state = {"on": False}
    monkeypatch.setattr(launcher, "autostart_enabled", lambda: state["on"])
    monkeypatch.setattr(launcher, "set_autostart", lambda v: state.update(on=v))
    env = make_router(tmp_path)
    client = TestClient(
        create_app(Services(core=JarvisCore(env.router), router=env.router), "t"),
        base_url="http://127.0.0.1",
        headers={"X-Jarvis-Token": "t"},
    )
    assert client.get("/api/autostart").json()["enabled"] is False
    assert client.post("/api/autostart", json={"enabled": True}).json()["enabled"]
    assert state["on"] is True
    assert env.router.db.recent_actions(1)[0]["action"] == "autostart"


def test_logon_task_script() -> None:
    from openjarvis.assistant.app.launcher import logon_task_script

    on = logon_task_script(True, [r"C:\J's\pythonw.exe", "-m", "x", "--autostart"])
    assert "-AtLogOn" in on and "PT45S" in on and "IgnoreNew" in on
    assert "'C:\\J''s\\pythonw.exe'" in on  # quoted for PowerShell
    assert "-RestartCount 3" in on
    assert on.isascii()
    off = logon_task_script(False, [])
    assert off.startswith("Unregister-ScheduledTask -TaskName 'JarvisAssistant'")


def test_local_engine_is_kept_while_it_is_down(monkeypatch) -> None:
    from types import SimpleNamespace

    from openjarvis.assistant.app import launcher
    from openjarvis.core.registry import EngineRegistry
    from openjarvis.engine import _discovery

    class Local:
        is_cloud = False

    monkeypatch.setattr(EngineRegistry, "contains", classmethod(lambda c, k: True))
    monkeypatch.setattr(EngineRegistry, "get", classmethod(lambda c, k: Local))
    monkeypatch.setattr(_discovery, "_make_engine", lambda k, c: "engine")
    config = SimpleNamespace(engine=SimpleNamespace(default="ollama"))
    assert launcher._local_engine(config) == ("ollama", "engine")
    Local.is_cloud = True
    assert launcher._local_engine(config) is None


def test_ollama_keep_alive_goes_into_requests() -> None:
    from openjarvis.engine.ollama import OllamaEngine

    engine = OllamaEngine.__new__(OllamaEngine)
    assert engine._keep_alive_field() == {}
    engine.keep_alive = "2m"
    assert engine._keep_alive_field() == {"keep_alive": "2m"}


def test_glance_uses_the_small_model() -> None:
    from openjarvis.assistant.app.wake import stt_transcriber

    used = []

    class Backend:
        def __init__(self, name):
            self.name = name

        def transcribe(self, wav, format, language, **kw):  # noqa: A002
            used.append((self.name, language))
            return type("R", (), {"text": "x"})()

    t = stt_transcriber(Backend("big"), "ru+en", quick_backend=Backend("small"))
    t(b"", quick=True)
    t(b"")
    assert used == [("small", "ru"), ("big", "ru+en")]
