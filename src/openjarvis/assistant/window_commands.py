"""Stage 5: windows, programs and Windows settings by voice.

Mixed into CommandRouter. Every action reports what it really saw: a switch
checks that the window came to the front, «закрой все лишние» checks which
windows actually closed, an install checks winget's list afterwards.
"""

from __future__ import annotations

import logging
import ntpath
import time
from typing import List, Optional

from openjarvis.assistant.actions import ActionResult, Level
from openjarvis.assistant.windows import Window, WindowControl, describe
from openjarvis.assistant.winget import Package, Winget
from openjarvis.tools import _windows_apps as wa

logger = logging.getLogger(__name__)

PRONOUNS = {"его", "её", "ее", "это", "эту", "этот", "ее окно", "его окно", "it"}

SETTINGS_PAGES = {
    "": "ms-settings:",
    "звук": "ms-settings:sound", "звука": "ms-settings:sound",
    "bluetooth": "ms-settings:bluetooth", "блютуз": "ms-settings:bluetooth",
    "блютуза": "ms-settings:bluetooth",
    "wi fi": "ms-settings:network-wifi", "вай фай": "ms-settings:network-wifi",
    "вайфай": "ms-settings:network-wifi", "wifi": "ms-settings:network-wifi",
    "сеть": "ms-settings:network-status", "сети": "ms-settings:network-status",
    "интернет": "ms-settings:network-status", "интернета": "ms-settings:network-status",
    "экран": "ms-settings:display", "экрана": "ms-settings:display",
    "дисплей": "ms-settings:display", "дисплея": "ms-settings:display",
    "яркость": "ms-settings:display", "яркости": "ms-settings:display",
    "обновления": "ms-settings:windowsupdate",
    "обновлений": "ms-settings:windowsupdate",
    "приложения": "ms-settings:appsfeatures", "приложений": "ms-settings:appsfeatures",
    "программы": "ms-settings:appsfeatures", "программ": "ms-settings:appsfeatures",
    "персонализация": "ms-settings:personalization",
    "персонализации": "ms-settings:personalization",
    "обои": "ms-settings:personalization-background",
    "мышь": "ms-settings:mousetouchpad", "мыши": "ms-settings:mousetouchpad",
    "клавиатура": "ms-settings:typing", "клавиатуры": "ms-settings:typing",
    "язык": "ms-settings:regionlanguage", "языка": "ms-settings:regionlanguage",
    "уведомления": "ms-settings:notifications",
    "уведомлений": "ms-settings:notifications",
    "питание": "ms-settings:powersleep", "питания": "ms-settings:powersleep",
    "батарея": "ms-settings:batterysaver", "батареи": "ms-settings:batterysaver",
    "память": "ms-settings:storagesense", "памяти": "ms-settings:storagesense",
    "хранилище": "ms-settings:storagesense", "диска": "ms-settings:storagesense",
    "микрофон": "ms-settings:privacy-microphone",
    "микрофона": "ms-settings:privacy-microphone",
    "автозагрузка": "ms-settings:startupapps",
    "автозагрузки": "ms-settings:startupapps",
    "игровой режим": "ms-settings:gaming-gamemode",
    "игр": "ms-settings:gaming-gamemode",
    "дата и время": "ms-settings:dateandtime", "времени": "ms-settings:dateandtime",
}  # fmt: skip

SYSTEM_TOOLS = {
    "task_manager": ("taskmgr.exe", "диспетчер задач"),
    "control_panel": ("control.exe", "панель управления"),
    "device_manager": ("devmgmt.msc", "диспетчер устройств"),
}


