"""Buttons, fields and menu items inside other programs (UI Automation)."""

from __future__ import annotations

from pathlib import Path
from typing import Dict, List

from openjarvis.assistant import intents as it
from openjarvis.assistant.ui_automation import Element, UIBackend, best, is_risky, score
from openjarvis.assistant.ui_commands import original_case

from .test_stage5_windows import env as win_env


class FakeUI(UIBackend):
    """Elements per window handle; actions change them like a program would."""

    def __init__(self, per_window: Dict[int, List[Element]]) -> None:
        self.per_window = per_window
        self.done: List[str] = []
        self.no_effect = False

    def elements(self, handle: int, limit: int = 4000) -> List[Element]:
        return list(self.per_window.get(handle, []))

    def act(self, el: Element, how: str = "click") -> str:
        self.done.append(f"{how}:{el.name}")
        if self.no_effect:
            return "invoke"
        if el.kind == "CheckBox":
            el.toggled = not el.toggled
            return "toggle"
        if how == "select" and el.kind in ("TabItem", "ListItem"):
            el.selected = True
            return "select"
        el.extra["clicks"] = el.extra.get("clicks", 0) + 1
        el.value = f"clicked {el.extra['clicks']}"  # the window changed
        return "invoke"

    def set_text(self, el: Element, text: str) -> str:
        self.done.append(f"type:{el.name}:{text}")
        el.value = text
        return "value"

    def refresh(self, el: Element) -> Element:
        return el


def chrome() -> List[Element]:
    return [
        Element("◉ Главная", "Button"),
        Element("Загрузки", "Button"),
        Element("Настройки звука", "TabItem", selected=False),
        Element("Адресная строка и строка поиска", "Edit", value=""),
        Element("Пароль", "Edit", password=True, value=""),
        Element("Запомнить меня", "CheckBox", toggled=False),
        Element("Удалить историю", "Button"),
        Element("Отправить", "Button", enabled=False),
    ]


def env(tmp_path: Path, answers=None, front: int = 1):
    e = win_env(tmp_path, answers, front=front)
    e.ui = FakeUI({1: chrome(), 2: [Element("Сообщение", "Edit", value="")]})
    e.router._ui_init(e.ui)
    return e


# -- matching ----------------------------------------------------------------------


def test_names_match_the_way_people_say_them() -> None:
    assert score("◉ Главная", "главная") == 1.0
    assert score("Загрузки", "загрузку") > 0.9  # inflected
    assert score("Настройки звука", "настройки") > 0.6
    assert score("Отправить", "настройки") == 0
    assert score("Ок", "о") == 0  # one letter matches nothing
    els = [Element("Настройки", "Text"), Element("Настройки", "Button")]
    assert best(els, "настройки")[0].kind == "Button"  # a real control first
    off = [
        Element("Сохранить", "Button", enabled=False),
        Element("Сохранить как", "Button"),
    ]
    assert best(off, "сохранить")[0].name == "Сохранить как"


def test_risky_buttons() -> None:
    for name in ("Удалить", "Отправить", "Оплатить заказ", "Купить", "Send", "Publish"):
        assert is_risky(name), name
    for name in ("Загрузки", "Настройки", "Главная", "Поиск"):
        assert not is_risky(name), name


def test_phrases() -> None:
    cases = {
        "нажми кнопку загрузки": ("ui_click", {"name": "загрузки", "app": None}),
        "нажми главная в хроме": ("ui_click", {"name": "главная", "app": "хроме"}),
        "нажми вторую": ("ui_click", {"index": 2}),
        "выбери третий пункт": ("ui_click", {"index": 3}),
        "какие кнопки есть": ("ui_list", {"app": None}),
        "что можно нажать в дискорде": ("ui_list", {"app": "дискорде"}),
        "нажми на паузу": ("media", {"command": "play_pause"}),
    }
    for text, (name, args) in cases.items():
        intent = it.parse(text)
        assert intent is not None and intent.name == name, text
        assert intent.args == args, text
    typed = it.parse("введи котики в поиск в хроме")
    assert typed.name == "ui_type" and typed.args["field"] == "поиск"
    assert typed.args["app"] == "хроме"
    assert it.parse("напечатай привет").name == "type_text"  # unchanged
    assert it.parse("напиши маме в телеграме привет").name == "tg_reply"


def test_original_case_is_kept() -> None:
    assert (
        original_case("Джарвис, введи Привет Мир в поле поиск", "привет мир")
        == "Привет Мир"
    )


# -- actions -----------------------------------------------------------------------


def test_click_in_the_window_in_front(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("нажми кнопку загрузки")
    assert e.ui.done == ["click:Загрузки"] and "Нажал кнопку «Загрузки»" in reply
    assert e.router.last_success


def test_click_in_a_named_program(tmp_path: Path) -> None:
    e = env(tmp_path, front=3)  # Word is in front
    e.router.handle("нажми главная в хроме")
    assert e.ui.done == ["click:◉ Главная"]


def test_jarvis_window_in_front_means_the_next_window(tmp_path: Path) -> None:
    e = env(tmp_path, front=4)
    e.router.handle("нажми загрузки")
    assert e.ui.done == ["click:Загрузки"]


def test_toggle_and_tab_are_checked(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "включён" in e.router.handle("поставь галочку запомнить меня")
    assert "Выбрал вкладку «Настройки звука»" in e.router.handle(
        "выбери вкладку настройки звука"
    )


def test_no_visible_effect_is_said(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.ui.no_effect = True
    assert "ничего заметно не изменилось" in e.router.handle("нажми загрузки")


def test_risky_button_asks_every_time(tmp_path: Path) -> None:
    e = env(tmp_path, answers=["нет"])
    e.router.handle("нажми удалить историю")
    assert e.ui.done == [] and e.asked
    e = env(tmp_path / "2", answers=["да"])
    e.router.handle("нажми удалить историю")
    assert e.ui.done == ["click:Удалить историю"]


def test_disabled_and_missing(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "неактивна" in e.router.handle("нажми отправить")
    reply = e.router.handle("нажми кнопку настройки профиля")
    assert "Не нашёл" in reply and "Загрузки" in reply  # says what there is
    assert e.ui.done == []


def test_in_unknown_place_is_part_of_the_name(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.ui.per_window[1].append(Element("Сохранить в формате PDF", "Button"))
    e.router.handle("нажми сохранить в формате pdf")
    assert e.ui.done == ["click:Сохранить в формате PDF"]


def test_type_into_a_field_keeps_case_and_never_passwords(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("введи Котики в поиск")
    assert e.ui.done == ["type:Адресная строка и строка поиска:Котики"]
    assert "Ввёл" in reply
    assert "паролей" in e.router.handle("введи 1234 в поле пароль")
    assert len(e.ui.done) == 1


def test_list_then_press_by_number(tmp_path: Path) -> None:
    e = env(tmp_path)
    listing = e.router.handle("какие кнопки есть")
    assert "1. кнопка «◉ Главная»" in listing and "Отправить" not in listing  # disabled
    e.router.handle("нажми вторую")
    assert e.ui.done == ["click:Загрузки"]


def test_number_without_a_list(tmp_path: Path) -> None:
    e = env(tmp_path)
    assert "какие кнопки есть" in e.router.handle("нажми третью")


def test_program_that_shows_nothing(tmp_path: Path) -> None:
    e = env(tmp_path, front=5)  # Проводник: no elements in the fake
    assert "не показывает" in e.router.handle("какие кнопки есть")
