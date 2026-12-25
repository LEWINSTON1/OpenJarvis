"""Route parsed commands to actions, with permissions and logging.

``CommandRouter.handle(text)`` returns the reply to show and speak, or
``None`` when *text* is not a command (the chat then asks the model).
"""

from __future__ import annotations

import logging
import re
import threading
from datetime import datetime
from pathlib import Path
from typing import Callable, Dict, List, Optional

from openjarvis.assistant import intents as it
from openjarvis.assistant.actions import ActionExecutor, ActionResult, ConfirmFn, Level
from openjarvis.assistant.apps import AppRecord, AppRegistry
from openjarvis.assistant.brain import BrainCommands
from openjarvis.assistant.comms_commands import CommsCommands
from openjarvis.assistant.db import AssistantDB, utc_now
from openjarvis.assistant.knowledge_commands import KnowledgeCommands
from openjarvis.assistant.media import YANDEX_MUSIC_HINT, MediaSessions
from openjarvis.assistant.monitor_commands import MonitorCommands
from openjarvis.assistant.music_commands import MusicCommands
from openjarvis.assistant.personal import DEFAULT_TZ, PersonalMemory
from openjarvis.assistant.personal_commands import PersonalCommands
from openjarvis.assistant.share_commands import ShareCommands
from openjarvis.assistant.system import (
    KNOWN_FOLDERS,
    SystemControl,
    find_files,
    is_executable_file,
    known_folder,
    normalize_url,
    search_url,
)
from openjarvis.assistant.system_commands import SystemCommands
from openjarvis.assistant.ui_commands import UICommands
from openjarvis.assistant.window_commands import PRONOUNS as _PRONOUN_WORDS
from openjarvis.assistant.window_commands import WindowCommands
from openjarvis.assistant.yandex_music import YandexMusicSearch, YandexTrack
from openjarvis.assistant.youtube import first_video_url
from openjarvis.tools import _windows_apps as wa

logger = logging.getLogger(__name__)

BUILTIN_SITES: Dict[str, str] = {
    "ютуб": "https://www.youtube.com",
    "youtube": "https://www.youtube.com",
    "вк": "https://vk.com",
    "вконтакте": "https://vk.com",
    "vk": "https://vk.com",
    "гугл": "https://www.google.com",
    "google": "https://www.google.com",
    "яндекс": "https://ya.ru",
    "почта": "https://mail.google.com",
    "почту": "https://mail.google.com",
    "gmail": "https://mail.google.com",
    "джимейл": "https://mail.google.com",
    "кинопоиск": "https://www.kinopoisk.ru",
    "твич": "https://www.twitch.tv",
    "twitch": "https://www.twitch.tv",
    "гитхаб": "https://github.com",
    "github": "https://github.com",
    "переводчик": "https://translate.google.com",
    "карты": "https://yandex.ru/maps",
    "погода": "https://yandex.ru/pogoda",
    "погоду": "https://yandex.ru/pogoda",
    "чат гпт": "https://chatgpt.com",
    "чатгпт": "https://chatgpt.com",
    "chatgpt": "https://chatgpt.com",
    "википедия": "https://ru.wikipedia.org",
    "википедию": "https://ru.wikipedia.org",
}

FOLDER_NAMES = {
    "desktop": "рабочий стол",
    "documents": "документы",
    "downloads": "загрузки",
    "music": "музыку",
    "pictures": "изображения",
    "videos": "видео",
}

_MONTHS = [
    "января", "февраля", "марта", "апреля", "мая", "июня", "июля",
    "августа", "сентября", "октября", "ноября", "декабря",
]  # fmt: skip
_WEEKDAYS = [
    "понедельник", "вторник", "среда", "четверг", "пятница", "суббота", "воскресенье"
]  # fmt: skip

_BAD_FOLDER_CHARS = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def _installed_as_other(asked: str, name: str) -> bool:
    """True when the program was found under a different name (a family)."""
    found = wa.normalize(name)
    for term in wa.search_terms(asked):
        if term and (term in found or found in term):
            return False
    return bool(wa.family_of(asked))