class WindowCommands:
    def _win_init(
        self, windows: Optional[WindowControl], winget: Optional[Winget]
    ) -> None:
        self.windows = windows or WindowControl()
        self.winget = winget or Winget()
        self._last_app: Optional[str] = None  # «закрой его»
        # Set by the app: say something later (a long install finished).
        self.announce = None

    # -- helpers ------------------------------------------------------------------

    def _resolve_pronoun(self, name: Optional[str]) -> Optional[str]:
        if name and wa.normalize(name) in PRONOUNS:
            return self._last_app
        return name

    def _windows_of(self, name: str) -> List[Window]:
        record = self.registry.find(name)  # type: ignore[attr-defined]
        names = []
        if record is not None:
            names.append(record.name)
            if record.exe:
                names.append(ntpath.basename(record.exe).rsplit(".", 1)[0])
        return self.windows.find(name, names)

    def _pick_window(self, wins: List[Window]) -> Window:
        visible = [w for w in wins if not w.minimized]
        return (visible or wins)[0]

    def _target_window(self, name: Optional[str]) -> Optional[Window]:
        """The window a command means: by name, else the one in front
        (not Jarvis's own window)."""
        if name:
            wins = self._windows_of(name)
            return self._pick_window(wins) if wins else None
        front = self.windows.foreground()
        for w in self.windows.windows():
            if w.handle == front and w.title != "J.A.R.V.I.S.":
                return w
        return None

    # -- windows -------------------------------------------------------------------

    def _do_switch_window(self, text: str, name: str) -> ActionResult:
        name = self._resolve_pronoun(name) or name
        wins = self._windows_of(name)
        if not wins:
            record = self.registry.find(name)  # type: ignore[attr-defined]
            if record is not None:
                result = self._launch(text, record, name)  # type: ignore[attr-defined]
                if result.success:
                    result.message = f"{record.name} не был открыт — запускаю."
                return result
            open_now = describe(self.windows.windows(), 6)
            return ActionResult(
                False,
                f"Не вижу открытого окна «{name}». "
                f"Сейчас открыты: {open_now or 'ничего'}.",
            )
        win = self._pick_window(wins)

        def go() -> ActionResult:
            self.windows.activate(win)
            time.sleep(0.2)
            self._last_app = name
            if self.windows.foreground() == win.handle:
                return ActionResult(True, f"Переключился на {win.title}.")
            return ActionResult(
                False,
                f"Окно «{win.title}» нашёл, но Windows не дала вывести его вперёд. "
                "Оно мигает на панели задач.",
            )

        return self._run(text, "switch_window", Level.SAFE, {"window": win.title}, go)  # type: ignore[attr-defined]

    def _do_minimize_window(
        self, text: str, name: Optional[str] = None
    ) -> ActionResult:
        win = self._target_window(self._resolve_pronoun(name))
        if win is None:
            return ActionResult(
                False, f"Не вижу окна «{name}»." if name else "Нечего сворачивать."
            )

        def go() -> ActionResult:
            self.windows.minimize(win)
            return ActionResult(True, f"Свернул {win.title}.")

        return self._run(text, "minimize_window", Level.SAFE, {"window": win.title}, go)  # type: ignore[attr-defined]

    def _do_maximize_window(
        self, text: str, name: Optional[str] = None
    ) -> ActionResult:
        win = self._target_window(self._resolve_pronoun(name))
        if win is None:
            return ActionResult(
                False, f"Не вижу окна «{name}»." if name else "Нечего разворачивать."
            )

        def go() -> ActionResult:
            self.windows.maximize(win)
            return ActionResult(True, f"Развернул {win.title} на весь экран.")

        return self._run(text, "maximize_window", Level.SAFE, {"window": win.title}, go)  # type: ignore[attr-defined]

    def _do_minimize_all(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            count = self.windows.minimize_all()
            if not count:
                return ActionResult(True, "Все окна уже свёрнуты.")
            return ActionResult(
                True, f"Свернул окон: {count}. Рабочий стол перед вами."
            )

        return self._run(text, "minimize_all", Level.SAFE, {}, go)  # type: ignore[attr-defined]

    def _do_list_windows(self, text: str) -> str:
        wins = [w for w in self.windows.windows() if w.title != "J.A.R.V.I.S."]
        if not wins:
            return "Открытых окон нет."
        return f"Открыто окон: {len(wins)}. {describe(wins)}."

    def _keep_windows(self, names: List[str]) -> tuple:
        """Windows of the programs named in «кроме …», and names not found."""
        handles, missing = set(), []
        for name in names:
            wins = []
            for form in _name_forms(name):
                wins = self._windows_of(form)
                if wins:
                    break
            if wins:
                handles.update(w.handle for w in wins)
            else:
                missing.append(name)
        return handles, missing

    def _do_close_extra(
        self, text: str, keep: Optional[List[str]] = None
    ) -> ActionResult:
        front = self.windows.foreground()
        extra = self.windows.extra(keep_handle=front)
        kept_names: List[str] = []
        if keep:
            handles, missing = self._keep_windows(keep)
            if missing and not handles:
                return ActionResult(
                    False,
                    f"Не нашёл открытого окна «{', '.join(missing)}», поэтому ничего "
                    "не закрываю, чтобы не закрыть нужное.",
                )
            kept_names = [w.title for w in extra if w.handle in handles]
            extra = [w for w in extra if w.handle not in handles]
        if not extra:
            return ActionResult(
                True, "Лишних окон нет: открыто только то, с чем вы работаете."
            )
        listing = describe(extra, 8)
        kept = next((w.title for w in self.windows.windows() if w.handle == front), "")

        def go() -> ActionResult:
            for w in extra:
                self.windows.close(w)
            left = self.windows.still_open(extra, wait=3.0)
            closed = len(extra) - len(left)
            msg = f"Закрыл окон: {closed}."
            if kept_names:
                msg += f" Оставил {describe_titles(kept_names)}."
            elif kept and kept != "J.A.R.V.I.S.":
                msg += f" Оставил «{kept}»."
            if left:
                msg += (
                    f" Не закрылись: {describe(left, 5)} — наверное, спрашивают о "
                    "сохранении."
                )
            return ActionResult(not left, msg)

        return self._run(  # type: ignore[attr-defined]
            text,
            "close_extra_windows",
            Level.CONFIRM,
            {"windows": [w.title for w in extra][:20]},
            go,
            question=(
                f"Закрыть {len(extra)} окон: {listing}?"
                + (f" Оставлю {describe_titles(kept_names)}." if kept_names else "")
                + " Программы с несохранёнными "
                "данными спросят сами. Да, нет или всегда?"
            ),
        )

    # -- programs ------------------------------------------------------------------

    def _do_is_running(self, text: str, name: str) -> str:
        name = self._resolve_pronoun(name) or name
        record = self.registry.find(name)  # type: ignore[attr-defined]
        wins = self._windows_of(name)
        if record is None and not wins:
            return f"Не знаю программу «{name}» — среди установленных её нет."
        label = record.name if record else wins[0].app
        running = bool(wins) or bool(
            record and self.system.processes.find(record)  # type: ignore[attr-defined]
        )
        if not running:
            return f"{label} сейчас не запущен."
        if wins:
            return f"Да, {label} запущен: окно «{wins[0].title}»."
        return f"Да, {label} работает в фоне, без окна."

    def _do_restart_app(self, text: str, name: str) -> ActionResult:
        name = self._resolve_pronoun(name) or name
        record = self.registry.find(name)  # type: ignore[attr-defined]
        if record is None:
            return ActionResult(False, f"Не нашёл программу «{name}».")
        processes = self.system.processes  # type: ignore[attr-defined]

        def go() -> ActionResult:
            if processes.find(record):
                report = processes.close(record, force=False)
                if report.remaining:
                    return ActionResult(
                        False, f"{record.name} не закрылся, перезапуск отменён."
                    )
            self.system.launch(record)  # type: ignore[attr-defined]
            self._last_app = record.name
            for _ in range(20):
                time.sleep(0.5)
                if processes.find(record):
                    return ActionResult(True, f"Перезапустил {record.name}.")
            return ActionResult(True, f"Закрыл и снова запускаю {record.name}.")

        return self._run(  # type: ignore[attr-defined]
            text,
            "restart_app",
            Level.CONFIRM,
            {"app": record.name},
            go,
            question=f"Перезапустить {record.name}? Да, нет или всегда?",
            target=record.key,
        )

    def _do_find_app(self, text: str, name: str) -> str:
        record = self.registry.find(name)  # type: ignore[attr-defined]
        if record is None:
            similar = self.registry.similar(name)  # type: ignore[attr-defined]
            if similar:
                return (
                    f"«{name}» не установлен. Похожие: "
                    + ", ".join(r.name for r in similar)
                    + "."
                )
            return f"Я проверил установленные программы: «{name}» нет. Установить?"
        where = record.exe or record.install_dir
        if not where:
            where = {
                "steam": "в библиотеке Steam",
                "epic": "в Epic Games",
            }.get(record.source, "приложение из Microsoft Store или меню «Пуск»")
        kind = "Игра" if record.kind == "game" else "Программа"
        return f"{kind} {record.name} установлена: {where}."

    # -- install / uninstall ---------------------------------------------------------

    def _install_app(self, text: str, pkg: Package) -> ActionResult:
        def work() -> None:
            ok, detail = self.winget.install(pkg)
            if ok:
                try:
                    self.registry.refresh()  # type: ignore[attr-defined]
                except Exception:  # noqa: BLE001
                    pass
                msg = f"{pkg.name} установлен. Скажите «открой {pkg.name}»."
            else:
                why = detail or "winget вернул ошибку"
                msg = f"Установить {pkg.name} не получилось: {why}."
            self.db.log_action(  # type: ignore[attr-defined]
                source="background", utterance=text, action="install_app_done",
                params={"id": pkg.id}, level="dangerous", decision="allowed",
                success=ok, result=msg,
            )  # fmt: skip
            if self.announce:
                self.announce(msg)

        def go() -> ActionResult:
            self._background(work)  # type: ignore[attr-defined]
            return ActionResult(
                True,
                f"Устанавливаю {pkg.name} через winget. Если Windows спросит "
                "разрешение — подтвердите. Скажу, когда закончу.",
            )

        version = f", версия {pkg.version}" if pkg.version else ""
        return self._run(  # type: ignore[attr-defined]
            text,
            "install_app",
            Level.DANGEROUS,
            {"id": pkg.id, "name": pkg.name},
            go,
            question=(
                f"Установить {pkg.name} ({pkg.id}{version}) из каталога winget? "
                "Да или нет?"
            ),
        )

    def _do_uninstall_app(self, text: str, name: str) -> ActionResult:
        name = self._resolve_pronoun(name) or name
        try:
            found = self.winget.installed(name=name)
        except Exception:  # noqa: BLE001
            found = []
        key = wa.normalize(name)
        exact = [p for p in found if wa.normalize(p.name) == key] or found[:1]
        if not exact:
            self.system.open("ms-settings:appsfeatures")  # type: ignore[attr-defined]
            return ActionResult(
                False,
                f"Через winget «{name}» не нашёл. Открыл «Установленные приложения» "
                "— там её можно удалить вручную.",
            )
        pkg = exact[0]

        def work() -> None:
            ok, detail = self.winget.uninstall(pkg)
            if ok:
                try:
                    self.registry.refresh()  # type: ignore[attr-defined]
                except Exception:  # noqa: BLE001
                    pass
            msg = (
                f"{pkg.name} удалён."
                if ok
                else f"{pkg.name} удалить не получилось: {detail or 'ошибка winget'}."
            )
            self.db.log_action(  # type: ignore[attr-defined]
                source="background", utterance=text, action="uninstall_app_done",
                params={"id": pkg.id}, level="dangerous", decision="allowed",
                success=ok, result=msg,
            )  # fmt: skip
            if self.announce:
                self.announce(msg)

        def go() -> ActionResult:
            self._background(work)  # type: ignore[attr-defined]
            return ActionResult(True, f"Удаляю {pkg.name}. Скажу, когда закончу.")

        return self._run(  # type: ignore[attr-defined]
            text,
            "uninstall_app",
            Level.DANGEROUS,
            {"id": pkg.id, "name": pkg.name},
            go,
            question=(
                f"Удалить программу {pkg.name} с компьютера? Её настройки могут "
                "пропасть. Да или нет?"
            ),
        )

    # -- Windows tools ---------------------------------------------------------------

    def _do_open_settings(self, text: str, page: str = "") -> ActionResult:
        key = wa.normalize(page or "")
        uri = SETTINGS_PAGES.get(key)
        if uri is None:
            # «настройки звука и громкости»: the first word that we know.
            uri = next(
                (SETTINGS_PAGES[w] for w in key.split() if w in SETTINGS_PAGES), None
            )
        if uri is None:
            uri = "ms-settings:"
            label = "Параметры Windows"
        else:
            label = f"Параметры: {page}" if page else "Параметры Windows"

        def go() -> ActionResult:
            self.system.open(uri)  # type: ignore[attr-defined]
            return ActionResult(True, f"Открываю {label}.")

        return self._run(text, "open_settings", Level.SAFE, {"uri": uri}, go)  # type: ignore[attr-defined]

    def _do_open_tool(self, text: str, tool: str) -> ActionResult:
        target, label = SYSTEM_TOOLS[tool]

        def go() -> ActionResult:
            self.system.open(target)  # type: ignore[attr-defined]
            return ActionResult(True, f"Открываю {label}.")

        return self._run(text, "open_tool", Level.SAFE, {"tool": target}, go)  # type: ignore[attr-defined]


__all__ = ["WindowCommands", "SETTINGS_PAGES", "PRONOUNS"]


def _name_forms(name: str) -> List[str]:
    """«клода» → «клода», «клод»: names come in the genitive after «кроме»."""
    name = name.strip().strip("«»\"'")
    forms = [name]
    for end in ("ого", "ого", "а", "я", "ы", "и", "у", "ю", "ов"):
        if len(name) > len(end) + 2 and name.endswith(end):
            forms.append(name[: -len(end)])
    if name.endswith("ы") or name.endswith("и"):
        forms.append(name[:-1] + "а")
    return forms


def describe_titles(titles: List[str]) -> str:
    shown = [f"«{t}»" for t in titles[:3]]
    more = len(titles) - len(shown)
    return ", ".join(shown) + (f" и ещё {more}" if more > 0 else "")
