"""Stage 10: the HUD window — states, sections and their endpoints."""

from __future__ import annotations

import re
from pathlib import Path

from openjarvis.assistant.actions import ActionResult

from .test_router import make_router

STATIC = Path(__file__).parents[2] / "src/openjarvis/assistant/app/static"


class Clock:
    def __init__(self) -> None:
        self.t = 1000.0

    def __call__(self) -> float:
        return self.t


def core_env(tmp_path: Path, generate=None):
    from openjarvis.assistant.app.core import JarvisCore

    e = make_router(tmp_path)
    clock = Clock()
    core = JarvisCore(e.router, generate=generate, clock=clock)
    return e, core, clock


def client_for(tmp_path: Path, **services):
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    e = make_router(tmp_path)
    core = JarvisCore(e.router)
    srv = Services(core=core, router=e.router, **services)
    client = TestClient(
        create_app(srv, "t"),
        base_url="http://127.0.0.1",
        headers={"X-Jarvis-Token": "t"},
    )
    return e, core, client


def test_command_outcome_done_then_fades(tmp_path: Path) -> None:
    e, core, clock = core_env(tmp_path)
    core._turn("громкость 30", "typed")
    assert core.state()["outcome"] == "done"
    clock.t += 5
    assert core.state()["outcome"] is None


def test_failed_command_shows_error(tmp_path: Path) -> None:
    e, core, clock = core_env(tmp_path)
    e.router._do_volume_set = lambda text, **kw: ActionResult(False, "Нет звука.")
    core._turn("громкость 30", "typed")
    assert e.router.last_success is False
    assert core.state()["outcome"] == "error"


def test_crashing_command_shows_error(tmp_path: Path) -> None:
    e, core, clock = core_env(tmp_path)

    def boom(text, **kw):
        raise RuntimeError("сломалось")

    e.router._do_volume_set = boom
    core._turn("громкость 30", "typed")
    assert core.state()["outcome"] == "error"


def test_model_answer_and_model_failure(tmp_path: Path) -> None:
    e, core, clock = core_env(tmp_path, generate=lambda msgs: "Добрый вечер, сэр.")
    core._turn("как дела у тебя сегодня", "typed")
    assert core.state()["outcome"] == "done"

    def down(msgs):
        raise ConnectionError("нет связи")

    e2, core2, _ = core_env(tmp_path / "b", generate=down)
    core2._turn("как дела у тебя сегодня", "typed")
    assert core2.state()["outcome"] == "error"


def test_every_nav_button_has_a_page_and_every_page_a_loader_or_static() -> None:
    html = (STATIC / "index.html").read_text(encoding="utf-8")
    js = (STATIC / "app.js").read_text(encoding="utf-8")
    pages = re.findall(r'data-page="(\w+)"', html)
    assert {"apps", "automation", "memory", "voice", "ai", "security"} <= set(pages)
    for name in pages:
        assert f'id="page-{name}"' in html, name
        assert f"loaders.{name} =" in js or name == "home", name
    # every element the script looks up by id exists in the page
    for ident in set(re.findall(r'\$\("(\w+)"\)', js)):
        assert f'id="{ident}"' in html, ident
    for state in ("idle", "listening", "thinking", "executing", "done", "error"):
        assert f'data-state="{state}"' in html


def test_apps_section(tmp_path: Path) -> None:
    e, core, client = client_for(tmp_path)
    data = client.get("/api/apps").json()
    assert data["total"] >= 3 and data["apps"]
    names = [a["name"] for a in data["apps"]]
    assert names == sorted(names, key=str.lower)
    discord = client.get("/api/apps", params={"q": "disc"}).json()["apps"]
    assert [a["name"] for a in discord] == ["Discord"]
    # not in any name: the spoken-name lookup still finds it
    spoken = client.get("/api/apps", params={"q": "дискорд"}).json()
    assert spoken["apps"][0]["name"] == "Discord" and spoken["hint"]
    games = client.get("/api/apps", params={"kind": "game"}).json()["apps"]
    assert games and all(a["kind"] == "game" for a in games)

    r = client.post("/api/apps/alias", json={"alias": "дискач", "name": "Discord"})
    assert r.json()["app"] == "Discord"
    assert client.get("/api/apps").json()["aliases"] == {"дискач": "Discord"}
    assert client.post(
        "/api/apps/alias", json={"alias": "x", "name": "нет такой"}
    ).status_code == 404
    assert client.delete("/api/apps/alias/дискач").json()["ok"] is True

    assert client.post("/api/apps/open", json={"name": "Discord"}).json()["ok"]
    assert core._tasks.get_nowait() == ("text", "открой Discord", "window")


