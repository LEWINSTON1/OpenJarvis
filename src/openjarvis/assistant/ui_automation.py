"""Buttons, fields and menu items inside other programs (Windows UI Automation).

UI Automation is the accessibility interface of Windows: every normal
program describes its buttons, fields, tabs and menu items to it (that is
how screen readers work). Jarvis reads that description, finds the element
whose name matches what was said, and uses the element's own action
(Invoke, Toggle, Select, Value) — not a blind mouse click. Only when an
element has no such action is it clicked at its centre.

Every action is checked afterwards: a toggle's state, a field's value, or
whether anything in the window changed. Password fields are never typed
into.
"""

from __future__ import annotations

import difflib
import logging
import re
import sys
import time
from dataclasses import dataclass, field
from typing import Any, Iterable, List, Optional, Sequence, Tuple

logger = logging.getLogger(__name__)

# What each verb may act on.
CLICKABLE = (
    "Button", "SplitButton", "MenuItem", "Hyperlink", "TabItem", "ListItem",
    "CheckBox", "RadioButton", "TreeItem", "MenuBar", "Image", "Text",
)  # fmt: skip
TYPABLE = ("Edit", "ComboBox", "Document")
SELECTABLE = (
    "ListItem", "TabItem", "MenuItem", "RadioButton", "CheckBox", "TreeItem",
    "ComboBox", "DataItem", "Button",
)  # fmt: skip
LISTED = ("Button", "SplitButton", "MenuItem", "Hyperlink", "TabItem", "CheckBox",
          "RadioButton", "Edit", "ComboBox", "ListItem")  # fmt: skip

KIND_RU = {
    "Button": "кнопка", "SplitButton": "кнопка", "MenuItem": "пункт меню",
    "Hyperlink": "ссылка", "TabItem": "вкладка", "ListItem": "пункт списка",
    "CheckBox": "флажок", "RadioButton": "переключатель", "TreeItem": "пункт",
    "Edit": "поле", "ComboBox": "список", "Document": "поле", "Text": "надпись",
    "Image": "значок", "DataItem": "строка", "MenuBar": "меню",
}  # fmt: skip

KIND_RU_ACC = dict(
    KIND_RU,
    Button="кнопку", SplitButton="кнопку", Hyperlink="ссылку", TabItem="вкладку",
    Text="надпись", DataItem="строку",
)  # fmt: skip

# Buttons that send, pay, publish or delete: asked about every time.
RISKY = re.compile(
    r"(удал|сотр|очист|отправ|опублик|публик|оплат|купить|покуп|заказ|перевест|"
    r"перевод|подтверд|выйти|выход из|выключ|перезагр|форматир|сброс|"
    r"delete|remove|erase|send|post|publish|pay|buy|purchase|order|checkout|"
    r"confirm|transfer|sign out|log out|logout|uninstall|format|reset|shut)",
    re.I,
)


@dataclass
class Element:
    name: str
    kind: str  # "Button", "Edit", ...
    ref: Any = None  # the backend's own object
    enabled: bool = True
    password: bool = False
    value: Optional[str] = None
    toggled: Optional[bool] = None
    selected: Optional[bool] = None
    rect: Tuple[int, int, int, int] = (0, 0, 0, 0)
    extra: dict = field(default_factory=dict)

    def label_acc(self) -> str:
        """«нажал кнопку «Выбрать»», «выбрал вкладку «Звук»»."""
        kind = KIND_RU_ACC.get(self.kind, "элемент")
        return f"{kind} «{self.name}»" if self.name else kind

    @property
    def kind_ru(self) -> str:
        return KIND_RU.get(self.kind, "элемент")

    def label(self) -> str:
        return f"{self.kind_ru} «{self.name}»"


def _norm(text: str) -> str:
    t = (text or "").lower().replace("ё", "е")
    t = re.sub(r"[^\w\s+#.@-]", " ", t)  # drop icons such as ◉ ▦ ♫
    return " ".join(t.split())


