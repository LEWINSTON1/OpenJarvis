"""Stage 4: is everything Jarvis needs actually working? Fix what can be fixed.

Checked at start and then every minute:

- microphone — the always-on listener has an open, working input stream
  (it reopens a lost microphone by itself; here we only report);
- speech recognition — the Whisper model is loaded;
- language model — Ollama answers and has the configured model; if Ollama
  is not running, it is started (its own «ollama app.exe»);
- voice — the voice backend synthesized speech successfully (the cached
  «Слушаю» at start proves it); a failure is retried later;
- autostart — Jarvis is registered to start at Windows logon.

Every check reports what it really saw; nothing is assumed.
"""

from __future__ import annotations

import logging
import os
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional

logger = logging.getLogger(__name__)

OLLAMA_URL = os.environ.get("OLLAMA_HOST", "http://127.0.0.1:11434")


@dataclass
class Status:
    key: str
    title: str
    ok: Optional[bool]  # None: still being checked / not applicable
    detail: str = ""

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


def _ollama_base() -> str:
    base = OLLAMA_URL
    if not base.startswith("http"):
        base = "http://" + base
    return base.rstrip("/").replace("0.0.0.0", "127.0.0.1")


def ollama_models(get: Optional[Callable[..., Any]] = None) -> Optional[List[str]]:
    """Installed model names, or None when Ollama does not answer."""
    if get is None:
        import httpx

        get = httpx.get
    try:
        response = get(_ollama_base() + "/api/tags", timeout=3)
        if response.status_code != 200:
            return None
        return [m.get("name", "") for m in response.json().get("models", [])]
    except Exception:  # noqa: BLE001
        return None


def find_ollama_app() -> Optional[Path]:
    """Ollama's tray app (it starts the server), or the bare server."""
    candidates = []
    local = os.environ.get("LOCALAPPDATA")
    if local:
        candidates.append(Path(local) / "Programs" / "Ollama" / "ollama app.exe")
    found = shutil.which("ollama")
    if found:
        candidates.append(Path(found).with_name("ollama app.exe"))
        candidates.append(Path(found))
    for path in candidates:
        if path.is_file():
            return path
    return None


