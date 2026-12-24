"""Stage 5: windows, programs, Windows settings — by voice."""

from __future__ import annotations

from pathlib import Path
from typing import Dict, List, Optional, Tuple

from openjarvis.assistant import intents as it
from openjarvis.assistant.windows import Window, WindowControl, describe
from openjarvis.assistant.winget import Package, Winget, parse_table

from .test_router import make_router


class FakeApi:
    def __init__(self, wins: List[Window], front: int = 0) -> None:
        self.wins = wins
        self.front = front
        self.calls: List[Tuple[str, int, int]] = []
        self.refuse_focus = False

    def list_windows(self) -> List[Window]:
        return list(self.wins)

    def foreground(self) -> int:
        return self.front

    def show(self, hwnd: int, cmd: int) -> None:
        self.calls.append(("show", hwnd, cmd))

    def post(self, hwnd: int, msg: int) -> None:
        self.calls.append(("post", hwnd, msg))
        self.wins = [
            w for w in self.wins if w.handle != hwnd or w.app.lower() == "winword"
        ]

    def activate(self, hwnd: int) -> bool:
        self.calls.append(("activate", hwnd, 0))
        if not self.refuse_focus:
            self.front = hwnd
        return not self.refuse_focus


WINDOWS = [
    Window(1, "YouTube — Google Chrome", "chrome.exe", 10),
    Window(2, "Discord", "Discord.exe", 20),
    Window(3, "Отчёт.docx - Word", "WINWORD.EXE", 30),
    Window(4, "J.A.R.V.I.S.", "pythonw.exe", 40),
    Window(5, "Проводник", "explorer.exe", 50),
    Window(6, "Unigram", "Telegram.exe", 60, minimized=True),
    Window(7, "Ollama", "ollama app.exe", 70),
]


class FakeWinget(Winget):
    def __init__(self, table: Dict[str, Package], installed=()) -> None:
        super().__init__(run=lambda argv, t: (1, ""))
        self.table = table
        self.have = set(installed)
        self.ran: List[str] = []

    def resolve(self, name: str) -> Optional[Package]:
        return self.table.get(name)

    def is_installed(self, pkg_id: str) -> bool:
        return pkg_id in self.have

    def installed(self, name: str = "", pkg_id: str = "") -> List[Package]:
        return [
            p
            for p in self.table.values()
            if p.id in self.have and p.name.lower() == name.lower()
        ]

    def install(self, pkg: Package):
        self.ran.append("install " + pkg.id)
        self.have.add(pkg.id)
        return True, ""

    def uninstall(self, pkg: Package):
        self.ran.append("uninstall " + pkg.id)
        self.have.discard(pkg.id)
        return True, ""


def env(tmp_path: Path, answers=None, front: int = 1, running=()):
    e = make_router(tmp_path, answers, running=running)
    api = FakeApi(list(WINDOWS), front)
    e.router.windows = WindowControl(api=api, lister=api.list_windows)
    e.router.winget = FakeWinget({"7-zip": Package("7-Zip", "7zip.7zip", "26.06")})
    e.router._background = lambda fn: fn()
    e.router._verify_started = lambda record: None  # tested in stage 7
    said: List[str] = []
    e.router.announce = said.append
    e.api, e.said = api, said
    return e


def intent(text: str):
    found = it.parse(text)
    return (found.name, found.args) if found else None


