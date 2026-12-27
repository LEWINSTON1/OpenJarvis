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
_FOLLOW_UP_SECONDS = 8.0  # after the greeting
# Spoken lead-ins that are not part of the command: «а теперь громкость 60».
_FILLER = re.compile(
    r"^(?:(?:а|и|ну|так|теперь|давай|пожалуйста|слушай|ещё|еще)[\s,]+)+",
    re.IGNORECASE,
)
# Words that end a conversation without a command.
_GOODBYE = re.compile(
    r"^(?:отбой|спасибо(?: всё| все)?|всё|все|это всё|это все|пока|ничего|"
    r"не надо|отмена|thanks|thank you|that'?s all|bye|never mind|nevermind)$"
)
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


# A reply from the chat model that says it *did* something on the computer.
_DID = re.compile(
    r"\bготово\b|\b(?:я\s+)?(?:уже\s+)?(?:перев[её]л|переключил|открыл|закрыл|свернул|развернул|"
    r"запустил|включил|выключил|отключил|установил|удалил|отправил|переслал|"
    r"перекинул|сохранил|скопировал|создал|переместил|поставил|убавил|прибавил|"
    r"сделал|выполнил|нажал|напечатал|настроил|изменил|переименовал)\w*\b"
)
# A request that sounds like an order to the computer.
_ORDER = re.compile(
    r"^(?:джарвис\s+)?(?:пожалуйста\s+)?(?:\w+(?:и|ай|ей|ой|уй|ь|йте|ите)|перейти|"
    r"перейди|открыть|закрыть|включить|выключить|сделать|поставить)\b"
)
NOT_A_COMMAND = (
    "Не разобрал команду, сэр, и ничего не сделал. Скажите проще, например: "
    "«покажи рабочий стол», «открой телеграм», «громкость 30»."
)


