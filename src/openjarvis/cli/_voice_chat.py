"""Voice input/output helpers for the interactive chat session."""

from __future__ import annotations

import logging
import queue
import re
import threading
from typing import Any, Optional

from rich.markup import escape

logger = logging.getLogger(__name__)

VOICE_EXIT = object()

# Replies are spoken sentence by sentence so playback can start after the
# first chunk is synthesized instead of after the whole reply. Fragments
# shorter than this are merged into the next one ("Sim, senhor." alone would
# add a pause for little gain).
_SENTENCE_BREAK = re.compile(r"(?<=[.!?…])\s+")
_MIN_SPEECH_CHUNK_CHARS = 20
# After the first sentence, the rest goes in big pieces: every piece is one
# request to the voice service, and a request that has not come back yet is
# a hole in the voice.
_REST_CHUNK_CHARS = 320

# Only local backends are warmed up with a real synthesis: for API backends
# it would be a billed request the user never asked for.
_LOCAL_TTS_BACKENDS = frozenset({"kokoro"})

# Backend selection is shared with the API server and lives in
# openjarvis.speech._tts_discovery. Importing that at module level would pull
# the whole speech stack -- numpy included -- into every `jarvis` invocation,
# which tests/cli/test_cli.py guards against, so these aliases resolve lazily.
_LAZY_TTS_NAMES = {
    "_TTS_BACKEND_ORDER": "TTS_BACKEND_ORDER",
    "_BACKEND_DEFAULT_VOICE": "BACKEND_DEFAULT_VOICE",
}


def __getattr__(name: str) -> Any:
    target = _LAZY_TTS_NAMES.get(name)
    if target is None:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    from openjarvis.speech import _tts_discovery

    return getattr(_tts_discovery, target)


def _terminal_safe_text(value: object) -> str:
    """Remove terminal controls and escape Rich markup from dynamic text."""
    printable = "".join(
        char for char in str(value) if char in ("\n", "\t") or char.isprintable()
    )
    return escape(printable)


