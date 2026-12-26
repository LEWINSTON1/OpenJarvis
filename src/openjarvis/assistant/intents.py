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


# -- monitoring questions (stage 9) -----------------------------------------------

_Q = r"(?:какая|какой|какое|сколько|покажи|проверь|скажи|как|какова)"
_CPU = r"(?:процессор\w*|цп|cpu)"
_GPU = r"(?:видеокарт\w*|видюх\w*|видяхи|видяха|gpu|графическ\w+\s+процессор\w*)"
_RAM = r"(?:оперативн\w*(?:\s+памят\w*)?|оперативк\w*|озу|ram|памят\w*)"


@rule(
    r"^(?:проверь|измерь|замерь|какая|покажи|узнай)\s+(?:мне\s+)?(?:у\s+меня\s+)?"
    r"скорость\s+(?:интернета|инета|сети|загрузки|соединения)$"
)
@rule(r"^(?:спидтест|speedtest|тест\s+скорости(?:\s+интернета)?)$")
@rule(r"^(?:быстрый|быстро\s+ли\s+работает)\s+(?:ли\s+)?(?:у\s+меня\s+)?интернет$")
def _speed_test(m):
    return Intent("speed_test", {})


@rule(rf"^(?:{_Q}\s+)?(?:у\s+меня\s+)?температур\w*\s+{_CPU}$")
@rule(rf"^(?:{_Q}\s+)?(?:горяч\w+|греется|нагрелся|перегрелся)\s+(?:ли\s+)?{_CPU}$")
def _cpu_temp(m):
    return Intent("cpu_temp", {})


@rule(
    rf"^(?:{_Q}\s+)?(?:у\s+меня\s+)?(?:температур\w*|загрузк\w*|нагрузк\w*|"
    rf"состояни\w*)?\s*{_GPU}$"
)
@rule(rf"^(?:{_Q}\s+)?(?:горяч\w+|греется|нагрелась|перегрелась)\s+(?:ли\s+)?{_GPU}$")
@rule(rf"^(?:{_Q}\s+)?(?:загружен\w*|занят\w*)\s+{_GPU}$")
@rule(r"^(?:сколько|какая)\s+(?:занято\s+|свободно\s+)?видеопамят\w*$")
def _gpu_status(m):
    return Intent("gpu_status", {})


@rule(rf"^(?:{_Q}\s+)?(?:у\s+меня\s+)?(?:загрузк\w*|нагрузк\w*)\s+{_CPU}$")
@rule(rf"^(?:{_Q}\s+|насколько\s+)?(?:загружен\w*|занят\w*)\s+{_CPU}$")
def _cpu_status(m):
    return Intent("cpu_status", {})


@rule(
    rf"^(?:{_Q}\s+)?(?:у\s+меня\s+)?(?:свободн\w*|занят\w*|осталось|есть)?\s*{_RAM}"
    r"(?:\s+(?:свободно|занято|осталось|есть))?$"
)
@rule(rf"^сколько\s+(?:у\s+меня\s+)?(?:свободно|занято|осталось)\s+{_RAM}$")
def _ram_status(m):
    if "диск" in m.group(0):
        return None
    return Intent("ram_status", {})


@rule(
    rf"^(?:что|кто|какие\s+программы)\s+(?:так\s+)?(?:грузит|нагружает|ест|жрет|"
    rf"занимает)\s+{_CPU}$"
)
@rule(r"^(?:какие\s+)?процессы\s+(?:грузят|нагружают)\s+(?:процессор|компьютер|комп)$")
def _top_cpu(m):
    return Intent("top_processes", {"by": "cpu"})


@rule(
    rf"^(?:что|кто|какие\s+программы)\s+(?:так\s+)?(?:ест|жрет|занимает|грузит)\s+{_RAM}$"
)
@rule(
    r"^(?:какие|покажи|покажи\s+мне)\s+(?:запущенные\s+)?(?:процессы|программы)"
    r"(?:\s+(?:запущены|работают|открыты))?$"
)
@rule(r"^(?:что|какие\s+программы)\s+(?:сейчас\s+)?(?:запущено|работает)\s+на\s+(?:компьютере|пк)$")
def _top_memory(m):
    return Intent("top_processes", {"by": "memory"})


@rule(
    r"^(?:сколько|какой|какая|проверь|покажи)\s+(?:у\s+меня\s+)?(?:заряд\w*|батаре\w*)"
    r"(?:\s+(?:осталось|батареи|ноутбука))?$"
)
@rule(r"^(?:заряд|батарея)$|^сколько\s+(?:процентов\s+)?(?:осталось\s+)?заряда$")
def _battery(m):
    return Intent("battery_status", {})


@rule(
    r"^(?:сколько|как\s+долго)\s+(?:уже\s+)?(?:работает|включен)\s+(?:мой\s+)?"
    r"(?:компьютер|комп|пк|ноутбук|система)$"
)
@rule(r"^(?:когда|давно\s+ли)\s+(?:я\s+)?(?:перезагружал\w*|включал\w*)\s+(?:компьютер|пк|ноутбук)$")
def _uptime(m):
    return Intent("uptime", {})


# -- tasks with several steps (stage 7) --------------------------------------------

_MACHINE = r"(?:компьютер\w*|комп\w*|пк|ноутбук\w*|ноут\w*|систем\w*|железо)"


@rule(
    rf"^(?:подготовь|подготовить|настрой|оптимизируй|разгрузи)\s+(?:мой\s+)?{_MACHINE}"
    r"\s+(?:к|для)\s+(?:игре|игр[аеы]?|играм|гейминга|катке)$"
)
@rule(r"^(?:включи|запусти|активируй)\s+игровой\s+режим$|^игровой\s+режим$")
@rule(r"^(?:хочу|буду|собираюсь)\s+(?:поиграть|играть)(?:\s+подготовь\s+\w+)?$")
def _game_mode(m):
    return Intent("game_mode", {})


@rule(
    r"^(?:верни|открой|запусти)\s+(?:обратно\s+)?(?:закрытые\s+|мои\s+)?программы"
    r"(?:\s+обратно)?$"
)
@rule(r"^(?:выключи|отключи)\s+игровой\s+режим$")
def _restore_apps(m):
    return Intent("restore_apps", {})


@rule(
    rf"^(?:проверь|покажи|какое|как)\s+(?:там\s+)?(?:состояние\s+)?(?:моего\s+|мой\s+)?{_MACHINE}"
    r"(?:\s+(?:в\s+порядке|себя\s+чувствует))?$"
)
@rule(rf"^(?:состояние|диагностика|нагрузка|загрузка)\s+(?:моего\s+)?{_MACHINE}$")
@rule(
    r"^(?:что|кто)\s+(?:так\s+)?(?:грузит|нагружает|тормозит|ест)\s+"
    rf"(?:{_MACHINE}|процессор|память|оперативку|видеокарту)$"
)
@rule(r"^(?:почему|чего)\s+(?:тормозит|лагает|виснет)\s+" + _MACHINE + r"$")
@rule(r"^(?:насколько|как)\s+загружен\w*\s+" + _MACHINE + r"$")
def _system_status(m):
    return Intent("system_status", {})


# -- Windows controls (stage 6) ----------------------------------------------------

_BRIGHT = r"(?:яркость|яркости|brightness)"


@rule(rf"^(?:какая|сколько)\s+{_BRIGHT}$|^{_BRIGHT}$")
def _brightness_get(m):
    return Intent("brightness_get", {})


@rule(
    rf"^(?:сделай\s+|поставь\s+|установи\s+)?{_BRIGHT}\s+(?:на\s+)?(?P<n>\S+(?:\s+\S+)?)"
    r"(?:\s*(?:%|процент\w*))?$"
)
def _brightness_set(m):
    n = parse_number(m.group("n"))
    if n is None:
        word = m.group("n").strip()
        n = {"максимум": 100, "максимальная": 100, "минимум": 0}.get(word)
    if n is None:
        return None
    return Intent("brightness_set", {"percent": max(0, min(100, n))})