def claims_an_action(request: str, reply: str) -> bool:
    """The model answered an order with «я сделал …» — which it cannot do."""
    req = _norm(request)
    return bool(_ORDER.match(req)) and bool(
        _DID.search(reply.lower().replace("ё", "е"))
    )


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
    ) -> None:
        self.router = router
        self.router.confirm = self._confirm
        self._generate = generate
        self.interpreter = interpreter
        self._speaker = speaker
        self.system_prompt = system_prompt
        self.quiet_titles: set = {"Reels — аналитика"}
        self.tz = ZoneInfo(tz)
        self._toast = toast
        self._clock = clock

        self.status = "idle"  # idle | listening | thinking | speaking
        self.voice_enabled = speaker is not None
        self.listening_enabled = True
        self.started_at = clock()
        self.model_name = ""
        self.extra_state: Dict[str, Callable[[], Any]] = {}
        # A multi-step task in progress: {"title", "steps", "current"}.
        self.task: Optional[Dict[str, Any]] = None
        # How the last command ended, shown for a few seconds: done | error.
        self._outcome: Optional[tuple] = None

        self._tasks: "queue.Queue[tuple]" = queue.Queue()
        self._log: Deque[LogEntry] = deque(maxlen=300)
        self._log_id = 0
        self._history: List[Any] = []
        self._lock = threading.RLock()
        self._question: Optional[Question] = None
        self._question_id = 0
        self._follow_up_until = 0.0
        self._spoke_at = 0.0  # when Jarvis last stopped talking
        self.heard_stats: Dict[str, int] = {}  # outcome → count (no words)
        # Listening without «Джарвис»: set the moment the wake word is heard
        # (not after Jarvis has answered it), so a command said right away is
        # never lost.
        self.command_seconds = 8.0
        self.conversation_seconds = 15.0
        self.wake_reply = "Слушаю"
        # Plays the wake reply at once (cached audio, does not block the
        # worker); None: the reply is spoken like any other.
        self.ack_player: Optional[Callable[[], None]] = None
        self._ack_until = 0.0
        self._conversation = False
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
            "task": self.task,
            "outcome": self.outcome(),
            "ears": self.ears_state(),
            "voice": self.voice_enabled,
            "listening": self.listening_enabled,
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
        """A reminder or notice: shown at once, spoken when Jarvis is free.

        Notices whose title is in ``quiet_titles`` (unasked news such as the
        Reels analysis) are only shown and written in the window: Jarvis
        does not start talking about them on his own."""
        if title in self.quiet_titles:
            if self._toast is not None:
                try:
                    self._toast(title, text)
                except Exception:  # noqa: BLE001
                    logger.debug("Toast failed", exc_info=True)
            self.log("notice", text)
            return
        if toast and self._toast is not None:
            try:
                self._toast(title, text)
            except Exception:  # noqa: BLE001
                logger.debug("Toast failed", exc_info=True)
        self._tasks.put(("announce", text, "notice"))

    def heard(self, text: str, started_at: Optional[float] = None) -> None:
        """Everything the microphone transcribed goes here (from wake.py).

        *started_at* is when the phrase began: a phrase that began while
        Jarvis was still talking is most likely his own voice from the
        speakers, so it only counts if it is «стоп» or «Джарвис, …»."""
        text = (text or "").strip()
        if not text or _HALLUCINATIONS.search(text):
            self._trace("пусто или шум")
            return
        if SPEECH_STOP.speaking.is_set():
            stop, command = classify(text)
            if stop:
                SPEECH_STOP.request("voice", command)
            self._trace("стоп" if stop else "пока Jarvis говорил")
            return
        addressed, rest = split_wake(text)
        if not addressed:
            rest = self._strip_ack_echo(_norm(text))
            if not rest:
                return  # only our own «Слушаю» came back through the mic
        question = self._question
        if question is not None and not question.done.is_set():
            question.answer = rest if addressed else text
            question.done.set()
            return
        # The window counts from when the phrase *began*: recognising it on
        # a busy CPU (a game) can take longer than the rest of the window.
        began = started_at if started_at is not None else self._clock()
        capturing = min(began, self._clock()) < self._follow_up_until
        # A phrase that began while Jarvis was speaking a reply is his own
        # voice. (The cached «Слушаю» is not a reply: a command said over it
        # counts, and its echo was stripped above.)
        echo = started_at is not None and started_at < self._spoke_at + _ECHO_SECONDS
        if echo and not addressed:
            self._trace("эхо ответа")
            return
        if addressed:
            self._trace("команда" if rest else "имя")
            if rest:
                self._start_command(rest)
            else:
                self.wake()
            return
        self._trace("разговор" if capturing else "без «Джарвис»")
        if capturing:
            if _GOODBYE.match(rest):
                self._follow_up_until = 0.0
                self._conversation = False
                self.log("user", text, "voice")
                self.log("jarvis", "Хорошо, сэр.")
                return
            self._start_command(rest)

    def _trace(self, outcome: str) -> None:
        """What became of a heard phrase — never its words (privacy)."""
        self.heard_stats[outcome] = self.heard_stats.get(outcome, 0) + 1
        logger.info("Phrase: %s (ears: %s)", outcome, self.ears_state())

    def wake(self, source: str = "voice") -> None:
        """«Джарвис» alone, the push-to-talk hotkey or the window's mic
        button: answer at once and listen for the command."""
        self._follow_up_until = self._clock() + self.command_seconds
        self._conversation = False
        if self.ack_player is not None and self.voice_enabled:
            self._ack_until = self._clock() + 1.5
            self.log("jarvis", self.wake_reply, source)
            try:
                self.ack_player()
                return
            except Exception:  # noqa: BLE001 - fall back to a spoken reply
                logger.debug("Wake reply failed", exc_info=True)
        self._tasks.put(("wake", "", source))

    def _start_command(self, text: str) -> None:
        # Keep the window closed while the command runs; it reopens after the
        # reply (conversation mode), so Jarvis's own reply is never a command.
        self._follow_up_until = 0.0
        self._conversation = self.conversation_seconds > 0
        self.submit(_FILLER.sub("", text) or text, "voice")

    def _strip_ack_echo(self, norm: str) -> str:
        """Remove our own wake reply heard back from the speakers."""
        reply = _norm(self.wake_reply)
        if reply and self._clock() < self._ack_until + 3.0:
            for echo in (reply, "да сэр", "слушаю вас"):
                if norm == echo:
                    return ""
                if norm.startswith(echo + " "):
                    return norm[len(echo) + 1 :]
        return norm

    def ears_state(self) -> str:
        """What the microphone is waiting for: wake | command | conversation."""
        if self._clock() < self._follow_up_until:
            return "conversation" if self._conversation else "command"
        return "wake"

    def wants_audio(self) -> bool:
        """Whether the listener should transcribe what it hears now."""
        if SPEECH_STOP.speaking.is_set():
            return True  # for «стоп»
        if not self.listening_enabled:
            return False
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
                    self._follow_up_until = self._clock() + _FOLLOW_UP_SECONDS
                elif kind == "wake":
                    self.say(self.wake_reply)
                    self._follow_up_until = self._clock() + self.command_seconds
            except Exception:  # noqa: BLE001 - one bad turn must not kill Jarvis
                logger.exception("Turn failed")
                self.log("system", "Что-то пошло не так. Подробности в журнале.")
            finally:
                self.status = "idle"
                self._busy.clear()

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

    def progress(self, title: str, steps: List[str], current: int) -> None:
        """Called by multi-step tasks; the window shows the steps."""
        if current >= len(steps):
            self.task = {
                "title": title,
                "steps": steps,
                "current": current,
                "done": True,
            }
            self.status = "thinking"
            return
        self.task = {"title": title, "steps": steps, "current": current, "done": False}
        self.status = "executing"

    def outcome(self, seconds: float = 4.0) -> Optional[str]:
        if self._outcome and self._clock() - self._outcome[1] <= seconds:
            return self._outcome[0]
        return None

    def recent_context(self, turns: int = 2) -> str:
        """The last exchanges, for the command interpreter."""
        lines = []
        for m in self._history[-turns * 2 :]:
            who = (
                "Пользователь"
                if str(getattr(m.role, "value", m.role)) == "user"
                else "Джарвис"
            )
            lines.append(f"{who}: {m.content[:200]}")
        last = getattr(self.router, "_last_app", None)
        if last:
            lines.append(f"Последняя программа, о которой шла речь: {last}")
        return "\n".join(lines)

    def _turn(self, text: str, source: str) -> None:
        self.log("user", text, source)
        self.status = "thinking"
        self.task = None
        reply: Optional[str] = None
        failed = False
        try:
            from openjarvis.assistant.pipeline import handle_utterance

            reply = handle_utterance(self.router, text, self.interpreter)
            failed = getattr(self.router, "last_success", None) is False
        except Exception as exc:  # noqa: BLE001
            logger.exception("Command failed")
            reply = f"Не получилось выполнить команду: {exc}"
            failed = True
        if reply is None:
            reply = self._ask_model(text)
            failed = self._model_failed
        else:
            self._remember(text, reply)
        self._outcome = ("error" if failed else "done", self._clock())
        if reply:
            self.say(reply)
        if source == "voice" and self._conversation and self.conversation_seconds > 0:
            # Active conversation: the next command needs no «Джарвис».
            self._follow_up_until = self._clock() + self.conversation_seconds

    _model_failed = False

    def _ask_model(self, text: str) -> str:
        self._model_failed = True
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
        self._model_failed = False
        if claims_an_action(text, reply):
            # The model only talks; it cannot have done anything. A small
            # model still says «Я перевёл …» — never pass that on.
            reply = NOT_A_COMMAND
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
        try:
            self._speaker(clean_for_speech(text))
        except Exception:  # noqa: BLE001
            logger.warning("Speech failed", exc_info=True)
        finally:
            self.status = "idle"
            self._spoke_at = self._clock()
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


__all__ = ["JarvisCore", "LogEntry", "clean_for_speech", "greeting", "split_wake"]
