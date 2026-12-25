# ruff: noqa: E501 - one rule per line reads best here
"""English commands: «Jarvis, open Discord», «volume thirty», «what's on screen».

Each English phrasing is rewritten into the Russian command it means, which
the ordinary Russian rules then handle — so everything Jarvis does in
Russian works in English too, with the same checks and confirmations.
Names keep their spelling («open Steam» → «открой steam»). Jarvis answers
in Russian (his voice is Russian).
"""

from __future__ import annotations

import re
from typing import Callable, List, Optional, Tuple, Union

_NUM = {
    "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
    "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
    "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
    "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
    "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80,
    "ninety": 90, "hundred": 100, "a": 1, "an": 1,
}  # fmt: skip
_ORD = {
    "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6,
    "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "last": -1,
}  # fmt: skip
_RU_ORD = {1: "первый", 2: "второй", 3: "третий", 4: "четвертый", 5: "пятый",
           6: "шестой", 7: "седьмой", 8: "восьмой", 9: "девятый", 10: "десятый",
           -1: "последний"}  # fmt: skip
_RU_ORD_F = {1: "первую", 2: "вторую", 3: "третью", 4: "четвертую", 5: "пятую",
             6: "шестую", 7: "седьмую", 8: "восьмую", 9: "девятую", 10: "десятую",
             -1: "последнюю"}  # fmt: skip

_NUMS = r"(?:\d+|(?:(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)[\s-]?)?(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)|an?)"  # noqa: E501
_ORDS = "|".join(_ORD)


def number(text: str) -> Optional[int]:
    """«30», «thirty», «twenty five», «a» (an hour) → int."""
    text = text.strip().replace("-", " ")
    if text.isdigit():
        return int(text)
    total = 0
    for word in text.split():
        if word not in _NUM:
            return None
        total += _NUM[word]
    return total if text else None


Out = Union[str, Callable[[re.Match], Optional[str]]]
_RULES: List[Tuple[re.Pattern, Out]] = []
_TAIL: List[Tuple[re.Pattern, Out]] = []  # «open X», «play X»: tried last


def en(pattern: str, out: Out) -> None:
    _RULES.append((re.compile(pattern), out))


def en_last(pattern: str, out: Out) -> None:
    _TAIL.append((re.compile(pattern), out))


def _unit(word: str, n: int) -> str:
    forms = {"min": ("минуту", "минуты", "минут"), "hou": ("час", "часа", "часов"),
             "sec": ("секунду", "секунды", "секунд"), "day": ("день", "дня", "дней")}  # fmt: skip
    one, few, many = forms.get(word[:3], (word, word, word))
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


_A = r"(?:the\s+|my\s+|a\s+)?"
_PC = r"(?:computer|pc|laptop|system)"
_APP = r"(?P<x>.+?)"
_AT = r"(?:\s+(?:in|on)\s+(?P<app>[\w.\- ]+?))?"

# -- talking ---------------------------------------------------------------------------
en(r"^(?:what(?:'s| is) the time|what time is it|tell me the time)$", "который час")

