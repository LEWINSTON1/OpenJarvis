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
