"""App registry: discover, remember, find, launch and close programs/games.

Discovery uses what Windows already knows, so nothing is hard-coded:

* ``Get-StartApps`` — every Start-menu entry with a launchable AppID,
  including Microsoft Store apps (Яндекс Музыка) and Steam game links;
* Start-menu shortcut targets — the ``.exe`` behind each entry, needed to
  find the process when closing an app;
* Steam / Epic manifests — installed games with their folders.

Results are cached in ``assistant.db`` (table ``apps``) and refreshed once a
day or on request. User aliases ("кска" → Counter-Strike 2) live in
``app_aliases``.
"""

from __future__ import annotations

import json
import logging
import ntpath
import re
import subprocess
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Callable, Dict, List, Optional

from openjarvis.assistant.db import AssistantDB, utc_now
from openjarvis.tools import _windows_apps as wa

logger = logging.getLogger(__name__)

_REFRESH_AFTER = timedelta(hours=24)

# Start-menu entries that are not programs a user would ask for.
_NOISE = re.compile(
    r"uninstall|удал|деинсталл|readme|release notes|manual|documentation|"
    r"help|справк|support center|error reporter|updater|website",
    re.IGNORECASE,
)
_NOISE_TARGET = re.compile(r"\.(html?|chm|txt|pdf|url)$|^https?://", re.IGNORECASE)

# Processes the assistant must never close.
PROTECTED_PROCESSES = {
    "explorer.exe",
    "svchost.exe",
    "csrss.exe",
    "wininit.exe",
    "winlogon.exe",
    "lsass.exe",
    "services.exe",
    "smss.exe",
    "dwm.exe",
    "system",
    "registry",
    "fontdrvhost.exe",
    "sihost.exe",
    "taskhostw.exe",
    "ctfmon.exe",
    "ollama.exe",
    "ollama app.exe",
}

_PS_START_APPS = (
    "[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
    "Get-StartApps | Select-Object Name,AppID | ConvertTo-Json -Compress"
)
_PS_SHORTCUTS = (
    "[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
    "$s=New-Object -ComObject WScript.Shell;"
    "$r=@($env:ProgramData,$env:APPDATA)|%{Join-Path $_ "
    "'Microsoft\\Windows\\Start Menu\\Programs'}|?{Test-Path $_};"
    "Get-ChildItem $r -Recurse -Filter *.lnk -ErrorAction SilentlyContinue|"
    "%{[pscustomobject]@{Name=$_.BaseName;Target=$s.CreateShortcut($_.FullName)"
    ".TargetPath}}|ConvertTo-Json -Compress"
)


@dataclass(frozen=True, slots=True)
class AppRecord:
    key: str
    name: str
    kind: str  # "app" | "game"
    source: str  # "start" | "steam" | "epic"
    target: str  # what to launch: AppID, URI or path
    exe: str = ""  # main executable path, if known
    install_dir: str = ""


def _run_powershell(script: str, timeout: float = 60.0) -> object:
    if sys.platform != "win32":
        return []
    completed = subprocess.run(  # noqa: S603 -- fixed script, no user input
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", script],
        capture_output=True,
        timeout=timeout,
        check=False,
    )
    text = completed.stdout.decode("utf-8", errors="replace").strip()
    if not text:
        return []
    data = json.loads(text)
    return data if isinstance(data, list) else [data]


def discover_start_apps() -> List[Dict[str, str]]:
    try:
        rows = _run_powershell(_PS_START_APPS)
    except Exception:
        logger.warning("Get-StartApps failed", exc_info=True)
        return []
    return [
        {"name": str(r.get("Name", "")), "app_id": str(r.get("AppID", ""))}
        for r in rows
        if isinstance(r, dict) and r.get("Name") and r.get("AppID")
    ]


def discover_shortcut_targets() -> Dict[str, str]:
    try:
        rows = _run_powershell(_PS_SHORTCUTS)
    except Exception:
        logger.warning("Shortcut discovery failed", exc_info=True)
        return {}
    out: Dict[str, str] = {}
    for r in rows:
        if isinstance(r, dict) and r.get("Name") and r.get("Target"):
            target = str(r["Target"])
            if target.lower().endswith(".exe"):
                out[str(r["Name"])] = target
    return out


def _main_exe(exe: str) -> str:
    """Squirrel apps (Discord, Slack) start through ``Update.exe``."""
    folder, name = ntpath.split(exe)
    parent = ntpath.basename(folder)
    if name.lower() == "update.exe" and parent:
        return ntpath.join(folder, f"{parent}.exe")
    return exe