@rule(r"^(?:сделай\s+)?(?:экран\s+)?(?:ярче|посветлее|светлее)(?:\s+экран)?$")
@rule(rf"^(?:прибавь|увеличь|подними)\s+{_BRIGHT}$")
def _brighter(m):
    return Intent("brightness_change", {"delta": 20})


@rule(r"^(?:сделай\s+)?(?:экран\s+)?(?:темнее|потемнее|тусклее)(?:\s+экран)?$")
@rule(rf"^(?:убавь|уменьши|понизь|снизь)\s+{_BRIGHT}$")
def _darker(m):
    return Intent("brightness_change", {"delta": -20})


@rule(
    r"^(?:сделай|сними|заскринь|скринни)\s+(?:мне\s+)?(?:скриншот|скрин|снимок\s+экрана)?"
    r"\s*(?P<win>окна|этого\s+окна|активного\s+окна)?$"
)
@rule(r"^(?:скриншот|скрин|screenshot)(?:\s+(?P<win>окна))?$")
def _screenshot(m):
    text = m.group(0)
    if not re.search(r"скрин|снимок|screenshot", text):
        return None
    return Intent("screenshot", {"window": bool(m.group("win"))})


@rule(r"^(?:открой|включи|выключи|покажи|настрой)\s+(?:блютуз|bluetooth)$")
def _bluetooth(m):
    return Intent("open_settings", {"page": "bluetooth"})


@rule(
    r"^(?:проверь|покажи|какой|какая)\s+(?:мой\s+|у\s+меня\s+)?(?:интернет|инет|сеть|"
    r"wi\s?fi|вай\s?фай|вайфай|подключение|скорость\s+интернета)$"
)
@rule(r"^(?:есть\s+ли|работает\s+ли)\s+(?:у\s+меня\s+)?(?:интернет|инет|wi\s?fi|вай\s?фай)$")
@rule(r"^(?:интернет|инет)\s+(?:работает|есть|пропал|не\s+работает|тупит)$")
def _network_check(m):
    return Intent("network_check", {})


@rule(
    r"^(?:проверь|покажи|сколько)\s+(?:свободного\s+)?(?:место|места|диск|диски|память)"
    r"(?:\s+на\s+(?:диске|дисках|компьютере|компе))?(?:\s+\w)?$"
)
@rule(
    r"^(?:у\s+меня\s+)?(?:заканчивается|кончается|мало|не\s+хватает)\s+(?:свободного\s+)?"
    r"мест[ао](?:\s+на\s+(?:диске|компьютере|компе))?(?:\s+\w)?$"
)
@rule(r"^(?:освободи|почисти)\s+(?:место|диск)(?:\s+на\s+(?:диске|компьютере))?$")
def _disk_check(m):
    return Intent("disk_check", {})


@rule(r"^(?:очисти|почисти|удали)\s+(?:временные\s+файлы|темп|temp|папку\s+temp)$")
def _clean_temp(m):
    return Intent("clean_temp", {})


@rule(r"^(?:очисти|почисти|опустоши|освободи)\s+корзину$|^empty recycle bin$")
def _empty_recycle_bin(m):
    return Intent("empty_recycle_bin", {})


# -- media ----------------------------------------------------------------------

_MEDIA_OBJ = r"(?:\s+(?:музыку|музыка|трек|песню|видео|воспроизведение))?"

_MUSIC_WORDS = (
    r"(?:музыку|музыка|музон|музончик|песни|песню|песенку|трек|треки|плейлист)"
)


# -- playlists and favourite artists ----------------------------------------------

_PL = r"(?:плейлист|плейлиста|плейлисте|playlist)"
_SONG = r"(?:песню|песня|трек|композицию)"
_THIS_SONG = r"(?:эту|этот|текущую|текущий|сейчас\s+играющую)\s+" + _SONG
_ARTIST = r"(?:артист|артиста|исполнитель|исполнителя|группа|группу|певец|певица|рэпер)"


@rule(rf"^(?:какие|покажи|перечисли|список)\s+(?:у\s+меня\s+|мои\s+)?{_PL}\w*$")
def _playlist_list(m):
    return Intent("playlist_list")


@rule(rf"^(?:создай|сделай|заведи|создать)\s+(?:новый\s+)?{_PL}\s+(?P<name>.+)$")
def _playlist_create(m):
    return Intent("playlist_create", {"name": m.group("name")})


@rule(rf"^(?:удали|убери|сотри)\s+{_PL}\s+(?P<name>.+)$")
def _playlist_delete(m):
    return Intent("playlist_delete", {"name": m.group("name")})


@rule(
    rf"^(?:что|какие\s+песни|какие\s+треки|покажи|что\s+есть)\s+(?:есть\s+)?"
    rf"(?:в\s+)?{_PL}\s+(?P<name>.+)$"
)
def _playlist_show(m):
    return Intent("playlist_show", {"name": m.group("name")})


@rule(
    rf"^(?:добавь|сохрани|закинь|запиши|кинь)\s+{_THIS_SONG}\s+в\s+"
    rf"(?:{_PL}\s+)?(?P<name>.+)$"
)
@rule(rf"^(?:добавь|сохрани|запомни|лайкни)\s+{_THIS_SONG}(?:\s+в\s+избранное)?$")
@rule(r"^(?:мне\s+)?(?:нравится|понравилась)\s+эта\s+(?:песня|композиция)$")
def _playlist_add_current(m):
    name = m.groupdict().get("name") or "избранное"
    return Intent("playlist_add_current", {"name": name})


@rule(rf"^(?:добавь|закинь|кинь)\s+в\s+{_PL}\s+(?P<name>.+?)\s+{_SONG}\s+(?P<q>.+)$")
@rule(
    rf"^(?:добавь|закинь|кинь)\s+(?:{_SONG}\s+)?(?P<q>.+?)\s+в\s+{_PL}\s+(?P<name>.+)$"
)
@rule(rf"^(?:добавь|закинь|кинь)\s+(?:{_SONG}\s+)?(?P<q>.+?)\s+в\s+избранное$")
def _playlist_add(m):
    name = m.groupdict().get("name") or "избранное"
    return Intent("playlist_add", {"name": name, "query": m.group("q")})


@rule(rf"^(?:удали|убери|выкинь)\s+из\s+{_PL}\s+(?P<name>.+?)\s+{_SONG}\s+(?P<q>.+)$")
@rule(
    rf"^(?:удали|убери|выкинь)\s+(?:{_SONG}\s+)?(?P<q>.+?)\s+из\s+{_PL}\s+(?P<name>.+)$"
)
@rule(
    rf"^(?:удали|убери|выкинь)\s+(?P<q>\w+\s+)?{_SONG}\s+из\s+{_PL}\s+"
    r"(?P<name>.+)$"
)
def _playlist_remove(m):
    query = (m.groupdict().get("q") or "").strip()
    if not query:
        return None
    if re.fullmatch(_THIS_SONG, query) or query in ("эту", "этот"):
        query = "эту"
    return Intent("playlist_remove", {"name": m.group("name"), "query": query})


@rule(
    rf"^(?:включи|включить|запусти|поставь|играй|вруби|врубай|давай|play)\s+"
    rf"(?:мой\s+)?{_PL}\s+(?P<name>.+?)"
    r"(?P<shuffle>\s+(?:вперемешку|в\s+случайном\s+порядке|рандомно|шафл))?$"
)
@rule(rf"^(?:перемешай|включи\s+вперемешку|включи\s+рандомно)\s+{_PL}\s+(?P<name>.+)$")
@rule(
    r"^(?:включи|поставь|запусти|вруби)\s+(?:мое\s+|моё\s+)?(?P<name>избранное)"
    r"(?P<shuffle>\s+(?:вперемешку|в\s+случайном\s+порядке|рандомно))?$"
)
def _playlist_play(m):
    groups = m.groupdict()
    shuffle = bool(groups.get("shuffle")) or m.string.startswith(
        ("перемешай", "включи вперемешку", "включи рандомно")
    )
    return Intent("playlist_play", {"name": groups["name"], "shuffle": shuffle})


