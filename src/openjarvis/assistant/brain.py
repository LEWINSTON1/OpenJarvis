"""Stage 7: multi-step tasks that check their own results.

A task is a fixed sequence of steps written in code (not improvised by the
model), so every step is real and verifiable:

«подготовь компьютер к игре»
  1. look at what is running;  2. measure CPU, memory, graphics card;
  3. find what is safe to close (browsers, chat/office apps you do not need
  in a game, cloud sync) and Jarvis's own model in video memory;
  4. ask once, close politely (WM_CLOSE: unsaved work still asks);
  5. measure again and report what really changed.
  «верни программы» opens again what was closed.

«проверь состояние компьютера» — the numbers and what to do about problems.

Progress goes to ``self.progress(title, steps, current)`` (the app shows it).
"""

from __future__ import annotations

import logging
import os
import time
from dataclasses import dataclass
from typing import Callable, List, Optional

from openjarvis.assistant import monitor
from openjarvis.assistant.actions import ActionResult, Level

logger = logging.getLogger(__name__)

#: Safe to suggest closing before a game (they ask to save if needed).
CLOSE_FOR_GAMES = {
    "chrome.exe": "Google Chrome",
    "msedge.exe": "Microsoft Edge",
    "firefox.exe": "Firefox",
    "opera.exe": "Opera",
    "browser.exe": "Яндекс Браузер",
    "ms-teams.exe": "Teams",
    "teams.exe": "Teams",
    "zoom.exe": "Zoom",
    "skype.exe": "Skype",
    "onedrive.exe": "OneDrive",
    "creative cloud.exe": "Adobe Creative Cloud",
    "acrobat.exe": "Adobe Acrobat",
    "slack.exe": "Slack",
    "whatsapp.exe": "WhatsApp",
}
#: Never closed: the game itself, launchers, voice chat, music, Jarvis.
KEEP_FOR_GAMES = {
    "steam.exe", "steamwebhelper.exe", "epicgameslauncher.exe", "discord.exe",
    "obs64.exe", "yandex.music.exe", "spotify.exe", "explorer.exe", "pythonw.exe",
    "python.exe", "ollama.exe", "ollama app.exe", "claude.exe", "nvcontainer.exe",
    "nvidia overlay.exe", "nvidia app.exe", "windowsterminal.exe", "taskmgr.exe",
}  # fmt: skip
BIG_APP = 1536 << 20  # a windowed program using more than 1.5 GB


@dataclass
class Candidate:
    process: str  # "chrome.exe"
    label: str
    memory: int
    exe: str
    windows: list  # Window objects (empty: windowless, e.g. OneDrive)