_ENDINGS = (
    "ами", "ями", "ого", "его", "ому", "ему", "ой", "ей", "ую", "юю",
    "ом", "ем", "ах", "ях", "у", "ю", "е", "а", "я", "ы", "и", "ь",
)  # fmt: skip


def _stem(word: str) -> str:
    """«кнопку настройки» ~ «Настройки», «вкладке загрузки» ~ «Загрузки»."""
    for end in _ENDINGS:
        if len(word) > len(end) + 2 and word.endswith(end):
            return word[: -len(end)]
    return word


def _stems(text: str) -> List[str]:
    return [_stem(w) for w in _norm(text).split()]


def score(name: str, query: str) -> float:
    """How well an element's name matches what was said (0 … 1)."""
    n, q = _norm(name), _norm(query)
    if not n or not q:
        return 0.0
    if n == q:
        return 1.0
    ns, qs = _stems(n), _stems(q)
    if ns == qs:
        return 0.97
    if n.startswith(q + " ") or n.startswith(q):
        return 0.9 if len(q) >= 3 else 0.0
    joined = " ".join(ns)
    if all(s in joined for s in qs) and len(q) >= 3:
        # every spoken word is in the name: «настройки» in «Настройки звука»
        return 0.8 - 0.1 * min(3, max(0, len(ns) - len(qs))) / 3
    ratio = difflib.SequenceMatcher(None, " ".join(qs), joined).ratio()
    return ratio * 0.85 if ratio >= 0.8 else 0.0


def best(
    elements: Sequence[Element], query: str, kinds: Iterable[str] = ()
) -> List[Element]:
    """Elements whose names match *query*, best first (disabled ones last)."""
    kinds = tuple(kinds)
    scored = []
    seen = set()
    for i, el in enumerate(elements):
        if kinds and el.kind not in kinds:
            continue
        s = score(el.name, query)
        if s <= 0:
            continue
        key = (el.name, el.kind, el.rect)
        if key in seen:
            continue
        seen.add(key)
        # prefer enabled, then real controls over plain text, then document order
        order = s + (0.05 if el.enabled else -0.3) - (0.05 if el.kind == "Text" else 0)
        scored.append((-order, i, el))
    scored.sort(key=lambda t: (t[0], t[1]))
    return [el for _, _, el in scored]


def is_risky(name: str) -> bool:
    return bool(RISKY.search(name or ""))


# -- the real backend (Windows) -------------------------------------------------------


class UIBackend:
    """Reads and operates the elements of one top-level window."""

    def elements(self, handle: int, limit: int = 4000) -> List[Element]:
        raise NotImplementedError

    def act(self, el: Element, how: str = "click") -> str:
        """Invoke / toggle / select / expand *el*; returns the method used."""
        raise NotImplementedError

    def set_text(self, el: Element, text: str) -> str:
        raise NotImplementedError

    def refresh(self, el: Element) -> Element:
        """The element read again (value, toggle state, ...)."""
        return el

    def signature(self, handle: int) -> Tuple:
        """A cheap fingerprint of the window, to see whether an action did
        anything."""
        return tuple((e.kind, e.name, e.value, e.toggled, e.selected)
                     for e in self.elements(handle, limit=600))  # fmt: skip


