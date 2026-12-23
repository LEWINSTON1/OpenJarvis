"""JarvisCore: the brain of the J.A.R.V.I.S. app.

Everything Jarvis says or does goes through one worker thread, so replies,
reminders and confirmations never talk over each other:

    heard / typed text ──► submit() ──► worker ──► commands or model ──► say()
    reminders, mail     ──► announce() ─┘

The window (``server.py``) only reads :meth:`state` and calls :meth:`submit`,
:meth:`answer`, :meth:`stop_speaking` — it has no logic of its own.
"""

from __future__ import annotations

import logging
import queue
import re
import threading
import time
from collections import deque
from dataclasses import asdict, dataclass, field
from datetime import datetime
from typing import Any, Callable, Deque, Dict, List, Optional
from zoneinfo import ZoneInfo

from openjarvis.speech.interrupt import SPEECH_STOP, classify

logger = logging.getLogger(__name__)

Generate = Callable[[List[Any]], str]  # messages -> reply text
Speaker = Callable[[str], None]

_WAKE = re.compile(r"^(?:эй\s+|окей\s+|ok\s+)?(?:джарвис\w*|жарвис\w*|jarvis)\b")
_THINK = re.compile(r"<think>.*?</think>", re.S)
_MARKDOWN = re.compile(r"[*_`#>|]+")
# Whisper "hears" these in silence or noise; never treat them as speech.
_HALLUCINATIONS = re.compile(
    r"субтитр|продолжение следует|спасибо за просмотр|подписывайтесь|"
    r"редактор субтитров|dimatorzok|amara\.org|^\W*$",
    re.IGNORECASE,
)
_ECHO_SECONDS = 0.4
_FOLLOW_UP_SECONDS = 8.0  # default "active conversation" window after a reply
_COMMAND_SECONDS = 10.0  # default wait for the command after «Джарвис»
_WAKE_ACK = "Слушаю, сэр."
_ANSWER_SECONDS = 20.0
_HISTORY = 16


def _norm(text: str) -> str:
    text = text.lower().replace("ё", "е")
    text = re.sub(r"[^\w\s-]+", " ", text)
    return " ".join(text.split())


def split_wake(text: str) -> tuple[bool, str]:
    """(addressed to Jarvis?, the rest): «Джарвис, открой стим» → (True,
    "открой стим"); also tolerates misheard names («Джервис», «Жарвис»)."""
    from openjarvis.assistant.intents import _misheard_wake_word

    norm = _norm(text)
    match = _WAKE.match(norm)
    if match:
        return True, norm[match.end() :].strip(" -")
    first, _, rest = norm.partition(" ")
    if first and _misheard_wake_word(first):
        return True, rest.strip()
    return False, norm


def is_echo(heard: str, spoken: str) -> bool:
    """Whether *heard* is (a piece of) what Jarvis himself just said.

    Without echo cancellation the microphone picks up the speakers, so a
    phrase that is mostly made of Jarvis' last words is his own voice."""
    heard_n, spoken_n = _norm(heard), _norm(spoken)
    if not heard_n or not spoken_n:
        return False
    if heard_n in spoken_n:
        return True
    words = heard_n.split()
    spoken_words = set(spoken_n.split())
    shared = sum(1 for w in words if w in spoken_words)
    return len(words) <= 6 and shared / len(words) >= 0.75


def strip_echo(heard: str, spoken: str) -> str:
    """«слушаю сэр открой телеграм» heard during «Слушаю, сэр.» → the command."""
    heard_n, spoken_n = _norm(heard), _norm(spoken)
    if spoken_n and heard_n.startswith(spoken_n):
        return heard_n[len(spoken_n) :].strip()
    return heard


def greeting(now: datetime) -> str:
    hour = now.hour
    if 5 <= hour < 12:
        part = "Доброе утро"
    elif 12 <= hour < 18:
        part = "Добрый день"
    elif 18 <= hour < 23:
        part = "Добрый вечер"
    else:
        part = "Доброй ночи"
    return f"{part}, сэр."


def clean_for_speech(text: str) -> str:
    text = _THINK.sub("", text)
    text = _MARKDOWN.sub(" ", text)
    return " ".join(text.split())


@dataclass
class LogEntry:
    id: int
    at: str
    who: str  # user | jarvis | notice | system
    text: str
    source: str = ""


