"""Stage 7 (and the base of stage 9): real measurements of the computer.

psutil for CPU, memory, disks, battery, uptime and processes; NVML (the
NVIDIA driver's own library) for the graphics card. A value that cannot be
read is ``None`` and is reported as unavailable — never invented. The CPU
temperature in particular is not readable without admin-level drivers on
most laptops, so it is only reported when Windows exposes it.
"""

from __future__ import annotations

import logging
import time
from dataclasses import dataclass, field
from typing import Dict, List, Optional

logger = logging.getLogger(__name__)


@dataclass
class GpuInfo:
    name: str
    load: Optional[int] = None  # %
    vram_used: Optional[int] = None  # bytes
    vram_total: Optional[int] = None
    temp: Optional[int] = None  # °C
    power_w: Optional[float] = None


@dataclass
class ProcInfo:
    name: str  # "chrome.exe"
    memory: int  # bytes, all processes of that name together
    cpu: float  # % of the whole CPU
    count: int = 1
    exe: str = ""


@dataclass
class Snapshot:
    cpu: float
    cores: int
    ram_used: int
    ram_total: int
    gpus: List[GpuInfo] = field(default_factory=list)
    battery: Optional[int] = None
    plugged: Optional[bool] = None
    uptime_hours: float = 0.0
    processes: List[ProcInfo] = field(default_factory=list)  # by memory
    cpu_temp: Optional[float] = None

    @property
    def ram_percent(self) -> int:
        return round(100 * self.ram_used / self.ram_total) if self.ram_total else 0


_SKIP = {
    "system idle process", "system", "registry", "memory compression",
    "memcompression", "idle", "secure system",
}  # fmt: skip


def processes(sample: float = 0.5) -> List[ProcInfo]:
    """Running programs grouped by name, largest memory first."""
    import psutil

    procs = list(psutil.process_iter(["name", "memory_info", "exe"]))
    for p in procs:
        try:
            p.cpu_percent(None)  # first call primes the counter
        except Exception:  # noqa: BLE001
            pass
    time.sleep(sample)
    cores = psutil.cpu_count() or 1
    grouped: Dict[str, ProcInfo] = {}
    for p in procs:
        try:
            name = p.info["name"] or ""
            if not name or name.lower() in _SKIP:
                continue
            mem = p.info["memory_info"].rss if p.info["memory_info"] else 0
            cpu = p.cpu_percent(None) / cores
        except Exception:  # noqa: BLE001 - it exited, or access denied
            continue
        info = grouped.get(name.lower())
        if info is None:
            grouped[name.lower()] = ProcInfo(name, mem, cpu, 1, p.info.get("exe") or "")
        else:
            info.memory += mem
            info.cpu += cpu
            info.count += 1
            info.exe = info.exe or p.info.get("exe") or ""
    return sorted(grouped.values(), key=lambda x: -x.memory)


def gpus() -> List[GpuInfo]:
    try:
        import pynvml

        pynvml.nvmlInit()
    except Exception:  # noqa: BLE001 - no NVIDIA card or driver
        return []
    out = []
    try:
        for i in range(pynvml.nvmlDeviceGetCount()):
            h = pynvml.nvmlDeviceGetHandleByIndex(i)
            name = pynvml.nvmlDeviceGetName(h)
            info = GpuInfo(name.decode() if isinstance(name, bytes) else name)
            for attr, fn in (
                ("load", lambda: pynvml.nvmlDeviceGetUtilizationRates(h).gpu),
                ("temp", lambda: pynvml.nvmlDeviceGetTemperature(h, 0)),
                ("power_w", lambda: round(pynvml.nvmlDeviceGetPowerUsage(h) / 1000, 1)),
            ):
                try:
                    setattr(info, attr, fn())
                except Exception:  # noqa: BLE001
                    pass
            try:
                mem = pynvml.nvmlDeviceGetMemoryInfo(h)
                info.vram_used, info.vram_total = int(mem.used), int(mem.total)
            except Exception:  # noqa: BLE001
                pass
            out.append(info)
    finally:
        try:
            pynvml.nvmlShutdown()
        except Exception:  # noqa: BLE001
            pass
    return out


def cpu_temperature() -> Optional[float]:
    """Only when Windows exposes it (ACPI thermal zone); usually it does not."""
    try:
        import psutil

        temps = getattr(psutil, "sensors_temperatures", lambda: {})()
        for entries in temps.values():
            for e in entries:
                if e.current:
                    return float(e.current)
    except Exception:  # noqa: BLE001
        pass
    return None