# -- apps and windows ------------------------------------------------------------------
# «open X» is left to the Russian rules' strict English one: only known apps.
en(rf"^(?:close|quit|exit|kill)\s+{_A}(?:it|that)$", "закрой его")
en(
    r"^close\s+all\s+(?:the\s+)?(?:extra|unneeded|other)\s+windows$",
    "закрой все лишние окна",
)
en_last(rf"^(?:close|quit|exit|kill)\s+{_A}{_APP}$", "закрой {x}")
en_last(rf"^(?:restart|relaunch|reopen)\s+{_A}{_APP}$", "перезапусти {x}")
en(rf"^(?:switch|go(?: back)?|change)\s+to\s+{_A}{_APP}$", "переключись на {x}")
en(r"^minimi[sz]e\s+(?:all|all\s+(?:the\s+)?windows|everything)$", "сверни все окна")
en(r"^minimi[sz]e\s+(?:the\s+|this\s+)?window$", "сверни окно")
en(rf"^minimi[sz]e\s+{_A}{_APP}$", "сверни {x}")
en(rf"^maximi[sz]e\s+{_A}{_APP}$", "разверни {x}")
en(
    r"^(?:what|which)\s+windows\s+are\s+open$|^list\s+(?:the\s+)?windows$",
    "какие окна открыты",
)
en(rf"^is\s+{_APP}\s+(?:running|open)$", "запущен ли {x}")
en(rf"^where\s+is\s+{_APP}\s+installed$", "где установлен {x}")
en(rf"^install\s+(?:the\s+)?(?:program\s+|app\s+)?{_APP}$", "установи программу {x}")
en(
    rf"^(?:uninstall|remove)\s+(?:the\s+)?(?:program\s+|app\s+){_APP}$",
    "удали программу {x}",
)
en(r"^(?:open\s+)?task\s+manager$", "открой диспетчер задач")
en(r"^(?:open\s+)?(?:the\s+)?(?:windows\s+)?settings$", "открой настройки")
en(r"^(?:open\s+)?(?:sound|audio)\s+settings$", "открой настройки звука")
en(r"^(?:open\s+)?bluetooth(?:\s+settings)?$", "открой bluetooth")
en(r"^(?:open\s+)?(?:wi-?fi|network)\s+settings$", "открой настройки wi-fi")
en(r"^(?:open\s+)?display\s+settings$", "открой настройки экрана")
en(r"^(?:get|make)\s+(?:the\s+)?(?:computer|pc)\s+ready\s+for\s+(?:a\s+)?gam(?:e|ing)$",
   "подготовь компьютер к игре")  # fmt: skip
en(r"^(?:show\s+)?my\s+games$|^what\s+games\s+do\s+i\s+have$", "покажи мои игры")

# -- volume, brightness, media ------------------------------------------------------------


def _volume(m: re.Match) -> Optional[str]:
    n = number(m.group("n"))
    return f"громкость {n}" if n is not None else None


en(
    rf"^(?:set\s+(?:the\s+)?)?volume\s+(?:to\s+|at\s+)?(?P<n>{_NUMS})(?:\s*%|\s+percent)?$",
    _volume,
)
en(rf"^(?:turn\s+(?:the\s+)?volume\s+up|volume\s+up|louder)\s+by\s+(?P<n>{_NUMS})(?:\s*%|\s+percent)?$",
   lambda m: f"громче на {number(m.group('n'))}")  # fmt: skip
en(rf"^(?:turn\s+(?:the\s+)?volume\s+down|volume\s+down|quieter)\s+by\s+(?P<n>{_NUMS})(?:\s*%|\s+percent)?$",
   lambda m: f"тише на {number(m.group('n'))}")  # fmt: skip
en(
    r"^(?:turn\s+(?:it|the\s+volume)\s+up|volume\s+up|louder|make\s+it\s+louder)$",
    "громче",
)
en(
    r"^(?:turn\s+(?:it|the\s+volume)\s+down|volume\s+down|quieter|make\s+it\s+quieter)$",
    "тише",
)
en(r"^(?:mute|mute\s+(?:the\s+)?(?:sound|audio|volume))$", "выключи звук")
en(r"^(?:unmute|unmute\s+(?:the\s+)?(?:sound|audio|volume)|turn\s+(?:the\s+)?sound\s+(?:back\s+)?on)$",
   "включи звук")  # fmt: skip
en(rf"^(?:set\s+(?:the\s+)?)?brightness\s+(?:to\s+)?(?P<n>{_NUMS})(?:\s*%|\s+percent)?$",
   lambda m: f"яркость {number(m.group('n'))}")  # fmt: skip
en(r"^(?:brighter|make\s+(?:it|the\s+screen)\s+brighter)$", "сделай ярче")
en(
    r"^(?:dimmer|darker|make\s+(?:it|the\s+screen)\s+(?:dimmer|darker))$",
    "сделай темнее",
)
en(
    r"^(?:pause|play|resume|pause\s+(?:the\s+)?music|resume\s+(?:the\s+)?music)$",
    "пауза",
)
en(
    r"^(?:next|skip|next\s+(?:track|song)|skip\s+(?:this\s+)?(?:track|song))$",
    "следующий трек",
)
en(
    r"^(?:previous|back|previous\s+(?:track|song)|go\s+back\s+a\s+song)$",
    "предыдущий трек",
)
en(r"^what(?:'s| is)\s+(?:playing|this\s+song)(?:\s+now)?$", "что сейчас играет")
en(r"^(?:play|put\s+on)\s+(?:some\s+)?music$", "включи музыку")
en(rf"^(?:play|put\s+on)\s+{_APP}\s+on\s+youtube$", "включи на ютубе {x}")
en(rf"^(?:search|look)\s+(?:on\s+)?youtube\s+for\s+{_APP}$", "найди на ютубе {x}")
en(rf"^search\s+{_APP}\s+on\s+youtube$", "найди на ютубе {x}")
en(rf"^(?:play|put\s+on)\s+(?:the\s+)?playlist\s+{_APP}(?P<sh>\s+shuffled|\s+on\s+shuffle)?$",
   lambda m: f"включи плейлист {m.group('x')}" + (" вперемешку" if m.group("sh") else ""))  # fmt: skip
