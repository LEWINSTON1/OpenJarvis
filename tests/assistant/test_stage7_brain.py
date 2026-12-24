"""Stage 7: multi-step tasks with verification, status report, context."""

from __future__ import annotations

from pathlib import Path
from typing import List

from openjarvis.assistant import intents as it
from openjarvis.assistant import monitor
from openjarvis.assistant.monitor import GpuInfo, ProcInfo, Snapshot
from openjarvis.assistant.windows import Window, WindowControl

from .test_router import make_router
from .test_stage5_windows import FakeApi

GB = 1 << 30


def snap(procs, ram_used=12 * GB, cpu=20.0, plugged=True, gpu_temp=55, vram=3 * GB):
    return Snapshot(
        cpu=cpu,
        cores=16,
        ram_used=ram_used,
        ram_total=16 * GB,
        gpus=[GpuInfo("RTX 4060 Laptop", 8, vram, 8 * GB, gpu_temp, 8.0)],
        battery=100,
        plugged=plugged,
        uptime_hours=12,
        processes=procs,
    )


BEFORE = [
    ProcInfo("chrome.exe", 3 * GB, 4.0, 30, r"C:\Chrome\chrome.exe"),
    ProcInfo("Discord.exe", 1 * GB, 1.0, 6, r"C:\Discord\Discord.exe"),
    ProcInfo("OneDrive.exe", 200 << 20, 0.1, 1, r"C:\OneDrive\OneDrive.exe"),
    ProcInfo("Photoshop.exe", 2 * GB, 0.5, 1, r"C:\Adobe\Photoshop.exe"),
    ProcInfo("SearchIndexer.exe", 300 << 20, 0.2, 1, r"C:\Windows\SearchIndexer.exe"),
    ProcInfo("cs2.exe", 4 * GB, 30.0, 1, r"D:\steamapps\common\cs2\cs2.exe"),
]
WINDOWS = [
    Window(1, "YouTube — Google Chrome", "chrome.exe", 10),
    Window(2, "Discord", "Discord.exe", 20),
    Window(3, "Photoshop", "Photoshop.exe", 30),
    Window(4, "Counter-Strike 2", "cs2.exe", 40),
]


class FakeOllama:
    def __init__(self, vram=3 * GB):
        self.vram, self.unloaded = vram, 0

    def loaded_vram(self):
        return self.vram

    def unload(self):
        self.unloaded += 1
        self.vram = 0
        return True


def env(tmp_path: Path, answers=None, after=None, vram=3 * GB):
    e = make_router(tmp_path, answers)
    r = e.router
    api = FakeApi(list(WINDOWS))
    r.windows = WindowControl(api=api, lister=api.list_windows)
    snaps = [
        snap(BEFORE),
        after
        or snap(
            [
                p
                for p in BEFORE
                if p.name not in ("chrome.exe", "Photoshop.exe", "OneDrive.exe")
            ],
            ram_used=7 * GB,
            vram=0,
        ),
    ]
    r._snapshot = lambda: snaps.pop(0) if len(snaps) > 1 else snaps[0]
    r.ollama = FakeOllama(vram)
    started: List[str] = []
    r._start_exe = started.append
    r._sleep = lambda s: None
    steps: List[tuple] = []
    r.progress = lambda title, st, cur: steps.append((title, cur, len(st)))
    e.api, e.started, e.steps = api, started, steps
    return e


def intent(text):
    found = it.parse(text)
    return found.name if found else None


def test_phrases() -> None:
    for text in (
        "подготовь компьютер к игре",
        "подготовь комп для игры",
        "оптимизируй ноутбук для игр",
        "включи игровой режим",
        "хочу поиграть",
    ):
        assert intent(text) == "game_mode", text
    assert intent("верни программы") == "restore_apps"
    assert intent("выключи игровой режим") == "restore_apps"
    for text in (
        "проверь состояние компьютера",
        "проверь компьютер",
        "как там мой компьютер",
        "что грузит компьютер",
        "почему тормозит компьютер",
        "нагрузка системы",
    ):
        assert intent(text) == "system_status", text
    assert intent("включи музыку") != "game_mode"
    assert intent("проверь интернет") == "network_check"


