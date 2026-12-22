"""Command router: permissions, confirmations, logging, app registry."""

from __future__ import annotations

from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
from typing import List, Optional

import pytest

from openjarvis.assistant.actions import Answer, parse_answer
from openjarvis.assistant.apps import AppRecord, AppRegistry, build_records
from openjarvis.assistant.db import MIGRATIONS, AssistantDB
from openjarvis.assistant.router import CommandRouter
from openjarvis.assistant.system import (
    CloseReport,
    ProcessControl,
    SystemControl,
    VolumeControl,
    find_files,
    normalize_url,
)
from openjarvis.tools._windows_apps import Game

RECORDS = build_records(
    [
        {"name": "Steam", "app_id": r"{7C5A}\Steam\steam.exe"},
        {"name": "Discord", "app_id": "com.squirrel.Discord.Discord"},
        {"name": "Яндекс.Музыка", "app_id": "A025C540.Yandex.Music_vfvw9svesycw6!App"},
        {"name": "Google Chrome", "app_id": "Chrome"},
        {"name": "Steam Support Center", "app_id": "http://support.steampowered.com/"},
        {"name": "Uninstall Foo", "app_id": r"C:\foo\uninstall.exe"},
        {"name": "Counter-Strike 2", "app_id": "steam://rungameid/730"},
        {"name": "ГТА 5 ярлык", "app_id": "steam://rungameid/271590"},
    ],
    {
        "Discord": r"C:\Users\A\AppData\Local\Discord\Update.exe",
        "Google Chrome": r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    },
    [
        Game(
            "Grand Theft Auto V",
            "steam",
            "steam://rungameid/271590",
            r"D:\GTAV",
            "271590",
        )
    ],
)


class FakeProcesses(ProcessControl):
    def __init__(self, running: set[str]) -> None:
        super().__init__(process_iter=lambda: [])
        self.running = running
        self.closed: List[tuple[str, bool]] = []

    def find(self, record: AppRecord) -> list:
        return [record.name] if record.name in self.running else []

    def close(self, record: AppRecord, *, force: bool = False) -> CloseReport:
        self.closed.append((record.name, force))
        self.running.discard(record.name)
        return CloseReport(1, 1, [])


class FakeVolume(VolumeControl):
    def __init__(self) -> None:
        self.level = 40
        self.muted = False

    def get(self) -> Optional[int]:
        return self.level

    def set(self, percent: int) -> int:
        self.level = max(0, min(100, percent))
        return self.level

    def change(self, delta: int) -> Optional[int]:
        return self.set(self.level + delta)

    def set_mute(self, mute):
        self.muted = mute
        return mute


def make_router(tmp_path: Path, answers: Optional[List[str]] = None, running=()):
    opened: List[str] = []
    keys: List[int] = []
    commands: List[List[str]] = []
    recycled: List[str] = []
    asked: List[str] = []
    queue = list(answers or [])

    def confirm(question: str) -> Optional[str]:
        asked.append(question)
        return queue.pop(0) if queue else None

    db = AssistantDB(tmp_path / "a.db")
    system = SystemControl(
        opener=opened.append,
        press_key=lambda vk, n: keys.append(vk),
        run=commands.append,
        volume=FakeVolume(),
        processes=FakeProcesses(set(running)),
        recycle=recycled.append,
    )
    router = CommandRouter(
        db,
        registry=AppRegistry(db, discover=lambda: list(RECORDS)),
        system=system,
        confirm=confirm,
        now=lambda: datetime(2026, 12, 20, 9, 5),
        file_roots=[tmp_path / "files"],
    )
    return SimpleNamespace(
        router=router,
        opened=opened,
        keys=keys,
        commands=commands,
        recycled=recycled,
        asked=asked,
        system=system,
        db=db,
    )


def test_build_records_filters_noise_and_resolves_exes() -> None:
    names = {r.name: r for r in RECORDS}
    assert "Steam Support Center" not in names
    assert "Uninstall Foo" not in names
    assert names["Discord"].exe.endswith(r"Discord\Discord.exe")
    assert names["Counter-Strike 2"].kind == "game"
    assert names["Grand Theft Auto V"].install_dir == r"D:\GTAV"
    assert "ГТА 5 ярлык" not in names  # duplicate of the Steam manifest game