class CommandRouter(
    PersonalCommands,
    CommsCommands,
    MusicCommands,
    WindowCommands,
    SystemCommands,
    BrainCommands,
    KnowledgeCommands,
    MonitorCommands,
    UICommands,
    ShareCommands,
):
    def __init__(
        self,
        db: Optional[AssistantDB] = None,
        *,
        registry: Optional[AppRegistry] = None,
        system: Optional[SystemControl] = None,
        confirm: Optional[ConfirmFn] = None,
        source: str = "chat",
        now: Callable[[], datetime] = datetime.now,
        file_roots: Optional[List[Path]] = None,
        media: Optional[MediaSessions] = None,
        youtube: Callable[[str], Optional[str]] = first_video_url,
        background: Optional[Callable[[Callable[[], None]], None]] = None,
        tz: str = DEFAULT_TZ,
        yandex: Optional[YandexMusicSearch] = None,
        calendar: Optional[object] = None,
        mail: Optional[object] = None,
        telegram: Optional[object] = None,
        complete: Optional[Callable[[str, str], str]] = None,
        mail_allow_send: bool = False,
        telegram_allow_send: bool = False,
        windows: Optional[object] = None,
        winget: Optional[object] = None,
        ui: Optional[object] = None,
    ) -> None:
        self.db = db or AssistantDB()
        self.registry = registry or AppRegistry(self.db)
        self.system = system or SystemControl()
        self.executor = ActionExecutor(self.db, confirm, source=source)
        self._now = now
        self._file_roots = file_roots
        self._last_files: List[Path] = []
        self.media = media or MediaSessions()
        self.personal = PersonalMemory(self.db, tz)
        self.yandex = yandex or YandexMusicSearch()
        self.calendar = calendar  # GoogleCalendar, when connected
        self.mail = mail  # Gmail
        self.telegram = telegram  # TelegramUser
        self.complete = complete  # local model, for summaries and drafts
        self.mail_allow_send = mail_allow_send
        self.telegram_allow_send = telegram_allow_send
        self._comms_init()
        self._music_init()
        self._win_init(windows, winget)  # type: ignore[arg-type]
        self._sys_init()
        self._brain_init()
        self._know_init()
        self._mon_init()
        self._ui_init(ui)
        self._youtube = youtube
        self._background = background or _start_thread
        # Set when the phrase looked like a command but named nothing known,
        # so the caller can ask the model to reinterpret it.
        self.last_unresolved = False

    @property
    def confirm(self) -> Optional[ConfirmFn]:
        return self.executor._confirm

    @confirm.setter
    def confirm(self, fn: Optional[ConfirmFn]) -> None:
        self.executor._confirm = fn

    # ------------------------------------------------------------------

    def handle(self, text: str) -> Optional[str]:
        self.last_unresolved = False
        self.last_success: Optional[bool] = None  # for the window: done / error
        intent = it.parse(text)
        if intent is None:
            return None
        handler = getattr(self, "_do_" + intent.name, None)
        if handler is None:
            return None
        try:
            result = handler(text, **intent.args)
        except Exception as exc:
            logger.exception("Command %s failed", intent.name)
            self.last_success = False
            return f"Не получилось выполнить команду: {exc}"
        if isinstance(result, ActionResult):
            self.last_success = bool(result.success)
            return result.message
        self.last_success = True
        return result

    def _run(self, text: str, action: str, level: Level, params: dict, fn, **kw):
        return self.executor.run(
            action=action, level=level, params=params, fn=fn, utterance=text, **kw
        )

    def _roots(self) -> List[Path]:
        if self._file_roots is not None:
            return self._file_roots
        return [known_folder(key) for key in KNOWN_FOLDERS]

    # -- apps ------------------------------------------------------------

    def _site_url(self, name: str) -> Optional[str]:
        norm = wa.normalize(name)
        rows = self.db.query("SELECT url FROM site_aliases WHERE alias = ?", (norm,))
        if rows:
            return rows[0]["url"]
        if norm in BUILTIN_SITES:
            return BUILTIN_SITES[norm]
        stem = wa._stem_phrase(norm)
        for alias, url in BUILTIN_SITES.items():
            if wa._stem_phrase(alias) == stem:
                return url
        return None

    def _launch(self, text: str, record: AppRecord, asked: str = "") -> ActionResult:
        def go() -> ActionResult:
            self.system.launch(record)
            self._last_app = record.name
            self._verify_started(record)
            verb = "Запускаю" if record.kind == "game" else "Открываю"
            note = ""
            if asked and _installed_as_other(asked, record.name):
                # «открой телеграм» → Unigram: say so, it is not obvious.
                note = (
                    f" — у вас {asked.strip().capitalize()} установлен под этим именем"
                )
            return ActionResult(True, f"{verb} {record.name}{note}.")

        return self._run(
            text,
            "launch_app",
            Level.SAFE,
            {"app": record.name, "target": record.target},
            go,
        )

    launch_check_seconds = 15.0

    def _verify_started(self, record: AppRecord) -> None:
        """Check that the program really started; say so if it did not.
        Only for programs whose process we can recognise."""
        if self.announce is None or record.kind != "app" or not record.exe:
            return
        if self.system.processes.find(record):
            return  # it was already running

        def check() -> None:
            import time

            wait = self.launch_check_seconds
            deadline = time.monotonic() + wait
            while time.monotonic() < deadline:
                time.sleep(min(1.0, wait))
                if self.system.processes.find(record):
                    return
            self.db.log_action(
                source="background", utterance="", action="launch_check",
                params={"app": record.name}, level="safe", decision="allowed",
                success=False, result="not started",
            )  # fmt: skip
            if self.announce:
                self.announce(
                    f"{record.name} так и не запустился. Попробуйте ещё раз или "
                    f"скажите «перезапусти {record.name}»."
                )

        self._background(check)

    def _open_url(self, text: str, url: str, label: str = "") -> ActionResult:
        # Only web pages: a link from a search result, a page or a document
        # must not start a program (file:, ms-…:, javascript: and the like).
        if not re.match(r"^https?://[^\s/]", url or "", re.IGNORECASE):
            return ActionResult(False, "Открываю только веб-адреса http и https.")

        def go() -> ActionResult:
            self.system.open(url)
            return ActionResult(True, f"Открываю {label or url}.")

        return self._run(text, "open_url", Level.SAFE, {"url": url}, go)

    def _do_open(
        self, text: str, name: str, strict: bool = False
    ) -> Optional[ActionResult]:
        url = normalize_url(name)
        if url:
            return self._open_url(text, url)
        site = self._site_url(name)
        if site:
            return self._open_url(text, site, name)
        record = self.registry.find(name)
        if record is not None:
            return self._launch(text, record, name)
        if strict:
            return None  # not ours: let the model answer
        # Maybe it was installed a minute ago: look again before giving up.
        try:
            self.registry.refresh()
        except Exception:  # noqa: BLE001
            logger.debug("Program rescan failed", exc_info=True)
        record = self.registry.find(name)
        if record is not None:
            return self._launch(text, record, name)
        self.last_unresolved = True
        similar = self.registry.similar(name)
        if similar:
            names = ", ".join(r.name for r in similar)
            return ActionResult(
                False,
                f"Я проверил установленные программы: «{name}» среди них нет. "
                f"Похожие: {names}. Скажите, какую открыть, или «запомни что "
                f"{name} это …», и я запомню.",
            )
        return ActionResult(
            False,
            f"Я проверил установленные программы и игры — «{name}» среди них нет. "
            "Если она установлена в необычное место, скажите «запомни что "
            f"{name} это …» с её названием из меню «Пуск».",
        )

    def _do_close_app(self, text: str, name: str, force: bool = False) -> ActionResult:
        asked = name
        name = self._resolve_pronoun(name) or name
        if name == asked and wa.normalize(name) in _PRONOUN_WORDS:
            return ActionResult(False, "Не понял, что закрыть: назовите программу.")
        record = self.registry.find(name)
        if record is None:
            return ActionResult(False, f"Не нашёл программу «{name}».")
        self._last_app = record.name
        if not self.system.processes.find(record):
            return ActionResult(True, f"{record.name} сейчас не запущен.")

        def go() -> ActionResult:
            report = self.system.processes.close(record, force=force)
            if report.remaining:
                return ActionResult(
                    False,
                    f"{record.name} не закрылся полностью. Если он завис, скажите "
                    f"«закрой принудительно {name}».",
                )
            return ActionResult(True, f"Закрыл {record.name}.")

        if force:
            question = (
                f"Принудительно завершить {record.name}? Несохранённые данные "
                "пропадут. Да или нет?"
            )
            level = Level.DANGEROUS
        else:
            question = f"Закрыть {record.name}? Да, нет или всегда?"
            level = Level.CONFIRM
        return self._run(
            text,
            "force_close_app" if force else "close_app",
            level,
            {"app": record.name},
            go,
            question=question,
            target=record.key,
        )

    def _do_install_game(self, text: str, name: str, kind: str = "") -> ActionResult:
        from openjarvis.tools.app_launcher import AppLauncherTool

        if kind != "game":
            # A program (7-Zip, Chrome…) through winget; a game through Steam.
            try:
                pkg = self.winget.resolve(name)
            except Exception:  # noqa: BLE001 - no winget: try Steam
                logger.debug("winget lookup failed", exc_info=True)
                pkg = None
            if pkg is not None:
                try:
                    if self.winget.is_installed(pkg.id):
                        return ActionResult(
                            True, f"{pkg.name} уже установлен. Скажите «открой {name}»."
                        )
                except Exception:  # noqa: BLE001
                    pass
                return self._install_app(text, pkg)
            if kind == "app":
                return ActionResult(
                    False,
                    f"В каталоге winget не нашёл программу «{name}». Назовите точнее "
                    "или скачайте с официального сайта.",
                )

        def go() -> ActionResult:
            tool = AppLauncherTool(opener=self.system.open)
            result = tool.execute(action="install_game", name=name)
            return ActionResult(result.success, _install_reply(result.content, name))

        return self._run(text, "install_game", Level.SAFE, {"name": name}, go)

    def _do_list_games(self, text: str) -> str:
        games = self.registry.all("game")
        if not games:
            return "Не нашёл установленных игр."
        names = ", ".join(g.name for g in games[:15])
        more = f" и ещё {len(games) - 15}" if len(games) > 15 else ""
        return f"Установлено игр: {len(games)}. {names}{more}."

    def _do_refresh_apps(self, text: str) -> str:
        count = self.registry.refresh()
        if not count:
            return "Не удалось обновить список программ."
        return f"Готово, нашёл {count} программ и игр."

    def _do_add_alias(self, text: str, alias: str, target: str) -> str:
        url = normalize_url(target)
        if url:
            self.db.execute(
                "INSERT OR REPLACE INTO site_aliases (alias, url, created_at)"
                " VALUES (?, ?, ?)",
                (wa.normalize(alias), url, utc_now()),
            )
            return f"Запомнил: «{alias}» — это сайт {url}."
        record = self.registry.add_alias(alias, target)
        if record is None:
            # Not a program: a personal fact ("мой любимый жанр это рок").
            self.personal.set_pref(alias, target)
            return f"Запомнил: {alias} — {target}."
        return f"Запомнил: «{alias}» — это {record.name}."

    def _do_history(self, text: str) -> str:
        rows = self.db.recent_actions(5)
        if not rows:
            return "Пока ничего не выполнял."
        parts = [f"{r['action']}: {r['result']}" for r in reversed(rows)]
        return "Последние действия. " + " ".join(parts)

    # -- volume and media ------------------------------------------------

    def _do_volume_set(self, text: str, percent: int) -> ActionResult:
        def go() -> ActionResult:
            value = self.system.volume.set(percent)
            return ActionResult(True, f"Громкость {value}%.")

        return self._run(text, "volume_set", Level.SAFE, {"percent": percent}, go)

    def _do_volume_change(self, text: str, delta: int) -> ActionResult:
        def go() -> ActionResult:
            value = self.system.volume.change(delta)
            if value is None:
                return ActionResult(
                    True, "Сделал громче." if delta > 0 else "Сделал тише."
                )
            return ActionResult(True, f"Громкость {value}%.")

        return self._run(text, "volume_change", Level.SAFE, {"delta": delta}, go)

    def _do_volume_get(self, text: str) -> str:
        value = self.system.volume.get()
        return "Не могу узнать громкость." if value is None else f"Громкость {value}%."

    def _do_mute(self, text: str, mute: bool) -> ActionResult:
        def go() -> ActionResult:
            self.system.volume.set_mute(mute)
            return ActionResult(True, "Звук выключен." if mute else "Звук включён.")

        return self._run(text, "mute", Level.SAFE, {"mute": mute}, go)

    def _do_media(self, text: str, command: str) -> ActionResult:
        replies = {
            "play_pause": "Готово.",
            "next": "Следующий трек.",
            "previous": "Предыдущий трек.",
            "stop": "Остановил.",
        }

        def go() -> ActionResult:
            if command in ("next", "previous"):
                moved = self.playlist_step(command)
                if moved is not None:
                    return ActionResult(True, moved)
            self.system.media(command)
            return ActionResult(True, replies[command])

        return self._run(text, "media", Level.SAFE, {"command": command}, go)

    def _do_play_music(self, text: str) -> ActionResult:
        """Start music: resume Яндекс Музыка, launching it if needed."""
        record = self.registry.find("яндекс музыка")
        if record is None:
            result = self._do_youtube_play(text, "музыка")
            if result.success:
                return ActionResult(
                    True, "Яндекс Музыка не найдена, включаю музыку на YouTube."
                )
            return result

        def go() -> ActionResult:
            session = self.media.find(YANDEX_MUSIC_HINT)
            if session is not None and session.playing:
                track = session.describe()
                return ActionResult(
                    True, f"Уже играет: {track}." if track else "Музыка уже играет."
                )
            if session is not None:
                self.media.control("play", YANDEX_MUSIC_HINT)
                track = session.describe()
                return ActionResult(
                    True, f"Включаю: {track}." if track else "Включаю музыку."
                )
            self.system.launch(record)
            self._background(self._play_when_ready)
            return ActionResult(True, f"Открываю {record.name} и включаю музыку.")

        return self._run(text, "play_music", Level.SAFE, {"app": record.name}, go)

    def _play_when_ready(self) -> None:
        """After launching the player, press play once it is up."""
        if self.media.available:
            session = self.media.wait_for(YANDEX_MUSIC_HINT, timeout=25)
            if session is not None and not session.playing:
                self.media.control("play", YANDEX_MUSIC_HINT)
            return
        # No media-session API: give the app time to start, then media key.
        import time

        time.sleep(8)
        self.system.media("play_pause")

    def _do_yandex_play(self, text: str, query: str) -> ActionResult:
        """Play an artist or a song in Яндекс Музыка (not on YouTube)."""
        record = self.registry.find("яндекс музыка")
        track = self.yandex.find(query)
        if track is None:
            return ActionResult(
                False,
                f"Не нашёл «{query}» в Яндекс Музыке. Скажите имя артиста или "
                "название песни иначе.",
            )

        def go() -> ActionResult:
            if record is None:
                # No desktop app: the web player in the browser.
                self.system.open(track.web_link)
                return ActionResult(
                    True, f"Открываю в Яндекс Музыке в браузере: {track.describe()}."
                )
            self.player.stop()  # something else was asked for
            self.system.open(track.link)
            self._background(lambda: self._ensure_playing(track))
            return ActionResult(True, f"Включаю в Яндекс Музыке: {track.describe()}.")

        return self._run(
            text,
            "yandex_play",
            Level.SAFE,
            {"query": query, "track": track.describe()},
            go,
        )

    def _ensure_playing(self, track: YandexTrack) -> None:
        """Press play if the app loaded the requested track but did not start it.

        Only when the loaded track is the one asked for: pressing play on a
        different, older queue would be wrong.
        """
        if not self.media.available:
            return
        import time

        wanted = track.title.casefold()
        for _ in range(20):
            session = self.media.find(YANDEX_MUSIC_HINT)
            if session is not None and session.title.casefold() == wanted:
                if not session.playing:
                    self.media.control("play", YANDEX_MUSIC_HINT)
                return
            time.sleep(1)

    def _do_youtube_play(self, text: str, query: str) -> ActionResult:
        self.player.stop()
        url = self._youtube(query)
        if url is None:
            return self._do_web_search(text, "youtube", query)
        result = self._open_url(text, url)
        if result.success:
            return ActionResult(True, f"Включаю на YouTube: {query}.")
        return result

    def _do_now_playing(self, text: str) -> str:
        if not self.media.available:
            return "Windows не сообщает, что сейчас играет."
        session = self.media.now_playing()
        if session is None:
            return "Сейчас ничего не играет."
        track = session.describe()
        return f"Сейчас играет: {track}." if track else "Что-то играет, без названия."

    # -- power -----------------------------------------------------------

    def _do_lock(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            self.system.lock()
            return ActionResult(True, "Блокирую компьютер.")

        return self._run(text, "lock", Level.SAFE, {}, go)

    def _do_sleep(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            self.system.sleep()
            return ActionResult(True, "Перевожу в спящий режим.")

        return self._run(
            text,
            "sleep",
            Level.CONFIRM,
            {},
            go,
            question="Перевести компьютер в спящий режим? Да, нет или всегда?",
        )

    def _do_shutdown(self, text: str, restart: bool) -> ActionResult:
        what = "перезагрузится" if restart else "выключится"

        def go() -> ActionResult:
            self.system.shutdown(restart=restart, delay_seconds=60)
            return ActionResult(
                True,
                f"Компьютер {what} через минуту. Чтобы отменить, скажите "
                "«отмени выключение».",
            )

        verb = "Перезагрузить" if restart else "Выключить"
        return self._run(
            text,
            "restart" if restart else "shutdown",
            Level.DANGEROUS,
            {},
            go,
            question=f"{verb} компьютер? Да или нет?",
        )

    def _do_cancel_shutdown(self, text: str) -> ActionResult:
        def go() -> ActionResult:
            self.system.cancel_shutdown()
            return ActionResult(True, "Выключение отменено.")

        return self._run(text, "cancel_shutdown", Level.SAFE, {}, go)

    # -- time ------------------------------------------------------------

    def _do_time(self, text: str) -> str:
        now = self._now()
        return f"Сейчас {now.hour}:{now.minute:02d}."

    def _do_date(self, text: str) -> str:
        now = self._now()
        return (
            f"Сегодня {_WEEKDAYS[now.weekday()]}, {now.day} {_MONTHS[now.month - 1]} "
            f"{now.year} года."
        )

    # -- web -------------------------------------------------------------

    def _do_web_search(self, text: str, engine: str, query: str) -> ActionResult:
        url = search_url(engine, query)
        label = {"youtube": "YouTube", "yandex": "Яндексе"}.get(engine, "Google")
        result = self._open_url(text, url)
        if result.success:
            where = "на YouTube" if engine == "youtube" else f"в {label}"
            return ActionResult(True, f"Ищу {where}: {query}.")
        return result

    # -- folders and files -------------------------------------------------

    def _do_open_folder(self, text: str, folder: str) -> ActionResult:
        path = known_folder(folder)

        def go() -> ActionResult:
            self.system.open(str(path))
            return ActionResult(True, f"Открываю {FOLDER_NAMES[folder]}.")

        return self._run(text, "open_folder", Level.SAFE, {"path": str(path)}, go)

    def _do_create_folder(self, text: str, name: str, folder: str) -> ActionResult:
        clean = _BAD_FOLDER_CHARS.sub("", name).strip().strip(".")
        if not clean or clean in (".", ".."):
            return ActionResult(False, "Такое имя папки не подходит.")
        path = known_folder(folder) / clean

        def go() -> ActionResult:
            if path.exists():
                return ActionResult(False, f"Папка «{clean}» уже есть.")
            path.mkdir(parents=False)
            return ActionResult(True, f"Создал папку «{clean}».")

        return self._run(text, "create_folder", Level.SAFE, {"path": str(path)}, go)

    def _search(self, query: str) -> List[Path]:
        self._last_files = find_files(query, self._roots())
        self._last_list = "files"
        return self._last_files

    def _do_find_file(self, text: str, query: str) -> str:
        files = self._search(query)
        if not files:
            return f"Не нашёл файлов с «{query}» в названии."
        lines = [f"{i}. {p.name} ({p.parent.name})" for i, p in enumerate(files[:5], 1)]
        tail = " Скажите «открой первый», «открой второй» и так далее."
        return f"Нашёл {len(files)}: " + "; ".join(lines) + "." + tail

    def _open_path(self, text: str, path: Path) -> ActionResult:
        def go() -> ActionResult:
            self.system.open(str(path))
            return ActionResult(True, f"Открываю {path.name}.")

        risky = is_executable_file(path)
        question = (
            f"{path.name} — это программа или скрипт. Запустить? Да или нет?"
            if risky
            else f"Открыть {path.name} из папки {path.parent.name}? Да, нет или всегда?"
        )
        return self._run(
            text,
            "open_file",
            Level.DANGEROUS if risky else Level.CONFIRM,
            {"path": str(path)},
            go,
            question=question,
            target=str(path).lower(),
        )

    def _do_open_result(self, text: str, index: int) -> ActionResult:
        if self._last_list == "web" and self._last_web:
            return self._do_open_link(text, index)
        if not 1 <= index <= len(self._last_files):
            return ActionResult(False, "Сначала найдите файл: скажите «найди файл …».")
        return self._open_path(text, self._last_files[index - 1])

    def _do_open_file(self, text: str, query: str) -> ActionResult:
        files = self._search(query)
        if not files:
            return ActionResult(False, f"Не нашёл файлов с «{query}» в названии.")
        return self._open_path(text, files[0])

    def _do_delete_file(self, text: str, query: str) -> ActionResult:
        files = self._search(query)
        if not files:
            return ActionResult(False, f"Не нашёл файлов с «{query}» в названии.")
        path = files[0]

        def go() -> ActionResult:
            self.system.recycle(path)
            return ActionResult(True, f"Переместил {path.name} в Корзину.")

        return self._run(
            text,
            "delete_file",
            Level.DANGEROUS,
            {"path": str(path)},
            go,
            question=(
                f"Переместить в Корзину файл {path.name} из папки {path.parent}? "
                "Да или нет?"
            ),
        )


def _start_thread(fn: Callable[[], None]) -> None:
    threading.Thread(target=fn, name="jarvis-bg", daemon=True).start()


def _install_reply(content: str, name: str) -> str:
    if "already installed" in content:
        return f"{name} уже установлена."
    if "Steam install dialog" in content:
        return "Открыл окно установки в Steam, подтвердите установку там."
    if "Epic Games Launcher" in content and "Opened" in content:
        return "В Steam не нашёл, открыл Epic Games: установите игру из библиотеки."
    return f"Не получилось начать установку {name}."


__all__ = ["BUILTIN_SITES", "CommandRouter"]
