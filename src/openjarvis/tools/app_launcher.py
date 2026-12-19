"""Open desktop apps and launch or install games (Windows).

One tool with an ``action`` switch keeps the choice simple for small local
models:

* ``open_app``     — Steam, Discord, Epic Games, Telegram, Chrome, or any
                     program with a Start Menu shortcut.
* ``launch_game``  — an installed Steam or Epic game, by spoken name
                     ("кс", "гта 5", "дота").
* ``install_game`` — opens Steam's own install dialog for a game, which the
                     user confirms there. Epic has no install link, so the
                     launcher's library is opened instead.
* ``list_games``   — installed games.

Nothing here closes programs or changes files.
"""

from __future__ import annotations

import logging
import os
import subprocess
import sys
from typing import Any, Callable, Optional

from openjarvis.core.registry import ToolRegistry
from openjarvis.core.types import ToolResult
from openjarvis.tools import _windows_apps as apps
from openjarvis.tools._stubs import BaseTool, ToolSpec

logger = logging.getLogger(__name__)

_ACTIONS = ("open_app", "launch_game", "install_game", "list_games")
_STEAM_SEARCH_URL = "https://store.steampowered.com/api/storesearch/"


def _default_opener(target: str) -> None:
    if sys.platform != "win32":
        raise OSError("Launching apps is only supported on Windows")
    os.startfile(target)  # type: ignore[attr-defined]  # noqa: S606


