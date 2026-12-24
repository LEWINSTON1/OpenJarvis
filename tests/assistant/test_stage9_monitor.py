"""Stage 9: monitoring questions, live page data, speed test, alerts."""

from __future__ import annotations

from pathlib import Path

from openjarvis.assistant import intents as it
from openjarvis.assistant import monitor
from openjarvis.assistant.monitor import Alerts, GpuInfo, ProcInfo, Rates, Snapshot

from .test_router import make_router

GB = 1 << 30


def snap(cpu=20.0, ram=8 * GB, temp=55, battery=100, plugged=True, cpu_temp=None):
    return Snapshot(
        cpu=cpu,
        cores=16,
        ram_used=ram,
        ram_total=16 * GB,
        gpus=[GpuInfo("RTX 4060 Laptop", 30, 3 * GB, 8 * GB, temp, 41.0)],
        battery=battery,
        plugged=plugged,
        uptime_hours=30.5,
        processes=[
            ProcInfo("chrome.exe", 3 * GB, 12.0, 25),
            ProcInfo("cs2.exe", 2 * GB, 40.0, 1),
            ProcInfo("Discord.exe", 1 * GB, 1.0, 6),
        ],
        cpu_temp=cpu_temp,
    )


def env(tmp_path: Path, s=None, speed=55.4):
    e = make_router(tmp_path)
    e.router._snapshot = lambda: s or snap()
    e.router._speed = lambda: speed
    said = []
    e.router.say_now = said.append
    e.said = said
    return e


def name(text):
    found = it.parse(text)
    return (found.name, found.args) if found else None


def test_phrases() -> None:
    cases = {
        "загрузка процессора": ("cpu_status", {}),
        "насколько загружен процессор": ("cpu_status", {}),
        "температура процессора": ("cpu_temp", {}),
        "какая температура видеокарты": ("gpu_status", {}),
        "видеокарта": ("gpu_status", {}),
        "греется ли видеокарта": ("gpu_status", {}),
        "сколько свободно оперативной памяти": ("ram_status", {}),
        "сколько оперативки": ("ram_status", {}),
        "что грузит процессор": ("top_processes", {"by": "cpu"}),
        "что ест память": ("top_processes", {"by": "memory"}),
        "какие процессы запущены": ("top_processes", {"by": "memory"}),
        "сколько заряда": ("battery_status", {}),
        "батарея": ("battery_status", {}),
        "сколько работает компьютер": ("uptime", {}),
        "проверь скорость интернета": ("speed_test", {}),
        "какая скорость интернета": ("speed_test", {}),
        "спидтест": ("speed_test", {}),
    }
    for text, want in cases.items():
        assert name(text) == want, text
    # older commands unchanged
    assert name("проверь интернет")[0] == "network_check"
    assert name("проверь состояние компьютера")[0] == "system_status"
    assert name("почему тормозит компьютер")[0] == "system_status"
    assert name("сколько места на диске")[0] == "disk_check"


def test_answers(tmp_path: Path) -> None:
    e = env(tmp_path)
    r = e.router
    assert r.handle("загрузка процессора") == (
        "Процессор загружен на 20%, ядер: 16. "
        "Больше всех: cs2 40%, chrome 12%, Discord 1%."
    )
    assert r.handle("температура видеокарты") == (
        "RTX 4060 Laptop, загрузка 30%, 55°, видеопамять 3 ГБ из 8 ГБ, 41 Вт."
    )
    assert "Windows на этом ноутбуке не сообщает" in r.handle("температура процессора")
    assert "Видеокарта сейчас 55°" in r.handle("температура процессора")
    assert r.handle("сколько свободно оперативной памяти").startswith(
        "Оперативная память: занято 8 ГБ из 16 ГБ (50%), свободно 8 ГБ."
    )
    assert r.handle("что ест память") == (
        "Больше всего памяти: chrome 3 ГБ (25 проц.), cs2 2 ГБ, "
        "Discord 1 ГБ (6 проц.). "
        "Всего процессов: 32."
    )
    assert r.handle("что грузит процессор").startswith("Процессор нагружают: cs2 40%")
    assert r.handle("сколько заряда") == "Батарея 100%, на зарядке."
    assert r.handle("сколько работает компьютер") == (
        "Компьютер работает без перезагрузки 1 дн 6 ч."
    )