@rule(rf"^(?:останови|выключи|хватит|стоп)\s+{_PL}$")
def _playlist_stop(m):
    return Intent("playlist_stop")


@rule(
    rf"^(?:мой|моя)\s+любим\w*\s+{_ARTIST}\s+(?:это\s+|-\s+)?(?P<a>.+)$"
    rf"|^(?:добавь|запомни|запиши)\s+(?P<b>.+?)\s+в\s+(?:мои\s+)?любимы[хе]"
    rf"(?:\s+(?:артист\w*|исполнител\w*|музык\w*))?$"
)
def _favorite_add(m):
    return Intent("favorite_add", {"artist": (m.group("a") or m.group("b")).strip()})


@rule(
    r"^(?:удали|убери|выкинь)\s+(?P<a>.+?)\s+из\s+(?:моих\s+)?любимых"
    r"(?:\s+(?:артист\w*|исполнител\w*))?$"
)
def _favorite_remove(m):
    return Intent("favorite_remove", {"artist": m.group("a").strip()})


@rule(
    r"^(?:какие|кто)\s+(?:у\s+меня\s+)?(?:мои\s+)?любимы\w*\s*"
    r"(?:артист\w*|исполнител\w*|группы)?$"
    r"|^кого\s+я\s+люблю\s+слушать$"
)
def _favorite_list(m):
    return Intent("favorite_list")


@rule(
    r"^(?:включи|поставь|вруби|давай|запусти)\s+(?:мне\s+)?"
    r"(?:что-нибудь|что\s+нибудь|что-то|что\s+то|чего-нибудь)\s+"
    r"(?:из\s+)?(?:любимого|моего\s+любимого|любимых|моих\s+любимых|моего)$"
    r"|^(?:включи|поставь|вруби)\s+(?:мою\s+)?любимую\s+музыку$"
    r"|^(?:включи|поставь|вруби)\s+(?:моих\s+)?любимых\s+(?:артистов|исполнителей)$"
)
def _play_favorite(m):
    return Intent("play_favorite")


@rule(
    r"^(?:включи|включить|запусти|запустить|поставь|вруби|врубай|давай|играй|"
    r"сыграй|хочу|play)\s+(?:мне\s+|нам\s+)?(?:послушать\s+)?"
    r"(?:какую-нибудь\s+|какую-то\s+|какую то\s+|мою\s+|любимую\s+|"
    r"немного\s+|что-нибудь\s+|что-то\s+)?(?:из\s+)?"
    rf"{_MUSIC_WORDS}(?:\s+в\s+(?:яндекс\s+)?музыке)?$"
)
@rule(r"^(?:хочу\s+)?(?:послушать|послушаем)\s+музыку$")
@rule(r"^(?:включи|запусти|вруби|врубай|поставь)\s+" + r"яндекс\s*музыку$")
def _play_music(m):
    return Intent("play_music")


_YM = r"(?:яндекс\s*музык[еуиа]|яндекс\s*music|yandex\s*music|яндексе)"
_PLAY_VERB = (
    r"(?:включи|включить|поставь|запусти|вруби|врубай|играй|сыграй|найди|давай|play)"
)


@rule(
    r"^"
    + _PLAY_VERB
    + r"\s+(?:мне\s+)?(?:через|в|на|из)\s+"
    + _YM
    + r"\s+(?:песню\s+|песни\s+|трек\s+|треки\s+|альбом\s+|музыку\s+|"
    r"исполнителя\s+|артиста\s+|группу\s+)?(?P<q>.+)$"
)
@rule(
    r"^" + _PLAY_VERB + r"\s+(?:мне\s+)?(?P<q>.+?)\s+(?:через|в|на|из)\s+" + _YM + "$"
)
@rule(
    r"^" + _PLAY_VERB + r"\s+(?:мне\s+)?(?:песню|песни|трек|треки|альбом|"
    r"музыку|исполнителя|артиста|группу)\s+(?P<q>.+)$"
)
def _yandex_play(m):
    query = m.group("q").strip()
    if not query or re.fullmatch(_MUSIC_WORDS, query):
        return None
    return Intent("yandex_play", {"query": query})


@rule(
    r"^(?:что|какая|какой|какую)\s+(?:сейчас\s+)?(?:играет|за\s+песня|"
    r"за\s+трек|песня\s+играет|трек\s+играет|песня|трек)(?:\s+сейчас)?$"
)
def _now_playing(m):
    return Intent("now_playing")


@rule(rf"^(?:пауза|на паузу|поставь на паузу|останови|стоп|pause){_MEDIA_OBJ}$")
@rule(rf"^(?:продолжи|продолжай|сними с паузы|играй|resume|play){_MEDIA_OBJ}$")
def _play_pause(m):
    return Intent("media", {"command": "play_pause"})


@rule(
    r"^(?:(?:включи|поставь|давай|играй)\s+)?"
    r"(?:следующий|следующая|следующую|дальше|переключи|скипни|пропусти|next)"
    r"(?:\s+(?:трек|песня|песню|композиция|композицию|видео|track|song))?$"
)
def _next(m):
    return Intent("media", {"command": "next"})