class VoiceSession:
    """Cache healthy speech backends for one interactive chat session."""

    def __init__(self, config: object | None = None) -> None:
        self._config = config
        self._stt_resolved = False
        self._stt_backend: Any = None
        self._tts_backend: Any = None
        self._tts_attempted: set[str] = set()
        self._voice_prefs: tuple[str, str, float] | None = None
        self._voice_warned: set[str] = set()
        # Held while a backend is resolved or warmed up, so a turn that starts
        # mid warm-up waits for the loaded model instead of loading a second copy.
        self._stt_lock = threading.RLock()
        self._tts_lock = threading.RLock()
        self._synthesis_lock = threading.Lock()

    def _synthesize(
        self,
        backend: Any,
        text: str,
        synth_kwargs: dict[str, Any],
        *,
        cancel_event: threading.Event | None = None,
    ) -> Any:
        """Serialize generation across replies and cancel work waiting for a slot."""
        while True:
            if cancel_event is not None and cancel_event.is_set():
                raise RuntimeError("Speech synthesis cancelled")
            if self._synthesis_lock.acquire(timeout=0.05):
                break
        try:
            if cancel_event is not None and cancel_event.is_set():
                raise RuntimeError("Speech synthesis cancelled")
            return backend.synthesize(text, **synth_kwargs)
        finally:
            self._synthesis_lock.release()

    def warm_up(self) -> None:
        """Load the STT and TTS models in a background thread.

        Both load lazily on first use, which on CPU adds tens of seconds to
        the first voice turn. Failures are only logged here; the real call
        reports them to the user.
        """
        threading.Thread(target=self._warm_up, name="voice-warmup", daemon=True).start()

    def _warm_up(self) -> None:
        with self._stt_lock:
            try:
                ensure_model = getattr(self.get_stt_backend(), "_ensure_model", None)
                if callable(ensure_model):
                    ensure_model()
            except Exception:
                logger.debug("STT warm-up failed", exc_info=True)
        with self._tts_lock:
            try:
                backend = self.get_tts_backend()
                if getattr(backend, "backend_id", "") in _LOCAL_TTS_BACKENDS:
                    # A short synthesis also loads the language pipeline and
                    # voice tensor, not just the shared model.
                    self._synthesize(backend, "Ok.", self.synth_kwargs_for(backend))
            except Exception:
                logger.debug("TTS warm-up failed", exc_info=True)

    def get_stt_backend(self) -> Any:
        """Resolve and health-check STT once, then reuse the loaded backend."""
        with self._stt_lock:
            if not self._stt_resolved:
                from openjarvis.core.config import load_config
                from openjarvis.speech._discovery import get_speech_backend

                config = self._config if self._config is not None else load_config()
                self._stt_backend = get_speech_backend(config)
                self._stt_resolved = True
            return self._stt_backend

    def get_stt_language(self) -> Optional[str]:
        """Return the configured ``speech.language``, or None to auto-detect."""
        from openjarvis.core.config import load_config

        config = self._config if self._config is not None else load_config()
        return (getattr(config.speech, "language", "") or "").strip() or None

    def get_tts_backend(self) -> Any:
        """Return a cached healthy TTS backend, falling through once per key."""
        with self._tts_lock:
            if self._tts_backend is not None:
                return self._tts_backend

            from openjarvis.speech._tts_discovery import get_tts_backend

            preferred, _, _ = self.get_voice_preferences()
            self._tts_backend = get_tts_backend(
                preferred, attempted=self._tts_attempted
            )
            return self._tts_backend

    def synth_kwargs_for(self, backend: Any, console: Any = None) -> dict[str, Any]:
        """Keyword arguments for ``backend.synthesize`` from the voice config."""
        voice_id, speed = self.voice_for_backend(backend, console)
        synth_kwargs: dict[str, Any] = {"output_format": "wav", "speed": speed}
        if voice_id:
            synth_kwargs["voice_id"] = voice_id
        return synth_kwargs

    def get_voice_preferences(self) -> tuple[str, str, float]:
        """Resolve configured (tts_backend, voice_id, speed), cached per session."""
        if self._voice_prefs is None:
            from openjarvis.core.config import load_config
            from openjarvis.speech._tts_discovery import voice_preferences

            config = self._config if self._config is not None else load_config()
            self._voice_prefs = voice_preferences(config)
        return self._voice_prefs

    def voice_for_backend(self, backend: Any, console: Any = None) -> tuple[str, float]:
        """Return the voice ID valid for ``backend``, plus the configured speed.

        Voice IDs are not portable across backends, so the configured
        ``speech.voice_id`` is honored only when ``backend`` is the configured
        ``speech.tts_backend``. Otherwise the fallback backend's own default is
        used and the substitution is reported once per session.
        """
        want_backend, voice_id, speed = self.get_voice_preferences()
        active = getattr(backend, "backend_id", "") or ""
        if active == want_backend:
            return voice_id, speed

        from openjarvis.speech._tts_discovery import default_voice_for

        substitute = default_voice_for(active)
        if console is not None and active not in self._voice_warned:
            self._voice_warned.add(active)
            console.print(
                f"[dim yellow]Voice: {want_backend!r} unavailable — using "
                f"{active!r} with its default voice "
                f"({substitute or 'backend default'}).[/dim yellow]"
            )
        return substitute, speed

    def _speech_config(self) -> Any:
        from openjarvis.core.config import load_config

        config = self._config if self._config is not None else load_config()
        return getattr(config, "speech", None)

    def get_max_spoken_sentences(self) -> int:
        """``speech.max_spoken_sentences`` (0 = speak everything)."""
        try:
            return int(getattr(self._speech_config(), "max_spoken_sentences", 4))
        except (TypeError, ValueError):
            return 4

    def barge_in_transcriber(self) -> Any:
        """A function that transcribes a short phrase heard while Jarvis
        talks, or None when ``speech.barge_in`` is off or STT is missing."""
        speech = self._speech_config()
        if not bool(getattr(speech, "barge_in", True)):
            return None
        if not self._stt_resolved:
            return None  # never load a model just to listen for «стоп»
        backend = self._stt_backend
        if backend is None:
            return None
        language = self.get_stt_language()

        def transcribe(wav: bytes) -> str:
            kwargs: dict[str, Any] = {}
            if getattr(backend, "supports_hotwords", False) is True:
                kwargs["hotwords"] = VOICE_HOTWORDS + ", стоп, хватит"
            with self._stt_lock:
                result = backend.transcribe(
                    wav, format="wav", language=language, **kwargs
                )
            return getattr(result, "text", "") or ""

        return transcribe

    def discard_tts_backend(self) -> None:
        """Forget a backend that failed synthesis and allow the next fallback."""
        self._tts_backend = None


VOICE_PROMPT = "You> [type, or press Enter to speak] "
VOICE_HOTWORDS = "Джарвис, Jarvis"


