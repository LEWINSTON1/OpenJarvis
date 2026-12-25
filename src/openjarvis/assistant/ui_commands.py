"""Voice commands for buttons, fields and menu items in other programs.

    «нажми кнопку настройки»            «нажми вторую»  (after a list)
    «нажми загрузки в хроме»           «введи привет в поле поиск»
    «выбери вкладку звук»               «какие кнопки есть»

Mixed into CommandRouter. The window is the one named («в дискорде») or the
one in front (never Jarvis's own). Buttons that send, pay, publish or
delete are asked about every time; nothing presses Enter.
"""

from __future__ import annotations

import logging
import re
import time
from typing import List, Optional

from openjarvis.assistant.actions import ActionResult, Level
from openjarvis.assistant.ui_automation import (
    CLICKABLE,
    LISTED,
    SELECTABLE,
    TYPABLE,
    Element,
    UIBackend,
    best,
    default_backend,
    is_risky,
)
from openjarvis.assistant.windows import Window

logger = logging.getLogger(__name__)

JARVIS_TITLE = "J.A.R.V.I.S."


def original_case(text: str, lowered: str) -> str:
    """*lowered* (from the normalized utterance) with the user's own case."""
    if not lowered:
        return lowered
    pattern = re.escape(lowered).replace("е", "[её]").replace(r"\ ", r"\s+")
    m = re.search(pattern, text, re.I)
    return m.group(0) if m else lowered


