"""Always-on listening: hear «Джарвис, …» without pressing anything.

One microphone stream for the whole app. A simple energy detector with an
adaptive noise floor cuts the audio into phrases; each phrase (0.4–12 s) is
transcribed by the local Whisper model on the GPU and handed to
:meth:`JarvisCore.heard`, which decides what it means:

- while Jarvis talks — only «стоп» / «Джарвис, …» count (barge-in);
- while he waits for "да / нет" — the answer;
- right after «Джарвис» alone — Jarvis says «Слушаю» from a cache at once
  and the next phrase is the command, even if it began during «Слушаю»;
- after a reply — the next phrase is a command too, for a while
  (conversation mode), until «отбой» / «спасибо»;
- otherwise only phrases that start with «Джарвис» are commands.

Nothing is recorded to disk; audio lives in memory only for the phrase
being transcribed. Listening can be paused from the window or the tray.
"""

from __future__ import annotations

import logging
import queue
import threading
import time
from collections import deque
from typing import Any, Callable, List, Optional

logger = logging.getLogger(__name__)

Transcribe = Callable[[bytes], str]

SAMPLE_RATE = 16000
BLOCK = 512  # 32 ms


def rms(data: bytes) -> float:
    import numpy as np

    samples = np.frombuffer(data, dtype=np.int16).astype(np.float32)
    if samples.size == 0:
        return 0.0
    return float(np.sqrt(np.mean(samples * samples)))


class PhraseDetector:
    """Feed 32 ms blocks; get back whole phrases (lists of blocks)."""

    def __init__(
        self,
        *,
        block_seconds: float = BLOCK / SAMPLE_RATE,
        min_threshold: float = 450.0,
        ratio: float = 3.0,
        start_seconds: float = 0.15,
        end_silence_seconds: float = 0.8,
        min_seconds: float = 0.4,
        max_seconds: float = 20.0,
        pre_roll_seconds: float = 0.5,
    ) -> None:
        self.block_seconds = block_seconds
        self.min_threshold = min_threshold
        self.ratio = ratio
        self.start_blocks = max(1, int(start_seconds / block_seconds))
        self.end_blocks = max(1, int(end_silence_seconds / block_seconds))
        # Audio kept from before the speech started, so the first syllable
        # («от-крой») is not cut off.
        self.pre_blocks = max(1, int(pre_roll_seconds / block_seconds))
        self.min_blocks = int(min_seconds / block_seconds)
        self.max_blocks = int(max_seconds / block_seconds)
        self.floor = min_threshold / ratio
        self._pre: List[bytes] = []
        self._phrase: List[bytes] = []
        self._loud = 0
        self._quiet = 0

    @property
    def threshold(self) -> float:
        return max(self.min_threshold, self.floor * self.ratio)

    def feed(
        self, block: bytes, level: Optional[float] = None
    ) -> Optional[List[bytes]]:
        level = rms(block) if level is None else level
        loud = level > self.threshold
        if not self._phrase:
            if not loud:
                # Slowly follow the background noise (fan, music, game).
                self.floor = 0.98 * self.floor + 0.02 * level
            self._pre = (self._pre + [block])[-self.pre_blocks :]
            self._loud = self._loud + 1 if loud else 0
            if self._loud >= self.start_blocks:
                self._phrase = list(self._pre)
                self._quiet = 0
            return None
        self._phrase.append(block)
        self._quiet = 0 if loud else self._quiet + 1
        if self._quiet >= self.end_blocks or len(self._phrase) >= self.max_blocks:
            phrase, self._phrase, self._loud = self._phrase, [], 0
            speech_blocks = len(phrase) - self._quiet
            self._quiet = 0
            if speech_blocks >= self.min_blocks:
                return phrase
        return None

    def set_end_silence(self, seconds: float) -> None:
        self.end_blocks = max(1, int(seconds / self.block_seconds))

    @property
    def in_phrase(self) -> bool:
        return bool(self._phrase)


def threshold_for(sensitivity: int) -> float:
    """1 (only loud, close speech) .. 10 (quiet speech) → energy threshold."""
    level = min(max(int(sensitivity), 1), 10)
    return 450.0 * 1.25 ** (5 - level)


