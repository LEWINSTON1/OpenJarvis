"""Turn free phrasing into a canonical command with the local model.

The rule-based parser in :mod:`openjarvis.assistant.intents` understands a
fixed set of phrasings ("громкость 40", "открой стим"). People say the same
thing in many other ways ("врубай музон", "сделай чтоб было погромче",
"хочу поиграть в кс"), and speech recognition adds its own noise. For those,
the model is asked to rewrite the phrase into one canonical command.

The model never executes anything itself: its answer is only accepted when
the same strict parser recognises it as a command, and the command then runs
through the router with its usual permission levels and confirmations.
"""

from __future__ import annotations

import logging
import re
from typing import Callable, Optional

from openjarvis.assistant import intents

logger = logging.getLogger(__name__)

# Words that suggest the user wants something done on the computer. Ordinary
# questions without them go straight to the model, with no extra round trip.
_ACTION_STEMS = (
    "откр", "закр", "запуст", "включ", "выключ", "вруб", "выруб", "постав",
    "сдела", "убав", "прибав", "увелич", "уменьш", "громк", "тише", "громче",
    "звук", "музык", "музон", "песн", "трек", "плейлист", "пауз", "дальш",
    "следующ", "предыдущ", "назад", "игр", "поигра", "катк", "стим", "steam",
    "дискорд", "discord", "браузер", "хром", "chrome", "ютуб", "youtube",
    "сайт", "найд", "поиск", "загугл", "папк", "файл", "документ", "загрузк",
    "удал", "создай", "установ", "скача", "компьютер", "комп", "блокир",
    "заблок", "спящ", "перезагру", "отмени", "запомн", "стоп", "останов",
    "верни", "заглуш", "mute", "open", "close", "launch", "play", "volume",
)

_MAX_WORDS = 14

SYSTEM_PROMPT = """\
Ты переводишь просьбу пользователя в ОДНУ команду для голосового помощника \
на Windows. Отвечай только командой, без пояснений и кавычек. Если просьба \
не про управление компьютером или ты не уверен, ответь: НЕТ

Доступные команды (подставляй свои слова вместо <...>):
открой <программа, игра или сайт>
закрой <программа>
громкость <число от 0 до 100>
громче на <число>
тише на <число>
выключи звук
включи звук
пауза
следующий трек
предыдущий трек
найди на ютубе <запрос>
найди в интернете <запрос>
найди файл <имя>
открой папку <загрузки|документы|рабочий стол|музыка|видео|изображения>
создай папку <имя>
покажи мои игры
установи игру <название>
заблокируй компьютер
спящий режим
выключи компьютер
перезагрузи компьютер
отмени выключение
который час
какое сегодня число

Примеры:
врубай музон -> открой яндекс музыку
сделай чтоб было погромче -> громче на 10
убавь звук до минимума -> громкость 0
поставь на паузу -> пауза
хочу поиграть в кс -> открой counter-strike 2
включи что-нибудь на ютубе про космос -> найди на ютубе космос
сколько сейчас времени -> который час
расскажи анекдот -> НЕТ
как дела -> НЕТ"""

Generate = Callable[[str, str], str]
"""``generate(system_prompt, user_text) -> model reply``."""


def looks_like_action(text: str) -> bool:
    """Cheap check: is it worth asking the model to interpret *text*?"""
    t = intents.normalize_utterance(text)
    if not t or len(t.split()) > _MAX_WORDS:
        return False
    return any(stem in t for stem in _ACTION_STEMS)


def _clean(reply: str) -> str:
    line = (reply or "").strip().splitlines()[0] if (reply or "").strip() else ""
    line = re.sub(r"^(команда|command)\s*[:\-]\s*", "", line, flags=re.I)
    line = line.split("->")[-1]
    return line.strip().strip("\"'«»`.").strip()


class CommandInterpreter:
    """Ask the model for a canonical command and keep it only if it parses."""

    def __init__(self, generate: Generate) -> None:
        self._generate = generate

    def interpret(self, text: str) -> Optional[str]:
        """Return a canonical command for *text*, or ``None``."""
        if not looks_like_action(text):
            return None
        try:
            reply = self._generate(SYSTEM_PROMPT, text.strip())
        except Exception:
            logger.debug("Command interpretation failed", exc_info=True)
            return None
        command = _clean(reply)
        if not command or command.upper().startswith(("НЕТ", "NONE", "NO")):
            return None
        if intents.parse(command) is None:
            logger.debug("Model suggested %r, which is not a command", command)
            return None
        return command


def engine_generate(engine, model: str, **engine_kwargs) -> Generate:
    """Adapt an OpenJarvis inference engine to :data:`Generate`."""
    from openjarvis.core.types import Message, Role

    def _generate(system: str, user: str) -> str:
        result = engine.generate(
            [
                Message(role=Role.SYSTEM, content=system),
                Message(role=Role.USER, content=user),
            ],
            model=model,
            temperature=0.0,
            max_tokens=40,
            **engine_kwargs,
        )
        if isinstance(result, dict):
            return str(result.get("content", ""))
        return str(result)

    return _generate


__all__ = [
    "CommandInterpreter",
    "SYSTEM_PROMPT",
    "engine_generate",
    "looks_like_action",
]