@rule(
    r"^(?:(?:включи|поставь|давай)\s+)?"
    r"(?:предыдущий|предыдущая|предыдущую|прошлый|прошлую|верни|previous)"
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


# -- mail and Telegram (stage 4) --------------------------------------------------

_REF_ORDINALS = {
    "первое": 1, "первый": 1, "первую": 1, "второе": 2, "второй": 2, "вторую": 2,
    "третье": 3, "третий": 3, "третью": 3, "четвертое": 4, "четвертый": 4,
    "четвертую": 4, "пятое": 5, "пятый": 5, "пятую": 5, "шестое": 6, "шестой": 6,
    "седьмое": 7, "седьмой": 7, "восьмое": 8, "восьмой": 8, "девятое": 9,
    "девятый": 9, "десятое": 10, "десятый": 10, "последнее": -1, "последний": -1,
    "последнюю": -1, "новое": -1, "свежее": -1,
}  # fmt: skip
_NUM = r"(?:\d{1,2}|один|одно|два|три|четыре|пять|шесть|семь|восемь|девять|десять)"
_ORD = "(?:" + "|".join(_REF_ORDINALS) + ")"
_LETTER = r"(?:письм\w*)"
_MAIL = r"(?:почт\w*|gmail|джимейл\w*|имейл\w*|email)"
_TG = r"(?:телеграм\w*|телеге|телега|телегу|тг|telegram)"


def number_ref(text: Optional[str]) -> Optional[int]:
    """ "2", "второе", "номер два", "последнее" (-1)."""
    if not text:
        return None
    text = text.replace("номер", "").strip()
    if text in _REF_ORDINALS:
        return _REF_ORDINALS[text]
    if text.isdigit():
        return int(text)
    n = _NUM_WORDS.get(text) if text != "одно" else 1
    return n


_MAIL_REF = (
    rf"(?:{_LETTER}\s+(?:номер\s+)?(?P<n>{_NUM})|(?P<o>{_ORD})\s+{_LETTER}"
    rf"|{_LETTER}\s+от\s+(?P<who>.+?))"
)


@rule(
    rf"^(?:проверь|посмотри|покажи|прочитай|прочти|глянь)\s+(?:мою\s+|мои\s+)?"
    rf"(?:{_MAIL}|(?:новые\s+)?письма)(?:\s+в\s+{_MAIL})?$"
    rf"|^(?:что|есть\s+что\s*-?\s*(?:нибудь|то))\s+(?:новое\s+)?(?:на|в)\s+{_MAIL}$"
    rf"|^(?:есть\s+(?:ли\s+)?|какие\s+(?:у\s+меня\s+)?(?:есть\s+)?)?(?:новые\s+)?"
    rf"письма(?:\s+(?:на|в)\s+{_MAIL})?$"
    r"|^(?:мне\s+)?(?:кто\s+)?(?:пришли|пришло)\s+(?:ли\s+)?(?:новые\s+)?письм\w*$"
)
def _mail_check(m):
    return Intent("mail_check")


@rule(
    rf"^(?:кратко|коротко|перескажи|резюмируй|суть|о\s+ч[её]м|что\s+в)\s+"
    rf"(?:в\s+)?{_MAIL_REF}$"
)
def _mail_summary(m):
    return Intent(
        "mail_summary", {"n": number_ref(m.group("n") or m.group("o")),
                         "who": m.group("who")}
    )  # fmt: skip


@rule(rf"^(?:прочитай|прочти|зачитай|открой|покажи|проверь)\s+{_MAIL_REF}$")
def _mail_read(m):
    return Intent(
        "mail_read", {"n": number_ref(m.group("n") or m.group("o")),
                      "who": m.group("who")}
    )  # fmt: skip


@rule(
    rf"^(?:ответь|напиши\s+ответ|подготовь\s+ответ|составь\s+ответ|черновик\s+ответа)"
    rf"\s+на\s+(?:{_LETTER}\s+(?:номер\s+)?(?P<n>{_NUM})|(?P<o>{_ORD})\s+{_LETTER})"
    r"(?:\s+(?:что|текстом|так)?\s*(?P<body>.+))?$"
)
def _mail_reply(m):
    body = (m.group("body") or "").strip() or None
    return Intent(
        "mail_reply", {"n": number_ref(m.group("n") or m.group("o")), "body": body}
    )


@rule(
    rf"^(?:проверь|посмотри|покажи|прочитай|прочти|глянь|открой\s+новые)\s+"
    rf"(?:мой\s+|мои\s+)?(?:{_TG}|(?:новые\s+)?сообщения(?:\s+в\s+{_TG})?)$"
    rf"|^(?:что|есть\s+что\s*-?\s*(?:нибудь|то))\s+(?:новое\s+)?(?:в|на)\s+{_TG}$"
    rf"|^(?:есть\s+(?:ли\s+)?|какие\s+(?:у\s+меня\s+)?(?:есть\s+)?)?(?:новые\s+)?"
    rf"сообщения(?:\s+(?:в|на)\s+{_TG})?$"
    rf"|^кто\s+(?:мне\s+)?(?:писал|написал|пишет)(?:\s+в\s+{_TG})?$"
)
def _tg_check(m):
    return Intent("tg_check")


_CHAT_REF = (
    rf"(?:чат\w*\s+(?:номер\s+)?(?P<n>{_NUM})|(?P<o>{_ORD})\s+чат\w*"
    r"|(?:чат\w*|переписк\w*|сообщени\w*|диалог\w*)\s+(?:с|со|от|в)\s+(?P<who>.+?)"
    r"|(?:с|от)\s+(?P<who2>.+?))"
)


@rule(
    rf"^(?:кратко|коротко|перескажи|резюмируй|о\s+ч[её]м\s+(?:пишут|говорят|речь))"
    rf"\s+(?:в\s+)?{_CHAT_REF}(?:\s+в\s+{_TG})?$"
)
def _tg_summary(m):
    return Intent(
        "tg_summary",
        {"n": number_ref(m.group("n") or m.group("o")),
         "who": m.group("who") or m.group("who2")},
    )  # fmt: skip


@rule(
    rf"^(?:прочитай|прочти|зачитай|открой|покажи)\s+{_CHAT_REF}(?:\s+в\s+{_TG})?$"
    rf"|^что\s+(?:мне\s+)?(?:пишет|написал|написала|пишут)\s+(?P<who3>.+?)"
    rf"(?:\s+в\s+{_TG})?$"
)
def _tg_read(m):
    return Intent(
        "tg_read",
        {"n": number_ref(m.group("n") or m.group("o")),
         "who": m.group("who") or m.group("who2") or m.group("who3")},
    )  # fmt: skip


@rule(
    rf"^(?:ответь|напиши|подготовь\s+ответ|составь\s+ответ)\s+"
    rf"(?:в\s+{_TG}\s+(?P<who>\S+)|(?P<who2>\S+)\s+в\s+{_TG}"
    rf"|в\s+чат\s+(?:номер\s+)?(?P<n>{_NUM})|в\s+(?P<o>{_ORD})\s+чат)"
    r"(?:\s+(?:что|текстом|так)?\s*(?P<body>.+))?$"
)
def _tg_reply(m):
    body = (m.group("body") or "").strip() or None
    return Intent(
        "tg_reply",
        {"n": number_ref(m.group("n") or m.group("o")),
         "who": m.group("who") or m.group("who2"), "body": body},
    )  # fmt: skip


# -- personal memory ------------------------------------------------------------

_KIND_WORDS = {
    "задач": "task", "дел": "task", "напоминани": "reminder", "заметк": "note",
    "заметок": "note", "событи": "event", "встреч": "event", "дни рождени": "birthday",
    "день рождени": "birthday", "дней рождени": "birthday",
}  # fmt: skip


def kind_from_word(word: str) -> Optional[str]:
    word = (word or "").strip()
    for stem, kind in _KIND_WORDS.items():
        if word.startswith(stem):
            return kind
    return None


@rule(
    r"^(?:напомни|напоминай|поставь напоминание|создай напоминание|"
    r"добавь напоминание|напоминание)\s+(?P<body>.+)$"
)
def _add_reminder(m):
    return Intent("add_reminder", {"body": m.group("body")})


@rule(r"^когда\s+(?:у\s+)?(?:(?P<a>.+?)\s+)?день рождения(?:\s+у\s+(?P<b>.+))?$")
def _when_birthday(m):
    who = (m.group("a") or m.group("b") or "").strip()
    return Intent("find_birthday", {"name": who}) if who else None


@rule(
    r"^(?:(?:покажи|какие|ближайшие|чьи)\s+)+(?:у\s+меня\s+)?"
    r"(?:ближайшие\s+)?дни рождения(?:\s+скоро)?$|^(?:мои\s+)?дни рождения$"
)
def _list_birthdays(m):
    return Intent("list_items", {"kind": "birthday"})


@rule(r"^(?:(?:запомни|запиши|добавь)\s+(?:что\s+)?)?(?P<body>.*\bдень рождения\b.+)$")
def _add_birthday(m):
    return Intent("add_birthday", {"body": m.group("body")})


@rule(
    r"^(?:добавь|запиши|создай|новая|новую)\s+(?:мне\s+)?(?:в\s+)?"
    r"(?:задачу|задача|дело|список дел|задачи)\s+(?P<body>.+)$"
)
def _add_task(m):
    return Intent("add_task", {"body": m.group("body")})


@rule(
    r"^(?:добавь|запиши|создай|запланируй)\s+(?:мне\s+)?(?:в\s+)?"
    r"(?:событие|встречу|календарь|в календарь)\s+(?P<body>.+)$"
)
def _add_event(m):
    return Intent("add_event", {"body": m.group("body")})


@rule(
    r"^(?:какие\s+(?:у\s+меня\s+)?|мои\s+|покажи\s+(?:мои\s+)?|список\s+|"
    r"прочитай\s+(?:мои\s+)?)(?P<what>задачи|задач|дела|напоминания|напоминаний|"
    r"события|заметки|заметок|встречи)(?:\s+есть)?$"
)
def _list_items(m):
    return Intent("list_items", {"kind": kind_from_word(m.group("what"))})


@rule(
    r"^(?:что\s+(?:у\s+меня|я\s+планировал|запланировано)|какие\s+(?:у\s+меня\s+)?"
    r"планы|мои\s+планы|(?:мое\s+|покажи\s+)?расписание|что\s+по\s+планам)"
    r"(?:\s+(?:на\s+)?(?P<when>сегодня|завтра|послезавтра|неделю|неделе|"
    r"этой неделе|эту неделю))?$"
)
def _agenda(m):
    when = m.group("when") or "сегодня"
    span = (
        "week"
        if "недел" in when
        else {
            "сегодня": "today",
            "завтра": "tomorrow",
            "послезавтра": "after_tomorrow",
        }[when]
    )
    return Intent("agenda", {"span": span})


@rule(
    r"^(?:отметь|пометь)\s+(?:задачу\s+)?(?P<q>.+?)\s+(?:как\s+)?"
    r"(?:выполненн\w*|сделанн\w*|готов\w*)$"
)
@rule(r"^(?:задача|задачу)\s+(?P<q>.+?)\s+(?:выполнена|сделана|готова)$")
@rule(
    r"^(?:я\s+)?(?:сделал|выполнил|закончил|сделала|выполнила)\s+(?:задачу\s+)?(?P<q>.+)$"
)
def _complete_item(m):
    return Intent("complete_item", {"query": m.group("q")})


@rule(
    r"^(?:удали|удалить|сотри|убери)\s+(?P<kind>задачу|напоминание|заметку|событие|"
    r"встречу|день рождения)\s+(?:про\s+|о\s+|об\s+|у\s+)?(?P<q>.+)$"
)
def _delete_item(m):
    return Intent(
        "delete_item", {"kind": kind_from_word(m.group("kind")), "query": m.group("q")}
    )


@rule(r"^забудь\s+(?:про\s+|о\s+|об\s+|что\s+)?(?P<q>.+)$")
def _forget(m):
    return Intent("delete_item", {"kind": None, "query": m.group("q")})


@rule(
    r"^отмени\s+(?P<kind>напоминание|задачу|событие|встречу)\s+"
    r"(?:про\s+|о\s+|об\s+)?(?P<q>.+)$"
)
def _cancel_item(m):
    return Intent(
        "cancel_item", {"kind": kind_from_word(m.group("kind")), "query": m.group("q")}
    )


@rule(r"^(?:перенеси|передвинь|сдвинь)\s+(?P<body>.+)$")
def _reschedule(m):
    return Intent("reschedule", {"body": m.group("body")})


@rule(
    r"^(?:что\s+ты\s+(?:знаешь|помнишь)|что\s+ты\s+запомнил|что\s+я\s+просил\s+"
    r"запомнить)(?:\s+(?:обо\s+мне|про\s+меня))?(?:\s+(?:про|о|об)\s+(?P<q>.+))?$"
)
@rule(r"^(?:найди|поищи)\s+в\s+(?:заметках|памяти)\s+(?P<q>.+)$")
def _recall(m):
    return Intent("recall", {"query": (m.group("q") or "").strip()})


@rule(r"^запомни\s+(?:что\s+)?(?P<alias>.+?)\s+(?:это|значит|=)\s+(?P<target>.+)$")
def _alias(m):
    return Intent("add_alias", {"alias": m.group("alias"), "target": m.group("target")})


@rule(r"^(?:запомни|запиши\s+заметку|запиши|заметка)\s+(?:что\s+)?(?P<body>.+)$")
def _add_note(m):
    return Intent("add_note", {"body": m.group("body")})


@rule(r"^(?:история команд|последние команды|что ты (?:сделал|делал)(?: последн\w+)?)$")
def _history(m):
    return Intent("history")


# -- web --------------------------------------------------------------------------


_YT = r"(?:ютубе|ютуб|youtube|ютьюбе|ютюбе)"
_YT_FILLER = (
    r"(?:что-нибудь\s+|что-то\s+|что то\s+|какую-нибудь\s+|какую-то\s+|"
    r"какую то\s+|какое-нибудь\s+|видео\s+|ролик\s+|видос\s+)?"
)


@rule(
    r"^(?:найди|поищи|ищи|покажи)\s+(?:мне\s+)?"
    + _YT_FILLER
    + r"(?:на|в)\s+"
    + _YT
    + r"\s+(?:про\s+|о\s+|об\s+)?(?P<q>.+)$"
)
@rule(r"^(?:найди|поищи|покажи)\s+(?:мне\s+)?(?P<q>.+?)\s+(?:на|в)\s+" + _YT + "$")
def _youtube_search(m):
    return Intent("web_search", {"engine": "youtube", "query": m.group("q")})


@rule(
    r"^(?:включи|поставь|запусти|открой|вруби|давай|play)\s+(?:мне\s+)?"
    + _YT_FILLER
    + r"(?:на|в)\s+"
    + _YT
    + r"\s+(?:про\s+|о\s+|об\s+)?(?P<q>.+)$"
)
@rule(
    r"^(?:включи|поставь|запусти|вруби|давай)\s+(?:мне\s+)?"
    + _YT_FILLER
    + r"(?P<q>.+?)\s+(?:на|в|с)\s+"
    + _YT
    + "$"
)
def _youtube_play(m):
    return Intent("youtube_play", {"query": m.group("q")})


@rule(r"^(?:найди|поищи|ищи)\s+(?:в|на)\s+(?:яндексе|yandex)\s+(?P<q>.+)$")
def _yandex_search(m):
    return Intent("web_search", {"engine": "yandex", "query": m.group("q")})


@rule(
    r"^(?:(?:найди|поищи|ищи)\s+(?:в|на)\s+(?:интернете|гугле|google|сети)"
    r"|загугли|погугли|google)\s+(?P<q>.+)$"
)
def _google_search(m):
    return Intent("web_search", {"engine": "google", "query": m.group("q")})


# -- documents and the internet (stage 8) -------------------------------------------

_DOCW = r"(?:документ\w*|файл\w*|pdf|пдф|ворд\w*|эксель\w*|таблиц\w*)"
_ABOUT = r"(?:о|об|обо|про|по|насчет)"
_NEWS = r"(?:новост\w*|новинк\w*)"
_LINK = r"(?:ссылк\w*|новост\w*|результат\w*|сайт\w*|статью|стать\w*)"
# «о первой новости», «о третьей ссылке»: the feminine and prepositional forms.
_LINK_ORD = {
    **_REF_ORDINALS,
    "первой": 1, "первом": 1, "второй": 2, "втором": 2, "третьей": 3, "третьем": 3,
    "четвертой": 4, "четвертом": 4, "пятой": 5, "пятом": 5, "последней": -1,
    "последнем": -1,
}  # fmt: skip
_LORD = "(?:" + "|".join(sorted(_LINK_ORD, key=len, reverse=True)) + ")"


@rule(
    rf"^(?:перескажи|расскажи|прочитай|прочти|кратко|коротко|резюмируй)\s+"
    rf"(?:мне\s+)?(?:что\s+в\s+)?(?P<o>{_ORD})\s+{_DOCW}$"
)
@rule(r"^(?:перескажи|прочитай|прочти)\s+(?:его|этот\s+файл|этот\s+документ|ее)$")
def _doc_summary_ref(m):
    o = m.groupdict().get("o")
    return Intent("doc_summary", {"index": number_ref(o) if o else -1})


@rule(
    rf"^(?:перескажи|прочитай|прочти|кратко|коротко|резюмируй|суть)\s+"
    rf"(?:мне\s+)?{_DOCW}\s+(?P<q>.+)$"
)
@rule(rf"^(?:о\s+ч[её]м|что\s+в|что\s+написано\s+в)\s+{_DOCW}\s+(?P<q>.+)$")
def _doc_summary(m):
    return Intent("doc_summary", {"query": m.group("q")})


@rule(
    r"^(?:найди|поищи|ищи)\s+(?:в\s+(?:документах|файлах)|внутри\s+файлов|"
    r"по\s+(?:содержимому|тексту)(?:\s+файлов)?)\s+(?:слово\s+|текст\s+|фразу\s+)?"
    r"(?P<q>.+)$"
)
@rule(
    r"^(?:найди|поищи)\s+(?:файл|документ)\s+(?:где|в\s+котором)\s+"
    r"(?:написано|есть|упоминается|говорится\s+о)\s+(?P<q>.+)$"
)
@rule(r"^в\s+каком\s+(?:файле|документе)\s+(?:написано|есть|упоминается)\s+(?P<q>.+)$")
def _search_in_files(m):
    return Intent("search_in_files", {"query": m.group("q")})


@rule(
    r"^(?:создай|сделай|создать)\s+(?:новый\s+)?(?:документ|вордовский\s+файл|"
    r"word\s+документ|текстовый\s+документ)\s+(?P<name>.+?)"
    r"(?:\s+(?:с\s+текстом|и\s+напиши|и\s+запиши|текст)\s+(?P<body>.+))?$"
)
def _create_doc(m):
    return Intent(
        "create_document", {"name": m.group("name"), "body": m.group("body") or ""}
    )


@rule(
    r"^(?:создай|сделай|создать)\s+(?:новую\s+)?(?:таблицу|эксель\w*|excel\s+файл)"
    r"\s+(?P<name>.+)$"
)
def _create_sheet(m):
    return Intent("create_document", {"name": m.group("name"), "kind": "xlsx"})


@rule(
    rf"^(?:найди|покажи|расскажи|какие|что\s+за|дай)?\s*(?:мне\s+)?(?:последние\s+|"
    rf"свежие\s+|главные\s+|новые\s+)?{_NEWS}(?:\s+(?:дня|сегодня|за\s+сегодня))?"
    rf"(?:\s+{_ABOUT}\s+(?P<q>.+?)|\s+(?P<q2>(?!дня|сегодня)\S.*?))?$"
)
@rule(r"^что\s+нового\s+(?:у|в|про|о|об)\s+(?P<q>.+)$")
def _web_news(m):
    d = m.groupdict()
    return Intent("web_news", {"query": d.get("q") or d.get("q2") or ""})


@rule(
    rf"^(?:найди|поищи|узнай|собери)\s+(?:мне\s+)?(?:информацию|инфу|сведения|данные)"
    rf"\s+(?:{_ABOUT}\s+)?(?P<q>.+?)(?P<rep>\s+и\s+(?:сделай|составь|подготовь)\s+"
    rf"(?:краткий\s+)?отч[её]т)?$"
)
@rule(
    rf"^(?:сделай|составь|подготовь)\s+(?:мне\s+)?(?:краткий\s+)?отч[её]т\s+"
    rf"{_ABOUT}\s+(?P<q>.+)$"
)
def _web_report(m):
    starts = m.group(0).startswith(("сделай", "составь", "подготовь"))
    rep = m.groupdict().get("rep") or starts
    return Intent("web_report", {"query": m.group("q"), "open_it": bool(rep)})


@rule(r"^(?:открой|покажи)\s+(?:последний\s+)?отч[её]т$")
@rule(r"^(?:сделай|составь|подготовь)\s+(?:мне\s+)?(?:краткий\s+)?отч[её]т$")
def _open_report(m):
    return Intent("open_report", {})


@rule(
    r"^(?:найди|открой|покажи|зайди\s+на|перейди\s+на)\s+(?:мне\s+)?официальн\w+\s+"
    r"сайт\s+(?P<name>.+)$"
)
@rule(r"^(?:какой|где)\s+официальн\w+\s+сайт\s+(?P<name>.+)$")
def _official_site(m):
    return Intent("official_site", {"name": m.group("name")})


@rule(r"^(?:сравни|сопоставь)\s+(?P<a>.+?)\s+(?:и|с|со|против|vs)\s+(?P<b>.+)$")
def _web_compare(m):
    return Intent("web_compare", {"a": m.group("a"), "b": m.group("b")})


@rule(r"^(?:сравни|сопоставь)\s+(?:два|две|пару)\s+.+$")
def _web_compare_vague(m):
    return Intent("web_compare_vague", {})


@rule(rf"^(?:открой|покажи)\s+(?P<o>{_LORD})\s+{_LINK}$")
def _open_link(m):
    return Intent("open_link", {"index": _LINK_ORD[m.group("o")]})


@rule(
    rf"^(?:подробнее|поподробнее|расскажи\s+подробнее|расскажи|перескажи|прочитай)"
    rf"\s+(?:о\s+|об\s+|про\s+)?(?P<o>{_LORD})(?:\s+{_LINK})?$"
)
def _read_link(m):
    return Intent("read_link", {"index": _LINK_ORD[m.group("o")]})


# -- buttons, fields and menu items in other programs ---------------------------------

_UI_ORD = {
    "первую": 1, "первый": 1, "первое": 1, "вторую": 2, "второй": 2, "второе": 2,
    "третью": 3, "третий": 3, "третье": 3, "четвертую": 4, "четвертый": 4,
    "пятую": 5, "пятый": 5, "шестую": 6, "шестой": 6, "седьмую": 7, "седьмой": 7,
    "восьмую": 8, "восьмой": 8, "девятую": 9, "девятый": 9, "десятую": 10,
    "десятый": 10,
}  # fmt: skip
_UI_O = "|".join(_UI_ORD) + r"|\d{1,2}"
_UI_APP = r"(?:\s+(?:в|во|на)\s+(?P<app>\S+(?:\s+\S+)?))?"
_UI_MEDIA = {"паузу", "пауза", "плей", "play", "воспроизведение"}


_PIC = r"(?:картинк\w*|фото\w*|изображени\w*|снимк\w*|скриншот\w*|скан\w*)"


@rule(
    r"^(?:что\s+(?:тут\s+|там\s+)?написано|прочитай|прочти|прочитай\s+текст|"
    r"распознай\s+текст|что\s+за\s+текст)\s+(?:на|в|с|со)\s+"
    r"(?:экране|окне|экрана|окна)(?:\s+(?:в|во|у)\s+(?P<app>.+))?$"
    r"|^(?:прочитай|прочти)\s+(?:экран|окно)(?:\s+(?:в|во|у)\s+(?P<app2>.+))?$"
)
def _screen_text(m):
    return Intent("screen_text", {"app": m.group("app") or m.group("app2")})


@rule(
    rf"^(?:прочитай|прочти|распознай|что\s+написано)\s+(?:текст\s+)?"
    rf"(?:на|с|со|в)\s+{_PIC}\s+(?P<q>.+)$"
)
def _image_text(m):
    return Intent("image_text", {"query": m.group("q")})


@rule(
    r"^(?:какие|что\s+за)\s+(?:тут\s+|здесь\s+)?(?:есть\s+)?"
    r"(?:кнопки|элементы|поля|пункты|вкладки)(?:\s+есть)?"
    r"(?:\s+(?:в|во|на)\s+(?P<app>.+?))?(?:\s+есть)?$"
    r"|^что\s+(?:тут\s+|здесь\s+)?можно\s+нажать(?:\s+(?:в|во|на)\s+(?P<app2>.+))?$"
)
def _ui_list(m):
    return Intent("ui_list", {"app": m.group("app") or m.group("app2")})


@rule(
    rf"^(?:нажми|кликни|щелкни|тыкни|выбери)\s+(?:на\s+)?(?:номер\s+|пункт\s+)?"
    rf"(?P<o>{_UI_O})(?:\s+(?:кнопку|пункт|элемент|вариант))?$"
)
def _ui_click_index(m):
    o = m.group("o")
    return Intent("ui_click", {"index": int(o) if o.isdigit() else _UI_ORD[o]})


@rule(
    r"^(?:введи|впиши|напиши|вставь|набери)\s+(?P<value>.+?)\s+(?:в|во)\s+"
    r"(?:(?:поле|строку|графу|окошко)\s+(?P<field>.+?)"
    r"|(?P<search>поиск|строку\s+поиска|поисковую\s+строку))"
    rf"{_UI_APP}$"
)
def _ui_type(m):
    field = m.group("field") or ("поиск" if m.group("search") else "")
    return Intent("ui_type", {"value": m.group("value"), "field": field,
                              "app": m.group("app")})  # fmt: skip


@rule(
    r"^(?:нажми|нажать|кликни|щелкни|тыкни)\s+(?:на\s+)?"
    r"(?:кнопку\s+|ссылку\s+|вкладку\s+|пункт\s+|значок\s+|иконку\s+|флажок\s+)?"
    rf"(?P<name>.+?){_UI_APP}$"
)
def _ui_click(m):
    if m.group("name") in _UI_MEDIA and not m.group("app"):
        return Intent("media", {"command": "play_pause"})
    return Intent("ui_click", {"name": m.group("name"), "app": m.group("app")})


@rule(
    r"^(?:выбери|отметь|поставь\s+галочку|сними\s+галочку)\s+(?:на\s+)?"
    r"(?:вкладку\s+|пункт\s+|вариант\s+|раздел\s+|флажок\s+)?"
    rf"(?P<name>.+?){_UI_APP}$"
)
def _ui_select(m):
    return Intent("ui_click", {"name": m.group("name"), "app": m.group("app"),
                               "select": True})  # fmt: skip


@rule(r"^(?:напечатай|набери|введи|впиши|напиши\s+здесь)\s+(?:текст\s+)?(?P<body>.+)$")
def _type_text(m):
    return Intent("type_text", {"body": m.group("body")})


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


_SEND_VERB = r"(?:перекинь|скинь|отправь|пришли|перешли|сбрось|кинь|скопируй|сохрани)"
_REELS_OPT = (
    r"(?:\s+(?:по|про|для|из)?\s*(?:рилс\w*|рилз\w*|reels|инстаграм\w*|инсту|инсте|ролик\w*))?"
)


@rule(
    r"^" + _SEND_VERB + r"\s+(?:мне\s+)?(?:этот\s+|сегодняшн\w+\s+|вчерашн\w+\s+)?"
    r"(?:отчет|отчеты|статистик\w*|сводк\w*)" + _REELS_OPT
    + r"(?:\s+за\s+(?P<when>сегодня|вчера))?"
    r"(?P<tg>\s+(?:в|во|через)\s+(?:телеграм\w*|телегу|тг|избранное|telegram))?"
    r"(?:\s+мне)?$"
)
def _report_send(m):
    text = m.group(0)
    when = m.group("when") or ("вчера" if "вчерашн" in text else "сегодня")
    return Intent("report_send", {"when": when, "telegram": bool(m.group("tg"))})


@rule(r"^(?:покажи|открой|поставь|выведи|верни|перейди\s+на|перейти\s+на|"
      r"переведи(?:\s+меня)?\s+на|перейти\s+меня\s+на|перекинь(?:\s+меня)?\s+на|"
      r"вернись\s+на|вернуться\s+на|выйди\s+на|хочу\s+на|давай\s+на)\s+"
      r"(?:мне\s+)?рабоч\w+\s+стол\w*$")
def _show_desktop(m):
    # «открой рабочий стол» means the desktop itself; «открой папку рабочий
    # стол» still opens the folder.
    return Intent("minimize_all", {})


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


@rule(
    r"^(?:перемести|переместить|перенеси|перекинь|move)\s+(?:файл\s+|документ\s+)?"
    r"(?P<q>.+?)\s+(?:в|на)\s+(?:папку\s+)?(?P<where>.+)$"
)
def _move_file(m):
    return Intent("move_file", {"query": m.group("q"), "where": m.group("where")})


@rule(
    r"^(?:переименуй|переименовать|rename)\s+(?:файл\s+|документ\s+)?(?P<q>.+?)\s+"
    r"(?:в|на|to)\s+(?P<new>.+)$"
)
def _rename_file(m):
    return Intent("rename_file", {"query": m.group("q"), "new_name": m.group("new")})


@rule(
    r"^(?:отмени|отмени\s+это|отмени\s+последнее(?:\s+действие)?|верни\s+как\s+было|"
    r"верни\s+обратно|undo)$"
)
def _undo(m):
    return Intent("undo", {})


# -- windows, programs, Windows settings (stage 5) -----------------------------------

_WIN = r"(?:окно|окна|окошко)"


_SCREEN_WORD = r"(?:окна|экраны|экран|приложения|программы|вкладки)"
_SCREENS = (
    r"(?:(?:все|всё)\s+)?" + _SCREEN_WORD
    + r"(?:\s+(?:и\s+)?(?:(?:все|всё)\s+)?" + _SCREEN_WORD + r")*"
    r"(?:\s+(?:которые|что)\s+(?:у\s+меня\s+)?(?:есть\s+)?(?:открыты|на\s+экране))?"
)
_TO_DESKTOP = (
    r"(?:\s*(?:и|,)?\s*(?:на|в|до)\s+рабоч\w+\s+стол\w*"
    r"|\s*(?:и|,)?\s*(?:покажи|поставь|открой|выведи|верни)\s+рабоч\w+\s+стол\w*)?"
)


@rule(r"^(?:сверни|свернуть|minimize)\s+(?:все\s+окна|всё|все)$|^minimize all$")
@rule(r"^(?:сверни|свернуть|убери|спрячь)\s+(?:мне\s+)?(?:всё|все)\s+"
      r"(?:что|которое|которые)\s+(?:есть\s+)?(?:открыто|открыты|на\s+экране)" + _TO_DESKTOP + "$")  # noqa: E501
@rule(r"^(?:сверни|свернуть|убери|спрячь)\s+(?:мне\s+)?" + _SCREENS + _TO_DESKTOP + "$")
@rule(r"^(?:сверни|свернуть|убери|спрячь)\s+(?:всё|все)" + _TO_DESKTOP + "$")
@rule(r"^(?:на\s+)?рабоч\w+\s+стол\w*$|^show\s+(?:the\s+)?desktop$")
def _minimize_all(m):
    return Intent("minimize_all", {})


@rule(rf"^(?:сверни|свернуть|minimize)(?:\s+{_WIN})?(?:\s+(?P<name>.+))?$")
def _minimize_window(m):
    return Intent("minimize_window", {"name": m.group("name")})


@rule(
    rf"^(?:разверни|развернуть|maximize)(?:\s+{_WIN})?(?:\s+(?P<name>.+?))?"
    r"(?:\s+на\s+весь\s+экран)?$"
)
@rule(r"^(?:на\s+весь\s+экран|во\s+весь\s+экран)$")
def _maximize_window(m):
    name = m.groupdict().get("name")
    if name and name.strip() in ("на весь экран", "во весь экран"):
        name = None
    return Intent("maximize_window", {"name": name})


@rule(
    rf"^(?:переключись|переключиться|switch)\s+(?:на|в|к|to)\s+"
    rf"(?:{_WIN}\s+)?(?P<name>.+)$"
)
@rule(rf"^(?:покажи|выведи|перейди\s+в|переключи\s+на)\s+{_WIN}\s+(?P<name>.+)$")
def _switch_window(m):
    name = m.group("name")
    if re.search(r"трек|песн|композици|канал|плейлист|станци", name):
        return None  # «переключись на следующий трек» is music
    return Intent("switch_window", {"name": name})


@rule(
    r"^(?:закрой|закрыть|убери)\s+(?:все\s+)?(?:лишние|ненужные|остальные)"
    rf"(?:\s+{_WIN}|\s+программы|\s+приложения)?$"
)
@rule(r"^(?:закрой|убери)\s+(?:всё|все)\s+лишнее$")
def _close_extra(m):
    return Intent("close_extra", {})


# «закрой то, что мне не нужно, кроме клода», «закрой процессы всего, что
# мешает и занимает память, кроме дискорда и хрома», «закрой всё кроме хрома»
_CLOSE_VERB = r"(?:закрой|закрыть|убери|выключи|заверши|останови|убей)"
_UNNEEDED = (
    r"(?:(?:то|всё|все|всех|всего|те|процесс\w*|программ\w*|приложени\w*|окна|"
    r"лишн\w*|ненужн\w*|остальн\w*)\s*,?\s*)+"
    r"(?:(?:что|которое|которые|которая|чем)\s+(?:мне\s+)?(?:сейчас\s+)?"
    r"(?:не\s+нужн\w*|не\s+пользуюсь|мешает|мешают|лишн\w*|не\s+использую|"
    r"занимает\s+(?:много\s+)?памят\w*|занимают\s+(?:много\s+)?памят\w*|грузит|грузят)"
    r"(?:\s+(?:и|,)\s*(?:не\s+нужн\w*|мешает|мешают|занимает\s+(?:много\s+)?памят\w*|"
    r"занимают\s+(?:много\s+)?памят\w*|грузит|грузят))*\s*,?\s*)?"
)


@rule(r"^" + _CLOSE_VERB + r"\s+(?:мне\s+)?" + _UNNEEDED
      + r"(?:кроме|но\s+не|оставь|оставив|только\s+не)\s+(?P<keep>.+)$")
@rule(r"^" + _CLOSE_VERB + r"\s+(?:мне\s+)?" + _UNNEEDED.rstrip(")?") + r")$")
def _close_extra_except(m):
    keep = m.groupdict().get("keep") or ""
    names = [n.strip() for n in re.split(r"\s*(?:,|\bи\b)\s*", keep) if n.strip()]
    return Intent("close_extra", {"keep": names} if names else {})


@rule(
    rf"^(?:какие|что\s+за)\s+(?:{_WIN}|программы|приложения)\s+"
    r"(?:открыты|запущены|сейчас\s+открыты|сейчас\s+запущены|открыто)$"
)
@rule(r"^что\s+(?:сейчас\s+)?(?:у\s+меня\s+)?открыто$|^list windows$")
def _list_windows(m):
    return Intent("list_windows", {})


@rule(r"^(?:запущен|запущена|работает|открыт|открыта)\s+ли\s+(?:у\s+меня\s+)?(?P<name>.+)$")
def _is_running(m):
    return Intent("is_running", {"name": m.group("name")})


@rule(
    r"^(?:перезапусти|перезапустить|перезагрузи|restart)\s+"
    r"(?:программу\s+|приложение\s+)?(?P<name>.+)$"
)
def _restart_app(m):
    return Intent("restart_app", {"name": m.group("name")})


@rule(
    r"^(?:найди|покажи|где)\s+(?:установлен\w*\s+)?(?:программу\s+)?(?P<name>.+?)"
    r"(?:\s+установлен\w*)?$"
)
def _find_app_guard(m):
    # Only «найди установленный X» / «где установлен X»: plain «найди …» is a
    # file or web search, handled further down.
    text = m.group(0)
    if "установлен" not in text:
        return None
    return Intent("find_app", {"name": m.group("name")})


@rule(r"^установлен\w*\s+ли\s+(?:у\s+меня\s+)?(?P<name>.+)$")
@rule(r"^(?:есть\s+ли\s+у\s+меня)\s+(?P<name>.+)$")
def _find_app(m):
    return Intent("find_app", {"name": m.group("name")})


@rule(
    r"^(?:удали|удалить|деинсталлируй|снеси|uninstall)\s+(?:программу|приложение|игру)"
    r"\s+(?P<name>.+)$"
)
@rule(r"^(?:деинсталлируй|uninstall)\s+(?P<name>.+)$")
def _uninstall_app(m):
    return Intent("uninstall_app", {"name": m.group("name")})


@rule(
    r"^(?:открой|покажи|зайди\s+в|перейди\s+в)\s+(?:настройки|параметры)"
    r"(?:\s+windows|\s+виндовс|\s+системы)?(?:\s+(?P<page>.+))?$"
)
def _open_settings(m):
    return Intent("open_settings", {"page": m.group("page") or ""})


@rule(r"^(?:открой|запусти|покажи|вызови)\s+диспетчер\s+задач$|^task manager$")
def _task_manager(m):
    return Intent("open_tool", {"tool": "task_manager"})


@rule(r"^(?:открой|запусти|покажи)\s+панель\s+управления$")
def _control_panel(m):
    return Intent("open_tool", {"tool": "control_panel"})


@rule(r"^(?:открой|запусти|покажи)\s+диспетчер\s+устройств$")
def _device_manager(m):
    return Intent("open_tool", {"tool": "device_manager"})


# -- apps, games, sites -----------------------------------------------------------


@rule(
    r"^(?:установи|скачай|загрузи|install)\s+(?:мне\s+)?"
    r"(?P<game>игру\s+|программу\s+|приложение\s+)?(?P<name>.+)$"
)
def _install(m):
    kind = (m.group("game") or "").strip()
    return Intent(
        "install_game",
        {"name": m.group("name"), "kind": {"игру": "game"}.get(kind, kind and "app")},
    )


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
    r"зайди в|зайди на|перейди в|перейди на|давай|open|launch)\s+"
    r"(?:мне\s+|нам\s+)?"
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


_SPLIT = re.compile(
    r"(\s*,?\s*(?:\bи\s+(?:потом|затем|после\s+этого)\b|\bа\s+потом\b|"
    r"\bпотом\b|\bзатем\b|\bпосле\s+этого\b|\bи\b|,|\bthen\b|\band\b)\s*)"
)
_ACTION_START = re.compile(
    r"^(?:открой|закрой|запусти|включи|выключи|поставь|сделай|найди|поищи|"
    r"перейди|зайди|вруби|убавь|прибавь|громкость|громче|тише|пауза|"
    r"следующий|предыдущий|создай|покажи|удали|заблокируй|обнови|запомни|"
    r"open|close|launch|play|turn)\b"
)


def split_commands(text: str) -> List[str]:
    """Split "открой гугл и перейди в ютуб" into separate commands.

    Only splits where the next piece starts with an action word, so
    "найди файл отчет и счета" or "тише и тише" stay whole.
    """
    tokens = _SPLIT.split(normalize_utterance(text))
    # tokens alternate: piece, separator, piece, separator, ...
    parts: List[str] = [tokens[0]]
    for i in range(1, len(tokens) - 1, 2):
        separator, piece = tokens[i], tokens[i + 1]
        if piece and parts[-1] and _ACTION_START.match(piece):
            parts.append(piece)
        else:
            parts[-1] = parts[-1] + separator + piece
    parts = [p.strip() for p in parts if p.strip()]
    return parts if len(parts) > 1 else [text]


def parse(text: str) -> Optional[Intent]:
    """Return the command in *text*, or ``None`` if it is not a command."""
    t = normalize_utterance(text)
    if not t:
        return None
    from openjarvis.assistant import intents_en

    if intents_en.is_english(t):
        russian = intents_en.to_russian(t)
        if russian:
            intent = _match(normalize_utterance(russian))
            if intent is not None:
                return intent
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


__all__ = [
    "FOLDER_WORDS",
    "Intent",
    "normalize_utterance",
    "parse",
    "parse_number",
    "split_commands",
]
