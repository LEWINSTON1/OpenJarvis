"""Deterministic parser for everyday spoken commands (Russian + English).

Small local models call tools unreliably, so frequent commands are matched
here with explicit patterns. A phrase only becomes a command when it *starts*
with an imperative ("открой", "закрой", "громкость 30"...): questions such
as "как открыть файл?" return ``None`` and go to the language model.
"""

from __future__ import annotations

import difflib
import re
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Pattern, Tuple


@dataclass(frozen=True, slots=True)
class Intent:
    name: str
    args: Dict[str, Any] = field(default_factory=dict)


_WAKE = re.compile(
    r"^(?:(?:эй|ok|окей|привет|hey)\s+)?(?:джарвис|жарвис|джарви|jarvis)\b\s*"
)
_POLITE = re.compile(
    r"^(?:пожалуйста|будь добр|будь добра|можешь|ты можешь|можешь ли ты|"
    r"не мог бы ты|please|can you|could you)\b\s*"
)
_POLITE_END = re.compile(r"\s*\b(?:пожалуйста|please)$")

_NUM_WORDS = {
    "ноль": 0, "один": 1, "одну": 1, "два": 2, "две": 2, "три": 3, "четыре": 4,
    "пять": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10,
    "пятнадцать": 15, "двадцать": 20, "двадцать пять": 25, "тридцать": 30,
    "сорок": 40, "пятьдесят": 50, "шестьдесят": 60, "семьдесят": 70,
    "восемьдесят": 80, "девяносто": 90, "сто": 100, "половину": 50,
    "половина": 50, "максимум": 100, "минимум": 0,
}  # fmt: skip

_ORDINALS = {
    "первый": 1, "первую": 1, "1": 1, "второй": 2, "вторую": 2, "2": 2,
    "третий": 3, "третью": 3, "3": 3, "четвертый": 4, "4": 4, "пятый": 5, "5": 5,
}  # fmt: skip

FOLDER_WORDS = {
    "загрузки": "downloads", "загрузок": "downloads", "закачки": "downloads",
    "downloads": "downloads", "документы": "documents", "документов": "documents",
    "мои документы": "documents", "documents": "documents",
    "рабочий стол": "desktop", "рабочего стола": "desktop", "desktop": "desktop",
    "изображения": "pictures", "картинки": "pictures", "фото": "pictures",
    "фотографии": "pictures", "pictures": "pictures", "видео": "videos",
    "videos": "videos", "музыка": "music", "музыку": "music", "music": "music",
}  # fmt: skip

_FOLDER_IN = {
    "на рабочем столе": "desktop", "в документах": "documents",
    "в загрузках": "downloads", "в изображениях": "pictures",
    "в видео": "videos", "в музыке": "music",
}  # fmt: skip


def normalize_utterance(text: str) -> str:
    t = text.lower().replace("ё", "е").strip()
    t = re.sub(r"[!?,;:«»\"“”]+", " ", t)
    t = re.sub(r"\.(?=\s|$)", " ", t)  # sentence dots, but keep "vk.com"
    t = " ".join(t.split())
    for _ in range(3):
        before = t
        t = _WAKE.sub("", t)
        t = _POLITE.sub("", t)
        t = _POLITE_END.sub("", t)
        t = t.strip()
        if t == before:
            break
    return t


_NUMBER_FILLERS = {"на", "уровень", "до"}


def parse_number(text: str) -> Optional[int]:
    """Parse "30", "30 %", "тридцать процентов", "на максимум 100". Any other
    word makes it not a number, so "тише на 20" is not read as 20."""
    tokens = [
        t
        for t in text.replace("%", " ").split()
        if t not in ("процентов", "процента", "процент")
    ]
    if not tokens:
        return None
    digits = [t for t in tokens if t.isdigit()]
    others = [t for t in tokens if not t.isdigit()]
    if any(t not in _NUM_WORDS and t not in _NUMBER_FILLERS for t in others):
        return None
    if len(digits) == 1:
        return int(digits[0])  # "максимум 100": the spoken digits win
    if digits:
        return None
    words = [t for t in others if t in _NUM_WORDS]
    return sum(_NUM_WORDS[t] for t in words) if words else None