class UIAutomationBackend(UIBackend):  # pragma: no cover - needs Windows
    def __init__(self) -> None:
        import uiautomation as auto

        self.auto = auto
        auto.SetGlobalSearchTimeout(1.5)

    def _el(self, c) -> Element:
        auto = self.auto
        kind = (c.ControlTypeName or "").removesuffix("Control")
        value = toggled = selected = None
        try:
            if kind in TYPABLE:
                vp = c.GetPattern(auto.PatternId.ValuePattern)
                if vp is not None:
                    value = vp.Value
            tp = c.GetPattern(auto.PatternId.TogglePattern)
            if tp is not None:
                toggled = tp.ToggleState == auto.ToggleState.On
            sp = c.GetPattern(auto.PatternId.SelectionItemPattern)
            if sp is not None:
                selected = bool(sp.IsSelected)
        except Exception:  # noqa: BLE001 - some programs answer badly
            pass
        try:
            r = c.BoundingRectangle
            rect = (r.left, r.top, r.right, r.bottom)
        except Exception:  # noqa: BLE001
            rect = (0, 0, 0, 0)
        return Element(
            name=(c.Name or "").strip(),
            kind=kind,
            ref=c,
            enabled=bool(c.IsEnabled),
            password=bool(getattr(c, "IsPassword", False)),
            value=value,
            toggled=toggled,
            selected=selected,
            rect=rect,
            extra={"auto_id": c.AutomationId or ""},
        )

    def elements(self, handle: int, limit: int = 4000) -> List[Element]:
        auto = self.auto
        root = auto.ControlFromHandle(handle)
        if root is None:
            return []
        out: List[Element] = []
        start = time.monotonic()
        for c, _depth in auto.WalkControl(root, maxDepth=25):
            try:
                if c.IsOffscreen and c.ControlTypeName != "EditControl":
                    continue
                el = self._el(c)
            except Exception:  # noqa: BLE001
                continue
            if el.name or el.kind in TYPABLE:
                out.append(el)
            if len(out) >= limit or time.monotonic() - start > 6:
                break
        return out

    def act(self, el: Element, how: str = "click") -> str:
        auto, c = self.auto, el.ref
        order = {
            "click": ("invoke", "toggle", "select", "expand", "mouse"),
            "select": ("select", "toggle", "invoke", "expand", "mouse"),
        }[how]
        for method in order:
            try:
                if method == "invoke":
                    p = c.GetPattern(auto.PatternId.InvokePattern)
                    if p is not None:
                        p.Invoke()
                        return method
                elif method == "toggle":
                    p = c.GetPattern(auto.PatternId.TogglePattern)
                    if p is not None:
                        p.Toggle()
                        return method
                elif method == "select":
                    p = c.GetPattern(auto.PatternId.SelectionItemPattern)
                    if p is not None:
                        p.Select()
                        return method
                elif method == "expand":
                    p = c.GetPattern(auto.PatternId.ExpandCollapsePattern)
                    if p is not None:
                        p.Expand()
                        return method
                elif method == "mouse":
                    left, top, right, bottom = el.rect
                    if right > left and bottom > top:
                        c.Click(simulateMove=False)
                        return method
            except Exception:  # noqa: BLE001 - try the next way
                logger.debug("UIA %s failed on %s", method, el.name, exc_info=True)
        raise RuntimeError("у элемента нет действия, и на экране его не видно")

    def set_text(self, el: Element, text: str) -> str:
        auto, c = self.auto, el.ref
        try:
            p = c.GetPattern(auto.PatternId.ValuePattern)
            if p is not None and not p.IsReadOnly:
                p.SetValue(text)
                return "value"
        except Exception:  # noqa: BLE001
            logger.debug("SetValue failed", exc_info=True)
        # Rich editors (chats, browsers) take no value: focus and type it.
        c.SetFocus()
        time.sleep(0.15)
        from openjarvis.assistant.knowledge_commands import _send_text

        if not _send_text(text):
            raise RuntimeError("Windows не дала напечатать в это поле")
        return "typed"

    def refresh(self, el: Element) -> Element:
        try:
            fresh = self._el(el.ref)
            fresh.extra.update(el.extra)
            return fresh
        except Exception:  # noqa: BLE001
            return el


def default_backend() -> Optional[UIBackend]:
    if sys.platform != "win32":
        return None
    try:
        return UIAutomationBackend()
    except Exception:  # noqa: BLE001 - the package is missing
        logger.info("UI Automation is not available", exc_info=True)
        return None


__all__ = [
    "Element", "UIBackend", "UIAutomationBackend", "default_backend", "best",
    "score", "is_risky", "CLICKABLE", "TYPABLE", "SELECTABLE", "LISTED",
]  # fmt: skip
