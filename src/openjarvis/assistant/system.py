"""Windows control primitives used by the command router.

Only fixed, allow-listed operations live here: launching a known target,
closing the processes of a known app, volume and media keys, lock / sleep /
shutdown, opening folders, files and web pages, and moving a file to the
Recycle Bin. There is deliberately no "run this command" primitive.
"""

from __future__ import annotations

import logging
import ntpath
import os
import re
import subprocess
import sys
import urllib.parse
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Dict, Iterable, List, Optional

from openjarvis.assistant.apps import PROTECTED_PROCESSES, AppRecord
from openjarvis.tools import _windows_apps as wa

logger = logging.getLogger(__name__)

IS_WINDOWS = sys.platform == "win32"

# Virtual-key codes
VK_VOLUME_MUTE = 0xAD
VK_VOLUME_DOWN = 0xAE
VK_VOLUME_UP = 0xAF
VK_MEDIA_NEXT = 0xB0
VK_MEDIA_PREV = 0xB1
VK_MEDIA_STOP = 0xB2
VK_MEDIA_PLAY_PAUSE = 0xB3

KNOWN_FOLDERS: Dict[str, tuple[str, str]] = {
    # key: (Known Folder GUID, fallback under the home folder)
    "desktop": ("B4BFCC3A-DB2C-424C-B029-7FE99A87C641", "Desktop"),
    "documents": ("FDD39AD0-238F-46AF-ADB4-6C85480369C7", "Documents"),
    "downloads": ("374DE290-123F-4565-9164-39C4925E467B", "Downloads"),
    "music": ("4BD8D571-6D19-48D3-BE97-422220080E43", "Music"),
    "pictures": ("33E28130-4E1E-4676-835A-98395C3BC3BB", "Pictures"),
    "videos": ("18989B1D-99B5-455B-841C-AB7C74E4DDFC", "Videos"),
}

# Opening these runs code, so it needs a "dangerous" confirmation.
EXECUTABLE_EXTENSIONS = {
    ".exe", ".bat", ".cmd", ".com", ".ps1", ".vbs", ".vbe", ".js", ".jse",
    ".wsf", ".wsh", ".msi", ".msp", ".scr", ".lnk", ".reg", ".hta", ".cpl",
    ".pif", ".jar", ".py", ".pyw",
}  # fmt: skip


def _default_opener(target: str) -> None:
    if IS_WINDOWS:
        os.startfile(target)  # type: ignore[attr-defined]  # noqa: S606
        return
    import webbrowser

    if not webbrowser.open(target):
        raise OSError("No handler to open " + target)


def _press_key(vk: int, times: int = 1) -> None:
    if not IS_WINDOWS:
        raise OSError("Media keys are only available on Windows")
    import ctypes

    user32 = ctypes.windll.user32  # type: ignore[attr-defined]
    for _ in range(max(1, times)):
        user32.keybd_event(vk, 0, 0, 0)
        user32.keybd_event(vk, 0, 2, 0)  # KEYEVENTF_KEYUP


# ---------------------------------------------------------------------------
# Volume (Core Audio via pycaw, media keys as a fallback)
# ---------------------------------------------------------------------------