class BrainCommands:
    def _brain_init(
        self,
        snapshot: Optional[Callable[[], monitor.Snapshot]] = None,
        ollama: Optional["OllamaVram"] = None,
        starter: Optional[Callable[[str], None]] = None,
        sleep: Callable[[float], None] = time.sleep,
    ) -> None:
        self._snapshot = snapshot or monitor.snapshot
        self.ollama = ollama or OllamaVram()
        self._start_exe = starter or _start_exe
        self._sleep = sleep
        self.progress: Optional[Callable[[str, List[str], int], None]] = None

    def _step(self, title: str, steps: List[str], current: int) -> None:
        if self.progress is not None:
            try:
                self.progress(title, steps, current)
            except Exception:  # noqa: BLE001
                logger.debug("Progress update failed", exc_info=True)

    # -- status ------------------------------------------------------------------------

    def _do_system_status(self, text: str) -> str:
        title = "Проверка компьютера"
        steps = ["Процессор, память, видеокарта", "Диски", "Отчёт"]
        self._step(title, steps, 0)
        snap = self._snapshot()
        self._step(title, steps, 1)
        low = None
        try:
            from openjarvis.assistant.system_tools import drives, human_size

            for mount, total, free in drives():
                if total and (free / total < 0.1 or free < 15 << 30):
                    low = (
                        f"на диске {mount.rstrip(chr(92))} осталось "
                        f"{human_size(free)} — "
                        "скажите «проверь место на диске»"
                    )
                    break
        except Exception:  # noqa: BLE001
            logger.debug("Disk check failed", exc_info=True)
        self._step(title, steps, 2)
        report = monitor.describe(snap, low)
        heavy = [p for p in snap.processes[:3] if p.memory > 700 << 20]
        if heavy:
            report += (
                " Больше всего памяти: "
                + ", ".join(f"{_short(p.name)} {_gb(p.memory)}" for p in heavy)
                + "."
            )
        self._step(title, steps, len(steps))
        return report

    # -- game mode ---------------------------------------------------------------

    def _game_candidates(self, snap: monitor.Snapshot) -> List[Candidate]:
        wins = self.windows.windows()  # type: ignore[attr-defined]
        by_proc = {}
        for w in wins:
            by_proc.setdefault(w.process.lower(), []).append(w)
        out = []
        for p in snap.processes:
            key = p.name.lower()
            if key in KEEP_FOR_GAMES:
                continue
            label = CLOSE_FOR_GAMES.get(key)
            windows = by_proc.get(key, [])
            if label is None:
                # Any other big program with a window (not a game: games are
                # what the user is about to play, keep anything from Steam).
                if not windows or p.memory < BIG_APP or "steamapps" in p.exe.lower():
                    continue
                label = _short(p.name)
            if not windows and key != "onedrive.exe":
                continue  # a background helper: closing it is not ours to do
            out.append(Candidate(p.name, label, p.memory, p.exe, windows))
        return out

    def _do_game_mode(self, text: str) -> ActionResult:
        title = "Подготовка к игре"
        steps = [
            "Смотрю запущенные программы",
            "Меряю процессор, память и видеокарту",
            "Ищу лишнее",
            "Закрываю лишнее",
            "Проверяю результат",
        ]
        self._step(title, steps, 0)
        before = self._snapshot()
        self._step(title, steps, 1)
        notes = _game_notes(before)
        self._step(title, steps, 2)
        candidates = self._game_candidates(before)
        model_vram = self.ollama.loaded_vram()
        offers = [f"{c.label} ({_gb(c.memory)})" for c in candidates]
        if model_vram:
            offers.append(f"выгрузить модель Jarvis из видеопамяти ({_gb(model_vram)})")
        head = (
            f"Сейчас: процессор {before.cpu:.0f}%, память {before.ram_percent}%"
            + _gpu_short(before)
            + "."
        )
        if not offers:
            self._step(title, steps, len(steps))
            return ActionResult(
                True,
                f"{head} Лишнего не нашёл — можно играть. " + " ".join(notes),
            )

        def go() -> ActionResult:
            self._step(title, steps, 3)
            closed: List[Candidate] = []
            for c in candidates:
                try:
                    if c.windows:
                        for w in c.windows:
                            self.windows.close(w)  # type: ignore[attr-defined]
                    elif c.exe:
                        self._start_exe(f'"{c.exe}" /shutdown')  # OneDrive's own way
                    closed.append(c)
                except Exception:  # noqa: BLE001
                    logger.debug("Closing %s failed", c.process, exc_info=True)
            unloaded = self.ollama.unload() if model_vram else False
            self._step(title, steps, 4)
            self._sleep(4.0)
            after = self._snapshot()
            running = {p.name.lower() for p in after.processes}
            gone = [c for c in closed if c.process.lower() not in running]
            stayed = [c for c in closed if c.process.lower() in running]
            freed = max(0, before.ram_used - after.ram_used)
            msg = [f"Готово. {head.replace('Сейчас', 'Было')}"]
            if gone:
                msg.append("Закрыл: " + ", ".join(c.label for c in gone) + ".")
            if stayed:
                msg.append(
                    "Не закрылись: "
                    + ", ".join(c.label for c in stayed)
                    + " — возможно, спрашивают о сохранении."
                )
            msg.append(
                f"Теперь память {after.ram_percent}% (освободилось {_gb(freed)})"
                + _gpu_short(after)
                + "."
            )
            if unloaded:
                msg.append(
                    "Модель выгружена: первый ответ на вопрос будет чуть дольше, "
                    "команды работают как обычно."
                )
            if gone:
                self._remember_undo(  # type: ignore[attr-defined]
                    "закрытие программ перед игрой", lambda: self._reopen(gone)
                )
                self._game_closed = gone
                msg.append("Скажите «верни программы», чтобы открыть их обратно.")
            msg += notes
            self._step(title, steps, len(steps))
            return ActionResult(bool(gone) or unloaded, " ".join(msg))

        self._step(title, steps, 3)
        return self._run(  # type: ignore[attr-defined]
            text,
            "game_mode",
            Level.CONFIRM,
            {
                "close": [c.process for c in candidates],
                "unload_model": bool(model_vram),
            },
            go,
            question=(
                f"{head} Для игры можно закрыть: {', '.join(offers)}. "
                "Закрыть? Да, нет или всегда?"
            ),
        )

    def _reopen(self, apps: List[Candidate]) -> str:
        opened = []
        for c in apps:
            if c.exe:
                try:
                    self._start_exe(f'"{c.exe}"')
                    opened.append(c.label)
                except Exception:  # noqa: BLE001
                    logger.debug("Reopening %s failed", c.exe, exc_info=True)
        self._game_closed = []
        if not opened:
            return "Не смог открыть программы обратно."
        return "Открываю обратно: " + ", ".join(opened) + "."

    def _do_restore_apps(self, text: str) -> ActionResult:
        apps = getattr(self, "_game_closed", None)
        if not apps:
            return ActionResult(
                False, "Я ничего не закрывал перед игрой — возвращать нечего."
            )
        self._undo = [  # type: ignore[attr-defined]
            u
            for u in self._undo
            if u[0] != "закрытие программ перед игрой"  # type: ignore[attr-defined]
        ]
        return self._run(  # type: ignore[attr-defined]
            text,
            "restore_apps",
            Level.SAFE,
            {},
            lambda: ActionResult(True, self._reopen(apps)),
        )


