"""Install and uninstall programs with winget, the package manager built into
Windows 11 (no admin rights of our own: an installer that needs them shows
the normal Windows UAC prompt, which the user answers).

Only a fixed argv is run — never a shell, never text from the model.
"""

from __future__ import annotations

import logging
import re
import subprocess
import sys
from dataclasses import dataclass
from typing import Callable, List, Optional, Tuple

logger = logging.getLogger(__name__)

#: Well-known programs → their winget IDs (searching is slower and noisier).
KNOWN = {
    "7 zip": "7zip.7zip", "7zip": "7zip.7zip", "севен зип": "7zip.7zip",
    "chrome": "Google.Chrome", "google chrome": "Google.Chrome",
    "хром": "Google.Chrome", "гугл хром": "Google.Chrome",
    "firefox": "Mozilla.Firefox", "файрфокс": "Mozilla.Firefox",
    "discord": "Discord.Discord", "дискорд": "Discord.Discord",
    "telegram": "Telegram.TelegramDesktop", "телеграм": "Telegram.TelegramDesktop",
    "vlc": "VideoLAN.VLC", "влс": "VideoLAN.VLC",
    "obs": "OBSProject.OBSStudio", "обс": "OBSProject.OBSStudio",
    "steam": "Valve.Steam", "стим": "Valve.Steam",
    "epic games": "EpicGames.EpicGamesLauncher",
    "эпик геймс": "EpicGames.EpicGamesLauncher",
    "notepad++": "Notepad++.Notepad++", "нотепад": "Notepad++.Notepad++",
    "vs code": "Microsoft.VisualStudioCode",
    "visual studio code": "Microsoft.VisualStudioCode",
    "zoom": "Zoom.Zoom", "зум": "Zoom.Zoom",
    "winrar": "RARLab.WinRAR", "винрар": "RARLab.WinRAR",
    "qbittorrent": "qBittorrent.qBittorrent", "кубиторрент": "qBittorrent.qBittorrent",
    "powertoys": "Microsoft.PowerToys",
    "everything": "voidtools.Everything",
    "spotify": "Spotify.Spotify", "спотифай": "Spotify.Spotify",
    "audacity": "Audacity.Audacity",
    "blender": "BlenderFoundation.Blender", "блендер": "BlenderFoundation.Blender",
}  # fmt: skip

_COMMON = ["--disable-interactivity", "--accept-source-agreements"]


@dataclass(frozen=True)
class Package:
    name: str
    id: str
    version: str = ""
    source: str = ""


def _key(text: str) -> str:
    text = text.lower().replace("ё", "е")
    text = re.sub(r"[^\w+]+", " ", text)
    return " ".join(text.split())


def parse_table(output: str) -> List[Package]:
    """winget prints a fixed-width table; columns start where the header
    words start. Progress spinners before the header are skipped."""
    text = output.replace("\r\n", "\n").replace("\r", "\n")
    lines = [ln.rstrip() for ln in text.split("\n") if ln.strip()]
    for i, line in enumerate(lines):
        if i + 1 < len(lines) and re.fullmatch(r"-{10,}", lines[i + 1].strip()):
            header = line
            break
    else:
        return []
    starts = [m.start() for m in re.finditer(r"\S+", header)]
    if not starts:
        return []
    names = [header[s:].split()[0].lower() for s in starts]
    out: List[Package] = []
    for row in lines[i + 2 :]:
        if not row.strip() or len(row) < starts[-1] // 2:
            continue
        cells = []
        for n, start in enumerate(starts):
            end = starts[n + 1] if n + 1 < len(starts) else None
            cells.append(row[start:end].strip())
        info = dict(zip(names, cells))
        pkg_id = info.get("id", "")
        if not pkg_id or " " in pkg_id:
            continue
        out.append(
            Package(
                info.get("name", "").rstrip("…"),
                pkg_id,
                info.get("version", ""),
                info.get("source", ""),
            )
        )
    return out


class Winget:
    def __init__(
        self,
        run: Optional[Callable[[List[str], float], Tuple[int, str]]] = None,
    ) -> None:
        self._run = run or _run

    def available(self) -> bool:
        try:
            code, _ = self._run(["winget", "--version"], 15)
            return code == 0
        except Exception:  # noqa: BLE001
            return False

    def search(self, name: str) -> List[Package]:
        code, out = self._run(
            ["winget", "search", "--name", name, "--source", "winget", *_COMMON], 60
        )
        return parse_table(out)

    def installed(self, name: str = "", pkg_id: str = "") -> List[Package]:
        argv = ["winget", "list", *_COMMON]
        argv += ["--id", pkg_id, "--exact"] if pkg_id else ["--name", name]
        code, out = self._run(argv, 60)
        return parse_table(out)

    def resolve(self, name: str) -> Optional[Package]:
        """The package the user most likely means, or None."""
        key = _key(name)
        if key in KNOWN:
            pkg_id = KNOWN[key]
            for pkg in self.search(name) or []:
                if pkg.id.lower() == pkg_id.lower():
                    return pkg
            return Package(name, pkg_id)
        candidates = self.search(name)
        for pkg in candidates:
            if _key(pkg.name) == key:
                return pkg
        for pkg in candidates:
            if _key(pkg.name).startswith(key + " ") or _key(pkg.id).endswith(
                key.replace(" ", "")
            ):
                return pkg
        return None

    def install(self, pkg: Package) -> Tuple[bool, str]:
        code, out = self._run(
            [
                "winget", "install", "--id", pkg.id, "--exact", "--source", "winget",
                "--accept-package-agreements", "--silent", *_COMMON,
            ],
            1800,
        )  # fmt: skip
        return code == 0 or self.is_installed(pkg.id), _tail(out)

    def uninstall(self, pkg: Package) -> Tuple[bool, str]:
        code, out = self._run(
            ["winget", "uninstall", "--id", pkg.id, "--exact", "--silent", *_COMMON],
            900,
        )
        return not self.is_installed(pkg.id), _tail(out)

    def is_installed(self, pkg_id: str) -> bool:
        return any(
            p.id.lower() == pkg_id.lower() for p in self.installed(pkg_id=pkg_id)
        )


def _tail(out: str) -> str:
    lines = [ln.strip() for ln in out.replace("\r", "\n").split("\n") if ln.strip()]
    lines = [ln for ln in lines if not re.fullmatch(r"[-\\|/ █▒]+.*", ln)]
    return lines[-1] if lines else ""


def _run(argv: List[str], timeout: float) -> Tuple[int, str]:
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0) if sys.platform == "win32" else 0
    done = subprocess.run(  # noqa: S603 - fixed argv
        argv,
        capture_output=True,
        timeout=timeout,
        check=False,
        creationflags=flags,
    )
    text = done.stdout.decode("utf-8", errors="replace")
    return done.returncode, text


__all__ = ["KNOWN", "Package", "Winget", "parse_table"]
