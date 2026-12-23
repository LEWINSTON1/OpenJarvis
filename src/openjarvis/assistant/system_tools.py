"""Stage 6: Windows controls that need real measurements — brightness,
screenshots, the Recycle Bin, Wi-Fi and internet, disk space.

Everything here reports what it measured; nothing is guessed. Only fixed
commands run (PowerShell scripts with a single validated integer at most).
File contents are never read: the disk analysis looks at sizes and names.
"""

from __future__ import annotations

import ctypes
import logging
import os
import re
import socket
import subprocess
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Callable, Dict, List, Optional, Tuple

logger = logging.getLogger(__name__)

IS_WINDOWS = sys.platform == "win32"


def _ps(script: str, timeout: float = 20) -> Tuple[int, str]:
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0) if IS_WINDOWS else 0
    done = subprocess.run(  # noqa: S603 - fixed script
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", script],
        capture_output=True,
        timeout=timeout,
        check=False,
        creationflags=flags,
    )
    return done.returncode, done.stdout.decode("utf-8", errors="replace").strip()


def human_size(n: float) -> str:
    for unit, step in (
        ("ТБ", 1 << 40),
        ("ГБ", 1 << 30),
        ("МБ", 1 << 20),
        ("КБ", 1 << 10),
    ):
        if n >= step:
            value = n / step
            return (
                f"{value:.1f} {unit}".replace(".0 ", " ")
                if value < 100
                else f"{value:.0f} {unit}"
            )
    return f"{int(n)} байт"


# -- brightness ------------------------------------------------------------------


class Brightness:
    """Built-in laptop screen through WMI. External monitors are not
    reachable this way (they need DDC/CI); then `get()` returns None."""

    def __init__(self, ps: Callable[[str, float], Tuple[int, str]] = _ps) -> None:
        self._ps = ps

    def get(self) -> Optional[int]:
        code, out = self._ps(
            "(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness"
            " -ErrorAction Stop | Select-Object -First 1).CurrentBrightness",
            20,
        )
        if code != 0 or not out.strip().isdigit():
            return None
        return int(out.strip())

    def set(self, percent: int) -> Optional[int]:
        level = max(0, min(100, int(percent)))
        code, _ = self._ps(
            "(Get-CimInstance -Namespace root/WMI"
            " -ClassName WmiMonitorBrightnessMethods"
            " -ErrorAction Stop | Select-Object -First 1) | Invoke-CimMethod"
            " -MethodName WmiSetBrightness"
            f" -Arguments @{{Timeout=1; Brightness={level}}}"
            " | Out-Null",
            20,
        )
        if code != 0:
            return None
        time.sleep(0.3)
        return self.get()


# -- screenshots -----------------------------------------------------------------


def screenshot_folder() -> Path:
    from openjarvis.assistant.system import known_folder

    return known_folder("pictures") / "Screenshots"


def take_screenshot(
    folder: Optional[Path] = None,
    *,
    bbox: Optional[Tuple[int, int, int, int]] = None,
    grab: Optional[Callable[..., object]] = None,
    now: Callable[[], datetime] = datetime.now,
) -> Path:
    """Save the screen (all monitors) or one window's area as PNG."""
    if grab is None:
        from PIL import ImageGrab

        grab = ImageGrab.grab
    folder = folder or screenshot_folder()
    folder.mkdir(parents=True, exist_ok=True)
    image = grab(bbox=bbox, all_screens=bbox is None)
    path = folder / f"Jarvis {now():%Y-%m-%d %H-%M-%S}.png"
    image.save(path)  # type: ignore[attr-defined]
    return path


def window_rect(hwnd: int) -> Optional[Tuple[int, int, int, int]]:
    if not IS_WINDOWS:
        return None
    from ctypes import wintypes

    rect = wintypes.RECT()
    # The visible frame (without the invisible resize border of Windows 11).
    if ctypes.windll.dwmapi.DwmGetWindowAttribute(
        wintypes.HWND(hwnd), 9, ctypes.byref(rect), ctypes.sizeof(rect)
    ):
        if not ctypes.windll.user32.GetWindowRect(
            wintypes.HWND(hwnd), ctypes.byref(rect)
        ):
            return None
    if rect.right - rect.left < 10 or rect.bottom - rect.top < 10:
        return None
    return rect.left, rect.top, rect.right, rect.bottom