def test_open_app_game_store_app_and_site(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("открой стим") == "Открываю Steam."
    assert env.router.handle("запусти гту 5") == "Запускаю Grand Theft Auto V."
    assert env.router.handle("открой музыку") == "Открываю Яндекс.Музыка."
    assert env.router.handle("открой ютуб") == "Открываю ютуб."
    assert env.router.handle("открой vk.com") == "Открываю https://vk.com."
    assert env.opened == [
        r"shell:AppsFolder\{7C5A}\Steam\steam.exe",
        "steam://rungameid/271590",
        r"shell:AppsFolder\A025C540.Yandex.Music_vfvw9svesycw6!App",
        "https://www.youtube.com",
        "https://vk.com",
    ]


def test_unknown_program_is_not_guessed(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    reply = env.router.handle("открой кукол")
    assert "Не нашёл программу" in reply
    assert env.opened == []


def test_not_a_command_returns_none(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("как дела?") is None
    assert env.router.handle("open the pod bay doors") is None
    assert env.router.handle("open steam") == "Открываю Steam."


def test_close_asks_and_remembers_always(tmp_path: Path) -> None:
    env = make_router(tmp_path, answers=["да, всегда"], running={"Discord"})
    assert env.router.handle("закрой дискорд") == "Закрыл Discord."
    assert len(env.asked) == 1
    env.system.processes.running.add("Discord")
    assert env.router.handle("закрой дискорд") == "Закрыл Discord."
    assert len(env.asked) == 1  # remembered, not asked again


def test_close_declined_does_nothing(tmp_path: Path) -> None:
    env = make_router(tmp_path, answers=["нет"], running={"Discord"})
    assert env.router.handle("закрой дискорд") == "Хорошо, не буду."
    assert env.system.processes.closed == []


def test_close_not_running(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("закрой стим") == "Steam сейчас не запущен."


def test_shutdown_is_dangerous_and_always_asks(tmp_path: Path) -> None:
    env = make_router(tmp_path, answers=["всегда", "да"])
    assert "выключится через минуту" in env.router.handle("выключи компьютер")
    assert "выключится через минуту" in env.router.handle("выключи компьютер")
    assert len(env.asked) == 2  # "всегда" is not remembered for dangerous actions
    assert env.commands == [["shutdown", "/s", "/t", "60"]] * 2
    assert env.db.query("SELECT * FROM permission_grants") == []


def test_unclear_answer_cancels(tmp_path: Path) -> None:
    env = make_router(tmp_path, answers=["арбуз", "может быть"])
    assert "не понял" in env.router.handle("перезагрузи компьютер")
    assert env.commands == []


def test_no_confirmation_channel_refuses(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    env.router.confirm = None
    assert "требует подтверждения" in env.router.handle("выключи компьютер")
    assert env.commands == []


def test_volume_and_media(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("громкость 30") == "Громкость 30%."
    assert env.router.handle("сделай громче") == "Громкость 40%."
    assert env.router.handle("выключи звук") == "Звук выключен."
    assert env.router.handle("следующий трек") == "Следующий трек."
    assert env.keys == [0xB0]


def test_files_find_open_delete(tmp_path: Path) -> None:
    root = tmp_path / "files"
    (root / "Work").mkdir(parents=True)
    report = root / "Work" / "Годовой отчет 2026.docx"
    report.write_text("x")
    (root / "setup отчет.exe").write_text("x")
    env = make_router(tmp_path, answers=["да", "да"])
    reply = env.router.handle("найди файл отчет")
    assert "Нашёл 2" in reply
    index = 1 + [p.name for p in env.router._last_files].index(report.name)
    assert env.router.handle(f"открой {index} файл") == f"Открываю {report.name}."
    assert env.opened == [str(report)]
    assert env.router.handle("удали файл годовой отчет") == (
        f"Переместил {report.name} в Корзину."
    )
    assert env.recycled == [str(report)]
    assert "Корзину" in env.asked[-1]


def test_executable_needs_dangerous_confirmation(tmp_path: Path) -> None:
    root = tmp_path / "files"
    root.mkdir()
    (root / "installer.exe").write_text("x")
    env = make_router(tmp_path, answers=["всегда", "да"])
    env.router.handle("открой файл installer")
    env.router.handle("открой файл installer")
    assert len(env.asked) == 2
    assert "программа или скрипт" in env.asked[0]


def test_create_folder_rejects_paths(tmp_path: Path, monkeypatch) -> None:
    env = make_router(tmp_path)
    monkeypatch.setattr(
        "openjarvis.assistant.router.known_folder", lambda key: tmp_path
    )
    assert env.router.handle("создай папку Проекты") == "Создал папку «проекты»."
    assert (tmp_path / "проекты").is_dir()
    assert env.router.handle("создай папку ..") == "Такое имя папки не подходит."


def test_aliases_for_apps_and_sites(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("запомни что кс два это Counter-Strike 2") == (
        "Запомнил: «кс два» — это Counter-Strike 2."
    )
    assert env.router.handle("запусти кс два") == "Запускаю Counter-Strike 2."
    assert env.router.handle("запомни что сериалы это kinopoisk.ru") == (
        "Запомнил: «сериалы» — это сайт https://kinopoisk.ru."
    )
    assert env.router.handle("открой сериалы") == "Открываю сериалы."
    assert env.opened[-1] == "https://kinopoisk.ru"


def test_everything_is_logged(tmp_path: Path) -> None:
    env = make_router(tmp_path, answers=["нет"])
    env.router.handle("открой стим")
    env.router.handle("выключи компьютер")
    rows = env.db.recent_actions()
    assert [(r["action"], r["decision"], r["success"]) for r in rows] == [
        ("shutdown", "declined", 0),
        ("launch_app", "allowed", 1),
    ]
    assert rows[0]["utterance"] == "выключи компьютер"


def test_time_and_date(tmp_path: Path) -> None:
    env = make_router(tmp_path)
    assert env.router.handle("который час") == "Сейчас 9:05."
    assert env.router.handle("какое сегодня число") == (
        "Сегодня воскресенье, 20 декабря 2026 года."
    )


def test_registry_survives_restart_and_failed_refresh(tmp_path: Path) -> None:
    db = AssistantDB(tmp_path / "a.db")
    AppRegistry(db, discover=lambda: list(RECORDS)).refresh()
    db.close()
    db = AssistantDB(tmp_path / "a.db")
    registry = AppRegistry(db, discover=lambda: [])
    assert registry.refresh() == 0  # discovery failed: keep the old cache
    assert registry.find("дискорда").name == "Discord"


@pytest.mark.parametrize(
    ("text", "answer"),
    [
        ("Да", Answer.YES),
        ("давай", Answer.YES),
        ("да, всегда", Answer.ALWAYS),
        ("больше не спрашивай", Answer.ALWAYS),
        ("нет", Answer.NO),
        ("не надо", Answer.NO),
        ("Джарвис, отмена", Answer.NO),
        ("наверное", Answer.UNCLEAR),
        (None, Answer.UNCLEAR),
    ],
)
def test_parse_answer(text, answer) -> None:
    assert parse_answer(text) is answer


def test_normalize_url() -> None:
    assert normalize_url("vk.com") == "https://vk.com"
    assert normalize_url("https://ya.ru/maps") == "https://ya.ru/maps"
    assert normalize_url("стим") is None
    assert normalize_url("file:///c:/windows") is None
    assert normalize_url("javascript:alert(1)") is None


def test_find_files_matches_names_only(tmp_path: Path) -> None:
    (tmp_path / "a").mkdir()
    (tmp_path / "a" / "Резюме.pdf").write_text("отчет")
    (tmp_path / ".hidden").mkdir()
    (tmp_path / ".hidden" / "резюме старое.pdf").write_text("x")
    found = find_files("резюме", [tmp_path])
    assert [p.name for p in found] == ["Резюме.pdf"]
    assert find_files("отчет", [tmp_path]) == []  # contents are never read


def test_process_control_matching(tmp_path: Path) -> None:
    def proc(pid, name, exe):
        return SimpleNamespace(pid=pid, info={"pid": pid, "name": name, "exe": exe})

    procs = [
        proc(10, "Discord.exe", r"C:\Users\A\AppData\Local\Discord\app-1\Discord.exe"),
        proc(11, "GTA5.exe", r"D:\GTAV\GTA5.exe"),
        proc(
            12,
            "Яндекс Музыка.exe",
            r"C:\Program Files\WindowsApps\A025C540.Yandex.Music_5.0_x64__vfvw9svesycw6"
            r"\app.exe",
        ),
        proc(13, "explorer.exe", r"C:\Windows\explorer.exe"),
    ]
    control = ProcessControl(process_iter=lambda: procs)
    by_name = {r.name: r for r in RECORDS}
    assert [p.pid for p in control.find(by_name["Discord"])] == [10]
    assert [p.pid for p in control.find(by_name["Grand Theft Auto V"])] == [11]
    assert [p.pid for p in control.find(by_name["Яндекс.Музыка"])] == [12]
    explorer = AppRecord("explorer", "Explorer", "app", "start", "explorer.exe",
                         exe=r"C:\Windows\explorer.exe")  # fmt: skip
    assert control.find(explorer) == []  # protected


def test_volume_falls_back_to_media_keys() -> None:
    pressed: List[tuple[int, int]] = []
    volume = VolumeControl(press_key=lambda vk, n: pressed.append((vk, n)))
    volume._endpoint = lambda: (_ for _ in ()).throw(OSError("no audio"))  # type: ignore[method-assign]
    assert volume.set(30) == 30
    assert pressed == [(0xAE, 50), (0xAF, 15)]


def test_schema_version(tmp_path: Path) -> None:
    db = AssistantDB(tmp_path / "a.db")
    assert db.schema_version == len(MIGRATIONS)
