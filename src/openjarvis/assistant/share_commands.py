"""«Перекинь мне отчёт»: the Reels report as a file, on the clipboard, and on
request in your own Telegram «Избранное».

Nothing goes to anyone else: Saved Messages are seen only by you, and even
that is asked first.
"""

from __future__ import annotations

import logging
import os
import sys
from datetime import timedelta
from pathlib import Path

from openjarvis.assistant.actions import ActionResult, Level

logger = logging.getLogger(__name__)


def set_clipboard(text: str) -> bool:
    """Unicode text onto the Windows clipboard; never raises."""
    if sys.platform != "win32":
        return False
    try:
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.windll.user32
        kernel32 = ctypes.windll.kernel32
        kernel32.GlobalAlloc.restype = wintypes.HGLOBAL
        kernel32.GlobalLock.restype = wintypes.LPVOID
        kernel32.GlobalLock.argtypes = [wintypes.HGLOBAL]
        kernel32.GlobalUnlock.argtypes = [wintypes.HGLOBAL]
        user32.SetClipboardData.argtypes = [wintypes.UINT, wintypes.HANDLE]
        data = text.encode("utf-16-le") + b"\x00\x00"
        if not user32.OpenClipboard(None):
            return False
        try:
            user32.EmptyClipboard()
            handle = kernel32.GlobalAlloc(0x0002, len(data))  # GMEM_MOVEABLE
            pointer = kernel32.GlobalLock(handle)
            ctypes.memmove(pointer, data, len(data))
            kernel32.GlobalUnlock(handle)
            return bool(user32.SetClipboardData(13, handle))  # CF_UNICODETEXT
        finally:
            user32.CloseClipboard()
    except Exception:  # noqa: BLE001
        logger.debug("Clipboard failed", exc_info=True)
        return False


class ShareCommands:
    """Mixin for :class:`CommandRouter`."""

    def _reports_folder(self) -> Path:
        from openjarvis.assistant.knowledge_commands import REPORTS_DIR
        from openjarvis.assistant.system import known_folder

        folder = known_folder("documents").joinpath(*REPORTS_DIR)
        folder.mkdir(parents=True, exist_ok=True)
        return folder

    def _reels_text(self, when: str):
        try:
            from openjarvis.assistant.reels import ReelsClient, ReelsUnavailable
        except ImportError:
            return None, "Отчёты Reels недоступны: нет связи с Reels Autopilot."
        client = getattr(self, "reels_client", None) or ReelsClient()
        day = self._now().date() - timedelta(days=1 if when == "вчера" else 0)
        try:
            rep = client.report(day, refresh=True)
        except ReelsUnavailable as exc:
            return None, f"Не могу получить отчёт Reels: {exc}."
        text = (rep.text or rep.spoken or "").strip()
        if not text:
            return None, "Отчёт Reels пустой: за этот день данных нет."
        return (day, text), None

    def _do_report_send(self, text: str, when: str = "сегодня", telegram: bool = False):
        got, problem = self._reels_text(when)
        if got is None:
            return ActionResult(False, problem or "Отчёт не получился.")
        day, report = got
        path = self._reports_folder() / f"Reels {day.isoformat()}.txt"
        path.write_text(report + "\n", encoding="utf-8")
        copied = set_clipboard(report)
        if not telegram:
            try:
                if sys.platform == "win32":
                    os.startfile(str(path))  # type: ignore[attr-defined]
            except OSError:
                logger.debug("Could not open the report", exc_info=True)
            parts = [f"Готово, сэр. Отчёт Reels за {when} открыл"]
            parts.append("и скопировал: можно вставить куда угодно" if copied else "")
            message = " ".join(p for p in parts if p) + "."
            tg = getattr(self, "telegram", None)
            if tg is not None and getattr(tg, "connected", False):
                message += " Скажите «перекинь отчёт в телеграм», пришлю в «Избранное»."
            return ActionResult(True, message)
        tg = getattr(self, "telegram", None)
        if tg is None or not getattr(tg, "connected", False):
            return ActionResult(
                False,
                f"Telegram не подключён. Отчёт сохранён в {path.parent} и скопирован.",
            )

        def go() -> ActionResult:
            tg.send_saved(report)
            return ActionResult(True, "Отчёт в вашем «Избранном» Telegram.")

        return self._run(
            text,
            "telegram.send_saved",
            Level.CONFIRM,
            {"what": f"отчёт Reels за {when}"},
            go,
            question="Отправить отчёт Reels в ваше «Избранное» Telegram?",
        )


__all__ = ["ShareCommands", "set_clipboard"]
