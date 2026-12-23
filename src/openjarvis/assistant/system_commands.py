"""Stage 6: Windows controls by voice — brightness, screenshots, moving and
renaming files (with «отмени»), the Recycle Bin, network and disk checks.

Mixed into CommandRouter.
"""

from __future__ import annotations

import logging
import re
import shutil
from pathlib import Path
from typing import Callable, List, Optional, Tuple

from openjarvis.assistant import system_tools as st
from openjarvis.assistant.actions import ActionResult, Level
from openjarvis.assistant.system import known_folder

logger = logging.getLogger(__name__)

_BAD_NAME = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


class SystemCommands:
    def _sys_init(
        self,
        brightness: Optional[st.Brightness] = None,
        recycle_bin: Optional[st.RecycleBin] = None,
        network: Optional[Callable[[], st.NetworkReport]] = None,
        disk: Optional[Callable[[], st.DiskReport]] = None,
        screenshot: Optional[Callable[..., Path]] = None,
        clean_temp: Optional[Callable[[], Tuple[int, int, int]]] = None,
    ) -> None:
        self.brightness = brightness or st.Brightness()
        self.recycle_bin = recycle_bin or st.RecycleBin()
        self._network = network or st.network_report
        self._disk = disk or st.analyze_disk
        self._screenshot = screenshot or st.take_screenshot
        self._clean_temp = clean_temp or st.clean_temp
        # (description, undo function) of reversible actions, newest last.
        self._undo: List[Tuple[str, Callable[[], str]]] = []

    # -- brightness ------------------------------------------------------------------

    def _do_brightness_set(self, text: str, percent: int) -> ActionResult:
        def go() -> ActionResult:
            level = self.brightness.set(percent)
            if level is None:
                return ActionResult(
                    False,
                    "Яркость этого экрана Windows менять не даёт: так можно только "
                    "со встроенным экраном ноутбука. На мониторе — кнопками на нём.",
                )
            return ActionResult(True, f"Яркость {level}%.")

        return self._run(text, "brightness", Level.SAFE, {"percent": percent}, go)  # type: ignore[attr-defined]

    def _do_brightness_change(self, text: str, delta: int) -> ActionResult:
        current = self.brightness.get()
        if current is None:
            return self._do_brightness_set(text, 50 + delta)
        return self._do_brightness_set(text, current + delta)

    def _do_brightness_get(self, text: str) -> str:
        level = self.brightness.get()
        if level is None:
            return "Яркость этого экрана мне не видна (не встроенный экран ноутбука)."
        return f"Яркость {level}%."

    # -- screenshots -----------------------------------------------------------------

    def _do_screenshot(self, text: str, window: bool = False) -> ActionResult:
        def go() -> ActionResult:
            bbox = None
            label = "экрана"
            if window:
                win = self._target_window(None)  # type: ignore[attr-defined]
                if win is None:
                    return ActionResult(False, "Не вижу активного окна для скриншота.")
                bbox = st.window_rect(win.handle)
                label = f"окна «{win.title}»"
            path = self._screenshot(bbox=bbox)
            self._last_files = [path]  # type: ignore[attr-defined]
            return ActionResult(
                True,
                f"Скриншот {label} сохранён: {path.name} в папке «{path.parent.name}». "
                "Скажите «открой первый», чтобы посмотреть.",
            )

        return self._run(text, "screenshot", Level.SAFE, {"window": window}, go)  # type: ignore[attr-defined]

    # -- moving and renaming (reversible) --------------------------------------------

    def _destination(self, where: str) -> Optional[Path]:
        from openjarvis.assistant.intents import FOLDER_WORDS

        key = FOLDER_WORDS.get(where.strip().lower())
        if key:
            return known_folder(key)
        return _find_folder(where, self._roots())  # type: ignore[attr-defined]

    def _do_move_file(self, text: str, query: str, where: str) -> ActionResult:
        files = self._search(query)  # type: ignore[attr-defined]
        if not files:
            return ActionResult(False, f"Не нашёл файлов с «{query}» в названии.")
        source = files[0]
        folder = self._destination(where)
        if folder is None:
            return ActionResult(False, f"Не нашёл папку «{where}».")
        target = folder / source.name
        if target.exists():
            return ActionResult(
                False, f"В папке «{folder.name}» уже есть {source.name}."
            )

        def go() -> ActionResult:
            shutil.move(str(source), str(target))
            self._remember_undo(
                f"перемещение {source.name}",
                lambda: _move_back(target, source),
            )
            return ActionResult(
                True,
                f"Переместил {source.name} в «{folder.name}». "
                "Скажите «отмени», чтобы вернуть.",
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "move_file",
            Level.CONFIRM,
            {"from": str(source), "to": str(target)},
            go,
            question=(
                f"Переместить {source.name} из «{source.parent.name}» "
                f"в «{folder.name}»? "
                "Да, нет или всегда?"
            ),
        )

    def _do_rename_file(self, text: str, query: str, new_name: str) -> ActionResult:
        files = self._search(query)  # type: ignore[attr-defined]
        if not files:
            return ActionResult(False, f"Не нашёл файлов с «{query}» в названии.")
        source = files[0]
        clean = _BAD_NAME.sub("", new_name).strip().strip(".")
        if not clean:
            return ActionResult(False, "Такое имя файла не подходит.")
        if source.suffix and not Path(clean).suffix:
            clean += source.suffix  # «переименуй отчёт в итог» keeps .docx
        target = source.with_name(clean)
        if target.exists():
            return ActionResult(False, f"Файл {clean} уже есть в этой папке.")

        def go() -> ActionResult:
            source.rename(target)
            self._remember_undo(
                f"переименование в {clean}", lambda: _move_back(target, source)
            )
            return ActionResult(
                True,
                f"Переименовал {source.name} в {clean}. "
                "Скажите «отмени», чтобы вернуть.",
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "rename_file",
            Level.CONFIRM,
            {"from": str(source), "to": str(target)},
            go,
            question=f"Переименовать {source.name} в {clean}? Да, нет или всегда?",
        )

    def _remember_undo(self, what: str, fn: Callable[[], str]) -> None:
        self._undo.append((what, fn))
        del self._undo[:-20]

    def _do_undo(self, text: str) -> ActionResult:
        if not self._undo:
            return ActionResult(
                False,
                "Отменять нечего: я помню только перемещение и переименование файлов. "
                "Удалённое лежит в Корзине — его можно восстановить оттуда.",
            )
        what, fn = self._undo[-1]

        def go() -> ActionResult:
            message = fn()
            self._undo.pop()
            return ActionResult(True, message)

        return self._run(text, "undo", Level.SAFE, {"what": what}, go)  # type: ignore[attr-defined]

    # -- Recycle Bin -------------------------------------------------------------------

    def _do_empty_recycle_bin(self, text: str) -> ActionResult:
        info = self.recycle_bin.info()
        if info is not None and info[0] == 0:
            return ActionResult(True, "Корзина уже пуста.")
        size = f" ({info[0]} шт., {st.human_size(info[1])})" if info else ""

        def go() -> ActionResult:
            if not self.recycle_bin.empty():
                return ActionResult(False, "Windows не дала очистить Корзину.")
            after = self.recycle_bin.info()
            if after and after[0]:
                return ActionResult(False, f"В Корзине осталось {after[0]} файлов.")
            return ActionResult(
                True,
                "Корзина очищена"
                + (f", освободил {st.human_size(info[1])}." if info else "."),
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "empty_recycle_bin",
            Level.DANGEROUS,
            {"items": info[0] if info else None},
            go,
            question=f"Очистить Корзину{size}? Файлы удалятся навсегда. Да или нет?",
        )

    # -- checks ------------------------------------------------------------------------

    def _do_network_check(self, text: str) -> str:
        return st.describe_network(self._network())

    def _do_disk_check(self, text: str) -> str:
        report = self._disk()
        self._last_disk = report
        return st.describe_disk(report)

    def _do_clean_temp(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            deleted, freed, skipped = self._clean_temp()
            msg = (
                f"Удалил временных файлов: {deleted}, освободил {st.human_size(freed)}."
            )
            if skipped:
                msg += f" {skipped} заняты программами — их оставил."
            return ActionResult(True, msg)

        return self._run(  # type: ignore[attr-defined]
            text,
            "clean_temp",
            Level.DANGEROUS,
            {},
            go,
            question=(
                "Удалить временные файлы старше суток из папки TEMP? Ваши документы "
                "это не затронет. Да или нет?"
            ),
        )


def _find_folder(name: str, roots, max_depth: int = 4) -> Optional[Path]:
    """A folder by its spoken name («отчеты» finds «Отчёты»)."""
    import os

    from openjarvis.tools import _windows_apps as wa

    want = wa.normalize(name)
    if not want:
        return None
    for root in roots:
        root = Path(root)
        if not root.is_dir():
            continue
        base = len(root.parts)
        for dirpath, dirnames, _files in os.walk(root):
            if len(Path(dirpath).parts) - base >= max_depth:
                dirnames[:] = []
            dirnames[:] = [d for d in dirnames if not d.startswith((".", "$"))]
            for d in dirnames:
                if wa.normalize(d) == want:
                    return Path(dirpath) / d
    return None


def _move_back(now: Path, original: Path) -> str:
    if original.exists():
        return f"Вернуть не могу: на старом месте уже есть {original.name}."
    if not now.exists():
        return f"Вернуть не могу: {now.name} уже нет там, куда я его положил."
    shutil.move(str(now), str(original))
    return f"Вернул {original.name} в «{original.parent.name}»."


__all__ = ["SystemCommands"]