# -- Recycle Bin -----------------------------------------------------------------


class RecycleBin:
    def info(self) -> Optional[Tuple[int, int]]:
        """(items, bytes) in the Recycle Bin of all drives."""
        if not IS_WINDOWS:
            return None

        class Q(ctypes.Structure):
            _fields_ = [
                ("cbSize", ctypes.c_uint32),
                ("i64Size", ctypes.c_int64),
                ("i64NumItems", ctypes.c_int64),
            ]

        q = Q()
        q.cbSize = ctypes.sizeof(Q)
        if ctypes.windll.shell32.SHQueryRecycleBinW(None, ctypes.byref(q)) != 0:
            return None
        return int(q.i64NumItems), int(q.i64Size)

    def empty(self) -> bool:
        if not IS_WINDOWS:
            return False
        # The question was asked by Jarvis already: no second Windows dialog.
        flags = 0x1 | 0x2 | 0x4  # NOCONFIRMATION | NOPROGRESSUI | NOSOUND
        result = ctypes.windll.shell32.SHEmptyRecycleBinW(None, None, flags)
        # S_OK, or E_UNEXPECTED when it was already empty.
        return result in (0, -2147418113)


# -- network ---------------------------------------------------------------------


@dataclass
class NetworkReport:
    online: bool
    latency_ms: Optional[int] = None
    wifi: Dict[str, str] = field(default_factory=dict)  # ssid, signal, state, band
    wired: List[str] = field(default_factory=list)  # connected wired adapters


def parse_wlan(output: str) -> Dict[str, str]:
    """`netsh wlan show interfaces`: English or Russian keys."""
    keys = {
        "state": ("state", "состояние"),
        "ssid": ("ssid",),
        "signal": ("signal", "сигнал"),
        "band": ("band", "диапазон"),
        "rate": (
            "receive rate (mbps)",
            "скорость приема (мбит/с)",
            "скорость приёма (мбит/с)",
        ),
        "radio": ("radio type", "тип радио"),
    }
    out: Dict[str, str] = {}
    for line in output.splitlines():
        # English: «State   : connected»; Russian: «Состояние:   Подключено».
        m = re.match(r"^\s*([^:]+?)\s*:\s+(.*)$", line)
        if not m:
            continue
        name, value = m.group(1).strip().lower(), m.group(2).strip()
        for key, names in keys.items():
            if name in names and key not in out:
                out[key] = value
    return out


def check_internet(
    hosts: Tuple[Tuple[str, int], ...] = (("1.1.1.1", 443), ("8.8.8.8", 53)),
    timeout: float = 2.0,
) -> Optional[int]:
    """Round trip in ms to a public server, or None when offline."""
    for host, port in hosts:
        start = time.perf_counter()
        try:
            with socket.create_connection((host, port), timeout=timeout):
                return max(1, int((time.perf_counter() - start) * 1000))
        except OSError:
            continue
    return None


def network_report(
    netsh: Optional[Callable[[], str]] = None,
    ping: Callable[[], Optional[int]] = check_internet,
    wired: Optional[Callable[[], List[str]]] = None,
) -> NetworkReport:
    latency = ping()
    wifi: Dict[str, str] = {}
    try:
        text = netsh() if netsh else _netsh_wlan()
        wifi = parse_wlan(text)
    except Exception:  # noqa: BLE001 - no Wi-Fi adapter
        logger.debug("netsh failed", exc_info=True)
    try:
        cables = wired() if wired else _wired_up()
    except Exception:  # noqa: BLE001
        cables = []
    return NetworkReport(latency is not None, latency, wifi, cables)