def build_records(
    start_apps: List[Dict[str, str]],
    shortcut_targets: Dict[str, str],
    games: List[wa.Game],
) -> List[AppRecord]:
    records: Dict[str, AppRecord] = {}
    for game in games:
        key = wa.normalize(game.name)
        records[key] = AppRecord(
            key=key,
            name=game.name,
            kind="game",
            source=game.store,
            target=game.launch_uri,
            install_dir=game.install_dir,
        )
    game_targets = {g.launch_uri for g in games}
    for entry in start_apps:
        name, app_id = entry["name"], entry["app_id"]
        key = wa.normalize(name)
        if not key or key in records or _NOISE.search(name):
            continue
        if app_id in game_targets:
            continue  # same game as a Steam/Epic manifest, under another name
        if _NOISE_TARGET.search(app_id):
            continue
        is_game = app_id.startswith(("steam://", "com.epicgames.launcher://"))
        records[key] = AppRecord(
            key=key,
            name=name,
            kind="game" if is_game else "app",
            source="start",
            target=app_id,
            exe=_main_exe(shortcut_targets.get(name, "")),
        )
    return list(records.values())


class AppRegistry:
    """Persistent registry of launchable programs and games."""

    def __init__(
        self,
        db: AssistantDB,
        *,
        discover: Optional[Callable[[], List[AppRecord]]] = None,
    ) -> None:
        self.db = db
        self._discover = discover or self._discover_system

    @staticmethod
    def _discover_system() -> List[AppRecord]:
        return build_records(
            discover_start_apps(), discover_shortcut_targets(), wa.installed_games()
        )

    # -- cache -----------------------------------------------------------------

    def _is_stale(self) -> bool:
        rows = self.db.query("SELECT MAX(last_seen) AS ts FROM apps")
        ts = rows[0]["ts"] if rows else None
        if not ts:
            return True
        try:
            seen = datetime.fromisoformat(ts)
        except ValueError:
            return True
        return datetime.now(timezone.utc) - seen > _REFRESH_AFTER

    def refresh(self) -> int:
        records = self._discover()
        if not records:
            return 0  # keep the old cache if discovery failed
        now = utc_now()
        self.db.replace_rows(
            "DELETE FROM apps",
            "INSERT OR REPLACE INTO apps (key, name, kind, source, target, exe,"
            " install_dir, last_seen) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [
                (r.key, r.name, r.kind, r.source, r.target, r.exe, r.install_dir, now)
                for r in records
            ],
        )
        return len(records)

    def ensure_fresh(self) -> None:
        if self._is_stale():
            self.refresh()

    def all(self, kind: Optional[str] = None) -> List[AppRecord]:
        self.ensure_fresh()
        sql = "SELECT key, name, kind, source, target, exe, install_dir FROM apps"
        params: tuple = ()
        if kind:
            sql += " WHERE kind = ?"
            params = (kind,)
        return [
            AppRecord(**row) for row in self.db.query(sql + " ORDER BY name", params)
        ]

    # -- aliases ---------------------------------------------------------------

    def add_alias(self, alias: str, app_name: str) -> Optional[AppRecord]:
        record = self.find(app_name, use_aliases=False)
        if record is None:
            return None
        self.db.execute(
            "INSERT OR REPLACE INTO app_aliases (alias, app_key, created_at)"
            " VALUES (?, ?, ?)",
            (wa.normalize(alias), record.key, utc_now()),
        )
        return record

    def remove_alias(self, alias: str) -> bool:
        cur = self.db.execute(
            "DELETE FROM app_aliases WHERE alias = ?", (wa.normalize(alias),)
        )
        return cur.rowcount > 0

    def aliases(self) -> Dict[str, str]:
        rows = self.db.query(
            "SELECT a.alias, p.name FROM app_aliases a JOIN apps p ON p.key = a.app_key"
        )
        return {r["alias"]: r["name"] for r in rows}

    # -- lookup ----------------------------------------------------------------

    def similar(self, query: str, limit: int = 3) -> List[AppRecord]:
        """Programs whose names look like *query*, best first (suggestions)."""
        import difflib

        records = self.all()
        by_norm = {wa.normalize(r.name): r for r in records}
        found: List[AppRecord] = []
        for term in wa.search_terms(query):
            for name in difflib.get_close_matches(
                term, list(by_norm), n=limit, cutoff=0.5
            ):
                if by_norm[name] not in found:
                    found.append(by_norm[name])
            for name, record in by_norm.items():
                if term and len(term) >= 3 and term in name and record not in found:
                    found.append(record)
        return found[:limit]

    def find(
        self, query: str, *, kind: Optional[str] = None, use_aliases: bool = True
    ) -> Optional[AppRecord]:
        records = self.all(kind)
        if not records:
            return None
        by_key = {r.key: r for r in records}
        if use_aliases:
            row = self.db.query(
                "SELECT app_key FROM app_aliases WHERE alias = ?",
                (wa.normalize(query),),
            )
            if row and row[0]["app_key"] in by_key:
                return by_key[row[0]["app_key"]]
        names = {r.name: r for r in records}
        # Prefer games when the spoken name is a known game alias, and apps
        # otherwise, so "стим" opens Steam rather than a "Steam ..." game.
        match = wa.best_match(query, names, cutoff=0.75)
        return names.get(match) if match else None


__all__ = [
    "AppRecord",
    "AppRegistry",
    "PROTECTED_PROCESSES",
    "build_records",
    "discover_shortcut_targets",
    "discover_start_apps",
]