def test_phrases_map_to_commands() -> None:
    assert intent("переключись на хром") == ("switch_window", {"name": "хром"})
    assert intent("переключись на следующий трек") != (
        "switch_window",
        {"name": "следующий трек"},
    )
    assert intent("перейди на ютуб")[0] == "open"  # still a site
    assert intent("сверни все окна") == ("minimize_all", {})
    assert intent("сверни всё") == ("minimize_all", {})
    assert intent("сверни дискорд") == ("minimize_window", {"name": "дискорд"})
    assert intent("сверни окно") == ("minimize_window", {"name": None})
    assert intent("разверни хром на весь экран") == (
        "maximize_window",
        {"name": "хром"},
    )
    assert intent("закрой все лишние окна") == ("close_extra", {})
    assert intent("закрой всё лишнее") == ("close_extra", {})
    assert intent("какие окна открыты") == ("list_windows", {})
    assert intent("запущен ли дискорд") == ("is_running", {"name": "дискорд"})
    assert intent("перезапусти дискорд") == ("restart_app", {"name": "дискорд"})
    assert intent("перезагрузи компьютер")[0] != "restart_app"  # still the PC
    assert intent("найди установленный photoshop") == (
        "find_app",
        {"name": "photoshop"},
    )
    assert intent("где установлен photoshop") == ("find_app", {"name": "photoshop"})
    assert intent("найди файл отчет")[0] != "find_app"
    assert intent("установи мне 7-zip") == (
        "install_game",
        {"name": "7-zip", "kind": ""},
    )
    assert intent("установи игру rust") == (
        "install_game",
        {"name": "rust", "kind": "game"},
    )
    assert intent("удали программу discord") == ("uninstall_app", {"name": "discord"})
    assert intent("удали файл отчет")[0] == "delete_file"
    assert intent("открой настройки") == ("open_settings", {"page": ""})
    assert intent("открой настройки звука") == ("open_settings", {"page": "звука"})
    assert intent("открой диспетчер задач") == ("open_tool", {"tool": "task_manager"})


def test_switch_brings_the_window_forward(tmp_path: Path) -> None:
    e = env(tmp_path, front=2)
    assert (
        e.router.handle("переключись на хром")
        == "Переключился на YouTube — Google Chrome."
    )
    assert e.api.front == 1


def test_switch_tells_the_truth_when_windows_refuses(tmp_path: Path) -> None:
    e = env(tmp_path, front=2)
    e.api.refuse_focus = True
    assert "не дала вывести" in e.router.handle("переключись на хром")