def test_cpu_temp_when_known(tmp_path: Path) -> None:
    e = env(tmp_path, s=snap(cpu_temp=71.0))
    assert e.router.handle("температура процессора") == "Процессор: 71°."


def test_warnings_in_answers(tmp_path: Path) -> None:
    e = env(tmp_path, s=snap(ram=15 * GB, temp=88, battery=12, plugged=False))
    assert "Горячо" in e.router.handle("видеокарта")
    assert "Памяти мало" in e.router.handle("сколько оперативки")
    assert "Пора подключить зарядку" in e.router.handle("батарея")


def test_speed(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert e.router.handle("проверь скорость интернета") == (
        "Скорость загрузки около 55 Мбит/с. Хорошо: видео и игры без проблем."
    )
    assert e.said == ["Меряю скорость, секунд десять."]
    e = env(tmp_path / "2", speed=None)
    assert "сервер теста не ответил" in e.router.handle("спидтест")


def test_speed_test_counts_bytes() -> None:
    t = iter([0.0, 0.5, 1.0, 1.5, 2.0, 2.0])
    mbit = monitor.speed_test(
        get=lambda url: [b"x" * 5_000_000] * 4, clock=lambda: next(t)
    )
    assert mbit == 80.0  # 20 MB in 2 s
    assert monitor.speed_test(get=lambda url: [b"x" * 10]) is None
    assert monitor.speed_test(get=lambda url: (_ for _ in ()).throw(OSError())) is None


def test_rates() -> None:
    ticks = iter([0.0, 2.0])
    r = Rates(clock=lambda: next(ticks))
    first = r.sample()
    assert set(first) == {"disk_read", "disk_write", "net_down", "net_up"}
    assert first["net_down"] is None
    second = r.sample()
    assert second["net_down"] is not None and second["net_down"] >= 0


def test_alerts_wait_then_stay_quiet() -> None:
    now = [0.0]
    a = Alerts(clock=lambda: now[0])
    hot = snap(temp=90)
    assert a.check(hot) == []  # must last two minutes
    now[0] = 60
    assert a.check(hot) == []
    now[0] = 121
    msgs = a.check(hot)
    assert len(msgs) == 1 and "90°" in msgs[0]
    now[0] = 600
    assert a.check(hot) == []  # cooldown
    now[0] = 700
    assert a.check(snap()) == []  # cooled down: the timer resets
    now[0] = 2000
    assert a.check(hot) == []  # must last again


def test_alerts_battery_and_disk_at_once() -> None:
    a = Alerts(clock=lambda: 0.0)
    msgs = a.check(snap(battery=10, plugged=False), "на диске C: осталось всего 3 ГБ")
    assert "Батарея 10%. Подключите зарядку, сэр." in msgs
    assert "На диске C: осталось всего 3 ГБ." in msgs
    assert a.check(snap(battery=10, plugged=False)) == []


def test_to_json_and_real_snapshot() -> None:
    data = monitor.to_json(snap(), {"net_down": 1.0})
    assert (
        data["top_cpu"][0]["name"] == "cs2"
        and data["top_memory"][0]["name"] == "chrome"
    )
    assert data["process_count"] == 32 and data["gpus"][0]["temp"] == 55
    real = monitor.to_json(monitor.snapshot(sample=0.05), Rates().sample())
    assert real["ram_total"] > 0 and isinstance(real["disks"], list)


def test_monitor_endpoint(tmp_path: Path) -> None:
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    e = make_router(tmp_path)
    srv = Services(core=JarvisCore(e.router), router=e.router)
    client = TestClient(create_app(srv, "t"), base_url="http://127.0.0.1")
    assert client.get("/api/monitor").status_code in (401, 403)
    headers = {"X-Jarvis-Token": "t"}
    data = client.get("/api/monitor", headers=headers).json()
    assert data["ram_total"] > 0 and "rates" in data