en(r"^(?:play\s+)?(?:my\s+)?favou?rites$", "включи избранное")
en(r"^(?:what\s+are\s+)?my\s+playlists$", "какие у меня плейлисты")
en_last(
    rf"^(?:play|put\s+on)\s+{_APP}(?:\s+on\s+yandex(?:\s+music)?)?$",
    "включи в яндекс музыке {x}",
)

# -- the computer ---------------------------------------------------------------------------
en(rf"^(?:check|how\s+is)\s+{_A}{_PC}(?:'s)?(?:\s+(?:status|health|state))?$|^system\s+status$",
   "проверь состояние компьютера")  # fmt: skip
en(
    r"^(?:cpu|processor)\s+(?:usage|load)$|^how\s+busy\s+is\s+the\s+(?:cpu|processor)$",
    "загрузка процессора",
)
en(
    r"^(?:gpu|graphics\s+card|video\s+card)\s+temp(?:erature)?$",
    "температура видеокарты",
)
en(r"^(?:cpu|processor)\s+temp(?:erature)?$", "температура процессора")
en(
    r"^(?:how\s+much\s+)?(?:free\s+)?(?:ram|memory)(?:\s+is\s+free|\s+usage)?$",
    "сколько свободно оперативной памяти",
)
en(
    r"^what(?:'s| is)\s+(?:using|eating)\s+(?:the\s+)?(?:cpu|processor)$",
    "что грузит процессор",
)
en(
    r"^(?:battery|battery\s+level|how\s+much\s+battery(?:\s+is\s+left)?)$",
    "сколько заряда",
)
en(
    r"^(?:check\s+(?:the\s+)?)?internet\s+speed$|^(?:run\s+a\s+)?speed\s*test$",
    "проверь скорость интернета",
)
en(
    r"^(?:check\s+(?:the\s+)?)?(?:internet|connection|wi-?fi)$|^am\s+i\s+online$",
    "проверь интернет",
)
en(r"^(?:check\s+)?(?:the\s+)?disk\s+space$|^i(?:'m| am)\s+running\s+out\s+of\s+(?:disk\s+)?space$",
   "проверь место на диске")  # fmt: skip
en(r"^(?:take\s+a\s+)?screenshot$|^take\s+a\s+screen\s*shot$", "сделай скриншот")
en(r"^(?:take\s+a\s+)?screenshot\s+of\s+(?:the\s+|this\s+)?window$", "скриншот окна")
en(r"^(?:empty|clear)\s+(?:the\s+)?(?:recycle\s+bin|trash)$", "очисти корзину")
en(r"^(?:clear|delete)\s+(?:the\s+)?temp(?:orary)?\s+files$", "очисти временные файлы")
en(rf"^lock\s+{_A}(?:{_PC}|screen)$|^lock$", "заблокируй компьютер")
en(rf"^(?:put\s+{_A}{_PC}\s+to\s+sleep|sleep\s+mode|go\s+to\s+sleep)$", "спящий режим")
en(rf"^(?:shut\s*down|turn\s+off|power\s+off)(?:\s+{_A}{_PC})?$", "выключи компьютер")
en(rf"^(?:restart|reboot)\s+{_A}{_PC}$|^reboot$", "перезагрузи компьютер")
en(r"^(?:cancel\s+(?:the\s+)?shut\s*down|don'?t\s+shut\s*down)$", "отмени выключение")
en(r"^undo(?:\s+that)?$", "отмени")

