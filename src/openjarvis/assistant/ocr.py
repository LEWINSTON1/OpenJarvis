"""Text from pictures: scanned PDFs, images, and what is on the screen.

Uses the OCR built into Windows 10/11 (Windows.Media.Ocr) with the languages
installed in Windows (here: Russian and English), and Windows's own PDF
renderer (Windows.Data.Pdf) for scanned PDFs. Nothing leaves the computer;
no extra programs. Screen text is read only when asked («что написано на
экране»), never in the background.
"""

from __future__ import annotations

import asyncio
import io
import logging
import sys
import threading
from dataclasses import dataclass, field
from pathlib import Path
from typing import List, Tuple

logger = logging.getLogger(__name__)

IMAGE_EXT = {".png", ".jpg", ".jpeg", ".bmp", ".tif", ".tiff", ".gif"}
PDF_SCAN_PAGES = 12  # OCR is ~1 s a page
RENDER_WIDTH = 2000  # px: enough for small print, within OCR limits


class OcrUnavailable(Exception):
    pass


Rect = Tuple[int, int, int, int]  # left, top, right, bottom (image pixels)


@dataclass
class OcrLine:
    text: str
    rect: Rect
    words: List[Tuple[str, Rect]] = field(default_factory=list)

    def spans(self, n: int) -> List[Tuple[str, Rect]]:
        """Every run of *n* neighbouring words, with the box around it: a
        button's label is often a part of a longer line."""
        words = self.words or [(self.text, self.rect)]
        out = []
        for i in range(0, max(1, len(words) - n + 1)):
            part = words[i : i + n]
            out.append(
                (
                    " ".join(w for w, _ in part),
                    (
                        min(r[0] for _, r in part), min(r[1] for _, r in part),
                        max(r[2] for _, r in part), max(r[3] for _, r in part),
                    ),
                )
            )  # fmt: skip
        return out

    @property
    def centre(self) -> Tuple[int, int]:
        left, top, right, bottom = self.rect
        return (left + right) // 2, (top + bottom) // 2


def available() -> bool:
    if sys.platform != "win32":
        return False
    try:
        import winrt.windows.media.ocr  # noqa: F401
    except Exception:  # noqa: BLE001
        return False
    return True


def _run(coro):
    """Run a WinRT coroutine to the end, whatever thread we are on."""
    result: dict = {}

    def worker() -> None:
        try:
            result["value"] = asyncio.run(coro)
        except BaseException as exc:  # noqa: BLE001
            result["error"] = exc

    thread = threading.Thread(target=worker, name="jarvis-ocr", daemon=True)
    thread.start()
    thread.join(120)
    if "error" in result:
        raise result["error"]
    if thread.is_alive():
        raise TimeoutError("распознавание текста не уложилось в 2 минуты")
    return result.get("value")


def _engine():  # pragma: no cover - needs Windows
    from winrt.windows.globalization import Language
    from winrt.windows.media.ocr import OcrEngine

    for tag in ("ru", "ru-RU"):
        lang = Language(tag)
        if OcrEngine.is_language_supported(lang):
            return OcrEngine.try_create_from_language(lang)
    engine = OcrEngine.try_create_from_user_profile_languages()
    if engine is None:
        raise OcrUnavailable(
            "в Windows нет языка для распознавания текста (Параметры → Время и язык)"
        )
    return engine


async def _bitmap_from_stream(stream):  # pragma: no cover - needs Windows
    from winrt.windows.graphics.imaging import (
        BitmapAlphaMode,
        BitmapDecoder,
        BitmapPixelFormat,
        SoftwareBitmap,
    )

    decoder = await BitmapDecoder.create_async(stream)
    bitmap = await decoder.get_software_bitmap_async()
    if bitmap.bitmap_pixel_format != BitmapPixelFormat.BGRA8:
        bitmap = SoftwareBitmap.convert(
            bitmap, BitmapPixelFormat.BGRA8, BitmapAlphaMode.PREMULTIPLIED
        )
    return bitmap


async def _stream_from_bytes(data: bytes):  # pragma: no cover - needs Windows
    from winrt.windows.storage.streams import DataWriter, InMemoryRandomAccessStream

    stream = InMemoryRandomAccessStream()
    writer = DataWriter(stream)
    writer.write_bytes(data)
    await writer.store_async()
    await writer.flush_async()
    writer.detach_stream()
    stream.seek(0)
    return stream


async def _recognize(bitmap) -> List[OcrLine]:  # pragma: no cover - needs Windows
    engine = _engine()
    result = await engine.recognize_async(bitmap)
    lines = []
    for line in result.lines:
        words = []
        for w in line.words:
            r = w.bounding_rect
            box = (int(r.x), int(r.y), int(r.x + r.width), int(r.y + r.height))
            words.append((w.text, box))
        if not words:
            continue
        rect = (
            min(b[0] for _, b in words), min(b[1] for _, b in words),
            max(b[2] for _, b in words), max(b[3] for _, b in words),
        )  # fmt: skip
        lines.append(OcrLine(line.text, rect, words))
    return lines


