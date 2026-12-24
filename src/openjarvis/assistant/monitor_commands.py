"""Stage 9 commands: quick questions about the computer, answered from real
measurements («какая температура видеокарты», «что ест память», «проверь
скорость интернета»). A value Windows does not give is said to be unknown."""

from __future__ import annotations

from typing import Callable, Optional

from openjarvis.assistant import monitor
from openjarvis.assistant.actions import ActionResult, Level


def _gb(n: Optional[int]) -> str:
    if n is None:
        return "?"
    if n < 1 << 30:
        return f"{n / (1 << 20):.0f} МБ"
    return f"{n / (1 << 30):.1f}".replace(".0", "") + " ГБ"


def _hours(h: float) -> str:
    if h < 1:
        return f"{round(h * 60)} мин"
    days, hours = divmod(round(h), 24)
    if days:
        return f"{days} дн {hours} ч"
    return f"{hours} ч"


class MonitorCommands:
    def _mon_init(self, speed: Optional[Callable[[], Optional[float]]] = None) -> None:
        self._speed = speed or monitor.speed_test

    def _snap(self) -> monitor.Snapshot:
        return self._snapshot()  # type: ignore[attr-defined]  # from BrainCommands

    def _do_cpu_status(self, text: str) -> str:
        s = self._snap()
        busy = sorted(s.processes, key=lambda p: -p.cpu)[:3]
        who = ", ".join(
            f"{monitor._short(p.name)} {p.cpu:.0f}%" for p in busy if p.cpu >= 1
        )
        temp = f", {s.cpu_temp:.0f}°" if s.cpu_temp is not None else ""
        out = f"Процессор загружен на {s.cpu:.0f}%{temp}, ядер: {s.cores}."
        if who:
            out += f" Больше всех: {who}."
        return out

    def _do_cpu_temp(self, text: str) -> str:
        s = self._snap()
        if s.cpu_temp is not None:
            return f"Процессор: {s.cpu_temp:.0f}°."
        gpu = next((g for g in s.gpus if g.temp is not None), None)
        tail = f" Видеокарта сейчас {gpu.temp}°." if gpu else ""
        return (
            "Температуру процессора Windows на этом ноутбуке не сообщает — "
            "её видят только программы производителя, например Armoury Crate." + tail
        )

    def _do_gpu_status(self, text: str) -> str:
        s = self._snap()
        if not s.gpus:
            return "Видеокарту NVIDIA не вижу: данных о ней нет."
        parts = []
        for g in s.gpus:
            p = [g.name]
            if g.load is not None:
                p.append(f"загрузка {g.load}%")
            if g.temp is not None:
                p.append(f"{g.temp}°")
            if g.vram_used is not None:
                p.append(f"видеопамять {_gb(g.vram_used)} из {_gb(g.vram_total)}")
            if g.power_w is not None:
                p.append(f"{g.power_w:.0f} Вт")
            parts.append(", ".join(p))
        out = "; ".join(parts) + "."
        hot = [g for g in s.gpus if g.temp is not None and g.temp >= 85]
        if hot:
            out += " Горячо — проверьте, не закрыты ли решётки охлаждения."
        return out

    def _do_ram_status(self, text: str) -> str:
        s = self._snap()
        free = s.ram_total - s.ram_used
        top = ", ".join(
            f"{monitor._short(p.name)} {_gb(p.memory)}" for p in s.processes[:3]
        )
        out = (
            f"Оперативная память: занято {_gb(s.ram_used)} из {_gb(s.ram_total)} "
            f"({s.ram_percent}%), свободно {_gb(free)}."
        )
        if top:
            out += f" Больше всех: {top}."
        if s.ram_percent >= 85:
            out += (
                " Памяти мало — скажите «подготовь компьютер к игре», "
                "предложу, что закрыть."
            )
        return out

    def _do_top_processes(self, text: str, by: str = "memory") -> str:
        s = self._snap()
        total = sum(p.count for p in s.processes)
        if by == "cpu":
            items = sorted(s.processes, key=lambda p: -p.cpu)[:5]
            lines = [f"{monitor._short(p.name)} {p.cpu:.0f}%" for p in items]
            head = f"Процессор нагружают: {', '.join(lines)}. Всего процессов: {total}."
            return head + (" Нагрузка небольшая." if s.cpu < 30 else "")
        items = s.processes[:5]
        lines = [
            f"{monitor._short(p.name)} {_gb(p.memory)}"
            + (f" ({p.count} проц.)" if p.count > 3 else "")
            for p in items
        ]
        return f"Больше всего памяти: {', '.join(lines)}. Всего процессов: {total}."

    def _do_battery_status(self, text: str) -> str:
        s = self._snap()
        if s.battery is None:
            return "Батареи не вижу — похоже, компьютер работает от сети."
        state = "на зарядке" if s.plugged else "от батареи"
        out = f"Батарея {s.battery}%, {state}."
        if not s.plugged and s.battery <= 20:
            out += " Пора подключить зарядку."
        return out

    def _do_uptime(self, text: str) -> str:
        s = self._snap()
        out = f"Компьютер работает без перезагрузки {_hours(s.uptime_hours)}."
        if s.uptime_hours >= 24 * 7:
            out += " Давно — перезагрузка иногда заметно освежает систему."
        return out

    def _do_speed_test(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            self._working("Меряю скорость, секунд десять.")  # type: ignore[attr-defined]
            mbit = self._speed()
            if mbit is None:
                return ActionResult(
                    False,
                    "Замерить не вышло: сервер теста не ответил. Проверьте интернет.",
                )
            if mbit >= 100:
                verdict = "Отлично: хватит и на 4K, и на большие загрузки."
            elif mbit >= 25:
                verdict = "Хорошо: видео и игры без проблем."
            elif mbit >= 8:
                verdict = (
                    "Средне: видео в HD пойдёт, большие игры будут качаться долго."
                )
            else:
                verdict = "Медленно: возможно, сеть занята загрузками или слабый Wi-Fi."
            return ActionResult(
                True, f"Скорость загрузки около {mbit:.0f} Мбит/с. {verdict}"
            )

        return self._run(text, "speed_test", Level.SAFE, {}, go)  # type: ignore[attr-defined]


__all__ = ["MonitorCommands"]
