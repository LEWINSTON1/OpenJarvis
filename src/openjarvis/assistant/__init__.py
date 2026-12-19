"""Personal assistant layer: computer control, personal memory, reminders.

Built on top of the OpenJarvis chat/voice stack. Commands go through
``CommandRouter``: a deterministic Russian/English intent parser handles the
everyday commands ("открой стим", "громкость 30", "закрой дискорд"), every
action passes a permission check (confirmation for risky ones) and is written
to the action log in ``assistant.db``. Anything the parser does not recognise
falls through to the language model unchanged.
"""

from __future__ import annotations

__all__ = ["AssistantDB", "CommandRouter"]


def __getattr__(name: str):
    if name == "AssistantDB":
        from openjarvis.assistant.db import AssistantDB

        return AssistantDB
    if name == "CommandRouter":
        from openjarvis.assistant.router import CommandRouter

        return CommandRouter
    raise AttributeError(name)