# -- files, documents, the web ------------------------------------------------------------
en(rf"^(?:find|search\s+for|look\s+for)\s+(?:the\s+)?file\s+{_APP}$", "найди файл {x}")
en(r"^open\s+(?:the\s+|my\s+)?(?P<f>downloads|documents|desktop|music|videos|pictures)(?:\s+folder)?$",
   lambda m: "открой папку " + {"downloads": "загрузки", "documents": "документы",
                                 "desktop": "рабочий стол", "music": "музыка",
                                 "videos": "видео", "pictures": "изображения"}[m.group("f")])  # fmt: skip
en(
    rf"^(?:create|make)\s+(?:a\s+)?(?:new\s+)?folder\s+(?:called\s+|named\s+)?{_APP}$",
    "создай папку {x}",
)
en(
    rf"^(?:summari[sz]e|read)\s+(?:the\s+)?(?:document|file|pdf)\s+{_APP}$",
    "перескажи документ {x}",
)
en(rf"^(?:summari[sz]e|read)\s+the\s+(?P<o>{_ORDS})\s+(?:file|document|one)$",
   lambda m: f"перескажи {_RU_ORD[_ORD[m.group('o')]]} файл")  # fmt: skip
en(rf"^(?:search|look)\s+(?:inside\s+|in\s+)?(?:my\s+)?(?:documents|files)\s+for\s+{_APP}$",
   "найди в документах {x}")  # fmt: skip
en(
    rf"^(?:(?:the\s+)?latest\s+)?news\s+(?:about|on)\s+{_APP}$",
    "последние новости о {x}",
)
en(
    r"^(?:the\s+)?(?:latest\s+|top\s+)?news$|^what(?:'s| is)\s+in\s+the\s+news$",
    "главные новости",
)
en(rf"^open\s+the\s+(?P<o>{_ORDS})\s+(?:news|story|article|link|result)$",
   lambda m: f"открой {_RU_ORD_F[_ORD[m.group('o')]]} новость")  # fmt: skip
en(rf"^(?:find|look\s+up|get)\s+(?:some\s+)?info(?:rmation)?\s+(?:about|on)\s+{_APP}(?P<r>\s+and\s+(?:make|write)\s+a\s+report)?$",
   lambda m: f"найди информацию о {m.group('x')}" + (" и сделай отчёт" if m.group("r") else ""))  # fmt: skip
en(rf"^(?:find|what(?:'s| is))\s+the\s+official\s+(?:web)?site\s+(?:of|for)\s+{_APP}$",
   "найди официальный сайт {x}")  # fmt: skip
en(r"^compare\s+(?P<a>.+?)\s+(?:and|with|vs\.?|versus)\s+(?P<b>.+)$",
   lambda m: f"сравни {m.group('a')} и {m.group('b')}")  # fmt: skip
en(rf"^(?:google|search\s+(?:the\s+)?(?:web|internet|google)\s+for|search\s+for)\s+{_APP}$",
   "найди в интернете {x}")  # fmt: skip
en_last(rf"^type\s+{_APP}$", "напечатай {x}")

# -- buttons, fields, the screen -----------------------------------------------------------
en(r"^(?:what|which)\s+buttons\s+(?:are\s+there|can\s+i\s+press)$|^list\s+(?:the\s+)?buttons$",
   "какие кнопки есть")  # fmt: skip
en(rf"^(?:select|choose)\s+the\s+(?P<o>{_ORDS})(?:\s+(?:one|tab|item|option))?$",
   lambda m: f"выбери {_RU_ORD_F[_ORD[m.group('o')]]}")  # fmt: skip
en(rf"^(?:click|press|tap)\s+(?:on\s+)?the\s+(?P<o>{_ORDS})(?:\s+(?:one|button|item))?$",
   lambda m: f"нажми {_RU_ORD_F[_ORD[m.group('o')]]}")  # fmt: skip
en_last(rf"^(?:click|press|tap)\s+(?:on\s+)?(?:the\s+)?(?:button\s+|tab\s+|link\s+)?(?P<x>.+?)(?:\s+button)?{_AT}$",
   lambda m: f"нажми {m.group('x')}" + (f" в {m.group('app')}" if m.group("app") else ""))  # fmt: skip
en_last(rf"^(?:select|choose)\s+(?:the\s+)?(?:tab\s+|item\s+|option\s+)?(?P<x>.+?)(?:\s+tab)?{_AT}$",
   lambda m: f"выбери {m.group('x')}" + (f" в {m.group('app')}" if m.group("app") else ""))  # fmt: skip
