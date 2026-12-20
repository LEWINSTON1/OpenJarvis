"""From a spoken phrase to executed commands.

1. "открой стим и сделай потише" is split into separate commands.
2. Each piece goes through the rule-based router.
3. If no rule matched, or a rule matched but named nothing known
   ("открой ютуб включи музыку"), the model rewrites the piece into canonical
   commands, which go through the router again.

Returns ``None`` when nothing in the phrase was a command, so the chat can
let the model answer normally.
"""

from __future__ import annotations

from typing import Callable, List, Optional

from openjarvis.assistant import intents
from openjarvis.assistant.interpreter import CommandInterpreter
from openjarvis.assistant.router import CommandRouter

OnCommand = Callable[[str], None]


def _handle_one(
    router: CommandRouter,
    interpreter: Optional[CommandInterpreter],
    text: str,
    on_command: Optional[OnCommand],
) -> Optional[str]:
    reply = router.handle(text)
    if reply is not None and not router.last_unresolved:
        return reply
    if interpreter is None:
        return reply
    commands = interpreter.interpret_all(text, force=router.last_unresolved)
    # The model echoing the same unresolved phrase back would loop.
    commands = [
        c for c in commands
        if intents.normalize_utterance(c) != intents.normalize_utterance(text)
    ]
    if not commands:
        return reply
    replies: List[str] = []
    for command in commands:
        if on_command is not None:
            on_command(command)
        answer = router.handle(command)
        if answer:
            replies.append(answer)
    return " ".join(replies) if replies else reply


def handle_utterance(
    router: CommandRouter,
    text: str,
    interpreter: Optional[CommandInterpreter] = None,
    on_command: Optional[OnCommand] = None,
) -> Optional[str]:
    """Run every command in *text*; ``None`` if it contained none."""
    parts = intents.split_commands(text)
    if len(parts) == 1:
        return _handle_one(router, interpreter, text, on_command)
    replies: List[str] = []
    handled = False
    for part in parts:
        answer = _handle_one(router, interpreter, part, on_command)
        if answer is None:
            replies.append(f"Не понял: «{part}».")
        else:
            handled = True
            replies.append(answer)
    return " ".join(replies) if handled else None


__all__ = ["handle_utterance"]