def _netsh_wlan() -> str:
    if not IS_WINDOWS:
        return ""
    done = subprocess.run(  # noqa: S603 - fixed argv
        ["netsh", "wlan", "show", "interfaces"],
        capture_output=True,
        timeout=10,
        check=False,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    raw = done.stdout
    for enc in ("utf-8", f"cp{ctypes.windll.kernel32.GetOEMCP()}"):
        try:
            return raw.decode(enc)
        except (UnicodeDecodeError, LookupError):
            continue
    return raw.decode("utf-8", errors="replace")


def _wired_up() -> List[str]:
    import psutil

    names = []
    for name, st in psutil.net_if_stats().items():
        low = name.lower()
        if st.isup and ("ethernet" in low or "подключение по локальной" in low):
            if "vethernet" not in low and "virtual" not in low:
                names.append(name)
    return names


def describe_network(r: NetworkReport) -> str:
    parts = []
    connected = r.wifi.get("state", "").lower() in ("connected", "подключено")
    if connected:
        wifi = f"Wi-Fi «{r.wifi.get('ssid', '?')}»"
        if r.wifi.get("signal"):
            wifi += f", сигнал {r.wifi['signal']}"
        if r.wifi.get("band"):
            wifi += f", {r.wifi['band']}"
        if r.wifi.get("rate"):
            wifi += f", связь с роутером {r.wifi['rate']} Мбит/с"
        parts.append(wifi)
    if r.wired:
        parts.append("кабель (" + ", ".join(r.wired) + ")")
    link = " и ".join(parts) if parts else ""
    if r.online:
        head = f"Интернет есть, задержка {r.latency_ms} мс."
        if link:
            head += f" Подключение: {link}."
        signal = re.match(r"(\d+)", r.wifi.get("signal", ""))
        if connected and signal and int(signal.group(1)) < 40:
            head += " Сигнал слабый — подойдите ближе к роутеру."
        return head
    if link:
        return (
            f"К сети подключён ({link}), но интернета нет: серверы не отвечают. "
            "Проверьте роутер или провайдера."
        )
    if r.wifi:
        return "Wi-Fi не подключён и кабеля нет. Скажите «открой настройки wi-fi»."
    return "Интернета нет: ни Wi-Fi, ни кабеля не вижу."


# -- disk space ------------------------------------------------------------------


@dataclass
class DiskReport:
    drives: List[Tuple[str, int, int]]  # (mount, total, free)
    folders: List[Tuple[str, int]]  # (label, bytes), largest first
    big_files: List[Tuple[Path, int]]  # largest files in the user folders
    temp_bytes: int = 0
    recycle: Optional[Tuple[int, int]] = None
    partial: bool = False  # the scan stopped at its time limit


def drives() -> List[Tuple[str, int, int]]:
    import psutil

    out = []
    for part in psutil.disk_partitions(all=False):
        if "cdrom" in part.opts or not part.fstype:
            continue
        try:
            use = psutil.disk_usage(part.mountpoint)
        except OSError:
            continue
        out.append((part.mountpoint, use.total, use.free))
    return out


def temp_dirs() -> List[Path]:
    seen, out = set(), []
    for value in (os.environ.get("TEMP"), os.environ.get("TMP")):
        if value and Path(value).is_dir() and value.lower() not in seen:
            seen.add(value.lower())
            out.append(Path(value))
    return out


def folder_size(
    root: Path, deadline: float, big: Optional[List[Tuple[Path, int]]] = None
) -> Tuple[int, bool]:
    """Total size under root (no symlinks); fills `big` with files >= 200 MB."""
    total, stopped = 0, False
    stack = [root]
    while stack:
        if time.monotonic() > deadline:
            stopped = True
            break
        current = stack.pop()
        try:
            with os.scandir(current) as it:
                for entry in it:
                    try:
                        if entry.is_symlink():
                            continue
                        if entry.is_dir(follow_symlinks=False):
                            if not entry.name.startswith("$"):
                                stack.append(Path(entry.path))
                        elif entry.is_file(follow_symlinks=False):
                            size = entry.stat(follow_symlinks=False).st_size
                            total += size
                            if big is not None and size >= 200 << 20:
                                big.append((Path(entry.path), size))
                    except OSError:
                        continue
        except OSError:
            continue
    return total, stopped


def analyze_disk(
    folders: Optional[Dict[str, Path]] = None,
    *,
    time_limit: float = 20.0,
    recycle: Optional[RecycleBin] = None,
) -> DiskReport:
    from openjarvis.assistant.system import known_folder

    if folders is None:
        home = Path.home()
        folders = {
            "Загрузки": known_folder("downloads"),
            "Рабочий стол": known_folder("desktop"),
            "Документы": known_folder("documents"),
            "Видео": known_folder("videos"),
            "Изображения": known_folder("pictures"),
            "Музыка": known_folder("music"),
        }
        for name, sub in (("Кэш Steam (загрузки)", "steamapps/downloading"),):
            path = Path("C:/Program Files (x86)/Steam") / sub
            if path.is_dir():
                folders[name] = path
        _ = home
    deadline = time.monotonic() + time_limit
    sizes, big, partial = [], [], False
    for label, path in folders.items():
        if not path.is_dir():
            continue
        size, stopped = folder_size(path, deadline, big)
        partial |= stopped
        sizes.append((label, size))
    temp = 0
    for path in temp_dirs():
        size, stopped = folder_size(path, deadline + 5)
        temp += size
        partial |= stopped
    big.sort(key=lambda x: -x[1])
    sizes.sort(key=lambda x: -x[1])
    bin_info = (recycle or RecycleBin()).info()
    return DiskReport(drives(), sizes, big[:5], temp, bin_info, partial)


def describe_disk(r: DiskReport) -> str:
    lines = []
    low = False
    for mount, total, free in r.drives:
        share = free / total if total else 1
        note = ""
        if share < 0.1 or free < 15 << 30:
            note = " — мало"
            low = True
        lines.append(
            f"{mount.rstrip(chr(92))} свободно {human_size(free)}"
            f" из {human_size(total)}{note}"
        )
    text = "Диски: " + "; ".join(lines) + "."
    biggest = [
        f"{label} {human_size(size)}" for label, size in r.folders[:3] if size > 1 << 30
    ]
    if biggest:
        text += " Больше всего занимают: " + ", ".join(biggest) + "."
    tips = []
    if r.temp_bytes > 500 << 20:
        tips.append(
            f"временные файлы — {human_size(r.temp_bytes)} («очисти временные файлы»)"
        )
    if r.recycle and r.recycle[1] > 200 << 20:
        tips.append(f"Корзина — {human_size(r.recycle[1])} («очисти корзину»)")
    if r.big_files:
        files = ", ".join(
            f"{p.name} ({human_size(s)}, {p.parent.name})" for p, s in r.big_files[:3]
        )
        tips.append(f"крупные файлы: {files}")
    if tips:
        text += " Можно освободить: " + "; ".join(tips) + "."
    elif low:
        text += " Явного мусора не нашёл: посмотрите установленные игры и программы."
    if r.partial:
        text += " (Проверил не всё — диск большой, остановился через 20 секунд.)"
    if not low and not tips:
        text += " Места достаточно."
    return text + (" Сам я ничего не удаляю без вашего «да»." if tips else "")


def clean_temp(min_age_hours: float = 24.0) -> Tuple[int, int, int]:
    """Delete files in %TEMP% older than a day; files in use are skipped.
    Returns (files deleted, bytes freed, files skipped)."""
    cutoff = time.time() - min_age_hours * 3600
    deleted = freed = skipped = 0
    for root in temp_dirs():
        for dirpath, dirnames, filenames in os.walk(root, topdown=False):
            for name in filenames:
                path = os.path.join(dirpath, name)
                try:
                    st = os.lstat(path)
                    if st.st_mtime > cutoff:
                        continue
                    os.remove(path)
                    deleted += 1
                    freed += st.st_size
                except OSError:
                    skipped += 1
            for name in dirnames:
                try:
                    os.rmdir(os.path.join(dirpath, name))  # only if empty
                except OSError:
                    pass
    return deleted, freed, skipped


__all__ = [
    "Brightness",
    "DiskReport",
    "NetworkReport",
    "RecycleBin",
    "analyze_disk",
    "clean_temp",
    "describe_disk",
    "describe_network",
    "human_size",
    "network_report",
    "parse_wlan",
    "take_screenshot",
    "window_rect",
]