# ---------------------------------------------------------------------------
# Rules: (pattern, builder). First match wins, so order matters.
# ---------------------------------------------------------------------------

Builder = Callable[[re.Match], Optional[Intent]]
_RULES: List[Tuple[Pattern[str], Builder]] = []


def rule(pattern: str) -> Callable[[Builder], Builder]:
    compiled = re.compile(pattern)

    def register(fn: Builder) -> Builder:
        _RULES.append((compiled, fn))
        return fn

    return register


_PC = r"(?:компьютер|комп|пк|ноутбук|ноут|систему|computer|pc)"


@rule(r"^(?:отмени|отменить|отмена|cancel)\s+(?:выключени\w*|перезагрузк\w*|shutdown)$")
@rule(r"^не\s+(?:выключай|перезагружай)\b.*$")
def _cancel_shutdown(m):
    return Intent("cancel_shutdown")


@rule(rf"^(?:выключи|выключить|отключи|заверши работу|shut down|shutdown)\s+{_PC}$")
def _shutdown(m):
    return Intent("shutdown", {"restart": False})


@rule(rf"^(?:перезагрузи|перезагрузить|перезапусти|restart|reboot)\s+{_PC}$")
def _restart(m):
    return Intent("shutdown", {"restart": True})


@rule(rf"^(?:усыпи|усыпить)(?:\s+{_PC})?$")
@rule(rf"^(?:переведи|отправь)?\s*(?:{_PC}\s+)?в\s+(?:спящий режим|режим сна|сон)$")
@rule(r"^(?:спящий режим|режим сна|sleep)$")
def _sleep(m):
    return Intent("sleep")


@rule(rf"^(?:заблокируй|заблокировать|блокировка|lock)(?:\s+(?:{_PC}|экран))?$")
def _lock(m):
    return Intent("lock")


# -- volume -------------------------------------------------------------------


@rule(r"^(?:выключи|отключи|убери|mute)\s+звук$|^(?:без звука|замьють|mute)$")
def _mute(m):
    return Intent("mute", {"mute": True})


@rule(r"^(?:включи|верни)\s+звук$|^(?:размьють|unmute)$")
def _unmute(m):
    return Intent("mute", {"mute": False})


@rule(
    r"^(?:(?:сделай|поставь|установи)\s+)?(?:громкость|звук|volume)\s+"
    r"(?:на\s+)?(?P<n>[\w ]+?)(?:\s*(?:%|процент\w*))?$"
)
def _volume_set(m):
    n = parse_number(m.group("n"))
    return Intent("volume_set", {"percent": n}) if n is not None else None


@rule(r"^(?:сделай\s+)?(?:максимальн\w+ громкость|громкость на максимум|на максимум)$")
def _volume_max(m):
    return Intent("volume_set", {"percent": 100})


@rule(
    r"^(?:сделай\s+)?(?:звук\s+|музыку\s+)?"
    r"(?:громче|погромче|прибавь|увеличь|louder|volume up)"
    r"(?:\s+(?:звук|громкость))?(?:\s+на\s+(?P<n>[\w ]+?)(?:\s*(?:%|процент\w*))?)?$"
)
def _volume_up(m):
    n = parse_number(m.group("n")) if m.group("n") else None
    return Intent("volume_change", {"delta": n or 10})


@rule(
    r"^(?:сделай\s+)?(?:звук\s+|музыку\s+)?"
    r"(?:тише|потише|убавь|уменьши|quieter|volume down)"
    r"(?:\s+(?:звук|громкость))?(?:\s+на\s+(?P<n>[\w ]+?)(?:\s*(?:%|процент\w*))?)?$"
)
def _volume_down(m):
    n = parse_number(m.group("n")) if m.group("n") else None
    return Intent("volume_change", {"delta": -(n or 10)})


@rule(r"^(?:какая|сколько)\s+(?:сейчас\s+)?громкость$")
def _volume_get(m):
    return Intent("volume_get")


# -- media ----------------------------------------------------------------------