@dataclass
class Question:
    id: int
    text: str
    answer: Optional[str] = None
    done: threading.Event = field(default_factory=threading.Event)


class JarvisCore:
    def __init__(
        self,
        router: Any,
        *,
        generate: Optional[Generate] = None,
        interpreter: Any = None,
        speaker: Optional[Speaker] = None,
        system_prompt: str = "",
        tz: str = "Asia/Yerevan",
        toast: Optional[Callable[[str, str], None]] = None,
        clock: Callable[[], float] = time.time,
        command_seconds: float = _COMMAND_SECONDS,
        conversation_seconds: float = _FOLLOW_UP_SECONDS,
        wake_ack: str = _WAKE_ACK,
        listen_mode: str = "always",
    ) -> None:
        self.router = router
        self.router.confirm = self._confirm
        self._generate = generate
        self.interpreter = interpreter
        self._speaker = speaker
        self.system_prompt = system_prompt
        self.tz = ZoneInfo(tz)
        self._toast = toast
        self._clock = clock

        self.status = "idle"  # idle | listening | thinking | speaking
        self.voice_enabled = speaker is not None
        self.listening_enabled = True
        self.started_at = clock()
        self.model_name = ""
        self.extra_state: Dict[str, Callable[[], Any]] = {}

        self._tasks: "queue.Queue[tuple]" = queue.Queue()
        self._log: Deque[LogEntry] = deque(maxlen=300)
        self._log_id = 0
        self._history: List[Any] = []
        self._lock = threading.RLock()
        self._question: Optional[Question] = None
        self._question_id = 0
        # Voice flow (see heard()):
        # - after «Джарвис» alone: wait *command_seconds* for the command;
        #   this window opens the moment the name is heard, not after the
        #   spoken acknowledgement, so a command said over «Слушаю» counts;
        # - after a reply: *conversation_seconds* of "active conversation",
        #   where the next command needs no name (0 = off).
        self.command_seconds = float(command_seconds)
        self.conversation_seconds = float(conversation_seconds)
        self.wake_ack = wake_ack
        self.listen_mode = listen_mode  # always | push_to_talk | off
        self._awaiting_until = 0.0  # waiting for the command after the name
        self._follow_up_until = 0.0  # active conversation
        self._spoke_at = 0.0  # when Jarvis last stopped talking
        self._last_spoken = ""
        self._busy = threading.Event()
        self._stop = threading.Event()
        self._worker: Optional[threading.Thread] = None

    # -- log and state ---------------------------------------------------------

    def _now(self) -> datetime:
        return datetime.fromtimestamp(self._clock(), self.tz)

    def log(self, who: str, text: str, source: str = "") -> LogEntry:
        with self._lock:
            self._log_id += 1
            entry = LogEntry(
                self._log_id, self._now().strftime("%H:%M:%S"), who, text, source
            )
            self._log.append(entry)
        return entry

    def entries(self, after: int = 0) -> List[Dict[str, Any]]:
        with self._lock:
            return [asdict(e) for e in self._log if e.id > after]

    def state(self, after: int = 0) -> Dict[str, Any]:
        question = self._question
        data: Dict[str, Any] = {
            "status": self.status,
            "voice": self.voice_enabled,
            "listening": self.listening_enabled,
            "listen_mode": self.listen_mode,
            "awaiting_command": self.awaiting_command(),
            "model": self.model_name,
            "uptime": int(self._clock() - self.started_at),
            "question": (
                {"id": question.id, "text": question.text}
                if question and not question.done.is_set()
                else None
            ),
            "log": self.entries(after),
        }
        for key, getter in self.extra_state.items():
            try:
                data[key] = getter()
            except Exception:  # noqa: BLE001 - a broken section must not break the UI
                logger.debug("State section %s failed", key, exc_info=True)
                data[key] = None
        return data

    @property
    def busy(self) -> bool:
        return self._busy.is_set()

    # -- input -------------------------------------------------------------------

    def submit(self, text: str, source: str = "typed") -> None:
        text = (text or "").strip()
        if text:
            self._tasks.put(("text", text, source))

    def announce(self, text: str, *, title: str = "Jarvis", toast: bool = True) -> None:
        """A reminder or notice: shown at once, spoken when Jarvis is free."""
        if toast and self._toast is not None:
            try:
                self._toast(title, text)
            except Exception:  # noqa: BLE001
                logger.debug("Toast failed", exc_info=True)
        self._tasks.put(("announce", text, "notice"))

    def heard(self, text: str, started_at: Optional[float] = None) -> None:
        """Everything the microphone transcribed goes here (from wake.py).

        *started_at* is when the phrase began. Without echo cancellation the
        microphone also hears Jarvis himself, so:

        - right after «Джарвис» (the command window) a phrase counts unless
          it is his own acknowledgement — even if it was said over it;
        - otherwise a phrase that began while he was talking only counts if
          it is «стоп» or «Джарвис, …»."""
        text = (text or "").strip()
        if not text or _HALLUCINATIONS.search(text):
            return
        now = self._clock()
        addressed, rest = split_wake(text)
        if self.awaiting_command():
            if addressed:
                if rest:  # «Джарвис, открой стим» again: fine
                    self._take_command(rest)
                return  # «Джарвис» once more: still listening
            command = strip_echo(text, self.wake_ack)
            if command and not is_echo(command, self.wake_ack):
                self._take_command(command)
            return
        if SPEECH_STOP.speaking.is_set():
            stop, command = classify(text)
            if stop:
                SPEECH_STOP.request("voice", command)
            return
        echo = started_at is not None and started_at < self._spoke_at + _ECHO_SECONDS
        if echo and not addressed:
            return
        question = self._question
        if question is not None and not question.done.is_set():
            question.answer = rest if addressed else text
            question.done.set()
            return
        if (
            not addressed
            and is_echo(text, self._last_spoken)
            and (now < self._spoke_at + 3.0)
        ):
            return  # the tail of his own reply, heard a little late
        if addressed:
            if rest:
                self._take_command(rest)
            else:
                self.wake()
            return
        if now < self._follow_up_until:
            self._take_command(text)

    def wake(self, source: str = "voice") -> None:
        """«Джарвис» alone, or the push-to-talk hotkey: listen for the command.

        The window opens now; the spoken «Слушаю» does not delay it."""
        self._awaiting_until = self._clock() + self.command_seconds
        self._tasks.put(("wake", "", source))

    def awaiting_command(self) -> bool:
        return self._clock() < self._awaiting_until

    def in_conversation(self) -> bool:
        return self._clock() < self._follow_up_until

    def _take_command(self, text: str) -> None:
        self._awaiting_until = 0.0
        self._follow_up_until = 0.0
        self.submit(text, "voice")

    def wants_audio(self) -> bool:
        """Whether the listener should transcribe what it hears now."""
        if SPEECH_STOP.speaking.is_set():
            return True  # for «стоп»
        if not self.listening_enabled or self.listen_mode == "off":
            return self.awaiting_command()  # push-to-talk still works
        if self.listen_mode == "push_to_talk":
            question = self._question
            return (
                self.awaiting_command()
                or self.in_conversation()
                or (question is not None and not question.done.is_set())
            )
        return True

    def answer(self, text: str) -> bool:
        """An answer typed or clicked in the window."""
        question = self._question
        if question is None or question.done.is_set():
            return False
        question.answer = text
        question.done.set()
        return True

    def stop_speaking(self) -> None:
        SPEECH_STOP.request("app")

    # -- worker ------------------------------------------------------------------

    def start(self) -> None:
        if self._worker is None:
            self._worker = threading.Thread(
                target=self._run, name="jarvis-core", daemon=True
            )
            self._worker.start()

    def shutdown(self) -> None:
        self._stop.set()
        SPEECH_STOP.request("shutdown")
        self._tasks.put(("quit", "", ""))

    def _run(self) -> None:
        while not self._stop.is_set():
            kind, text, source = self._tasks.get()
            if kind == "quit":
                return
            self._busy.set()
            try:
                if kind == "text":
                    self._turn(text, source)
                elif kind == "announce":
                    self.say(text, who="notice")
                elif kind == "greet":
                    self.say(text)
                    self._open_conversation()
                elif kind == "wake":
                    if self.awaiting_command():
                        self.say(self.wake_ack)
                        # The window counts from the end of «Слушаю» too.
                        if self._awaiting_until:
                            self._awaiting_until = max(
                                self._awaiting_until,
                                self._clock() + self.command_seconds,
                            )
            except Exception:  # noqa: BLE001 - one bad turn must not kill Jarvis
                logger.exception("Turn failed")
                self.log("system", "Что-то пошло не так. Подробности в журнале.")
            finally:
                self.status = "idle"
                self._busy.clear()

    def _open_conversation(self) -> None:
        if self.conversation_seconds > 0:
            self._follow_up_until = self._clock() + self.conversation_seconds

    def run_once(self) -> bool:
        """Process one queued task in the calling thread (tests)."""
        try:
            task = self._tasks.get_nowait()
        except queue.Empty:
            return False
        self._tasks.put(task)
        self._tasks.put(("quit", "", ""))
        self._run()
        return True

    # -- turns ---------------------------------------------------------------------

    def _turn(self, text: str, source: str) -> None:
        self.log("user", text, source)
        self.status = "thinking"
        reply: Optional[str] = None
        try:
            from openjarvis.assistant.pipeline import handle_utterance

            reply = handle_utterance(self.router, text, self.interpreter)
        except Exception as exc:  # noqa: BLE001
            logger.exception("Command failed")
            reply = f"Не получилось выполнить команду: {exc}"
        if reply is None:
            reply = self._ask_model(text)
        else:
            self._remember(text, reply)
        if reply:
            self.say(reply)
        if source == "voice":
            self._open_conversation()

    def _ask_model(self, text: str) -> str:
        if self._generate is None:
            return "Модель сейчас недоступна, сэр. Команды компьютера работают."
        from openjarvis.core.types import Message, Role

        messages = []
        if self.system_prompt:
            messages.append(Message(role=Role.SYSTEM, content=self.system_prompt))
        messages += self._history[-_HISTORY:]
        messages.append(Message(role=Role.USER, content=text))
        try:
            reply = _THINK.sub("", self._generate(messages) or "").strip()
        except Exception as exc:  # noqa: BLE001
            logger.warning("Model failed: %s", exc)
            return "Не могу связаться с моделью, сэр. Проверьте, запущена ли Ollama."
        self._remember(text, reply)
        return reply

    def _remember(self, text: str, reply: str) -> None:
        from openjarvis.core.types import Message, Role

        self._history += [
            Message(role=Role.USER, content=text),
            Message(role=Role.ASSISTANT, content=reply),
        ]
        self._history = self._history[-_HISTORY * 2 :]

    def say(self, text: str, who: str = "jarvis") -> None:
        self.log(who, text)
        if not self.voice_enabled or self._speaker is None:
            return
        self.status = "speaking"
        self._last_spoken = text
        try:
            self._speaker(clean_for_speech(text))
        except Exception:  # noqa: BLE001
            logger.warning("Speech failed", exc_info=True)
        finally:
            self.status = "idle"
            self._spoke_at = self._clock()
            self._last_spoken = text
        command = SPEECH_STOP.take_command()
        if command:
            self.submit(command, "voice")

    # -- confirmations ---------------------------------------------------------------

    def _confirm(self, question_text: str) -> Optional[str]:
        """Asked by the router before closing apps, deleting, sending..."""
        with self._lock:
            self._question_id += 1
            question = Question(self._question_id, question_text)
            self._question = question
        self.say(question_text, who="jarvis")
        answered = question.done.wait(_ANSWER_SECONDS)
        self._question = None
        if not answered or not question.answer:
            self.log("system", "Ответа нет, ничего не делаю.")
            return None
        self.log("user", question.answer, "answer")
        return question.answer

    # -- greetings ---------------------------------------------------------------------

    def greet(
        self,
        summary: Optional[str] = None,
        *,
        returning: bool = False,
        ask: bool = True,
    ) -> None:
        """Say hello; then listen for a few seconds without «Джарвис»."""
        now = self._now()
        if returning:
            text = "С возвращением, сэр."
        else:
            text = f"{greeting(now)} Джарвис к вашим услугам."
        if summary:
            text = f"{text} {summary}"
        if ask:
            text = f"{text} Чем займёмся?"
        self._tasks.put(("greet", text, "greeting"))


__all__ = [
    "JarvisCore",
    "LogEntry",
    "clean_for_speech",
    "greeting",
    "is_echo",
    "split_wake",
    "strip_echo",
]