class OllamaVram:
    """How much video memory Jarvis's own model holds; unload it on request.
    The model loads again by itself on the next question."""

    def __init__(self, base: str = "http://127.0.0.1:11434") -> None:
        self.base = base

    def _loaded(self) -> list:
        import httpx

        try:
            return httpx.get(self.base + "/api/ps", timeout=3).json().get("models", [])
        except Exception:  # noqa: BLE001
            return []

    def loaded_vram(self) -> int:
        return sum(int(m.get("size_vram") or 0) for m in self._loaded())

    def unload(self) -> bool:
        import httpx

        ok = False
        for m in self._loaded():
            try:
                httpx.post(
                    self.base + "/api/generate",
                    json={"model": m["name"], "keep_alive": 0},
                    timeout=10,
                )
                ok = True
            except Exception:  # noqa: BLE001
                logger.debug("Unloading %s failed", m.get("name"), exc_info=True)
        return ok and self.loaded_vram() == 0


def _game_notes(s: monitor.Snapshot) -> List[str]:
    notes = []
    if s.plugged is False:
        notes.append(
            "Ноутбук не на зарядке: от батареи видеокарта работает медленнее — "
            "подключите зарядку."
        )
    for g in s.gpus:
        if g.temp is not None and g.temp >= 80:
            notes.append(
                f"Видеокарта уже {g.temp}° — проверьте, не закрыты ли решётки."
            )
    try:
        from openjarvis.assistant.system_tools import drives

        for mount, total, free in drives():
            if free < 10 << 30:
                notes.append(
                    f"На диске {mount.rstrip(chr(92))} мало места ({_gb(free)}): игры "
                    "могут не обновиться."
                )
    except Exception:  # noqa: BLE001
        pass
    return notes


def _gpu_short(s: monitor.Snapshot) -> str:
    if not s.gpus:
        return ""
    g = s.gpus[0]
    out = ""
    if g.load is not None:
        out += f", видеокарта {g.load}%"
    if g.vram_used is not None and g.vram_total:
        out += f", видеопамять {_gb(g.vram_used)} из {_gb(g.vram_total)}"
    return out


def _gb(n: Optional[int]) -> str:
    if n is None:
        return "?"
    if n < 1 << 30:
        return f"{n / (1 << 20):.0f} МБ"
    return f"{n / (1 << 30):.1f}".replace(".0", "") + " ГБ"


def _short(name: str) -> str:
    return name[:-4] if name.lower().endswith(".exe") else name


def _start_exe(command: str) -> None:
    import shlex
    import subprocess
    import sys

    if sys.platform != "win32":
        raise OSError("Windows only")
    parts = shlex.split(command, posix=False)
    exe = parts[0].strip('"')
    if not os.path.isfile(exe):
        raise OSError(f"no such program: {exe}")
    subprocess.Popen(  # noqa: S603 - a program that was running a minute ago
        [exe, *parts[1:]],
        close_fds=True,
        creationflags=getattr(subprocess, "DETACHED_PROCESS", 0),
    )


__all__ = ["BrainCommands", "CLOSE_FOR_GAMES", "KEEP_FOR_GAMES", "OllamaVram"]