_MEDIA_OBJ = r"(?:\s+(?:музыку|музыка|трек|песню|видео|воспроизведение))?"


@rule(rf"^(?:пауза|на паузу|поставь на паузу|останови|стоп|pause){_MEDIA_OBJ}$")
@rule(rf"^(?:продолжи|продолжай|сними с паузы|играй|resume|play){_MEDIA_OBJ}$")
def _play_pause(m):
    return Intent("media", {"command": "play_pause"})


@rule(
    r"^(?:следующий|следующая|следующую|дальше|переключи|скипни|пропусти|next)"
    r"(?:\s+(?:трек|песня|песню|композиция|композицию|видео|track|song))?$"
)
def _next(m):
    return Intent("media", {"command": "next"})


@rule(
    r"^(?:предыдущий|предыдущая|предыдущую|прошлый|прошлую|верни|previous)"
    r"(?:\s+(?:трек|песня|песню|композиция|композицию|видео|track|song))$"
)
def _previous(m):
    return Intent("media", {"command": "previous"})


# -- time -------------------------------------------------------------------------


@rule(
    r"^(?:сколько\s+(?:сейчас\s+)?времени|который\s+(?:сейчас\s+)?час|what time is it)$"
)
def _time(m):
    return Intent("time")


@rule(r"^(?:какое\s+сегодня\s+число|какая\s+сегодня\s+дата|какой\s+сегодня\s+день)$")
def _date(m):
    return Intent("date")


# -- registry maintenance --------------------------------------------------------


@rule(r"^обнови\s+список\s+(?:программ|приложений|игр)$|^refresh apps$")
def _refresh(m):
    return Intent("refresh_apps")


@rule(r"^(?:какие\s+(?:у меня\s+)?(?:есть\s+)?игры|список игр|покажи (?:мои )?игры)$")
def _list_games(m):
    return Intent("list_games")


@rule(r"^запомни\s+(?:что\s+)?(?P<alias>.+?)\s+(?:это|значит|=)\s+(?P<target>.+)$")
def _alias(m):
    return Intent("add_alias", {"alias": m.group("alias"), "target": m.group("target")})


@rule(r"^(?:история команд|последние команды|что ты (?:сделал|делал)(?: последн\w+)?)$")
def _history(m):
    return Intent("history")


# -- web --------------------------------------------------------------------------


@rule(
    r"^(?:найди|поищи|ищи|покажи|включи|поставь|запусти|открой)\s+(?:мне\s+)?"
    r"(?:что-нибудь\s+|что-то\s+|видео\s+|ролик\s+)?(?:на|в)\s+"
    r"(?:ютубе|ютуб|youtube)\s+(?:про\s+|о\s+|об\s+)?(?P<q>.+)$"
)
def _youtube_search(m):
    return Intent("web_search", {"engine": "youtube", "query": m.group("q")})


@rule(
    r"^(?:найди|поищи|покажи|включи|поставь)\s+(?:мне\s+)?(?P<q>.+?)\s+"
    r"(?:на|в)\s+(?:ютубе|youtube)$"
)
def _youtube_search_trailing(m):
    return Intent("web_search", {"engine": "youtube", "query": m.group("q")})


@rule(r"^(?:найди|поищи|ищи)\s+(?:в|на)\s+(?:яндексе|yandex)\s+(?P<q>.+)$")
def _yandex_search(m):
    return Intent("web_search", {"engine": "yandex", "query": m.group("q")})


@rule(
    r"^(?:(?:найди|поищи|ищи)\s+(?:в|на)\s+(?:интернете|гугле|google|сети)"
    r"|загугли|погугли|google)\s+(?P<q>.+)$"
)
def _google_search(m):
    return Intent("web_search", {"engine": "google", "query": m.group("q")})


# -- files and folders -------------------------------------------------------------


@rule(
    r"^создай\s+(?:новую\s+)?папку\s+(?P<name>.+?)"
    r"(?P<where>\s+(?:на рабочем столе|в документах|в загрузках|в изображениях|"
    r"в видео|в музыке))?$"
)
def _create_folder(m):
    where = (m.group("where") or "").strip()
    return Intent(
        "create_folder",
        {"name": m.group("name"), "folder": _FOLDER_IN.get(where, "desktop")},
    )