@ToolRegistry.register("app_launcher")
class AppLauncherTool(BaseTool):
    """Open programs and launch or install Steam/Epic games."""

    tool_id = "app_launcher"

    def __init__(
        self,
        *,
        opener: Optional[Callable[[str], None]] = None,
        games_provider: Optional[Callable[[], list]] = None,
        **_: Any,
    ) -> None:
        self._open = opener or _default_opener
        self._games = games_provider or apps.installed_games

    @property
    def spec(self) -> ToolSpec:
        return ToolSpec(
            name="app_launcher",
            description=(
                "Open programs and games on the user's Windows PC. Use it whenever "
                "the user asks to open, start, run or install an app or a game "
                "(Steam, Discord, Epic Games, Telegram, browser, Counter-Strike 2, "
                "GTA 5, Dota 2, ...). Actions: open_app (a program), launch_game "
                "(an installed Steam or Epic game), install_game (opens the Steam "
                "install dialog), list_games (installed games). Pass the name as "
                "the user said it, e.g. 'кс', 'гта 5', 'дискорд'."
            ),
            parameters={
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": list(_ACTIONS),
                        "description": "What to do.",
                    },
                    "name": {
                        "type": "string",
                        "description": (
                            "App or game name as the user said it. "
                            "Not needed for list_games."
                        ),
                    },
                },
                "required": ["action"],
            },
            category="system",
            timeout_seconds=30.0,
            required_capabilities=["tool:invoke"],
        )

    # -- helpers -------------------------------------------------------------

    def _result(self, content: str, success: bool = True) -> ToolResult:
        return ToolResult(tool_name="app_launcher", content=content, success=success)

    def _launch(self, target: str) -> Optional[str]:
        try:
            self._open(target)
        except OSError as exc:
            return str(exc)
        return None

    def _find_game(self, name: str):
        games = self._games()
        match = apps.best_match(name, [g.name for g in games])
        if match is None:
            return None, games
        return next(g for g in games if g.name == match), games

    # -- actions -------------------------------------------------------------

    def _open_app(self, name: str) -> ToolResult:
        terms = apps.search_terms(name)
        if "discord" in terms:
            update = apps.discord_target()
            if update:
                try:
                    subprocess.Popen(  # noqa: S603 -- fixed, local Discord launcher
                        [update, "--processStart", "Discord.exe"],
                        close_fds=True,
                    )
                    return self._result("Opened Discord.")
                except OSError as exc:
                    return self._result(f"Could not open Discord: {exc}", False)
        for term in terms:
            if term in apps.KNOWN_APPS:
                display, target = apps.KNOWN_APPS[term]
                error = self._launch(target)
                if error:
                    return self._result(f"Could not open {display}: {error}", False)
                return self._result(f"Opened {display}.")
        shortcuts = apps.start_menu_shortcuts()
        match = apps.best_match(name, shortcuts)
        if match is not None:
            error = self._launch(str(shortcuts[match]))
            if error:
                return self._result(f"Could not open {match}: {error}", False)
            return self._result(f"Opened {match}.")
        # Maybe it is a game rather than a program.
        game, _ = self._find_game(name)
        if game is not None:
            return self._launch_game(name)
        return self._result(
            f"No program called '{name}' was found in the Start Menu.", False
        )

    def _launch_game(self, name: str) -> ToolResult:
        game, games = self._find_game(name)
        if game is None:
            if not games:
                return self._result(
                    "No installed Steam or Epic games were found.", False
                )
            return self._result(
                f"No installed game matches '{name}'. Installed: "
                + ", ".join(sorted(g.name for g in games))
                + ". To install it, use install_game.",
                False,
            )
        error = self._launch(game.launch_uri)
        if error:
            return self._result(f"Could not launch {game.name}: {error}", False)
        store = "Steam" if game.store == "steam" else "Epic Games"
        return self._result(f"Launching {game.name} via {store}.")

    def _install_game(self, name: str) -> ToolResult:
        game, _ = self._find_game(name)
        if game is not None:
            return self._result(f"{game.name} is already installed.")
        app_id, title = self._steam_search(name)
        if app_id:
            error = self._launch(f"steam://install/{app_id}")
            if error:
                return self._result(f"Could not open Steam: {error}", False)
            return self._result(
                f"Opened the Steam install dialog for {title}. The user confirms "
                "the install there. If they do not own it, Steam shows its store "
                "page."
            )
        error = self._launch("com.epicgames.launcher://")
        if error:
            return self._result(
                f"'{name}' was not found on Steam, and Epic Games could not be "
                f"opened: {error}",
                False,
            )
        return self._result(
            f"'{name}' was not found on Steam. Opened Epic Games Launcher: the "
            "user installs it from the Library there."
        )

    def _steam_search(self, name: str) -> tuple[str, str]:
        terms = apps.search_terms(name)
        # Prefer the alias target / Latin form for the English store index.
        query = next((t for t in terms if t.isascii()), terms[0] if terms else name)
        try:
            import httpx

            response = httpx.get(
                _STEAM_SEARCH_URL,
                params={"term": query, "l": "english", "cc": "US"},
                timeout=10.0,
            )
            response.raise_for_status()
            items = response.json().get("items") or []
        except Exception:
            logger.debug("Steam store search failed", exc_info=True)
            return "", ""
        if not items:
            return "", ""
        titles = {str(item.get("name", "")): item for item in items}
        best = apps.best_match(name, titles) or str(items[0].get("name", ""))
        item = titles.get(best, items[0])
        return str(item.get("id", "")), str(item.get("name", ""))

    def _list_games(self) -> ToolResult:
        games = self._games()
        if not games:
            return self._result("No installed Steam or Epic games were found.")
        lines = [
            f"- {g.name} ({'Steam' if g.store == 'steam' else 'Epic'})"
            for g in sorted(games, key=lambda g: g.name.lower())
        ]
        return self._result("Installed games:\n" + "\n".join(lines))

    def execute(self, **params: Any) -> ToolResult:
        action = str(params.get("action", "")).strip()
        name = str(params.get("name", "") or "").strip()
        if action not in _ACTIONS:
            return self._result(
                f"Unknown action '{action}'. Use one of: {', '.join(_ACTIONS)}.",
                False,
            )
        if action == "list_games":
            return self._list_games()
        if not name:
            return self._result("Say which app or game.", False)
        if action == "open_app":
            return self._open_app(name)
        if action == "launch_game":
            return self._launch_game(name)
        return self._install_game(name)


__all__ = ["AppLauncherTool"]