def test_switch_to_closed_program_starts_it(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.api.wins = [w for w in WINDOWS if w.app != "Discord"]
    reply = e.router.handle("переключись на дискорд")
    assert "не был открыт" in reply and e.opened


def test_switch_to_unknown_lists_open_windows(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("переключись на фотошоп")
    assert "Не вижу открытого окна" in reply and "Discord" in reply


def test_minimize_and_maximize(tmp_path: Path) -> None:
    e = env(tmp_path, front=2)
    assert e.router.handle("сверни окно") == "Свернул Discord."
    assert e.api.calls[-1] == ("show", 2, 6)
    assert (
        e.router.handle("разверни хром")
        == "Развернул YouTube — Google Chrome на весь экран."
    )
    assert ("show", 1, 3) in e.api.calls


def test_minimize_all_keeps_jarvis_and_explorer(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("сверни все окна")
    minimized = {c[1] for c in e.api.calls if c[0] == "show"}
    assert minimized == {
        1,
        2,
        3,
    }  # not Jarvis (4), not Проводник (5), not already-minimized (6)
    assert "3" in reply


def test_close_extra_asks_and_checks(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"], front=1)
    reply = e.router.handle("закрой все лишние окна")
    question = e.asked[0]
    assert "Discord" in question and "Google Chrome" not in question  # front is kept
    closed = {c[1] for c in e.api.calls if c[0] == "post"}
    assert closed == {2, 3, 6}
    assert "Закрыл окон: 2" in reply and "Оставил «YouTube — Google Chrome»" in reply
    assert "Не закрылись" in reply and "Word" in reply  # Word asks to save


def test_close_extra_no(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("закрой все лишние окна")
    assert not [c for c in e.api.calls if c[0] == "post"]


def test_close_him_means_the_last_program(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"], running={"Discord"})
    e.router.handle("открой дискорд")
    reply = e.router.handle("закрой его")
    assert "Закрыть Discord?" in e.asked[0]
    assert reply == "Закрыл Discord."
    e2 = env(tmp_path / "b", answers=["да"])
    assert "назовите программу" in e2.router.handle("закрой его")


def test_is_running(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert (
        e.router.handle("запущен ли дискорд") == "Да, Discord запущен: окно «Discord»."
    )
    e.api.wins = []
    assert e.router.handle("запущен ли дискорд") == "Discord сейчас не запущен."


def test_restart(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"], running={"Discord"})
    e.router.system.launch = lambda record: e.system.processes.running.add(record.name)
    assert e.router.handle("перезапусти дискорд") == "Перезапустил Discord."
    assert e.system.processes.closed == [("Discord", False)]


def test_find_app(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "C:\\Program Files\\Google\\Chrome" in e.router.handle("где установлен хром")
    assert "D:\\GTAV" in e.router.handle("установлен ли гта 5")
    assert "нет" in e.router.handle("установлен ли фотошоп")


def test_install_asks_every_time_then_reports(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    reply = e.router.handle("установи мне 7-zip")
    assert "7zip.7zip" in e.asked[0] and "26.06" in e.asked[0]
    assert "Устанавливаю 7-Zip через winget" in reply
    assert e.router.winget.ran == ["install 7zip.7zip"]
    assert e.said == ["7-Zip установлен. Скажите «открой 7-Zip»."]
    assert e.router.handle("установи мне 7-zip").startswith("7-Zip уже установлен")


def test_install_no(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("установи мне 7-zip")
    assert e.router.winget.ran == []
    e.router.executor._confirm = lambda q: "всегда"
    e.router.handle("установи мне 7-zip")
    e.router.executor._confirm = lambda q: None  # no answer: nothing happens
    e.router.winget.have.clear()
    e.router.winget.ran.clear()
    e.router.handle("установи мне 7-zip")
    assert e.router.winget.ran == []  # «всегда» was not remembered for installs


def test_install_unknown_program(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "не нашёл программу" in e.router.handle("установи программу абвгд")


def test_uninstall(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    e.router.winget = FakeWinget(
        {"discord": Package("Discord", "Discord.Discord")}, {"Discord.Discord"}
    )
    reply = e.router.handle("удали программу discord")
    assert "Удалить программу Discord" in e.asked[0]
    assert reply.startswith("Удаляю Discord") and e.said == ["Discord удалён."]


def test_uninstall_not_in_winget_opens_settings(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("удали программу фотошоп")
    assert "Установленные приложения" in reply and e.opened == [
        "ms-settings:appsfeatures"
    ]


def test_settings_and_tools(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.router.handle("открой настройки звука")
    e.router.handle("открой настройки bluetooth")
    e.router.handle("открой параметры")
    e.router.handle("открой диспетчер задач")
    assert e.opened == [
        "ms-settings:sound",
        "ms-settings:bluetooth",
        "ms-settings:",
        "taskmgr.exe",
    ]


def test_list_windows(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("какие окна открыты")
    assert reply.startswith("Открыто окон: 6.") and "J.A.R.V.I.S." not in reply


def test_find_windows_by_family_and_exe(tmp_path: Path) -> None:
    api = FakeApi(list(WINDOWS))
    control = WindowControl(api=api, lister=api.list_windows)
    assert [w.handle for w in control.find("телеграм")] == [6]  # Unigram
    assert [w.handle for w in control.find("ворд")] == [3]
    assert describe(control.find("хром")) == "YouTube — Google Chrome"


SEARCH = """   - \\ |
Name                  Id                   Version
----------------------------------------------------------
7-Zip                 7zip.7zip            26.06
7-Zip ZS Non Darkmode mcmilk.7zip-zstd-ndm 26.02-v1.5.7-R2
"""


def test_parse_winget_table() -> None:
    pkgs = parse_table(SEARCH)
    assert pkgs[0] == Package("7-Zip", "7zip.7zip", "26.06", "")
    assert pkgs[1].name == "7-Zip ZS Non Darkmode"


def test_parse_real_windows_output() -> None:
    real = (
        "Name                  Id                   Version\r\n"
        "----------------------------------------------------------\r\n"
        "7-Zip                 7zip.7zip            26.06\r\n"
    )
    assert parse_table(real) == [Package("7-Zip", "7zip.7zip", "26.06", "")]
    assert parse_table("No package found matching input criteria.\r\n") == []


def test_resolve_prefers_known_ids_and_exact_names() -> None:
    calls: List[List[str]] = []

    def run(argv, timeout):
        calls.append(argv)
        return 0, SEARCH

    w = Winget(run=run)
    assert w.resolve("7 zip").id == "7zip.7zip"
    assert w.resolve("7-zip zs non darkmode").id == "mcmilk.7zip-zstd-ndm"
    assert all("--disable-interactivity" in c for c in calls)