class UICommands:
    def _ui_init(self, ui: Optional[UIBackend] = None, screen=None) -> None:
        self._ui = ui
        self._ui_loaded = ui is not None
        self._screen = screen
        self._screen_loaded = screen is not None
        self._screen_text = ""  # the last text read from a window
        self._ui_last: List[Element] = []  # «нажми вторую»
        self._ui_last_window: Optional[Window] = None

    @property
    def ui(self) -> Optional[UIBackend]:
        if not self._ui_loaded:
            self._ui = default_backend()
            self._ui_loaded = True
        return self._ui

    @property
    def screen(self):
        if not self._screen_loaded:
            from openjarvis.assistant import ocr

            self._screen = ocr.Screen() if ocr.available() else None
            self._screen_loaded = True
        return self._screen

    # -- which window --------------------------------------------------------------

    def _ui_app_window(self, app: str) -> Optional[Window]:
        """«в хроме», «в дискорде», «в стиме»: the program's open window."""
        tries = [app]
        for end in ("ом", "ем", "е", "у", "а", "ах"):
            if len(app) > len(end) + 3 and app.endswith(end):
                tries.append(app[: -len(end)])
        for name in tries:
            win = self._target_window(name)  # type: ignore[attr-defined]
            if win is not None:
                return win
        return None

    def _ui_split(self, name: str, app: Optional[str]):
        """«нажми сохранить в формате pdf»: «в формате pdf» is no program, so
        it is part of the button's name."""
        if app and self._ui_app_window(app) is None:
            return f"{name} в {app}".strip(), None
        return name, app

    def _ui_window(self, app: Optional[str]) -> Optional[Window]:
        if app:
            return self._ui_app_window(app)
        win = self._target_window(None)  # type: ignore[attr-defined]
        if win is not None:
            return win
        # Jarvis's own window is in front (the user just used it): take the
        # next visible program window, in the order Windows stacks them.
        for w in self.windows.windows():  # type: ignore[attr-defined]
            if w.title != JARVIS_TITLE and not w.minimized:
                return w
        return None

    def _ui_unavailable(self) -> Optional[ActionResult]:
        if self.ui is None:
            return ActionResult(
                False, "Управление кнопками программ работает только в Windows."
            )
        return None

    def _ui_find(
        self, query: str, app: Optional[str], kinds
    ) -> "tuple[Optional[Window], List[Element], List[Element]]":
        win = self._ui_window(app)
        if win is None:
            return None, [], []
        elements = self.ui.elements(win.handle)  # type: ignore[union-attr]
        return win, elements, best(elements, query, kinds)

    def _ui_not_found(
        self, win: Window, query: str, elements: List[Element], kinds
    ) -> str:
        names = []
        for el in elements:
            if el.kind in kinds and el.name and el.enabled and el.name not in names:
                names.append(el.name)
        where = f"в окне «{win.title}»"
        if not names:
            return (
                f"Не нашёл «{query}» {where}: эта программа не показывает Windows "
                "свои кнопки."
            )
        return f"Не нашёл «{query}» {where}. Есть: {', '.join(names[:8])}."

    # -- «нажми …» / «выбери …» ------------------------------------------------------

    def _do_ui_click(
        self,
        text: str,
        name: str = "",
        app: Optional[str] = None,
        index: Optional[int] = None,
        select: bool = False,
    ) -> ActionResult:
        off = self._ui_unavailable()
        if off is not None:
            return off
        kinds = SELECTABLE if select else CLICKABLE
        if index is not None:
            if not self._ui_last or not (1 <= index <= len(self._ui_last)):
                return ActionResult(
                    False, "Сначала спросите «какие кнопки есть», потом назовите номер."
                )
            el, win = self._ui_last[index - 1], self._ui_last_window
        else:
            name, app = self._ui_split(name, app)
            win, elements, found = self._ui_find(name, app, kinds)
            if win is None:
                return ActionResult(
                    False,
                    f"Не вижу окна «{app}»." if app else "Нет окна, где нажимать.",
                )
            if not found:
                # Not in what the program tells Windows (Steam, launchers,
                # web pages drawn as pictures): look for the words on screen.
                seen = self._ocr_click(text, name, win)
                if seen is not None:
                    return seen
                return ActionResult(
                    False, self._ui_not_found(win, name, elements, kinds)
                )
            el = found[0]
        if win is None:
            return ActionResult(False, "Не знаю, в каком окне нажимать.")
        if not el.enabled:
            return ActionResult(False, f"{el.label().capitalize()} сейчас неактивна.")
        level = Level.DANGEROUS if is_risky(el.name) else Level.SAFE
        ui = self.ui

        def go() -> ActionResult:
            before = ui.signature(win.handle)  # type: ignore[union-attr]
            old = (el.toggled, el.selected)
            method = ui.act(el, "select" if select else "click")  # type: ignore[union-attr]
            time.sleep(0.4)
            fresh = ui.refresh(el)  # type: ignore[union-attr]
            if (
                method == "toggle"
                and fresh.toggled is not None
                and fresh.toggled != old[0]
            ):
                state = "включён" if fresh.toggled else "выключен"
                return ActionResult(True, f"Готово: {el.label()} — {state}.")
            if method == "select" and fresh.selected:
                return ActionResult(True, f"Выбрал {el.label_acc()}.")
            try:
                changed = ui.signature(win.handle) != before  # type: ignore[union-attr]
            except Exception:  # noqa: BLE001 - the window closed: it did something
                changed = True
            if changed:
                return ActionResult(True, f"Нажал {el.label_acc()}.")
            return ActionResult(
                True,
                f"Нажал {el.label_acc()}, но в окне ничего заметно не изменилось.",
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "ui_select" if select else "ui_click",
            level,
            {"window": win.process, "element": el.name, "kind": el.kind},
            go,
        )

    # -- «введи … в поле …» ---------------------------------------------------------

    def _do_ui_type(
        self, text: str, value: str, field: str = "", app: Optional[str] = None
    ) -> ActionResult:
        off = self._ui_unavailable()
        if off is not None:
            return off
        value = " ".join(original_case(text, value).split())  # never Enter
        field, app = self._ui_split(field, app)
        win = self._ui_window(app)
        if win is None:
            return ActionResult(False, "Нет окна, куда вводить.")
        elements = self.ui.elements(win.handle)  # type: ignore[union-attr]
        fields = [e for e in elements if e.kind in TYPABLE]
        if field:
            found = best(fields, field)
            if not found:  # a field is often named by the label next to it
                found = (
                    [e for e in fields if not e.name][:1] if len(fields) == 1 else []
                )
        else:
            found = fields[:1]
        if not found:
            return ActionResult(
                False, self._ui_not_found(win, field or "поле", elements, TYPABLE)
            )
        el = found[0]
        if el.password:
            return ActionResult(False, "В поля паролей я не ввожу — введите сами.")
        ui = self.ui

        def go() -> ActionResult:
            method = ui.set_text(el, value)  # type: ignore[union-attr]
            time.sleep(0.3)
            fresh = ui.refresh(el)  # type: ignore[union-attr]
            label = f"поле «{el.name}»" if el.name else "поле"
            if fresh.value is not None and value in (fresh.value or ""):
                return ActionResult(True, f"Ввёл в {label}: {value}.")
            if method == "typed":
                return ActionResult(True, f"Напечатал в {label}: {value}.")
            return ActionResult(False, f"Ввёл, но в {label} этого текста не видно.")

        return self._run(  # type: ignore[attr-defined]
            text,
            "ui_type",
            Level.SAFE,
            {"window": win.process, "field": el.name, "chars": len(value)},
            go,
        )

    # -- «какие кнопки есть» ----------------------------------------------------------

    def _do_ui_list(self, text: str, app: Optional[str] = None) -> str:
        if self.ui is None:
            return "Управление кнопками программ работает только в Windows."
        win = self._ui_window(app)
        if win is None:
            return f"Не вижу окна «{app}»." if app else "Нет открытых окон."
        shown: List[Element] = []
        for el in self.ui.elements(win.handle):
            if el.kind not in LISTED or not el.enabled:
                continue
            if not el.name and el.kind not in TYPABLE:
                continue
            if any(s.name == el.name and s.kind == el.kind for s in shown):
                continue
            shown.append(el)
            if len(shown) >= 12:
                break
        self._ui_last, self._ui_last_window = shown, win
        if not shown:
            return (
                f"Окно «{win.title}» не показывает Windows своих кнопок "
                "(так делают игры и некоторые программы)."
            )
        items = [
            f"{i}. {e.label() if e.name else e.kind_ru}" for i, e in enumerate(shown, 1)
        ]
        return (
            f"В окне «{win.title}»: "
            + "; ".join(items)
            + ". Скажите «нажми …» или номер."
        )

    # -- the screen (OCR) -----------------------------------------------------------

    def _ui_front(self, win: Window) -> bool:
        """Bring *win* in front: a click by position must land on it."""
        if self.windows.foreground() == win.handle:  # type: ignore[attr-defined]
            return True
        self.windows.activate(win)  # type: ignore[attr-defined]
        time.sleep(0.3)
        return self.windows.foreground() == win.handle  # type: ignore[attr-defined]

    def _ocr_click(self, text: str, name: str, win: Window) -> Optional[ActionResult]:
        screen = self.screen
        if screen is None or win.minimized:
            return None
        try:
            image, (ox, oy) = screen.capture(win.handle)
            lines = screen.lines(image) if image is not None else []
        except Exception:  # noqa: BLE001 - OCR missing or the window went away
            logger.debug("OCR of the window failed", exc_info=True)
            return None
        n = max(1, len(name.split()))
        spans = [
            Element(words, "Text", rect=box)
            for line in lines
            for size in {n, n + 1}
            for words, box in line.spans(size)
        ]
        found = best(spans, name)
        if not found:
            return None
        hit = found[0]
        left, top, right, bottom = hit.rect
        x, y = ox + (left + right) // 2, oy + (top + bottom) // 2
        level = Level.DANGEROUS if is_risky(hit.name) else Level.SAFE

        def go() -> ActionResult:
            if not self._ui_front(win):
                return ActionResult(
                    False,
                    f"Нашёл «{hit.name}» на экране, но окно «{win.title}» не удаётся "
                    "вывести вперёд — мышью нажимать не стану.",
                )
            if screen.window_at(x, y) != win.handle:
                return ActionResult(
                    False,
                    f"«{hit.name}» закрыто другим окном — мышью нажимать не стану.",
                )
            before, _ = screen.capture(win.handle)
            screen.click(x, y)
            time.sleep(0.7)
            after, _ = screen.capture(win.handle)
            if screen.changed(before, after):
                return ActionResult(
                    True, f"Нажал «{hit.name}» (нашёл надпись на экране)."
                )
            return ActionResult(
                True,
                f"Нажал «{hit.name}» на экране, но в окне ничего не изменилось.",
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "ui_click_screen",
            level,
            {"window": win.process, "element": hit.name, "x": x, "y": y},
            go,
        )

    def _do_screen_text(self, text: str, app: Optional[str] = None) -> ActionResult:
        """«что написано на экране»: OCR of the window in front, when asked."""
        screen = self.screen
        if screen is None:
            return ActionResult(False, "Распознавание текста есть только в Windows.")
        win = self._ui_window(app)
        if win is None:
            return ActionResult(False, f"Не вижу окна «{app}»." if app else "Нет окна.")
        if win.minimized:
            return ActionResult(False, f"Окно «{win.title}» свёрнуто.")

        def go() -> ActionResult:
            image, _ = screen.capture(win.handle)
            if image is None:
                return ActionResult(
                    False,
                    "Не получилось снять окно: экран заблокирован или выключен.",
                )
            words = " ".join(line.text for line in screen.lines(image))
            self._screen_text = words
            if not words.strip():
                return ActionResult(False, f"В окне «{win.title}» не нашёл текста.")
            short = words if len(words) <= 700 else words[:700].rsplit(" ", 1)[0] + "…"
            return ActionResult(True, f"В окне «{win.title}»: {short}")

        return self._run(  # type: ignore[attr-defined]
            text, "screen_text", Level.SAFE, {"window": win.process}, go
        )

    def _do_image_text(self, text: str, query: str) -> ActionResult:
        """«прочитай текст с картинки чек»: OCR of a picture file."""
        from openjarvis.assistant import documents as docs

        files = [
            f
            for f in self._search(query)  # type: ignore[attr-defined]
            if f.suffix.lower() in docs.IMAGE_EXT
        ]
        if not files:
            return ActionResult(False, f"Не нашёл картинки с «{query}» в названии.")
        path = files[0]
        self._last_files = files  # type: ignore[attr-defined]

        def go() -> ActionResult:
            try:
                body = docs.read_document(path)
            except docs.UnsupportedDocument as exc:
                return ActionResult(False, f"{path.name}: {exc}.")
            body = " ".join(body.split("]", 1)[-1].split())
            short = body if len(body) <= 700 else body[:700].rsplit(" ", 1)[0] + "…"
            return ActionResult(True, f"На картинке {path.name}: {short}")

        return self._run(  # type: ignore[attr-defined]
            text, "image_text", Level.SAFE, {"path": str(path)}, go
        )


__all__ = ["UICommands", "original_case"]