class VolumeControl:
    """Master volume of the default playback device."""

    def __init__(self, press_key: Callable[[int, int], None] = _press_key) -> None:
        self._press = press_key

    @staticmethod
    def _endpoint():  # pragma: no cover - needs Windows audio
        import comtypes
        from pycaw.pycaw import AudioUtilities, IAudioEndpointVolume

        try:
            comtypes.CoInitialize()
        except OSError:
            pass
        device = AudioUtilities.GetSpeakers()
        endpoint = getattr(device, "EndpointVolume", None)
        if endpoint is not None:
            return endpoint
        from ctypes import POINTER, cast

        from comtypes import CLSCTX_ALL

        interface = device.Activate(IAudioEndpointVolume._iid_, CLSCTX_ALL, None)
        return cast(interface, POINTER(IAudioEndpointVolume))

    def get(self) -> Optional[int]:
        try:
            return round(self._endpoint().GetMasterVolumeLevelScalar() * 100)
        except Exception:
            logger.debug("Reading the volume failed", exc_info=True)
            return None

    def set(self, percent: int) -> int:
        percent = max(0, min(100, int(percent)))
        try:
            endpoint = self._endpoint()
            endpoint.SetMasterVolumeLevelScalar(percent / 100.0, None)
            if percent > 0 and endpoint.GetMute():
                endpoint.SetMute(0, None)
            return percent
        except Exception:
            logger.debug("Core Audio unavailable, using volume keys", exc_info=True)
        # Each volume key press moves the level by 2 %.
        self._press(VK_VOLUME_DOWN, 50)
        self._press(VK_VOLUME_UP, percent // 2)
        return percent - percent % 2

    def change(self, delta: int) -> Optional[int]:
        current = self.get()
        if current is None:
            key = VK_VOLUME_UP if delta > 0 else VK_VOLUME_DOWN
            self._press(key, max(1, abs(delta) // 2))
            return None
        return self.set(current + delta)

    def set_mute(self, mute: Optional[bool]) -> Optional[bool]:
        """Mute, unmute, or toggle (``None``). Returns the new state if known."""
        try:
            endpoint = self._endpoint()
            new = (not endpoint.GetMute()) if mute is None else mute
            endpoint.SetMute(1 if new else 0, None)
            return new
        except Exception:
            logger.debug("Core Audio unavailable, using the mute key", exc_info=True)
        self._press(VK_VOLUME_MUTE, 1)
        return None


# ---------------------------------------------------------------------------
# Processes
# ---------------------------------------------------------------------------


def _own_process_tree() -> set[int]:
    """This process and its ancestors (the terminal running Jarvis)."""
    pids = {os.getpid()}
    try:
        import psutil

        for parent in psutil.Process().parents():
            pids.add(parent.pid)
    except Exception:
        pass
    return pids


def _store_markers(target: str) -> Optional[tuple[str, str]]:
    """``Pkg.Name_publisher!App`` → markers found in its WindowsApps path."""
    if "!" not in target:
        return None
    family = target.split("!", 1)[0]
    name, _, publisher = family.rpartition("_")
    if not name or not publisher:
        return None
    return f"\\windowsapps\\{name.lower()}_", publisher.lower()


@dataclass(slots=True)
class CloseReport:
    matched: int
    closed: int
    remaining: List[str]


class ProcessControl:
    """Find and close the processes that belong to an app."""

    def __init__(self, process_iter: Optional[Callable[[], Iterable]] = None) -> None:
        self._iter = process_iter

    def _processes(self) -> Iterable:
        if self._iter is not None:
            return self._iter()
        import psutil

        return psutil.process_iter(["pid", "name", "exe"])

    def find(self, record: AppRecord) -> List:
        names: set[str] = set()
        if record.exe:
            names.add(ntpath.basename(record.exe).lower())
        folders = []
        if record.install_dir:
            folders.append(ntpath.normcase(record.install_dir).rstrip("\\") + "\\")
        markers = _store_markers(record.target)
        stem = re.sub(r"[^a-z0-9]", "", wa.transliterate(wa.normalize(record.name)))
        own = _own_process_tree()
        found = []
        for proc in self._processes():
            info = getattr(proc, "info", {}) or {}
            pid = info.get("pid", getattr(proc, "pid", None))
            name = (info.get("name") or "").lower()
            exe = ntpath.normcase(info.get("exe") or "")
            if pid in own or name in PROTECTED_PROCESSES:
                continue
            exe_l = exe.lower()
            hit = (
                (name and name in names)
                or any(exe.startswith(folder) for folder in folders)
                or (markers is not None and markers[0] in exe_l and markers[1] in exe_l)
                or (
                    stem and re.sub(r"[^a-z0-9]", "", name.removesuffix(".exe")) == stem
                )
            )
            if hit:
                found.append(proc)
        return found

    def close(self, record: AppRecord, *, force: bool = False) -> CloseReport:
        procs = self.find(record)
        if not procs:
            return CloseReport(0, 0, [])
        if force:
            for proc in procs:
                try:
                    proc.kill()
                except Exception:
                    logger.debug("kill failed", exc_info=True)
        else:
            for proc in procs:
                # taskkill without /F asks the windows to close, like the X button.
                subprocess.run(  # noqa: S603 -- fixed binary, numeric pid
                    ["taskkill", "/PID", str(int(proc.pid))],
                    capture_output=True,
                    check=False,
                )
        try:
            import psutil

            _gone, alive = psutil.wait_procs(procs, timeout=5)
        except Exception:
            alive = [p for p in procs if _is_running(p)]
        remaining = sorted(
            {(getattr(p, "info", {}) or {}).get("name", "") for p in alive}
        )
        return CloseReport(len(procs), len(procs) - len(alive), remaining)


def _is_running(proc) -> bool:
    try:
        return bool(proc.is_running())
    except Exception:
        return False


# ---------------------------------------------------------------------------
# Folders, files, web
# ---------------------------------------------------------------------------


def known_folder(key: str) -> Path:
    guid, fallback = KNOWN_FOLDERS[key]
    if IS_WINDOWS:
        try:
            import ctypes
            from ctypes import wintypes

            class GUID(ctypes.Structure):
                _fields_ = [
                    ("Data1", wintypes.DWORD),
                    ("Data2", wintypes.WORD),
                    ("Data3", wintypes.WORD),
                    ("Data4", ctypes.c_ubyte * 8),
                ]

            u = uuid.UUID(guid)
            g = GUID(u.time_low, u.time_mid, u.time_hi_version)
            g.Data4 = (ctypes.c_ubyte * 8)(*u.bytes[8:])
            out = ctypes.c_wchar_p()
            shell32 = ctypes.windll.shell32  # type: ignore[attr-defined]
            if (
                shell32.SHGetKnownFolderPath(
                    ctypes.byref(g), 0, None, ctypes.byref(out)
                )
                == 0
            ):
                path = out.value
                ctypes.windll.ole32.CoTaskMemFree(out)  # type: ignore[attr-defined]
                if path:
                    return Path(path)
        except Exception:
            logger.debug("SHGetKnownFolderPath failed", exc_info=True)
    return Path.home() / fallback


def find_files(
    query: str,
    roots: Iterable[Path],
    *,
    limit: int = 10,
    max_depth: int = 5,
    max_entries: int = 40000,
) -> List[Path]:
    """Find files whose *name* matches every word of *query*. Contents are
    never read."""
    words = [w for w in wa.normalize(query).split() if w]
    if not words:
        return []
    latin = [wa.transliterate(w) for w in words]
    hits: List[Path] = []
    seen = 0
    for root in roots:
        root = Path(root)
        if not root.is_dir():
            continue
        base_depth = len(root.parts)
        for dirpath, dirnames, filenames in os.walk(root):
            depth = len(Path(dirpath).parts) - base_depth
            dirnames[:] = [
                d
                for d in dirnames
                if not d.startswith((".", "$"))
                and d.lower() not in ("appdata", "node_modules")
            ]
            if depth >= max_depth:
                dirnames[:] = []
            for filename in filenames:
                seen += 1
                name = wa.normalize(filename)
                if all(w in name for w in words) or all(w in name for w in latin):
                    hits.append(Path(dirpath) / filename)
            if seen > max_entries:
                break

    def _mtime(p: Path) -> float:
        try:
            return p.stat().st_mtime
        except OSError:
            return 0.0

    return sorted(hits, key=_mtime, reverse=True)[:limit]


def is_executable_file(path: Path) -> bool:
    return path.suffix.lower() in EXECUTABLE_EXTENSIONS


_URL_RE = re.compile(r"^(https?://)?([\w-]+\.)+[a-z]{2,}(/\S*)?$", re.IGNORECASE)


def normalize_url(text: str) -> Optional[str]:
    """``vk.com`` → ``https://vk.com``; anything that is not a web URL → None."""
    candidate = text.strip().strip(".,").replace(" ", "")
    if not _URL_RE.match(candidate):
        return None
    if not candidate.lower().startswith(("http://", "https://")):
        candidate = "https://" + candidate
    parsed = urllib.parse.urlparse(candidate)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return None
    return candidate


def search_url(engine: str, query: str) -> str:
    q = urllib.parse.quote_plus(query.strip())
    if engine == "youtube":
        return f"https://www.youtube.com/results?search_query={q}"
    if engine == "yandex":
        return f"https://yandex.ru/search/?text={q}"
    return f"https://www.google.com/search?q={q}"


# ---------------------------------------------------------------------------
# Facade
# ---------------------------------------------------------------------------


class SystemControl:
    """Everything the router may do to the computer, injectable for tests."""

    def __init__(
        self,
        *,
        opener: Callable[[str], None] = _default_opener,
        press_key: Callable[[int, int], None] = _press_key,
        run: Callable[[List[str]], None] | None = None,
        volume: Optional[VolumeControl] = None,
        processes: Optional[ProcessControl] = None,
        recycle: Optional[Callable[[str], None]] = None,
    ) -> None:
        self.open = opener
        self.press_key = press_key
        self._run = run or self._run_fixed
        self.volume = volume or VolumeControl(press_key)
        self.processes = processes or ProcessControl()
        self._recycle = recycle

    @staticmethod
    def _run_fixed(argv: List[str]) -> None:
        subprocess.run(argv, capture_output=True, check=False)  # noqa: S603

    # apps ---------------------------------------------------------------------

    def launch(self, record: AppRecord) -> None:
        target = record.target
        if re.match(r"^[a-z][a-z0-9+.-]*://", target, re.IGNORECASE) or os.path.isabs(
            target
        ):
            self.open(target)
        else:
            # Start-menu AppID (Store apps, registered desktop apps)
            self.open("shell:AppsFolder\\" + target)

    # media --------------------------------------------------------------------

    def media(self, command: str) -> None:
        key = {
            "play_pause": VK_MEDIA_PLAY_PAUSE,
            "next": VK_MEDIA_NEXT,
            "previous": VK_MEDIA_PREV,
            "stop": VK_MEDIA_STOP,
        }[command]
        self.press_key(key, 1)

    # power --------------------------------------------------------------------

    def lock(self) -> None:
        if not IS_WINDOWS:
            raise OSError("Locking is only available on Windows")
        import ctypes

        ctypes.windll.user32.LockWorkStation()  # type: ignore[attr-defined]

    def sleep(self) -> None:
        if not IS_WINDOWS:
            raise OSError("Sleep is only available on Windows")
        import ctypes

        ctypes.windll.powrprof.SetSuspendState(0, 0, 0)  # type: ignore[attr-defined]

    def shutdown(self, *, restart: bool, delay_seconds: int = 60) -> None:
        flag = "/r" if restart else "/s"
        self._run(["shutdown", flag, "/t", str(int(delay_seconds))])

    def cancel_shutdown(self) -> None:
        self._run(["shutdown", "/a"])

    # files --------------------------------------------------------------------

    def recycle(self, path: Path) -> None:
        if self._recycle is not None:
            self._recycle(str(path))
            return
        from send2trash import send2trash

        send2trash(str(path))


__all__ = [
    "CloseReport",
    "IS_WINDOWS",
    "KNOWN_FOLDERS",
    "ProcessControl",
    "SystemControl",
    "VolumeControl",
    "find_files",
    "is_executable_file",
    "known_folder",
    "normalize_url",
    "search_url",
]
