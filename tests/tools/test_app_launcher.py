"""Tests for the app_launcher tool and Steam/Epic discovery."""

from __future__ import annotations

import json
from pathlib import Path

from openjarvis.tools import _windows_apps as apps
from openjarvis.tools._windows_apps import Game
from openjarvis.tools.app_launcher import AppLauncherTool

_LIBRARY_VDF = """
"libraryfolders"
{
\t"0"
\t{
\t\t"path"\t\t"{lib}"
\t\t"apps"
\t\t{
\t\t\t"730"\t\t"123"
\t\t}
\t}
}
"""


def _acf(app_id: str, name: str, installdir: str) -> str:
    return (
        '"AppState"\n{\n'
        f'\t"appid"\t\t"{app_id}"\n'
        f'\t"name"\t\t"{name}"\n'
        f'\t"installdir"\t\t"{installdir}"\n'
        "}\n"
    )


def test_parse_vdf_nested_and_escapes() -> None:
    data = apps.parse_vdf(
        '"a"\n{\n\t"path"\t"C:\\\\Games"\n\t"b"\n\t{\n\t\t"c"\t"1"\n\t}\n}'
    )
    assert data == {"a": {"path": "C:\\Games", "b": {"c": "1"}}}


def test_steam_games_reads_all_libraries(tmp_path: Path) -> None:
    root = tmp_path / "Steam"
    (root / "steamapps").mkdir(parents=True)
    second = tmp_path / "SteamLibrary"
    (second / "steamapps").mkdir(parents=True)
    (root / "steamapps" / "libraryfolders.vdf").write_text(
        _LIBRARY_VDF.replace("{lib}", str(second).replace("\\", "\\\\")),
        encoding="utf-8",
    )
    (root / "steamapps" / "appmanifest_730.acf").write_text(
        _acf("730", "Counter-Strike 2", "Counter-Strike Global Offensive"),
        encoding="utf-8",
    )
    (second / "steamapps" / "appmanifest_271590.acf").write_text(
        _acf("271590", "Grand Theft Auto V", "Grand Theft Auto V"), encoding="utf-8"
    )
    (second / "steamapps" / "appmanifest_228980.acf").write_text(
        _acf("228980", "Steamworks Common Redistributables", "Steamworks Shared"),
        encoding="utf-8",
    )

    games = apps.steam_games(apps.steam_library_dirs(root))

    by_name = {g.name: g for g in games}
    assert set(by_name) == {"Counter-Strike 2", "Grand Theft Auto V"}
    assert by_name["Counter-Strike 2"].launch_uri == "steam://rungameid/730"
    assert by_name["Grand Theft Auto V"].install_dir.endswith("Grand Theft Auto V")


def test_epic_games_builds_launch_uri(tmp_path: Path) -> None:
    (tmp_path / "a.item").write_text(
        json.dumps(
            {
                "DisplayName": "Fortnite",
                "AppName": "Fortnite",
                "CatalogNamespace": "fn",
                "CatalogItemId": "abc",
                "InstallLocation": "C:\\Epic\\Fortnite",
                "AppCategories": ["public", "games", "applications"],
            }
        ),
        encoding="utf-8",
    )
    (tmp_path / "b.item").write_text(
        json.dumps(
            {"DisplayName": "Plugin", "AppName": "P", "AppCategories": ["plugins"]}
        ),
        encoding="utf-8",
    )

    games = apps.epic_games(tmp_path)

    assert [g.name for g in games] == ["Fortnite"]
    assert games[0].launch_uri == (
        "com.epicgames.launcher://apps/fn%3Aabc%3AFortnite?action=launch&silent=true"
    )


def test_best_match_understands_spoken_names() -> None:
    names = [
        "Counter-Strike 2",
        "Grand Theft Auto V",
        "Dota 2",
        "The Witcher 3: Wild Hunt",
    ]
    assert apps.best_match("кс", names) == "Counter-Strike 2"
    assert apps.best_match("Контр-Страйк", names) == "Counter-Strike 2"
    assert apps.best_match("ГТА 5", names) == "Grand Theft Auto V"
    assert apps.best_match("gta v", names) == "Grand Theft Auto V"
    assert apps.best_match("дота", names) == "Dota 2"
    assert apps.best_match("witcher", names) == "The Witcher 3: Wild Hunt"
    assert apps.best_match("майнкрафт", names) is None


_GAMES = [
    Game("Counter-Strike 2", "steam", "steam://rungameid/730", "C:\\cs2", "730"),
    Game("Fortnite", "epic", "com.epicgames.launcher://apps/x", "C:\\fn", "Fortnite"),
]


def _tool(opened: list[str]) -> AppLauncherTool:
    return AppLauncherTool(opener=opened.append, games_provider=lambda: list(_GAMES))


def test_launch_game_opens_store_uri() -> None:
    opened: list[str] = []
    result = _tool(opened).execute(action="launch_game", name="кс")
    assert result.success
    assert opened == ["steam://rungameid/730"]


def test_launch_unknown_game_lists_installed() -> None:
    opened: list[str] = []
    result = _tool(opened).execute(action="launch_game", name="гта 5")
    assert not result.success
    assert "Counter-Strike 2" in result.content
    assert opened == []


def test_open_known_app_uses_uri(monkeypatch) -> None:
    opened: list[str] = []
    monkeypatch.setattr(apps, "start_menu_shortcuts", lambda: {})
    result = _tool(opened).execute(action="open_app", name="стим")
    assert result.success
    assert opened == ["steam://open/main"]


def test_open_app_falls_back_to_start_menu(monkeypatch, tmp_path: Path) -> None:
    opened: list[str] = []
    lnk = tmp_path / "Telegram.lnk"
    monkeypatch.setattr(apps, "start_menu_shortcuts", lambda: {"Telegram": lnk})
    result = _tool(opened).execute(action="open_app", name="телеграм")
    assert result.success
    assert opened == [str(lnk)]


def test_open_app_launches_game_by_name(monkeypatch) -> None:
    opened: list[str] = []
    monkeypatch.setattr(apps, "start_menu_shortcuts", lambda: {})
    result = _tool(opened).execute(action="open_app", name="фортнайт")
    assert result.success
    assert opened == ["com.epicgames.launcher://apps/x"]


def test_install_game_opens_steam_install_dialog(monkeypatch) -> None:
    opened: list[str] = []
    tool = _tool(opened)
    monkeypatch.setattr(tool, "_steam_search", lambda name: ("271590", "GTA V"))
    result = tool.execute(action="install_game", name="гта 5")
    assert result.success
    assert opened == ["steam://install/271590"]


def test_install_game_falls_back_to_epic(monkeypatch) -> None:
    opened: list[str] = []
    tool = _tool(opened)
    monkeypatch.setattr(tool, "_steam_search", lambda name: ("", ""))
    result = tool.execute(action="install_game", name="something")
    assert result.success
    assert opened == ["com.epicgames.launcher://"]


def test_list_games_and_bad_action() -> None:
    tool = _tool([])
    listing = tool.execute(action="list_games")
    assert "Counter-Strike 2 (Steam)" in listing.content
    assert "Fortnite (Epic)" in listing.content
    assert not tool.execute(action="delete_everything", name="x").success
    assert not tool.execute(action="launch_game").success


def test_open_failure_is_reported() -> None:
    def fail(target: str) -> None:
        raise OSError("not on Windows")

    tool = AppLauncherTool(opener=fail, games_provider=lambda: list(_GAMES))
    result = tool.execute(action="launch_game", name="кс")
    assert not result.success
    assert "not on Windows" in result.content
