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
    def _ui_init(self, ui: Optional[UIBackend] = None) -> None:
        self._ui = ui
        self._ui_loaded = ui is not None
        self._ui_last: List[Element] = []  # «нажми вторую»
        self._ui_last_window: Optional[Window] = None

    @property
    def ui(self) -> Optional[UIBackend]:
        if not self._ui_loaded:
            self._ui = default_backend()
            self._ui_loaded = True
        return self._ui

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


__all__ = ["UICommands", "original_case"]