def lines_from_png(data: bytes) -> List[OcrLine]:
    """OCR of an image given as encoded bytes (PNG, JPEG, ...)."""
    if not available():
        raise OcrUnavailable("распознавание текста есть только в Windows 10/11")

    async def go():
        stream = await _stream_from_bytes(data)
        return await _recognize(await _bitmap_from_stream(stream))

    return _run(go())


def lines_from_image(image) -> List[OcrLine]:
    """OCR of a PIL image (a screenshot)."""
    buf = io.BytesIO()
    image.convert("RGB").save(buf, format="PNG")
    return lines_from_png(buf.getvalue())


def text_of(lines: List[OcrLine]) -> str:
    return "\n".join(line.text for line in lines)


def read_image(path: Path) -> str:
    return text_of(lines_from_png(path.read_bytes()))


def read_scanned_pdf(
    path: Path, max_pages: int = PDF_SCAN_PAGES
) -> Tuple[str, int, int]:
    """(text, pages read, pages in the file) of a PDF made of pictures."""
    if not available():
        raise OcrUnavailable("распознавание текста есть только в Windows 10/11")

    async def go():  # pragma: no cover - needs Windows
        from winrt.windows.data.pdf import PdfDocument, PdfPageRenderOptions
        from winrt.windows.storage import StorageFile
        from winrt.windows.storage.streams import InMemoryRandomAccessStream

        file = await StorageFile.get_file_from_path_async(str(path.resolve()))
        doc = await PdfDocument.load_from_file_async(file)
        total = doc.page_count
        pages = []
        for i in range(min(total, max_pages)):
            page = doc.get_page(i)
            options = PdfPageRenderOptions()
            options.destination_width = RENDER_WIDTH
            stream = InMemoryRandomAccessStream()
            await page.render_to_stream_async(stream, options)
            stream.seek(0)
            lines = await _recognize(await _bitmap_from_stream(stream))
            pages.append(text_of(lines))
        return "\n\n".join(pages), len(pages), total

    return _run(go())


# -- the screen: text on a window, and clicking a word found there ---------------------


class _PerMonitorDpi:  # pragma: no cover - needs Windows
    """Physical pixels for this thread (window rectangles, screenshots and the
    mouse then agree on a scaled 125 %/150 % display)."""

    def __enter__(self):
        import ctypes

        self.old = None
        try:
            fn = ctypes.windll.user32.SetThreadDpiAwarenessContext
            fn.restype = ctypes.c_void_p
            fn.argtypes = [ctypes.c_void_p]
            self.old = fn(ctypes.c_void_p(-4))  # PER_MONITOR_AWARE_V2
            self.fn = fn
        except Exception:  # noqa: BLE001
            pass
        return self

    def __exit__(self, *exc):
        if self.old:
            self.fn(self.old)
        return False


class Screen:
    """Screenshots of one window, OCR of them, and a mouse click on a point."""

    def capture(self, hwnd: int):  # pragma: no cover - needs Windows
        from PIL import ImageGrab

        from openjarvis.assistant.system_tools import window_rect

        with _PerMonitorDpi():
            rect = window_rect(hwnd)
            if rect is None:
                return None, (0, 0)
            try:
                image = ImageGrab.grab(bbox=rect, all_screens=True)
            except OSError:  # the screen is locked or switched off
                return None, (0, 0)
        return image, (rect[0], rect[1])

    def lines(self, image) -> List[OcrLine]:
        return lines_from_image(image)

    def window_at(self, x: int, y: int) -> int:  # pragma: no cover - needs Windows
        import ctypes
        from ctypes import wintypes

        with _PerMonitorDpi():
            hwnd = ctypes.windll.user32.WindowFromPoint(wintypes.POINT(x, y))
            return int(ctypes.windll.user32.GetAncestor(hwnd, 2) or 0)  # GA_ROOT

    def click(self, x: int, y: int) -> None:  # pragma: no cover - needs Windows
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.windll.user32
        with _PerMonitorDpi():
            old = wintypes.POINT()
            user32.GetCursorPos(ctypes.byref(old))
            user32.SetCursorPos(x, y)
            user32.mouse_event(0x0002, 0, 0, 0, 0)  # left down
            user32.mouse_event(0x0004, 0, 0, 0, 0)  # left up
            import time as _t

            _t.sleep(0.05)
            user32.SetCursorPos(old.x, old.y)  # the pointer goes back

    @staticmethod
    def changed(a, b, threshold: float = 0.004) -> bool:
        """Whether two screenshots differ (a click did something)."""
        if a is None or b is None:
            return False
        try:
            from PIL import ImageChops

            small = (160, 100)
            da = a.convert("L").resize(small)
            db = b.convert("L").resize(small)
            diff = ImageChops.difference(da, db).point(lambda v: 255 if v > 24 else 0)
            return diff.histogram()[255] / (small[0] * small[1]) > threshold
        except Exception:  # noqa: BLE001
            return False


__all__ = [
    "IMAGE_EXT", "OcrLine", "OcrUnavailable", "Screen", "available", "lines_from_image",
    "lines_from_png", "read_image", "read_scanned_pdf", "text_of",
]  # fmt: skip
