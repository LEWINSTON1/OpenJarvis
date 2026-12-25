"""Local web API and page for the J.A.R.V.I.S. window.

Security:
- listens on 127.0.0.1 only;
- every API call needs the ``X-Jarvis-Token`` header with a random token
  made at start-up and passed to the window in its URL. Web sites open in a
  browser cannot read it and cannot send that header to another origin
  (no CORS is allowed), so they cannot control Jarvis;
- the Host header must be 127.0.0.1/localhost (blocks DNS rebinding);
- settings that widen permissions (sending mail or Telegram) cannot be
  changed from the window: only with ``jarvis config set`` by hand.
"""

from __future__ import annotations

import hmac
import logging
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional

logger = logging.getLogger(__name__)

STATIC = Path(__file__).parent / "static"

# Settings the window may change: key -> (type, min, max)
EDITABLE: Dict[str, tuple] = {
    "reminders.enabled": (bool, None, None),
    "reminders.game_minutes": (int, 15, 600),
    "reminders.video_minutes": (int, 15, 600),
    "reminders.repeat_minutes": (int, 5, 240),
    "reminders.break_minutes": (int, 1, 120),
    "speech.max_spoken_sentences": (int, 0, 20),
    "speech.barge_in": (bool, None, None),
    "speech.wake_command_seconds": (int, 3, 30),
    "speech.conversation_seconds": (int, 0, 120),
    "speech.mic_sensitivity": (int, 1, 10),
    "speech.noise_suppression": (bool, None, None),
    "speech.english_commands": (bool, None, None),
    "assistant.mail_notify": (bool, None, None),
    "assistant.telegram_notify": (bool, None, None),
    "assistant.telegram_include_bots": (bool, None, None),
    "assistant.comms_check_minutes": (int, 1, 120),
    "assistant.close_to_tray": (bool, None, None),
    "assistant.system_alerts": (bool, None, None),
    "speech.voice_speed": (float, 0.5, 2.0),
}


@dataclass
class Services:
    core: Any
    router: Any
    activity: Any = None
    calendar: Any = None
    config_path: Optional[Path] = None
    load_config: Optional[Callable[[], Any]] = None
    quit: Optional[Callable[[], None]] = None
    app_home: Optional[Path] = None  # ~/.openjarvis; None: the default
    # Shows the native window (a second start asks the running Jarvis).
    show_window: Optional[Callable[[], None]] = None
    # Called with {key: value} after settings are saved, to apply them live.
    on_settings: Optional[Callable[[Dict[str, Any]], None]] = None
    rates: Any = None  # monitor.Rates for the monitor page
    restart: Optional[Callable[[], None]] = None  # stage 10: restart from the window
    selftest: Optional[Callable[[bool], Any]] = None  # stage 11: build a Context
    _cache: Dict[str, tuple] = field(default_factory=dict)

    def cached(self, key: str, seconds: float, fn: Callable[[], Any]) -> Any:
        hit = self._cache.get(key)
        if hit and time.monotonic() - hit[0] < seconds:
            return hit[1]
        value = fn()
        self._cache[key] = (time.monotonic(), value)
        return value


def write_config_value(path: Path, key: str, value: Any) -> None:
    import tomlkit

    doc = (
        tomlkit.parse(path.read_text(encoding="utf-8"))
        if path.exists()
        else tomlkit.document()
    )
    current = doc
    parts = key.split(".")
    for part in parts[:-1]:
        if part not in current:
            current.add(part, tomlkit.table())
        current = current[part]
    current[parts[-1]] = value
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(tomlkit.dumps(doc), encoding="utf-8")


def coerce_setting(key: str, value: Any) -> Any:
    if key not in EDITABLE:
        raise ValueError(f"Эту настройку нельзя менять из окна: {key}")
    kind, low, high = EDITABLE[key]
    if kind is bool:
        if isinstance(value, bool):
            return value
        return str(value).lower() in ("1", "true", "yes", "да", "on")
    number = float(value) if kind is float else int(value)
    if kind is float:
        number = round(number, 2)
    if low is not None and number < low or high is not None and number > high:
        raise ValueError(f"{key}: допустимо от {low} до {high}")
    return number