@rule(r"^(?:найди|поищи|где)\s+(?:файл|документ)\s+(?P<q>.+)$")
def _find_file(m):
    return Intent("find_file", {"query": m.group("q")})


@rule(r"^(?:открой|запусти)\s+(?P<n>\w+)(?:\s+(?:файл|результат|вариант))?$")
def _open_result(m):
    n = _ORDINALS.get(m.group("n"))
    return Intent("open_result", {"index": n}) if n else None


@rule(r"^(?:открой)\s+(?:файл|документ)\s+(?P<q>.+)$")
def _open_file(m):
    return Intent("open_file", {"query": m.group("q")})


@rule(r"^(?:удали|удалить|сотри)\s+(?:файл|документ)\s+(?P<q>.+)$")
def _delete_file(m):
    return Intent("delete_file", {"query": m.group("q")})


@rule(r"^(?:открой|покажи)\s+(?:папку\s+)?(?P<f>[\w ]+)$")
def _open_folder(m):
    words = m.group("f").strip()
    explicit = m.group(0).split()[1:2] == ["папку"]
    folder = FOLDER_WORDS.get(words)
    if folder is None:
        return None
    # "открой музыку" means the music app; the folder needs "папку".
    if folder == "music" and not explicit:
        return None
    return Intent("open_folder", {"folder": folder})


# -- apps, games, sites -----------------------------------------------------------


@rule(r"^(?:установи|скачай|загрузи|install)\s+(?:игру\s+)?(?P<name>.+)$")
def _install(m):
    return Intent("install_game", {"name": m.group("name")})


@rule(
    r"^(?:закрой|закрыть|выключи|выруби|заверши|close|quit)\s+"
    r"(?:принудительно|насильно)\s+(?P<name>.+)$"
)
@rule(r"^(?:убей|kill)\s+(?:процесс\s+)?(?P<name>.+)$")
def _force_close(m):
    return Intent("close_app", {"name": m.group("name"), "force": True})


@rule(
    r"^(?:закрой|закрыть|выключи|выруби|заверши|close|quit)\s+"
    r"(?:игру\s+|программу\s+|приложение\s+)?(?P<name>.+)$"
)
def _close(m):
    return Intent("close_app", {"name": m.group("name"), "force": False})


@rule(
    r"^(?P<verb>открой|открыть|запусти|запустить|включи|включить|поставь|"
    r"зайди в|давай|open|launch)\s+(?:мне\s+|нам\s+)?"
    r"(?:игру\s+|программу\s+|приложение\s+|сайт\s+)?"
    r"(?P<name>.+)$"
)
def _open(m):
    # An English "open X" that names no known app goes to the model instead.
    strict = m.group("verb") in ("open", "launch")
    return Intent("open", {"name": m.group("name"), "strict": strict})


_WAKE_FORMS = ("джарвис", "jarvis")


def _misheard_wake_word(word: str) -> bool:
    """Speech recognition often mangles the name: "лярвись", "джервис"."""
    word = word.strip(".,!?")
    if len(word) < 4:
        return False
    return any(
        difflib.SequenceMatcher(None, word, form).ratio() >= 0.5
        or word.endswith(("рвис", "рвись", "rvis"))
        for form in _WAKE_FORMS
    )


def parse(text: str) -> Optional[Intent]:
    """Return the command in *text*, or ``None`` if it is not a command."""
    t = normalize_utterance(text)
    if not t:
        return None
    intent = _match(t)
    if intent is None:
        first, _, rest = t.partition(" ")
        if rest and _misheard_wake_word(first):
            intent = _match(normalize_utterance(rest))
    return intent


def _match(t: str) -> Optional[Intent]:
    for pattern, build in _RULES:
        match = pattern.match(t)
        if match:
            intent = build(match)
            if intent is not None:
                return intent
    return None


__all__ = ["FOLDER_WORDS", "Intent", "normalize_utterance", "parse", "parse_number"]