def start_ollama() -> bool:
    """Start Ollama the way Windows does at logon. Never with admin rights."""
    app = find_ollama_app()
    if app is None:
        return False
    args = [str(app)] if app.name.lower() == "ollama app.exe" else [str(app), "serve"]
    flags = 0
    if sys.platform == "win32":
        flags = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP
        flags |= getattr(subprocess, "CREATE_NO_WINDOW", 0)
    try:
        subprocess.Popen(  # noqa: S603 - a fixed, installed program
            args,
            creationflags=flags,
            close_fds=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return True
    except OSError:
        logger.warning("Could not start Ollama", exc_info=True)
        return False


def model_matches(wanted: str, installed: List[str]) -> bool:
    if not wanted:
        return bool(installed)
    names = {n.lower() for n in installed}
    wanted = wanted.lower()
    return wanted in names or f"{wanted}:latest" in names


class HealthMonitor:
    """Runs the checks; `statuses()` is what the window and the tray show."""

    def __init__(
        self,
        *,
        listener: Any = None,
        model: str = "",
        voice: Callable[[], Optional[bool]] = lambda: None,
        voice_enabled: Callable[[], bool] = lambda: True,
        autostart: Callable[[], bool] = lambda: False,
        models: Callable[[], Optional[List[str]]] = ollama_models,
        start_model_server: Callable[[], bool] = start_ollama,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.listener = listener
        self.model = model
        self.voice = voice
        self.voice_enabled = voice_enabled
        self.autostart = autostart
        self.models = models
        self.start_model_server = start_model_server
        self._clock = clock
        self._lock = threading.Lock()
        self._last: List[Status] = []
        self._ollama_started_at: Optional[float] = None
        self.repairs: List[str] = []

    # -- individual checks ---------------------------------------------------------

    def _microphone(self) -> Status:
        if self.listener is None:
            return Status("mic", "Микрофон", None, "слушание выключено")
        error = getattr(self.listener, "error", None)
        if error:
            return Status("mic", "Микрофон", False, f"{error} — переподключаюсь сам")
        thread = getattr(self.listener, "_thread", None)
        if thread is None or not thread.is_alive():
            return Status("mic", "Микрофон", None, "запускается")
        return Status("mic", "Микрофон", True, "слушает")

    def _recognition(self) -> Status:
        if self.listener is None:
            return Status("stt", "Распознавание речи", None, "слушание выключено")
        failed = getattr(self.listener, "stt_error", None)
        if failed:
            return Status("stt", "Распознавание речи", False, failed)
        thread = getattr(self.listener, "_thread", None)
        if thread is None:
            return Status("stt", "Распознавание речи", None, "модель загружается")
        return Status("stt", "Распознавание речи", True, "Whisper готов")

    def _model(self) -> Status:
        installed = self.models()
        if installed is None:
            now = self._clock()
            started = self._ollama_started_at
            if started is None or now - started > 120:
                # Not running: start it (at most every 2 minutes).
                if self.start_model_server():
                    self._ollama_started_at = now
                    self.repairs.append("Ollama запущена заново")
                    return Status("model", "AI-модель", None, "запускаю Ollama…")
                return Status(
                    "model",
                    "AI-модель",
                    False,
                    "Ollama не отвечает и не найдена. Установите её с ollama.com",
                )
            return Status("model", "AI-модель", None, "Ollama запускается…")
        self._ollama_started_at = None
        if not model_matches(self.model, installed):
            return Status(
                "model",
                "AI-модель",
                False,
                f"в Ollama нет модели {self.model}: ollama pull {self.model}",
            )
        return Status("model", "AI-модель", True, self.model or "Ollama")

    def _voice(self) -> Status:
        if not self.voice_enabled():
            return Status("voice", "Голос", None, "выключен")
        state = self.voice()
        if state is None:
            return Status("voice", "Голос", None, "проверяется")
        if state:
            return Status("voice", "Голос", True, "Fish Audio")
        return Status(
            "voice",
            "Голос",
            False,
            "синтез не удался (интернет или ключ). Ответы — текстом, повторю",
        )

    def _autostart(self) -> Status:
        try:
            on = self.autostart()
        except Exception:  # noqa: BLE001
            on = False
        return Status(
            "autostart",
            "Автозапуск",
            on,
            "при входе в Windows" if on else "выключен — включите в Настройках",
        )

    # -- all of them -------------------------------------------------------------

    def check(self) -> List[Status]:
        statuses: List[Status] = []
        for fn in (
            self._microphone,
            self._recognition,
            self._model,
            self._voice,
            self._autostart,
        ):
            try:
                statuses.append(fn())
            except Exception as exc:  # noqa: BLE001 - one check must not stop others
                logger.debug("Health check failed", exc_info=True)
                statuses.append(
                    Status(fn.__name__.strip("_"), fn.__name__, False, str(exc))
                )
        with self._lock:
            self._last = statuses
        return statuses

    def statuses(self) -> List[Dict[str, Any]]:
        with self._lock:
            return [s.to_dict() for s in self._last]

    def ready(self) -> bool:
        """The essentials work: listening, recognition and the model."""
        with self._lock:
            needed = {s.key: s.ok for s in self._last}
        return all(needed.get(k) is True for k in ("mic", "stt", "model"))

    def summary(self) -> str:
        with self._lock:
            bad = [s for s in self._last if s.ok is False]
        if not bad:
            return "Все системы в норме."
        return "Есть проблемы: " + "; ".join(
            f"{s.title.lower()} — {s.detail}" for s in bad
        )


def wait_until_ready(
    monitor: HealthMonitor, timeout: float = 90.0, step: float = 3.0
) -> bool:
    """Check repeatedly until the essentials work (or time runs out)."""
    deadline = time.monotonic() + timeout
    while True:
        monitor.check()
        if monitor.ready() or time.monotonic() >= deadline:
            return monitor.ready()
        time.sleep(step)


__all__ = [
    "HealthMonitor",
    "Status",
    "find_ollama_app",
    "model_matches",
    "ollama_models",
    "start_ollama",
    "wait_until_ready",
]
