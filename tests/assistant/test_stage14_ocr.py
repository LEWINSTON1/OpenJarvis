"""Text from pictures: scanned PDFs, images, the screen, and clicking a label."""

from __future__ import annotations

from pathlib import Path
from typing import List

import pytest

from openjarvis.assistant import documents as docs
from openjarvis.assistant import ocr
from openjarvis.assistant.ocr import OcrLine, Screen

from .test_stage13_ui import env as ui_env


def blank_pdf(path: Path) -> Path:
    from pypdf import PdfWriter

    writer = PdfWriter()
    writer.add_blank_page(width=200, height=200)
    with open(path, "wb") as f:
        writer.write(f)
    return path


def test_scanned_pdf_is_read_with_ocr(tmp_path: Path, monkeypatch) -> None:
    pdf = blank_pdf(tmp_path / "скан.pdf")
    monkeypatch.setattr(ocr, "read_scanned_pdf", lambda p: ("Договор аренды", 12, 30))
    text = docs.read_document(pdf)
    assert text.startswith(docs.SCAN_NOTE) and "12 из 30" in text
    assert "Договор аренды" in text


def test_search_never_runs_ocr(tmp_path: Path, monkeypatch) -> None:
    pdf = blank_pdf(tmp_path / "скан.pdf")
    called = []
    monkeypatch.setattr(ocr, "read_scanned_pdf", lambda p: called.append(p))
    with pytest.raises(docs.UnsupportedDocument):
        docs.read_document(pdf, quick=True)
    png = tmp_path / "чек.png"
    png.write_bytes(b"x")
    with pytest.raises(docs.UnsupportedDocument):
        docs.read_document(png, quick=True)
    assert called == []


def test_pictures_and_missing_ocr(tmp_path: Path, monkeypatch) -> None:
    png = tmp_path / "чек.png"
    png.write_bytes(b"x")
    monkeypatch.setattr(ocr, "read_image", lambda p: "ИТОГО 1500")
    assert "ИТОГО 1500" in docs.read_document(png)

    def none(p):
        raise ocr.OcrUnavailable("распознавание текста есть только в Windows 10/11")

    monkeypatch.setattr(ocr, "read_scanned_pdf", none)
    with pytest.raises(docs.UnsupportedDocument, match="скан"):
        docs.read_document(blank_pdf(tmp_path / "s.pdf"))


def test_spans_pick_one_label_out_of_a_line() -> None:
    line = OcrLine(
        "Магазин Библиотека Сообщество",
        (0, 0, 300, 20),
        [("Магазин", (0, 0, 90, 20)), ("Библиотека", (100, 0, 200, 20)),
         ("Сообщество", (210, 0, 300, 20))],
    )  # fmt: skip
    assert ("Библиотека", (100, 0, 200, 20)) in line.spans(1)
    assert ("Библиотека Сообщество", (100, 0, 300, 20)) in line.spans(2)


def test_screens_compare() -> None:
    from PIL import Image

    a = Image.new("RGB", (400, 300), "black")
    b = a.copy()
    assert not Screen.changed(a, b)
    b.paste((255, 255, 255), (0, 0, 200, 150))
    assert Screen.changed(a, b)


class FakeScreen:
    def __init__(self, lines: List[OcrLine], at: int = 1) -> None:
        self._lines = lines
        self.at = at
        self.clicks: List[tuple] = []
        self.shots = 0

    def capture(self, hwnd: int):
        self.shots += 1
        return f"shot{len(self.clicks)}", (1000, 500)

    def lines(self, image) -> List[OcrLine]:
        return self._lines

    def window_at(self, x: int, y: int) -> int:
        return self.at

    def click(self, x: int, y: int) -> None:
        self.clicks.append((x, y))

    @staticmethod
    def changed(a, b) -> bool:
        return a != b


STEAM = [
    OcrLine("МАГАЗИН БИБЛИОТЕКА СООБЩЕСТВО", (10, 10, 400, 30),
            [("МАГАЗИН", (10, 10, 100, 30)), ("БИБЛИОТЕКА", (120, 10, 260, 30)),
             ("СООБЩЕСТВО", (280, 10, 400, 30))]),
    OcrLine("Удалить игру", (10, 100, 120, 120),
            [("Удалить", (10, 100, 60, 120)), ("игру", (65, 100, 120, 120))]),
]  # fmt: skip


def env(tmp_path: Path, answers=None, front: int = 1, at: int = 1):
    e = ui_env(tmp_path, answers, front=front)
    e.ui.per_window[1] = []  # the program tells Windows nothing (like Steam)
    e.screen = FakeScreen(STEAM, at=at)
    e.router._ui_init(e.ui, e.screen)
    return e


def test_click_a_label_found_on_screen(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("нажми библиотека")
    assert e.screen.clicks == [(1000 + 190, 500 + 20)]  # the word's centre
    assert "Нажал «БИБЛИОТЕКА» (нашёл надпись на экране)" in reply


def test_risky_label_on_screen_asks(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("нажми удалить игру")
    assert e.screen.clicks == [] and e.asked


def test_never_clicks_into_another_window(tmp_path: Path) -> None:
    e = env(tmp_path, at=2)  # Discord lies over the spot
    assert "закрыто другим окном" in e.router.handle("нажми библиотека")
    assert e.screen.clicks == []


def test_window_that_cannot_come_forward(tmp_path: Path) -> None:
    e = env(tmp_path, front=3)
    e.api.refuse_focus = True
    reply = e.router.handle("нажми библиотека в хроме")
    assert "мышью нажимать не стану" in reply and e.screen.clicks == []


def test_nothing_on_screen_either(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "Не нашёл «профиль»" in e.router.handle("нажми профиль")


def test_screen_text(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("что написано на экране")
    assert "МАГАЗИН БИБЛИОТЕКА СООБЩЕСТВО Удалить игру" in reply
    assert e.screen.clicks == []
