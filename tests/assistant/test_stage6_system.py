"""Stage 6: Windows controls — brightness, screenshots, files with undo,
the Recycle Bin, network and disk checks."""

from __future__ import annotations

from pathlib import Path
from typing import List, Optional

from openjarvis.assistant import intents as it
from openjarvis.assistant import system_tools as st

from .test_router import make_router


class FakeBrightness(st.Brightness):
    def __init__(self, level: Optional[int] = 50) -> None:
        self.level = level

    def get(self):
        return self.level

    def set(self, percent):
        if self.level is None:
            return None
        self.level = max(0, min(100, percent))
        return self.level


class FakeBin(st.RecycleBin):
    def __init__(self, items=3, size=500 << 20) -> None:
        self.items, self.size, self.emptied = items, size, 0

    def info(self):
        return self.items, self.size

    def empty(self):
        self.emptied += 1
        self.items, self.size = 0, 0
        return True


def env(tmp_path: Path, answers=None):
    e = make_router(tmp_path, answers)
    r = e.router
    r.brightness = FakeBrightness()
    r.recycle_bin = FakeBin()
    shots: List[dict] = []

    def shot(bbox=None):
        shots.append({"bbox": bbox})
        path = tmp_path / "files" / "Jarvis 2026-12-23 10-00-00.png"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"png")
        return path

    r._screenshot = shot
    e.shots = shots
    files = tmp_path / "files"
    (files / "Отчёты").mkdir(parents=True, exist_ok=True)
    (files / "отчет за год.docx").write_text("x")
    return e


def intent(text):
    found = it.parse(text)
    return (found.name, found.args) if found else None


def test_phrases() -> None:
    assert intent("яркость 70") == ("brightness_set", {"percent": 70})
    assert intent("сделай яркость на 30 процентов") == (
        "brightness_set",
        {"percent": 30},
    )
    assert intent("яркость на максимум") == ("brightness_set", {"percent": 100})
    assert intent("сделай ярче") == ("brightness_change", {"delta": 20})
    assert intent("темнее") == ("brightness_change", {"delta": -20})
    assert intent("какая яркость") == ("brightness_get", {})
    assert intent("громкость 30")[0] == "volume_set"  # unchanged
    assert intent("сделай скриншот") == ("screenshot", {"window": False})
    assert intent("скриншот окна") == ("screenshot", {"window": True})
    assert intent("сделай громче")[0] != "screenshot"
    assert intent("включи блютуз") == ("open_settings", {"page": "bluetooth"})
    assert intent("проверь интернет") == ("network_check", {})
    assert intent("работает ли интернет") == ("network_check", {})
    assert intent("работает ли дискорд")[0] == "is_running"
    assert intent("проверь вай фай") == ("network_check", {})
    assert intent("у меня заканчивается место на диске") == ("disk_check", {})
    assert intent("сколько места на диске") == ("disk_check", {})
    assert intent("очисти корзину") == ("empty_recycle_bin", {})
    assert intent("очисти временные файлы") == ("clean_temp", {})
    assert intent("перемести файл отчет в загрузки") == (
        "move_file",
        {"query": "отчет", "where": "загрузки"},
    )
    assert intent("переименуй файл отчет в итоги") == (
        "rename_file",
        {"query": "отчет", "new_name": "итоги"},
    )
    assert intent("отмени") == ("undo", {})
    assert intent("отмени выключение")[0] == "cancel_shutdown"