en(r"^(?:type|enter|write)\s+(?P<v>.+?)\s+(?:in|into)\s+(?:the\s+)?(?:search(?:\s+box|\s+field)?)$",
   lambda m: f"введи {m.group('v')} в поиск")  # fmt: skip
en(r"^(?:type|enter|write)\s+(?P<v>.+?)\s+(?:in|into)\s+(?:the\s+)?(?P<f>.+?)\s+(?:field|box)$",
   lambda m: f"введи {m.group('v')} в поле {m.group('f')}")  # fmt: skip
en(r"^what(?:'s| is)\s+(?:written\s+)?on\s+(?:the\s+|my\s+)?screen$|^read\s+(?:the\s+)?screen$",
   "что написано на экране")  # fmt: skip
en(rf"^read\s+(?:the\s+)?text\s+(?:from|in|on)\s+(?:the\s+)?(?:image|picture|photo|screenshot)\s+{_APP}$",
   "прочитай текст с картинки {x}")  # fmt: skip

# -- mail, telegram, schedule ----------------------------------------------------------------
en(
    r"^(?:check|read)\s+(?:my\s+)?(?:e-?mail|mail|inbox|gmail)$|^any\s+new\s+(?:e-?mails?|mail)$",
    "проверь почту",
)
en(r"^(?:check|read)\s+(?:my\s+)?telegram$|^any\s+new\s+messages$", "проверь телеграм")
en(r"^what(?:'s| is)\s+(?:on\s+)?my\s+schedule(?:\s+for)?\s+today$|^what\s+do\s+i\s+have\s+today$",
   "что у меня сегодня")  # fmt: skip
en(r"^what(?:'s| is)\s+(?:on\s+)?my\s+schedule(?:\s+for)?\s+tomorrow$|^what\s+do\s+i\s+have\s+tomorrow$",
   "что у меня завтра")  # fmt: skip


def _remind(m: re.Match) -> Optional[str]:
    n = number(m.group("n"))
    if n is None:
        return None
    return f"напомни через {n} {_unit(m.group('u'), n)} {m.group('what')}"


en(rf"^remind\s+me\s+in\s+(?P<n>{_NUMS})\s+(?P<u>minutes?|mins?|hours?|seconds?|days?)\s+(?:to\s+)?(?P<what>.+)$",
   _remind)  # fmt: skip
en(r"^remind\s+me\s+at\s+(?P<h>\d{1,2})(?::(?P<mm>\d{2}))?\s*(?P<ap>am|pm)?\s+(?:to\s+)?(?P<what>.+)$",
   lambda m: "напомни в {}:{} {}".format(
       (int(m.group("h")) % 12 + (12 if m.group("ap") == "pm" else 0)) if m.group("ap") else int(m.group("h")),
       m.group("mm") or "00", m.group("what")))  # fmt: skip
en(r"^remind\s+me\s+tomorrow\s+(?:to\s+)?(?P<what>.+)$", "напомни завтра {what}")


_LATIN = re.compile(r"[a-z]")
_CYR = re.compile(r"[а-я]")


def is_english(text: str) -> bool:
    """Mostly Latin letters and no Cyrillic: an English phrase."""
    return bool(_LATIN.search(text)) and not _CYR.search(text)


def to_russian(text: str) -> Optional[str]:
    """The Russian command an English phrase means, or ``None``."""
    t = re.sub(
        r"\b(?:please|can you|could you|would you|will you|for me|now)\b", " ", text
    )
    t = re.sub(r"^(?:hey\s+|ok\s+|okay\s+)?jarvis\b\s*", "", t.strip())
    t = re.sub(
        r"^(?:i\s+want\s+(?:you\s+)?to|i(?:'d| would)\s+like\s+(?:you\s+)?to|let'?s)\s+",
        "",
        " ".join(t.split()),
    )
    t = t.strip(" .")
    for pattern, out in _RULES + _TAIL:
        m = pattern.match(t)
        if m is None:
            continue
        if callable(out):
            result = out(m)
            if result:
                return result
            continue
        return out.format(**{k: v for k, v in m.groupdict().items() if v is not None})
    return None


__all__ = ["is_english", "to_russian", "number"]