# Pauses inside a phrase: waiting for «Джарвис» a short pause ends the
# phrase; while a command is being said Jarvis waits longer, so «открой…
# телеграм» with a breath in the middle is one command.
WAKE_END_SILENCE = 0.8
COMMAND_END_SILENCE = 1.2
# No audio at all for this long while the stream is open: the microphone was
# unplugged or switched; reopen it.
STALL_SECONDS = 3.0
# Noise suppression: ~2 s of quiet microphone as the noise profile; a phrase
# with less speech than this in it is skipped.
NOISE_BLOCKS = int(2 * SAMPLE_RATE / BLOCK)
MIN_SPEECH_SECONDS = 0.15
# Waiting for «Джарвис»: a long phrase is first recognised only this far.
HEAD_SECONDS = 2.5
HEAD_BYTES = int(HEAD_SECONDS * SAMPLE_RATE) * 2
# Transcription fell this far behind: drop the oldest audio, keep the rest.
MAX_BACKLOG_BLOCKS = int(10 * SAMPLE_RATE / BLOCK)
KEEP_BLOCKS = int(2 * SAMPLE_RATE / BLOCK)


class WakeListener:
    def __init__(
        self,
        core: Any,
        transcribe: Transcribe,
        *,
        detector: Optional[PhraseDetector] = None,
        device: Any = None,
    ) -> None:
        self.core = core
        self.transcribe = transcribe
        self.detector = detector or PhraseDetector()
        self.device = device
        self._blocks: "queue.Queue[bytes]" = queue.Queue(maxsize=2000)
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self.error: Optional[str] = None
        self.level = 0.0
        self.restarts = 0  # how many times the microphone was reopened
        self.stt_error: Optional[str] = None  # the speech model did not load
        # Noise suppression (the app turns it on from the settings): the last
        # ~2 s heard while nobody spoke is the noise profile; phrases with no
        # speech in them are not transcribed.
        self.denoise = False
        self.speech_check: Optional[Callable[[bytes], Optional[float]]] = None
        self._noise: "deque[bytes]" = deque(maxlen=NOISE_BLOCKS)
        self.skipped = 0  # «phrases» that were only noise

    def start(self) -> None:
        self._thread = threading.Thread(
            target=self._run, name="jarvis-ears", daemon=True
        )
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()

    def _callback(self, indata, frames, time_info, status) -> None:  # noqa: ANN001
        try:
            self._blocks.put_nowait(bytes(indata))
        except queue.Full:
            pass  # transcription fell behind: drop audio rather than lag

    def _run(self) -> None:
        try:
            import sounddevice as sd
        except Exception as exc:  # noqa: BLE001
            self.error = f"Нет доступа к микрофону: {exc}"
            logger.warning(self.error)
            return
        while not self._stop.is_set():
            try:
                with sd.RawInputStream(
                    samplerate=SAMPLE_RATE,
                    channels=1,
                    dtype="int16",
                    blocksize=BLOCK,
                    device=self.device,
                    callback=self._callback,
                ):
                    self.error = None
                    self._loop()
            except Exception as exc:  # noqa: BLE001 - unplugged headset etc.
                self.error = f"Микрофон недоступен: {exc}"
                logger.warning(self.error)
                self.restarts += 1
                self._stop.wait(3.0)  # try again: the device may come back

    def _loop(self) -> None:
        silent_since = time.monotonic()
        while not self._stop.is_set():
            try:
                block = self._blocks.get(timeout=0.5)
            except queue.Empty:
                if time.monotonic() - silent_since > STALL_SECONDS:
                    raise RuntimeError("микрофон перестал присылать звук")
                continue
            silent_since = time.monotonic()
            self.process(block)

    def process(self, block: bytes) -> None:
        """One 32 ms block: detect phrases, transcribe, hand them to the core."""
        from openjarvis.speech.voice_io import _frames_to_wav

        if not self.core.wants_audio():
            self.level = 0.0
            return
        if not self.detector.in_phrase:
            # Decide the pause length when a phrase starts, not in the middle.
            waiting_command = getattr(self.core, "ears_state", lambda: "wake")()
            self.detector.set_end_silence(
                WAKE_END_SILENCE if waiting_command == "wake" else COMMAND_END_SILENCE
            )
        self.level = rms(block)
        quiet = not self.detector.in_phrase and self.level <= self.detector.threshold
        phrase = self.detector.feed(block, self.level)
        if quiet and not self.detector.in_phrase:
            self._noise.append(block)
        if phrase is None:
            return
        started_at = time.time() - len(phrase) * self.detector.block_seconds
        pcm = b"".join(phrase)
        if self.denoise:
            from openjarvis.assistant.app import denoise

            check = self.speech_check or denoise.speech_seconds
            speech = check(pcm)
            if speech is not None and speech < MIN_SPEECH_SECONDS:
                self.skipped += 1  # a cough, a click, the fan: not speech
                return
            if len(self._noise) >= NOISE_BLOCKS // 4:
                try:
                    pcm = denoise.denoise_blocks([pcm], list(self._noise))
                except Exception:  # noqa: BLE001 - never lose the phrase over it
                    logger.debug("Noise suppression failed", exc_info=True)
        if self._only_wake_word_counts() and len(pcm) > HEAD_BYTES * 1.4:
            # Nobody called Jarvis yet: is «Джарвис» at the start? Only the
            # first seconds are recognised (fast); background talk, videos
            # and Discord stop there instead of loading the graphics card.
            try:
                head = self._quick(_frames_to_wav([pcm[:HEAD_BYTES]], SAMPLE_RATE))
            except Exception:  # noqa: BLE001
                logger.debug("Transcription failed", exc_info=True)
                return
            if not self._calls_jarvis(head):
                self.skipped += 1
                return
        try:
            text = self.transcribe(_frames_to_wav([pcm], SAMPLE_RATE))
        except Exception:  # noqa: BLE001 - one bad phrase, keep listening
            logger.debug("Transcription failed", exc_info=True)
            return
        # Audio that queued up meanwhile is kept (it may be the command said
        # right after «Джарвис»); only a long backlog is trimmed.
        if self._blocks.qsize() > MAX_BACKLOG_BLOCKS:
            with self._blocks.mutex:
                while len(self._blocks.queue) > KEEP_BLOCKS:
                    self._blocks.queue.popleft()
        if text and text.strip():
            # What was said is not written to the log (privacy).
            logger.debug("Heard a phrase (%d characters)", len(text))
            self.core.heard(text, started_at)

    def _quick(self, wav: bytes) -> str:
        try:
            return self.transcribe(wav, quick=True)  # type: ignore[call-arg]
        except TypeError:  # a transcriber without the quick mode
            return self.transcribe(wav)

    def _only_wake_word_counts(self) -> bool:
        """Only a phrase that starts with «Джарвис» would be used now."""
        core = self.core
        if getattr(core, "ears_state", lambda: "wake")() != "wake":
            return False
        if getattr(core, "_question", None) is not None:
            return False  # a yes/no answer is awaited
        from openjarvis.speech.interrupt import SPEECH_STOP

        return not SPEECH_STOP.speaking.is_set()  # «стоп» while he talks

    @staticmethod
    def _calls_jarvis(text: str) -> bool:
        from openjarvis.assistant.app.core import split_wake

        try:
            return split_wake(text)[0]
        except Exception:  # noqa: BLE001
            return True  # when unsure, recognise the whole phrase


def stt_transcriber(
    backend: Any, language: Optional[str], quick_backend: Any = None
) -> Transcribe:
    """Adapt a speech backend; biased towards the assistant's name.

    *quick_backend* (a small model) does the frequent glance for «Джарвис»."""
    lock = threading.Lock()

    def transcribe(wav: bytes, quick: bool = False) -> str:
        kwargs = {}
        if getattr(backend, "supports_hotwords", False) is True:
            kwargs["hotwords"] = "Джарвис, Jarvis, стоп, хватит"
        # the quick look for «Джарвис» skips the language check
        lang = language.split("+")[0] if quick and language else language
        use = quick_backend if quick and quick_backend is not None else backend
        with lock:
            result = use.transcribe(wav, format="wav", language=lang, **kwargs)
        return getattr(result, "text", "") or ""

    return transcribe


__all__ = ["PhraseDetector", "WakeListener", "rms", "stt_transcriber"]