def test_brightness(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert e.router.handle("яркость 70") == "Яркость 70%."
    assert e.router.handle("сделай темнее") == "Яркость 50%."
    assert e.router.handle("какая яркость") == "Яркость 50%."
    e.router.brightness = FakeBrightness(None)
    assert "не даёт" in e.router.handle("яркость 70")


def test_screenshot(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("сделай скриншот")
    assert "сохранён: Jarvis 2026-12-23 10-00-00.png" in reply
    assert e.shots == [{"bbox": None}]
    assert e.router._last_files[0].name.endswith(".png")


def test_move_and_undo(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    reply = e.router.handle("перемести файл отчет в отчёты")
    files = tmp_path / "files"
    assert "Переместил отчет за год.docx в «Отчёты»" in reply
    assert (files / "Отчёты" / "отчет за год.docx").exists()
    assert e.router.handle("отмени") == "Вернул отчет за год.docx в «files»."
    assert (files / "отчет за год.docx").exists()
    assert "Отменять нечего" in e.router.handle("отмени")


def test_move_needs_yes(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("перемести файл отчет в отчёты")
    assert (tmp_path / "files" / "отчет за год.docx").exists()


def test_rename_keeps_extension_and_undo(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    reply = e.router.handle("переименуй файл отчет в итоги")
    files = tmp_path / "files"
    assert reply.startswith("Переименовал отчет за год.docx в итоги.docx")
    assert (files / "итоги.docx").exists()
    e.router.handle("отмени")
    assert (files / "отчет за год.docx").exists() and not (
        files / "итоги.docx"
    ).exists()


def test_rename_refuses_bad_names(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    assert "не подходит" in e.router.handle('переименуй файл отчет в "/"')


def test_recycle_bin(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    reply = e.router.handle("очисти корзину")
    assert "3 шт." in e.asked[0] and "навсегда" in e.asked[0]
    assert reply == "Корзина очищена, освободил 500 МБ."
    assert e.router.handle("очисти корзину") == "Корзина уже пуста."


def test_recycle_bin_always_is_not_remembered(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["всегда"])
    e.router.handle("очисти корзину")
    e.router.recycle_bin = FakeBin()
    e.router.executor._confirm = lambda q: None
    e.router.handle("очисти корзину")
    assert e.router.recycle_bin.emptied == 0


def test_network_reports() -> None:
    wifi = {"state": "connected", "ssid": "Home", "signal": "86%", "band": "5 GHz"}
    r = st.NetworkReport(True, 23, wifi, [])
    assert st.describe_network(r) == (
        "Интернет есть, задержка 23 мс. Подключение: Wi-Fi «Home», сигнал 86%, 5 GHz."
    )
    weak = st.NetworkReport(True, 80, dict(wifi, signal="25%"), [])
    assert "Сигнал слабый" in st.describe_network(weak)
    no_net = st.NetworkReport(False, None, wifi, [])
    assert "интернета нет" in st.describe_network(no_net)
    nothing = st.NetworkReport(False, None, {"state": "disconnected"}, [])
    assert "Wi-Fi не подключён" in st.describe_network(nothing)


NETSH_RU = """
    Имя                    : Беспроводная сеть
    Состояние              : подключено
    SSID                   : Дом
    Сигнал                 : 74%
"""


NETSH_RU_REAL = """
    Имя:                                Wi-Fi
    Состояние:                     Подключено
    SSID                   : Дом
    Диапазон               : 5 ГГц
    Скорость приема (Мбит/с):    1081
    Сигнал:                                     88% 
    AP BSSID               : aa:bb:cc:dd:ee:ff
"""


def test_parse_wlan_real_russian_windows() -> None:
    w = st.parse_wlan(NETSH_RU_REAL)
    assert w["state"] == "Подключено" and w["signal"] == "88%"
    assert w["rate"] == "1081" and w["ssid"] == "Дом"
    text = st.describe_network(st.NetworkReport(True, 16, w, []))
    assert "Wi-Fi «Дом», сигнал 88%, 5 ГГц, связь с роутером 1081 Мбит/с" in text


def test_parse_wlan_both_languages() -> None:
    assert st.parse_wlan(NETSH_RU)["signal"] == "74%"
    assert st.parse_wlan("    State : connected\n    SSID : X\n")["ssid"] == "X"


def test_network_command(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.router._network = lambda: st.NetworkReport(True, 15, {}, ["Ethernet"])
    assert e.router.handle("проверь интернет") == (
        "Интернет есть, задержка 15 мс. Подключение: кабель (Ethernet)."
    )


def test_disk_report_suggests_without_deleting(tmp_path: Path) -> None:
    gb = 1 << 30
    report = st.DiskReport(
        drives=[("C:\\", 926 * gb, 29 * gb)],
        folders=[("Загрузки", 120 * gb), ("Видео", 40 * gb), ("Музыка", 1 << 20)],
        big_files=[(tmp_path / "Загрузки" / "game.iso", 60 * gb)],
        temp_bytes=3 * gb,
        recycle=(10, 2 * gb),
    )
    text = st.describe_disk(report)
    assert "C: свободно 29 ГБ из 926 ГБ — мало" in text
    assert "Загрузки 120 ГБ, Видео 40 ГБ" in text and "Музыка" not in text
    assert "временные файлы — 3 ГБ" in text and "Корзина — 2 ГБ" in text
    assert "game.iso (60 ГБ, Загрузки)" in text
    assert "ничего не удаляю без вашего «да»" in text


def test_disk_scan_finds_big_files(tmp_path: Path) -> None:
    folder = tmp_path / "Загрузки"
    folder.mkdir()
    with open(folder / "big.bin", "wb") as f:
        f.truncate(250 << 20)  # sparse
    (folder / "small.txt").write_text("hi")
    report = st.analyze_disk({"Загрузки": folder}, recycle=FakeBin(0, 0))
    assert report.folders[0][0] == "Загрузки"
    assert [p.name for p, _ in report.big_files] == ["big.bin"]


def test_clean_temp_asks_every_time(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["да"])
    e.router._clean_temp = lambda: (12, 300 << 20, 2)
    reply = e.router.handle("очисти временные файлы")
    assert "Ваши документы" in e.asked[0]
    assert (
        reply
        == "Удалил временных файлов: 12, освободил 300 МБ. "
        "2 заняты программами — их оставил."
    )


def test_clean_temp_only_old_files(tmp_path: Path, monkeypatch) -> None:
    import os
    import time

    temp = tmp_path / "temp"
    temp.mkdir()
    old, new = temp / "old.tmp", temp / "new.tmp"
    old.write_text("x" * 10)
    new.write_text("y")
    past = time.time() - 3 * 86400
    os.utime(old, (past, past))
    monkeypatch.setattr(st, "temp_dirs", lambda: [temp])
    assert st.clean_temp() == (1, 10, 0)
    assert new.exists() and not old.exists()