def read_voice_input(
    console: Any,
    session: VoiceSession,
    on_submit: Optional[Any] = None,
) -> Optional[str] | object:
    """Accept a typed command/message, or record after an empty submission.

    ``on_submit`` runs as soon as the prompt returns, before any recording, so
    background speech (break reminders) can stay out of the microphone.
    """
    from openjarvis.speech.interrupt import SPEECH_STOP

    pending = SPEECH_STOP.take_command()
    if pending:
        # Said while Jarvis was talking: «Джарвис, открой стим».
        console.print(f"[bold]You (voice):[/bold] {_terminal_safe_text(pending)}")
        if on_submit is not None:
            on_submit()
        return pending
    try:
        typed = input(VOICE_PROMPT)
    except (EOFError, KeyboardInterrupt):
        return VOICE_EXIT
    if on_submit is not None:
        on_submit()
    typed = typed.strip()
    return typed if typed else record_voice(console, session)


def record_voice(
    console: Any,
    session: VoiceSession | None = None,
) -> Optional[str] | object:
    """Record from mic, transcribe, and return text or a loop sentinel."""
    from openjarvis.speech.voice_io import record_until_silence

    active_session = session or VoiceSession()
    backend = active_session.get_stt_backend()
    if backend is None:
        console.print(
            "[red]No speech-to-text backend available. "
            "Install the voice dependencies with: "
            "pip install 'OpenJarvis[speech]', or configure a healthy "
            "OpenAI/Deepgram backend.[/red]"
        )
        return VOICE_EXIT

    console.print("[dim cyan]Listening… (speak now, stops on silence)[/dim cyan]")
    try:
        audio_bytes = record_until_silence()
    except KeyboardInterrupt:
        return VOICE_EXIT
    except Exception as exc:
        # PortAudio failures are regular Exceptions (and can surface as
        # OSError), so report them without letting terminal control sequences
        # through. SystemExit deliberately continues to propagate, while
        # Ctrl-C maps to the chat loop's graceful-exit sentinel above.
        console.print(f"[red]Mic error: {_terminal_safe_text(exc)}[/red]")
        return VOICE_EXIT

    console.print("[dim]Transcribing…[/dim]")
    try:
        kwargs: dict[str, Any] = {}
        if getattr(backend, "supports_hotwords", False) is True:
            # Bias recognition towards the assistant's name ("Джарвис", not
            # "Лярвись"), so spoken commands addressed to it are understood.
            kwargs["hotwords"] = VOICE_HOTWORDS
        result = backend.transcribe(
            audio_bytes,
            format="wav",
            language=active_session.get_stt_language(),
            **kwargs,
        )
        text = result.text.strip()
        if text:
            console.print(f"[bold]You (voice):[/bold] {_terminal_safe_text(text)}")
            return text
        console.print("[dim]Nothing heard — try again.[/dim]")
        return None
    except Exception as exc:
        console.print(f"[red]Transcription error: {_terminal_safe_text(exc)}[/red]")
        return None


def speak(
    text: str,
    console: Any,
    session: VoiceSession | None = None,
    *,
    listen: bool = True,
    keyboard: bool = True,
) -> None:
    """Synthesize and play text, reusing a healthy backend for the session.

    While speaking, «стоп» on the microphone (*listen*) or a key press
    (*keyboard*) stops it. The app passes ``listen=False``: its own
    always-on listener already hears «стоп»."""
    from openjarvis.speech.voice_io import play_wav

    active_session = session or VoiceSession()

    # Resolved before the loop: a bad config value must surface as a config
    # error, not be swallowed by the per-backend fallback handler below.
    try:
        active_session.get_voice_preferences()
    except Exception as exc:
        console.print(f"[red]Invalid speech config: {_terminal_safe_text(exc)}[/red]")
        return

    from openjarvis.speech.interrupt import SPEECH_STOP, interruptible

    text = _limit_spoken(text, active_session.get_max_spoken_sentences())
    chunks = _split_for_speech(text)
    transcribe = active_session.barge_in_transcriber() if listen else None
    with interruptible(SPEECH_STOP, transcribe=transcribe, keyboard=keyboard):
        _speak_chunks(chunks, console, active_session, play_wav)
    if SPEECH_STOP.is_set():
        console.print("[dim]Остановлено.[/dim]")


def _limit_spoken(text: str, max_sentences: int) -> str:
    """Speak only the first sentences of a long reply; all of it is on screen."""
    if max_sentences <= 0:
        return text
    sentences = [s for s in _SENTENCE_BREAK.split(text.strip()) if s]
    if len(sentences) <= max_sentences:
        return text
    return " ".join(sentences[:max_sentences]) + " Остальное — на экране."


def _with_stop(play_wav: Any) -> Any:
    """Pass the stop flag to play_wav when it accepts one."""
    import inspect

    from openjarvis.speech.interrupt import SPEECH_STOP

    try:
        accepts = "stop_event" in inspect.signature(play_wav).parameters
    except (TypeError, ValueError):
        accepts = False
    if not accepts:
        return play_wav

    def play(audio: Any, sample_rate: int = 24000) -> None:
        play_wav(audio, sample_rate=sample_rate, stop_event=SPEECH_STOP)

    return play