def _item(item: Any, tz: Any, now: datetime) -> Dict[str, Any]:
    due = item.local_due(tz)
    return {
        "id": item.id,
        "kind": item.kind,
        "title": item.title,
        "details": item.details,
        "due": due.isoformat() if due else None,
        "due_text": (
            (due.strftime("%d.%m") if item.all_day or item.kind == "birthday"
             else due.strftime("%d.%m %H:%M"))
            if due else ""
        ),
        "recurrence": item.recurrence,
        "overdue": bool(due and due < now and not item.recurrence),
    }  # fmt: skip


def create_app(services: Services, token: str, port: int = 0):
    from fastapi import Body, FastAPI, HTTPException, Request
    from fastapi.responses import FileResponse, JSONResponse

    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
    core = services.core
    router = services.router

    @app.middleware("http")
    async def guard(request: Request, call_next):
        host = (request.headers.get("host") or "").split(":")[0]
        if host not in ("127.0.0.1", "localhost"):
            return JSONResponse({"error": "forbidden host"}, status_code=403)
        if request.url.path.startswith("/api/"):
            given = request.headers.get("x-jarvis-token", "")
            if not hmac.compare_digest(given, token):
                return JSONResponse({"error": "unauthorized"}, status_code=401)
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        response.headers["X-Frame-Options"] = "DENY"
        return response

    @app.get("/")
    def index():
        return FileResponse(STATIC / "index.html")

    @app.get("/static/{name}")
    def static(name: str):
        path = (STATIC / name).resolve()
        if path.parent != STATIC.resolve() or not path.is_file():
            raise HTTPException(404)
        return FileResponse(path)

    # -- conversation --------------------------------------------------------

    @app.get("/api/state")
    def state(after: int = 0):
        return core.state(after)

    @app.post("/api/say")
    def say(payload: dict = Body(...)):
        core.submit(str(payload.get("text", ""))[:2000], "window")
        return {"ok": True}

    @app.post("/api/listen")
    def listen_now():
        """The window's microphone button: like saying «Джарвис»."""
        core.wake("window")
        return {"ok": True}

    @app.post("/api/stop")
    def stop():
        core.stop_speaking()
        return {"ok": True}

    @app.post("/api/answer")
    def answer(payload: dict = Body(...)):
        return {"ok": core.answer(str(payload.get("text", ""))[:200])}

    @app.get("/api/autostart")
    def autostart_state():
        from openjarvis.assistant.app.launcher import autostart_enabled

        try:
            return {"enabled": autostart_enabled(), "available": True}
        except Exception:  # noqa: BLE001
            return {"enabled": False, "available": False}

    @app.post("/api/autostart")
    def autostart_set(payload: dict = Body(...)):
        from openjarvis.assistant.app.launcher import autostart_enabled, set_autostart

        enabled = bool(payload.get("enabled"))
        try:
            set_autostart(enabled)
        except Exception as exc:  # noqa: BLE001 - not Windows, registry denied
            raise HTTPException(400, str(exc)) from exc
        router.db.log_action(
            source="window", utterance="", action="autostart",
            params={"enabled": enabled}, level="safe", decision="allowed",
            success=autostart_enabled() == enabled, result="",
        )  # fmt: skip
        return {"ok": True, "enabled": autostart_enabled()}

    @app.post("/api/show")
    def show_window():
        if services.show_window is None:
            return {"ok": False}
        # never hold a web request while the window thread is busy
        threading.Thread(
            target=services.show_window, name="jarvis-show", daemon=True
        ).start()
        return {"ok": True}

    @app.post("/api/quit")
    def quit_app():
        if services.quit is None:
            raise HTTPException(400, "quit is not available")
        threading.Timer(0.3, services.quit).start()
        return {"ok": True}

    @app.post("/api/toggle")
    def toggle(payload: dict = Body(...)):
        if "listening" in payload:
            core.listening_enabled = bool(payload["listening"])
        if "voice" in payload:
            core.voice_enabled = bool(payload["voice"]) and core._speaker is not None
        return {"listening": core.listening_enabled, "voice": core.voice_enabled}

    # -- schedule ------------------------------------------------------------

    @app.get("/api/agenda")
    def agenda():
        personal = router.personal
        tz = personal.tz
        now = datetime.now(tz)
        groups: Dict[str, List[Dict[str, Any]]] = {}
        for item in personal.list(limit=300):
            if item.kind == "note":
                continue
            groups.setdefault(item.kind, []).append(_item(item, tz, now))
        calendar: List[Dict[str, Any]] = []
        cal = services.calendar
        if cal is not None and getattr(cal, "connected", False):
            for event in cal.events(now, now + timedelta(days=7)):
                start = event.start.astimezone(tz)
                calendar.append(
                    {
                        "title": event.title,
                        "due_text": start.strftime(
                            "%d.%m" if event.all_day else "%d.%m %H:%M"
                        ),
                        "location": event.location,
                    }
                )
        return {"groups": groups, "calendar": calendar}

    @app.post("/api/items/{item_id}/done")
    def item_done(item_id: int):
        item = router.personal.complete(item_id)
        router.db.log_action(
            source="window", utterance="", action="complete_item",
            params={"id": item_id}, level="safe", decision="allowed",
            success=item is not None, result=item.title if item else "",
        )  # fmt: skip
        return {"ok": item is not None}

    @app.delete("/api/items/{item_id}")
    def item_delete(item_id: int):
        # The window asks "Удалить …?" before calling this.
        item = router.personal.get(item_id)
        ok = router.personal.delete(item_id)
        router.db.log_action(
            source="window", utterance="", action="delete_item",
            params={"id": item_id}, level="confirm", decision="confirmed",
            success=ok, result=item.title if item else "",
        )  # fmt: skip
        return {"ok": ok}

    # -- mail and Telegram ------------------------------------------------------

    @app.get("/api/mail")
    def mail():
        account = getattr(router, "mail", None)
        if account is None or not account.connected:
            return {"connected": False, "letters": []}

        def load():
            return [
                {
                    "n": i,
                    "sender": m.sender,
                    "email": m.sender_email,
                    "subject": m.subject,
                    "snippet": m.snippet,
                    "date": m.date.strftime("%d.%m %H:%M") if m.date else "",
                }
                for i, m in enumerate(account.unread(limit=20), 1)
            ]

        try:
            return {"connected": True, "letters": services.cached("mail", 60, load)}
        except Exception as exc:  # noqa: BLE001
            return {"connected": True, "letters": [], "error": str(exc)}

    @app.get("/api/telegram")
    def telegram():
        tg = getattr(router, "telegram", None)
        if tg is None or not tg.connected:
            return {"connected": False, "chats": []}

        def load():
            return [
                {
                    "n": i,
                    "title": chat.title,
                    "unread": chat.unread,
                    "group": chat.is_group,
                    "last": chat.messages[-1].text if chat.messages else "",
                }
                for i, chat in enumerate(tg.unread(limit=20, per_chat=1), 1)
            ]

        try:
            return {"connected": True, "chats": services.cached("tg", 60, load)}
        except Exception as exc:  # noqa: BLE001
            return {"connected": True, "chats": [], "error": str(exc)}

    # -- music ---------------------------------------------------------------------

    def _log(action: str, params: dict, ok: bool, result: str = "") -> None:
        router.db.log_action(
            source="window", utterance="", action=action, params=params,
            level="safe", decision="allowed", success=ok, result=result,
        )  # fmt: skip

    def _reply(result: Any) -> dict:
        message = getattr(result, "message", result)
        success = getattr(result, "success", True)
        if message:
            core.log("jarvis", str(message), "window")
        return {"ok": bool(success), "message": str(message or "")}

    @app.get("/api/music")
    def music():
        from openjarvis.assistant.media import YANDEX_MUSIC_HINT

        now = None
        try:
            session = router.media.find(YANDEX_MUSIC_HINT) or router.media.now_playing()
        except Exception:  # noqa: BLE001
            session = None
        if session is not None:
            now = {
                "title": session.title,
                "artist": session.artist,
                "status": session.status,
                "yandex": YANDEX_MUSIC_HINT in session.app_id.lower(),
                "position": int(session.position),
                "duration": int(session.duration),
            }
        player = router.player
        active = None
        if player.active and player.current is not None:
            active = {
                "name": player.name,
                "index": player.index + 1,
                "total": len(player.tracks),
                "current": player.current.describe(),
            }
        lists = []
        for pl in router.playlists.all():
            lists.append(
                {
                    "id": pl.id,
                    "title": pl.title,
                    "url": pl.url,
                    "tracks": [
                        {
                            "id": t.id,
                            "n": t.position,
                            "title": t.track.title,
                            "artists": t.track.artists,
                        }
                        for t in router.playlists.tracks(pl)
                    ],
                }  # fmt: skip
            )
        volume = None
        try:
            volume = router.system.volume.get()
        except Exception:  # noqa: BLE001
            pass
        return {
            "now": now,
            "player": active,
            "playlists": lists,
            "favorites": router.favorites.all(),
            "volume": volume,
        }

    @app.post("/api/music/control")
    def music_control(payload: dict = Body(...)):
        command = str(payload.get("command", ""))
        if command not in ("play_pause", "next", "previous"):
            raise HTTPException(400, "unknown command")
        return _reply(router._do_media("", command))

    @app.post("/api/music/volume")
    def music_volume(payload: dict = Body(...)):
        percent = max(0, min(100, int(payload.get("percent", 0))))
        return _reply(router._do_volume_set("", percent))

    @app.post("/api/music/play")
    def music_play(payload: dict = Body(...)):
        name = str(payload.get("name", ""))[:100]
        shuffle = bool(payload.get("shuffle"))
        return _reply(router._do_playlist_play("", name, shuffle=shuffle))

    @app.post("/api/music/stop")
    def music_stop():
        return _reply(router._do_playlist_stop(""))

    @app.post("/api/music/create")
    def music_create(payload: dict = Body(...)):
        return _reply(
            router._do_playlist_create("", str(payload.get("name", ""))[:100])
        )

    @app.post("/api/music/add")
    def music_add(payload: dict = Body(...)):
        name = str(payload.get("name", ""))[:100]
        if payload.get("current"):
            return _reply(router._do_playlist_add_current("", name))
        query = str(payload.get("query", "")).strip()[:200]
        if not query:
            raise HTTPException(400, "Напишите песню или артиста.")
        return _reply(router._do_playlist_add("", name, query))

    @app.post("/api/music/link")
    def music_link(payload: dict = Body(...)):
        name = str(payload.get("name", ""))[:100]
        try:
            playlist = router.playlists.link(name, str(payload.get("url", "")))
        except ValueError as exc:
            raise HTTPException(400, str(exc)) from exc
        _log("playlist_link", {"name": playlist.title, "url": playlist.url}, True)
        return {"ok": True, "message": f"Ссылка сохранена в «{playlist.title}»."}

    @app.delete("/api/music/playlists/{playlist_id}")
    def music_delete_playlist(playlist_id: int):
        # The window asks "Удалить плейлист …?" before calling this.
        playlist = next(
            (p for p in router.playlists.all() if p.id == playlist_id), None
        )
        if playlist is None:
            raise HTTPException(404)
        if router.player.name == playlist.title:
            router.player.stop()
        router.playlists.delete(playlist)
        _log("playlist_delete", {"name": playlist.title}, True)
        return {"ok": True}

    @app.delete("/api/music/tracks/{track_row_id}")
    def music_delete_track(track_row_id: int):
        rows = router.db.query(
            "SELECT title, artists FROM playlist_tracks WHERE id = ?", (track_row_id,)
        )
        if not rows:
            raise HTTPException(404)
        router.db.execute("DELETE FROM playlist_tracks WHERE id = ?", (track_row_id,))
        _log("playlist_remove", {"track": rows[0]["title"]}, True)
        return {"ok": True}

    @app.post("/api/music/favorites")
    def music_favorite_add(payload: dict = Body(...)):
        artist = str(payload.get("artist", "")).strip()[:100]
        if not artist:
            raise HTTPException(400, "Напишите имя артиста.")
        return _reply(router._do_favorite_add("", artist))

    @app.post("/api/music/favorites/remove")
    def music_favorite_remove(payload: dict = Body(...)):
        return _reply(router._do_favorite_remove("", str(payload.get("artist", ""))))

    # -- activity, log, settings ------------------------------------------------

    @app.get("/api/activity")
    def activity():
        monitor = services.activity
        if monitor is None:
            return {"available": False}
        return {"available": True, "today": monitor.today(), "week": monitor.week()}

    @app.get("/api/monitor")
    def system_monitor():
        def measure():
            from openjarvis.assistant import monitor

            if services.rates is None:
                services.rates = monitor.Rates()
            snap = monitor.snapshot(sample=0.3)
            return monitor.to_json(snap, services.rates.sample())

        return services.cached("monitor", 1.5, measure)

    @app.post("/api/speedtest")
    def speedtest():
        from openjarvis.assistant import monitor

        mbit = monitor.speed_test()
        router.db.log_action(
            source="app", utterance="", action="speed_test", params={}, level="safe",
            decision="allowed", success=mbit is not None, result=str(mbit),
        )  # fmt: skip
        return {"mbit": mbit}

    # -- stage 10: applications, memory, automation, AI --------------------

    def _log(action: str, params: dict, success: bool = True, result: str = "") -> None:
        router.db.log_action(
            source="window", utterance="", action=action, params=params,
            level="safe", decision="allowed", success=success, result=result,
        )  # fmt: skip

    @app.get("/api/apps")
    def apps(q: str = "", kind: str = ""):
        from openjarvis.tools import _windows_apps as wa

        registry = router.registry
        records = registry.all(kind or None)
        hint = ""
        if q.strip():
            want = wa.normalize(q)
            found = [r for r in records if want in wa.normalize(r.name)]
            if not found:
                # the same smart lookup as «открой …»: synonyms (Telegram →
                # Unigram), own names, then names that look alike
                best = registry.find(q, kind=kind or None)
                found = [best] if best else []
                found += [
                    r for r in registry.similar(q, limit=5)
                    if r not in found and (not kind or r.kind == kind)
                ]  # fmt: skip
                if found:
                    hint = f"Точного «{q.strip()}» нет — похожие:"
            records = found
        else:
            records.sort(key=lambda r: r.name.lower())
        return {
            "total": len(registry.all()),
            "apps": [
                {"name": r.name, "kind": r.kind, "source": r.source,
                 "path": r.exe or r.install_dir}
                for r in records[:300]
            ],  # fmt: skip
            "aliases": registry.aliases(),
            "hint": hint,
        }

    @app.post("/api/apps/open")
    def apps_open(payload: dict = Body(...)):
        name = str(payload.get("name", "")).strip()
        if not name:
            raise HTTPException(400, "no name")
        core.submit(f"открой {name}", "window")  # the usual checks apply
        return {"ok": True}

    @app.post("/api/apps/alias")
    def apps_alias(payload: dict = Body(...)):
        alias = str(payload.get("alias", "")).strip()
        name = str(payload.get("name", "")).strip()
        if not alias or not name:
            raise HTTPException(400, "Нужны и название, и программа")
        record = router.registry.add_alias(alias, name)
        if record is None:
            raise HTTPException(404, f"Не нашёл программу «{name}»")
        _log("alias_add", {"alias": alias, "app": record.name})
        return {"ok": True, "app": record.name}

    @app.delete("/api/apps/alias/{alias}")
    def apps_alias_remove(alias: str):
        ok = router.registry.remove_alias(alias)
        _log("alias_remove", {"alias": alias}, ok)
        return {"ok": ok}

    @app.post("/api/apps/refresh")
    def apps_refresh():
        def go() -> None:
            try:
                count = router.registry.refresh()
                core.log("system", f"Список программ обновлён: {count}.")
            except Exception as exc:  # noqa: BLE001
                core.log("system", f"Список программ не обновился: {exc}")

        threading.Thread(target=go, name="jarvis-apps-refresh", daemon=True).start()
        _log("apps_refresh", {})
        return {"started": True}

    @app.get("/api/memory")
    def memory():
        personal = router.personal
        notes = personal.list("note", limit=200)
        return {
            "prefs": personal.prefs(),
            "notes": [
                {"id": n.id, "title": n.title, "details": n.details} for n in notes
            ],
            "counts": {
                kind: len(personal.list(kind, limit=1000))
                for kind in ("reminder", "task", "event", "birthday", "note")
            },
        }

    @app.post("/api/memory/note")
    def memory_note(payload: dict = Body(...)):
        text = " ".join(str(payload.get("text", "")).split())[:500]
        if not text:
            raise HTTPException(400, "Пустая заметка")
        item = router.personal.add("note", text, source="window")
        _log("note_add", {"id": item.id})
        return {"ok": True, "id": item.id}

    @app.delete("/api/memory/prefs/{key}")
    def memory_pref_remove(key: str):
        ok = router.personal.delete_pref(key)
        _log("pref_remove", {"key": key}, ok)
        return {"ok": ok}

    @app.get("/api/automation")
    def automation():
        personal = router.personal
        tz = personal.tz
        now = datetime.now(tz)
        repeating = [
            _item(i, tz, now)
            for kind in ("reminder", "task", "event")
            for i in personal.list(kind, limit=500)
            if i.recurrence
        ]
        birthdays = len(personal.list("birthday", limit=1000))
        return {"repeating": repeating, "birthdays": birthdays}

    def _ollama(path: str) -> list:
        import httpx

        try:
            data = httpx.get("http://127.0.0.1:11434" + path, timeout=3).json()
        except Exception:  # noqa: BLE001
            return []
        return data.get("models", [])

    @app.get("/api/ai")
    def ai():
        installed = _ollama("/api/tags")
        loaded = {m.get("name") for m in _ollama("/api/ps")}
        config = services.load_config() if services.load_config else None
        speech = getattr(config, "speech", None)
        return {
            "model": getattr(core, "model_name", "") or "",
            "ollama": bool(installed),
            "models": [
                {"name": m.get("name"), "size": m.get("size"),
                 "loaded": m.get("name") in loaded,
                 "params": (m.get("details") or {}).get("parameter_size", "")}
                for m in installed
            ],  # fmt: skip
            "interpreter": core.interpreter is not None,
            "tts": getattr(speech, "tts_backend", "") if speech else "",
            "stt_model": getattr(speech, "model", "") if speech else "",
            "language": getattr(speech, "language", "") if speech else "",
        }

    @app.get("/api/update")
    def update_check():
        from openjarvis.assistant.app import updater

        return updater.check()

    @app.post("/api/update/apply")
    def update_apply():
        from openjarvis.assistant.app import updater

        state = updater.check()
        if not state.get("can_apply"):
            raise HTTPException(400, state.get("message", "Обновление недоступно"))
        commit = state["latest"]["commit"]
        _log("update", {"commit": commit[:12]})
        updater.start_apply(commit=commit)
        if services.quit is not None:
            threading.Timer(1.0, services.quit).start()
        return {"ok": True, "message": "Обновляю: Jarvis закроется и запустится сам."}

    @app.post("/api/ai/model")
    def ai_model(payload: dict = Body(...)):
        name = str(payload.get("model", "")).strip()
        names = {m.get("name") for m in _ollama("/api/tags")}
        if name not in names:
            raise HTTPException(400, "Такой модели в Ollama нет")
        if services.config_path is None or services.load_config is None:
            raise HTTPException(400, "no config file")
        intel = getattr(services.load_config(), "intelligence", None)
        key = (
            "intelligence.model_chat"
            if (getattr(intel, "model_chat", "") or "").strip()
            else "intelligence.default_model"
        )
        write_config_value(services.config_path, key, name)
        _log("model_change", {"model": name})
        return {"ok": True, "restart": True}

    @app.post("/api/restart")
    def restart():
        if services.restart is None:
            raise HTTPException(400, "Перезапуск отсюда недоступен")
        _log("restart", {})
        threading.Timer(0.5, services.restart).start()
        return {"ok": True}

    # -- stage 11: self-test -------------------------------------------------

    selftest_state: Dict[str, Any] = {"running": False, "step": 0, "checks": None}

    @app.post("/api/selftest")
    def selftest_start(payload: dict = Body(default={})):
        if services.selftest is None:
            raise HTTPException(400, "Самопроверка здесь недоступна")
        if selftest_state["running"]:
            return {"started": False, "running": True}
        live = bool(payload.get("live"))

        def go() -> None:
            from openjarvis.assistant import selftest as st

            try:
                checks = st.run(
                    services.selftest(live),
                    progress=lambda n: selftest_state.update(step=n),
                )
                selftest_state["checks"] = st.as_dicts(checks)
                selftest_state["summary"] = st.summary(checks)
                _log("selftest", {"live": live}, True, st.summary(checks))
            except Exception as exc:  # noqa: BLE001
                logger.exception("Self-test failed")
                selftest_state["summary"] = f"Самопроверка прервалась: {exc}"
            finally:
                selftest_state["running"] = False
                selftest_state["finished"] = datetime.now().strftime("%d.%m %H:%M")

        selftest_state.update(running=True, step=0, checks=None, summary="")
        threading.Thread(target=go, name="jarvis-selftest", daemon=True).start()
        return {"started": True}

    @app.get("/api/selftest")
    def selftest_result():
        return selftest_state

    @app.get("/api/log")
    def action_log(limit: int = 100):
        return {"actions": router.db.recent_actions(min(max(limit, 1), 500))}

    # -- security (stage 8) --------------------

    def _home() -> Path:
        if services.app_home is not None:
            return services.app_home
        from openjarvis.core.config import get_config_dir

        return get_config_dir()

    @app.get("/api/security")
    def security():
        from openjarvis.assistant import security_check

        config = services.load_config() if services.load_config else None

        def run():
            checks = security_check.run_checks(
                config=config, db=router.db, app_home=_home()
            )
            grants = [
                {**g, "label": security_check.describe_grant(g)}
                for g in security_check.list_grants(router.db)
            ]
            return {"checks": [c.to_dict() for c in checks], "grants": grants}

        return services.cached("security", 5, run)

    @app.post("/api/security/revoke")
    def security_revoke(payload: dict = Body(...)):
        from openjarvis.assistant import security_check

        action = str(payload.get("action") or "")
        target = str(payload.get("target") or "")
        if not action:
            raise HTTPException(400, "action required")
        ok = security_check.revoke_grant(router.db, action, target)
        router.db.log_action(
            source="app",
            utterance="отозвать разрешение",
            action="revoke_permission",
            params={"action": action, "target": target},
            level="safe",
            decision="allowed",
            success=ok,
            result="revoked" if ok else "not found",
        )
        services._cache.pop("security", None)
        return {"ok": ok, "message": "Разрешение отозвано." if ok else "Не найдено."}

    @app.post("/api/security/clear-logs")
    def security_clear_logs():
        from openjarvis.assistant import security_check

        count = security_check.clear_logs(_home() / "logs")
        services._cache.pop("security", None)
        return {"ok": True, "message": f"Журнал программы очищен ({count})."}

    @app.get("/api/settings")
    def settings():
        config = services.load_config() if services.load_config else None
        values: Dict[str, Any] = {}
        for key in EDITABLE:
            section, name = key.split(".", 1)
            values[key] = getattr(getattr(config, section, None), name, None)
        locked = {
            "assistant.mail_allow_send": getattr(
                getattr(config, "assistant", None), "mail_allow_send", False
            ),
            "assistant.telegram_allow_send": getattr(
                getattr(config, "assistant", None), "telegram_allow_send", False
            ),
            "speech.stop_hotkey": getattr(
                getattr(config, "speech", None), "stop_hotkey", ""
            ),
        }
        return {"values": values, "locked": locked}

    @app.post("/api/settings")
    def save_settings(payload: dict = Body(...)):
        if services.config_path is None:
            raise HTTPException(400, "no config file")
        saved = {}
        for key, value in payload.items():
            try:
                typed = coerce_setting(key, value)
            except (ValueError, TypeError) as exc:
                raise HTTPException(400, str(exc)) from exc
            write_config_value(services.config_path, key, typed)
            saved[key] = typed
            if services.activity is not None and key.startswith("reminders."):
                name = key.split(".", 1)[1]
                if hasattr(services.activity.settings, name):
                    setattr(services.activity.settings, name, typed)
        if services.on_settings is not None and saved:
            try:
                services.on_settings(saved)
            except Exception:  # noqa: BLE001 - saved anyway; applies on restart
                logger.debug("Applying settings failed", exc_info=True)
        router.db.log_action(
            source="window", utterance="", action="settings",
            params=saved, level="safe", decision="allowed", success=True,
            result="",
        )  # fmt: skip
        return {"ok": True, "saved": saved}

    return app


__all__ = ["EDITABLE", "Services", "coerce_setting", "create_app", "write_config_value"]
