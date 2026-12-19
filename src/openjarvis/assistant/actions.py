"""Permission levels, confirmations and the action log.

Every assistant action has a level:

* ``safe``      — runs at once (open an app, change volume, pause music);
* ``confirm``   — asks first; the user may answer "всегда" to stop asking
                  for that action and target (close an app, open a file);
* ``dangerous`` — asks every time, "всегда" is not accepted (shut down,
                  delete a file, send a message).

Every attempt, including refusals and failures, goes to ``action_log``.
"""

from __future__ import annotations

import logging
import re
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Dict, Optional

from openjarvis.assistant.db import AssistantDB

logger = logging.getLogger(__name__)


class Level(str, Enum):
    SAFE = "safe"
    CONFIRM = "confirm"
    DANGEROUS = "dangerous"


class Answer(str, Enum):
    YES = "yes"
    NO = "no"
    ALWAYS = "always"
    UNCLEAR = "unclear"


@dataclass(slots=True)
class ActionResult:
    success: bool
    message: str
    data: Dict[str, Any] = field(default_factory=dict)


# (asks the question, returns the user's raw answer or None if unavailable)
ConfirmFn = Callable[[str], Optional[str]]

_ALWAYS = re.compile(
    r"\b(всегда|больше не спрашивай|не спрашивай|запомни|always|don'?t ask)\b"
)
_NO = re.compile(
    r"^(нет|не надо|не нужно|не|отмена|отменить|отмени|стоп|не стоит|никогда|"
    r"no|nope|cancel|stop)\b"
)
_YES = re.compile(
    r"^(да|давай|конечно|ага|угу|подтверждаю|выполняй|делай|можно|ок|окей|"
    r"хорошо|верно|yes|yep|yeah|sure|ok|okay|confirm)\b"
)


def parse_answer(text: Optional[str]) -> Answer:
    """Interpret a spoken or typed yes/no answer."""
    if not text:
        return Answer.UNCLEAR
    norm = re.sub(r"[^\w' ]+", " ", text.lower().replace("ё", "е"))
    norm = " ".join(norm.split())
    # "джарвис, да" — drop a leading wake word
    norm = re.sub(r"^(джарвис|jarvis)\s+", "", norm)
    if _NO.search(norm):
        return Answer.NO
    if _YES.search(norm):
        return Answer.ALWAYS if _ALWAYS.search(norm) else Answer.YES
    if _ALWAYS.search(norm):
        return Answer.ALWAYS
    return Answer.UNCLEAR


class ActionExecutor:
    """Check permission, confirm if needed, run, and log one action."""

    def __init__(
        self,
        db: AssistantDB,
        confirm: Optional[ConfirmFn] = None,
        *,
        source: str = "chat",
    ) -> None:
        self.db = db
        self._confirm = confirm
        self.source = source

    def _decide(self, action: str, level: Level, target: str, question: str) -> str:
        """Return ``allowed``, ``remembered`` or a refusal reason."""
        if level is Level.SAFE:
            return "allowed"
        if level is Level.CONFIRM:
            grant = self.db.get_grant(action, target)
            if grant == "always":
                return "remembered"
        if self._confirm is None:
            return "no_confirmation_channel"
        for _attempt in range(2):
            answer = parse_answer(self._confirm(question))
            if answer is Answer.YES:
                return "confirmed"
            if answer is Answer.ALWAYS:
                if level is Level.CONFIRM:
                    self.db.set_grant(action, target, "always")
                    return "confirmed_always"
                return "confirmed"  # dangerous: "всегда" counts as a single yes
            if answer is Answer.NO:
                return "declined"
        return "unclear_answer"

    def run(
        self,
        *,
        action: str,
        level: Level,
        params: Dict[str, Any],
        fn: Callable[[], ActionResult],
        question: str = "",
        target: str = "*",
        utterance: str = "",
    ) -> ActionResult:
        decision = self._decide(action, level, target, question)
        if decision in ("allowed", "remembered", "confirmed", "confirmed_always"):
            try:
                result = fn()
            except Exception as exc:  # report, never crash the chat
                logger.exception("Action %s failed", action)
                result = ActionResult(False, f"Не получилось: {exc}")
        elif decision == "declined":
            result = ActionResult(False, "Хорошо, не буду.")
        elif decision == "no_confirmation_channel":
            result = ActionResult(
                False,
                "Это действие требует подтверждения, а спросить вас сейчас нельзя.",
            )
        else:
            result = ActionResult(False, "Я не понял ответ, поэтому ничего не сделал.")
        try:
            self.db.log_action(
                source=self.source,
                utterance=utterance,
                action=action,
                params=params,
                level=level.value,
                decision=decision,
                success=result.success,
                result=result.message,
            )
        except Exception:
            logger.warning("Could not write the action log", exc_info=True)
        return result


__all__ = [
    "ActionExecutor",
    "ActionResult",
    "Answer",
    "ConfirmFn",
    "Level",
    "parse_answer",
]