def _speak_chunks(
    chunks: list[str], console: Any, active_session: "VoiceSession", play_wav: Any
) -> None:
    from openjarvis.speech.interrupt import SPEECH_STOP

    play_wav = _with_stop(play_wav)
    while (backend := active_session.get_tts_backend()) is not None:
        if SPEECH_STOP.is_set():
            return
        try:
            synth_kwargs = active_session.synth_kwargs_for(backend, console)
            # Only the first chunk decides whether this backend works; once it
            # is playing, falling back would restart the reply from the top.
            first = active_session._synthesize(backend, chunks[0], synth_kwargs)
        except Exception as exc:
            console.print(
                f"[dim yellow]Voice backend "
                f"{getattr(backend, 'backend_id', '?')!r} failed: "
                f"{_terminal_safe_text(exc)}[/dim yellow]"
            )
            active_session.discard_tts_backend()
            continue
        _play_pipelined(
            backend, first, chunks[1:], synth_kwargs, console, play_wav, active_session
        )
        return

    console.print(
        "[dim yellow]No TTS backend available — install kokoro: "
        "pip install kokoro[/dim yellow]"
    )


def _split_for_speech(text: str) -> list[str]:
    """Split a reply into sentence-sized chunks for incremental playback."""
    chunks: list[str] = []
    pending = ""
    for sentence in _SENTENCE_BREAK.split(text.strip()):
        pending = f"{pending} {sentence}".strip()
        # The first piece is short, so the voice starts at once; the next
        # ones are made while it plays.
        limit = _MIN_SPEECH_CHUNK_CHARS if not chunks else _REST_CHUNK_CHARS
        if len(pending) >= limit:
            chunks.append(pending)
            pending = ""
    if pending:
        if len(chunks) > 1 and len(pending) < _REST_CHUNK_CHARS // 3:
            chunks[-1] = f"{chunks[-1]} {pending}"
        else:
            chunks.append(pending)
    return chunks or [text]


def _play_pipelined(
    backend: Any,
    first: Any,
    rest: list[str],
    synth_kwargs: dict[str, Any],
    console: Any,
    play_wav: Any,
    session: VoiceSession,
) -> None:
    """Play ``first`` while prefetching at most one subsequent chunk.

    Cancellation prevents further synthesis. An already-running synchronous
    backend call may finish, so joining it on interruption is time-bounded.
    """
    results: queue.Queue[Any] = queue.Queue(maxsize=2)
    stop = threading.Event()
    finished = threading.Event()
    slots = threading.Semaphore(2)  # two pieces ahead: no wait between them

    def synthesize_rest() -> None:
        try:
            for chunk in rest:
                while not stop.is_set():
                    if slots.acquire(timeout=0.05):
                        break
                else:
                    return
                if stop.is_set():
                    return
                try:
                    result = session._synthesize(
                        backend, chunk, synth_kwargs, cancel_event=stop
                    )
                except Exception as exc:
                    if not stop.is_set():
                        results.put(exc)
                    return
                if stop.is_set():
                    return
                # A slot is released only when the player consumes a result.
                results.put(result)
        finally:
            finished.set()

    producer = None
    if rest:
        producer = threading.Thread(
            target=synthesize_rest, name="voice-tts", daemon=True
        )
        producer.start()

    try:
        from openjarvis.speech.interrupt import SPEECH_STOP

        result = first
        for remaining in range(len(rest), -1, -1):
            if SPEECH_STOP.is_set():
                return
            if isinstance(result, Exception):
                console.print(
                    f"[dim yellow]Voice playback stopped: "
                    f"{_terminal_safe_text(result)}[/dim yellow]"
                )
                return
            if result.audio:
                play_wav(result.audio, sample_rate=result.sample_rate)
            if remaining:
                while True:
                    if SPEECH_STOP.is_set():
                        return
                    try:
                        result = results.get(timeout=0.05)
                    except queue.Empty:
                        if finished.is_set() and results.empty():
                            raise RuntimeError(
                                "Speech synthesis ended before the next audio chunk"
                            ) from None
                    else:
                        slots.release()
                        break
    except Exception as exc:
        console.print(
            "[dim yellow]Voice playback failed: "
            f"{_terminal_safe_text(exc)}[/dim yellow]"
        )
    finally:
        stop.set()
        slots.release()
        if producer is not None:
            producer.join(timeout=0.25)


__all__ = ["VOICE_EXIT", "VoiceSession", "read_voice_input", "record_voice", "speak"]