def test_memory_section(tmp_path: Path) -> None:
    e, core, client = client_for(tmp_path)
    e.router.personal.set_pref("любимый артист", "Скриптонит")
    note = {"text": "  купить   молоко "}
    assert client.post("/api/memory/note", json=note).json()["ok"]
    assert client.post("/api/memory/note", json={"text": "  "}).status_code == 400
    data = client.get("/api/memory").json()
    assert data["prefs"] == {"любимый артист": "Скриптонит"}
    assert [n["title"] for n in data["notes"]] == ["купить молоко"]
    assert data["counts"]["note"] == 1
    assert client.delete("/api/memory/prefs/любимый артист").json()["ok"] is True
    assert client.get("/api/memory").json()["prefs"] == {}


def test_automation_section(tmp_path: Path) -> None:
    from datetime import datetime, timezone

    e, core, client = client_for(tmp_path)
    p = e.router.personal
    due = datetime(2026, 12, 25, 6, 0, tzinfo=timezone.utc)
    p.add("reminder", "пить воду", due_at=due, recurrence="daily")
    p.add("reminder", "разовое", due_at=due)
    data = client.get("/api/automation").json()
    assert [i["title"] for i in data["repeating"]] == ["пить воду"]
    assert data["repeating"][0]["recurrence"] == "daily"


def test_ai_section_without_ollama(tmp_path: Path, monkeypatch) -> None:
    import httpx

    def refused(*a, **kw):
        raise httpx.ConnectError("refused")

    monkeypatch.setattr(httpx, "get", refused)
    e, core, client = client_for(tmp_path)
    data = client.get("/api/ai").json()
    assert data["ollama"] is False and data["models"] == []
    # cannot pick a model Ollama does not have
    assert client.post("/api/ai/model", json={"model": "x"}).status_code == 400


def test_ai_model_choice_is_written(tmp_path: Path, monkeypatch) -> None:
    import httpx

    from openjarvis.core.config import load_config

    class R:
        def __init__(self, models):
            self.models = models

        def json(self):
            return {"models": self.models}

    tags = [{"name": "qwen3.5:4b", "size": 3e9}, {"name": "qwen3:8b", "size": 5e9}]
    monkeypatch.setattr(
        httpx, "get", lambda url, **kw: R(tags if url.endswith("tags") else [])
    )
    config = tmp_path / "config.toml"
    config.write_text(
        '[intelligence]\ndefault_model = "qwen3.5:4b"\n', encoding="utf-8"
    )
    e, core, client = client_for(
        tmp_path, config_path=config, load_config=lambda: load_config(config)
    )
    assert [m["name"] for m in client.get("/api/ai").json()["models"]] == [
        "qwen3.5:4b", "qwen3:8b",
    ]  # fmt: skip
    assert client.post("/api/ai/model", json={"model": "qwen3:8b"}).json()["restart"]
    assert 'default_model = "qwen3:8b"' in config.read_text(encoding="utf-8")


def test_voice_speed_setting(tmp_path: Path) -> None:
    from openjarvis.assistant.app.server import coerce_setting

    assert coerce_setting("speech.voice_speed", "1.234") == 1.23
    for bad in ("0.2", "3"):
        try:
            coerce_setting("speech.voice_speed", bad)
        except ValueError:
            continue
        raise AssertionError(bad)


def test_restart_from_window(tmp_path: Path) -> None:
    import time

    calls = []
    e, core, client = client_for(tmp_path, restart=lambda: calls.append(1))
    assert client.post("/api/restart").json()["ok"]
    time.sleep(0.8)
    assert calls == [1]
    e2, core2, client2 = client_for(tmp_path / "b")
    assert client2.post("/api/restart").status_code == 400


def test_script_does_not_shadow_browser_globals() -> None:
    # A top-level «const history» broke the whole window (stage 9 bug).
    js = (STATIC / "app.js").read_text(encoding="utf-8")
    for name in ("history", "location", "document", "window", "navigator", "screen"):
        assert not re.search(rf"^(const|let|var|function)\s+{name}\b", js, re.M), name