def snapshot(sample: float = 0.5) -> Snapshot:
    import psutil

    psutil.cpu_percent(None)  # start the system counter; read after the sample
    procs = processes(sample)
    cpu = psutil.cpu_percent(None)
    vm = psutil.virtual_memory()
    battery = None
    plugged = None
    try:
        b = psutil.sensors_battery()
        if b is not None:
            battery, plugged = int(b.percent), bool(b.power_plugged)
    except Exception:  # noqa: BLE001
        pass
    return Snapshot(
        cpu=round(cpu, 1),
        cores=psutil.cpu_count() or 1,
        ram_used=int(vm.used),
        ram_total=int(vm.total),
        gpus=gpus(),
        battery=battery,
        plugged=plugged,
        uptime_hours=round((time.time() - psutil.boot_time()) / 3600, 1),
        processes=procs,
        cpu_temp=cpu_temperature(),
    )


def _gb(n: Optional[int]) -> str:
    if n is None:
        return "?"
    return f"{n / (1 << 30):.1f}".replace(".0", "") + " ГБ"


def _short(name: str) -> str:
    return name[:-4] if name.lower().endswith(".exe") else name


def describe(s: Snapshot, low_disk: Optional[str] = None) -> str:
    """A spoken report: the numbers, then problems with what to do."""
    parts = [f"Процессор загружен на {s.cpu:.0f}%"]
    if s.cpu_temp is not None:
        parts[-1] += f", {s.cpu_temp:.0f}°"
    parts.append(f"память {_gb(s.ram_used)} из {_gb(s.ram_total)} ({s.ram_percent}%)")
    for g in s.gpus:
        gpu = f"видеокарта {g.load if g.load is not None else '?'}%"
        if g.temp is not None:
            gpu += f", {g.temp}°"
        if g.vram_used is not None:
            gpu += f", видеопамять {_gb(g.vram_used)} из {_gb(g.vram_total)}"
        parts.append(gpu)
    if s.battery is not None:
        parts.append(f"батарея {s.battery}%" + (", на зарядке" if s.plugged else ""))
    text = ", ".join(parts) + "."
    problems = []
    top = s.processes[:1]
    if s.cpu >= 85:
        busiest = sorted(s.processes, key=lambda p: -p.cpu)[:2]
        names = ", ".join(f"{_short(p.name)} {p.cpu:.0f}%" for p in busiest)
        problems.append(f"процессор почти полностью занят ({names})")
    if s.ram_percent >= 85 and top:
        problems.append(
            f"памяти мало, больше всех берёт {_short(top[0].name)} — "
            f"{_gb(top[0].memory)}"
        )
    for g in s.gpus:
        if g.temp is not None and g.temp >= 85:
            problems.append(f"видеокарта горячая ({g.temp}°) — проверьте охлаждение")
    if s.battery is not None and not s.plugged and s.battery <= 20:
        problems.append(f"батарея садится ({s.battery}%) — подключите зарядку")
    if s.uptime_hours >= 24 * 7:
        problems.append(
            f"компьютер не перезагружался {s.uptime_hours / 24:.0f} дней — "
            "перезагрузка часто помогает"
        )
    if low_disk:
        problems.append(low_disk)
    if problems:
        text += " Есть на что обратить внимание: " + "; ".join(problems) + "."
    else:
        text += " Всё в норме."
    if s.cpu_temp is None:
        text += " Температуру процессора Windows не сообщает."
    return text


__all__ = [
    "GpuInfo",
    "ProcInfo",
    "Snapshot",
    "describe",
    "gpus",
    "processes",
    "snapshot",
]


# -- stage 9: live rates, speed test, alerts ------------------------------------


_RATE_KEYS = ("disk_read", "disk_write", "net_down", "net_up")


class Rates:
    """Disk and network throughput between two calls (bytes per second)."""

    def __init__(self, clock=time.monotonic) -> None:
        self._clock = clock
        self._last: Optional[tuple] = None

    def sample(self) -> Dict[str, Optional[float]]:
        import psutil

        now = self._clock()
        try:
            d = psutil.disk_io_counters()
            n = psutil.net_io_counters()
            cur = (now, d.read_bytes, d.write_bytes, n.bytes_recv, n.bytes_sent)
        except Exception:  # noqa: BLE001
            return dict.fromkeys(_RATE_KEYS)
        last, self._last = self._last, cur
        if last is None or cur[0] - last[0] <= 0:
            return dict.fromkeys(_RATE_KEYS)
        dt = cur[0] - last[0]
        rate = [max(0.0, (cur[i] - last[i]) / dt) for i in range(1, 5)]
        return {
            "disk_read": rate[0], "disk_write": rate[1],
            "net_down": rate[2], "net_up": rate[3],
        }  # fmt: skip


SPEED_URL = "https://speed.cloudflare.com/__down?bytes={n}"