def test_game_mode_asks_closes_and_verifies(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    reply = e.router.handle("подготовь компьютер к игре")
    question = e.asked[0]
    # browsers, cloud sync, a big windowed app and the model; never Discord or the game
    assert "Google Chrome (3 ГБ)" in question and "OneDrive" in question
    assert "Photoshop (2 ГБ)" in question and "модель Jarvis" in question
    assert "Discord" not in question and "cs2" not in question
    assert "SearchIndexer" not in question  # background helper without a window
    closed = {c[1] for c in e.api.calls if c[0] == "post"}
    assert closed == {1, 3}
    assert e.started == ['"C:\\OneDrive\\OneDrive.exe" /shutdown']
    assert e.router.ollama.unloaded == 1
    assert "Закрыл: Google Chrome, OneDrive, Photoshop." in reply
    assert "освободилось 5 ГБ" in reply and "Модель выгружена" in reply
    assert "верни программы" in reply
    assert e.steps[-1] == ("Подготовка к игре", 5, 5)


def test_game_mode_reports_what_did_not_close(tmp_path: Path) -> None:
    after = snap([p for p in BEFORE if p.name != "chrome.exe"], ram_used=9 * GB, vram=0)
    e = env(tmp_path, answers=["да"], after=after)
    reply = e.router.handle("подготовь компьютер к игре")
    assert "Закрыл: Google Chrome." in reply
    assert "Не закрылись: OneDrive, Photoshop" in reply


def test_game_mode_no(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("подготовь компьютер к игре")
    assert not [c for c in e.api.calls if c[0] == "post"] and not e.started
    assert e.router.ollama.unloaded == 0


def test_nothing_to_close(tmp_path: Path) -> None:
    e = env(tmp_path, vram=0)
    e.router._snapshot = lambda: snap([BEFORE[1], BEFORE[5]])
    reply = e.router.handle("подготовь компьютер к игре")
    assert "Лишнего не нашёл" in reply and not e.asked


def test_notes_about_charger_and_heat(tmp_path: Path) -> None:
    e = env(tmp_path, vram=0)
    e.router._snapshot = lambda: snap([BEFORE[1]], plugged=False, gpu_temp=84)
    reply = e.router.handle("подготовь компьютер к игре")
    assert "не на зарядке" in reply and "84°" in reply


def test_restore_reopens_what_was_closed(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    e.router.handle("подготовь компьютер к игре")
    e.started.clear()
    reply = e.router.handle("верни программы")
    assert reply == "Открываю обратно: Google Chrome, OneDrive, Photoshop."
    assert '"C:\\Chrome\\chrome.exe"' in e.started
    assert "возвращать нечего" in e.router.handle("верни программы")


def test_undo_also_reopens(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    e.router.handle("подготовь компьютер к игре")
    e.started.clear()
    assert e.router.handle("отмени").startswith("Открываю обратно")


def test_status_report(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.router._snapshot = lambda: snap(BEFORE, ram_used=14 * GB, cpu=91.0)
    reply = e.router.handle("проверь состояние компьютера")
    assert reply.startswith("Процессор загружен на 91%, память 14 ГБ из 16 ГБ (88%)")
    assert "видеокарта 8%, 55°, видеопамять 3 ГБ из 8 ГБ" in reply
    assert "процессор почти полностью занят (cs2 30%" in reply
    assert "памяти мало, больше всех берёт chrome — 3 ГБ" in reply
    assert "Температуру процессора Windows не сообщает" in reply
    assert "Больше всего памяти: chrome 3 ГБ" in reply


def test_status_all_fine() -> None:
    s = snap([BEFORE[1]], ram_used=6 * GB, cpu=10)
    s.cpu_temp = 52.0
    text = monitor.describe(s)
    assert "Всё в норме." in text and "52°" in text and "не сообщает" not in text


def test_real_snapshot_runs() -> None:
    s = monitor.snapshot(sample=0.05)
    assert s.ram_total > 0 and s.cores >= 1 and isinstance(s.processes, list)


def test_launch_is_verified(tmp_path: Path) -> None:
    e = make_router(tmp_path)
    said: List[str] = []
    e.router.announce = said.append
    e.router._background = lambda fn: fn()
    e.router.launch_check_seconds = 0.05
    e.router.handle("открой дискорд")  # the fake never starts it
    assert said and "так и не запустился" in said[0]
    e.system.processes.running.add("Discord")
    said.clear()
    e.router.handle("открой дискорд")  # already running: nothing to check
    assert said == []


def test_core_progress_and_context(tmp_path: Path) -> None:
    from openjarvis.assistant.app.core import JarvisCore

    e = make_router(tmp_path)
    core = JarvisCore(e.router)
    core.progress("Подготовка", ["a", "b"], 0)
    assert core.status == "executing" and core.state()["task"]["current"] == 0
    core.progress("Подготовка", ["a", "b"], 2)
    assert core.state()["task"]["done"] is True
    core._remember("открой дискорд", "Открываю Discord.")
    e.router._last_app = "Discord"
    ctx = core.recent_context()
    assert "Пользователь: открой дискорд" in ctx and "Discord" in ctx.splitlines()[-1]


def test_interpreter_gets_context() -> None:
    from openjarvis.assistant.interpreter import CommandInterpreter

    seen = []

    def generate(system, user):
        seen.append(user)
        return "закрой discord"

    interp = CommandInterpreter(generate)
    interp.context = lambda: "Пользователь: открой дискорд"
    assert interp.interpret_all("а теперь вырубай эту штуку", force=True) == [
        "закрой discord"
    ]
    assert "открой дискорд" in seen[0] and "вырубай эту штуку" in seen[0]