def speed_test(
    get=None, clock=time.monotonic, size: int = 25_000_000, seconds: float = 12.0
) -> Optional[float]:
    """Download speed in megabits per second (Cloudflare's free test file).
    ``None`` when the download failed."""
    import httpx

    start = clock()
    got = 0

    def count(chunks) -> None:
        nonlocal got
        for chunk in chunks:
            got += len(chunk)
            if clock() - start > seconds:
                break

    try:
        if get is not None:
            count(get(SPEED_URL.format(n=size)))
        else:
            with httpx.Client(timeout=15, follow_redirects=True) as client:
                with client.stream("GET", SPEED_URL.format(n=size)) as resp:
                    resp.raise_for_status()
                    count(resp.iter_bytes())
    except Exception:  # noqa: BLE001
        logger.debug("Speed test failed", exc_info=True)
        return None
    elapsed = clock() - start
    if got < 1_000_000 or elapsed <= 0:
        return None
    return round(got * 8 / elapsed / 1e6, 1)


@dataclass
class AlertRule:
    key: str
    sustain: float  # seconds the condition must hold
    cooldown: float  # seconds before the same alert again


ALERT_RULES = {
    "gpu_hot": AlertRule("gpu_hot", 120, 1800),
    "ram_full": AlertRule("ram_full", 120, 1800),
    "cpu_busy": AlertRule("cpu_busy", 300, 3600),
    "battery_low": AlertRule("battery_low", 0, 1200),
    "disk_low": AlertRule("disk_low", 0, 6 * 3600),
}


class Alerts:
    """Warn once about a real problem that lasts, then stay quiet for a while."""

    def __init__(self, clock=time.monotonic, gpu_hot: int = 87) -> None:
        self._clock = clock
        self.gpu_hot = gpu_hot
        self._since: Dict[str, float] = {}
        self._said: Dict[str, float] = {}

    def _conditions(self, s: Snapshot, low_disk: Optional[str]) -> Dict[str, str]:
        out = {}
        for g in s.gpus:
            if g.temp is not None and g.temp >= self.gpu_hot:
                out["gpu_hot"] = (
                    f"Сэр, видеокарта нагрелась до {g.temp}°. Проверьте охлаждение — "
                    "решётки не должны быть закрыты."
                )
        if s.ram_percent >= 92:
            top = s.processes[0] if s.processes else None
            who = (
                f" Больше всех — {_short(top.name)} ({_gb(top.memory)})." if top else ""
            )
            out["ram_full"] = f"Оперативная память заполнена на {s.ram_percent}%.{who}"
        if s.cpu >= 95:
            busy = sorted(s.processes, key=lambda p: -p.cpu)[:1]
            who = f" Его занимает {_short(busy[0].name)}." if busy else ""
            out["cpu_busy"] = (
                f"Процессор уже несколько минут загружен почти полностью.{who}"
            )
        if s.battery is not None and s.plugged is False and s.battery <= 15:
            out["battery_low"] = f"Батарея {s.battery}%. Подключите зарядку, сэр."
        if low_disk:
            out["disk_low"] = low_disk[:1].upper() + low_disk[1:] + "."
        return out

    def check(self, s: Snapshot, low_disk: Optional[str] = None) -> List[str]:
        now = self._clock()
        active = self._conditions(s, low_disk)
        for key in list(self._since):
            if key not in active:
                del self._since[key]
        messages = []
        for key, text in active.items():
            rule = ALERT_RULES[key]
            since = self._since.setdefault(key, now)
            if now - since < rule.sustain:
                continue
            if now - self._said.get(key, -1e9) < rule.cooldown:
                continue
            self._said[key] = now
            messages.append(text)
        return messages


def to_json(s: Snapshot, rates: Optional[Dict[str, Optional[float]]] = None) -> dict:
    """For the window's monitor page."""
    import psutil

    disks = []
    try:
        for part in psutil.disk_partitions(all=False):
            if "cdrom" in part.opts or not part.fstype:
                continue
            u = psutil.disk_usage(part.mountpoint)
            disks.append(
                {"mount": part.mountpoint, "total": u.total, "free": u.free,
                 "percent": u.percent}
            )  # fmt: skip
    except Exception:  # noqa: BLE001
        pass
    by_cpu = sorted(s.processes, key=lambda p: -p.cpu)[:8]
    return {
        "cpu": s.cpu,
        "cores": s.cores,
        "cpu_temp": s.cpu_temp,
        "ram_used": s.ram_used,
        "ram_total": s.ram_total,
        "ram_percent": s.ram_percent,
        "gpus": [g.__dict__ for g in s.gpus],
        "battery": s.battery,
        "plugged": s.plugged,
        "uptime_hours": s.uptime_hours,
        "disks": disks,
        "rates": rates or {},
        "top_memory": [
            {"name": _short(p.name), "memory": p.memory, "cpu": round(p.cpu, 1),
             "count": p.count}
            for p in s.processes[:8]
        ],  # fmt: skip
        "top_cpu": [
            {"name": _short(p.name), "memory": p.memory, "cpu": round(p.cpu, 1),
             "count": p.count}
            for p in by_cpu
        ],  # fmt: skip
        "process_count": sum(p.count for p in s.processes),
    }
