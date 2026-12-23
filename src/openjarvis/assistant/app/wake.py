"""Always-on listening: hear «Джарвис, …» without pressing anything.

One microphone stream for the whole app. A simple energy detector with an
adaptive noise floor cuts the audio into phrases; each phrase is transcribed
by the local Whisper model and handed to :meth:`JarvisCore.heard`, which
decides what it means:

Capture/segmentation and transcription run in separate threads, so audio is
never thrown away while Whisper is busy with the previous phrase (that is
how the command after «Джарвис» used to get lost). While Jarvis waits for a
command the detector is more patient: a pause of up to
``command_pause_seconds`` does not end the phrase, and phrases may be longer.

- while Jarvis talks — only «стоп» / «Джарвис, …» count (barge-in);
- while he waits for "да / нет" — the answer;
- right after «Джарвис» alone — the next phrase is the command;
- otherwise only phrases that start with «Джарвис» are commands.

Nothing is recorded to disk; audio lives in memory only for the phrase
being transcribed. Listening can be paused from the window or the tray.
"""

from __future__ import annotations

import logging
import queue
import threading
import time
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
        end_silence_seconds: float = 0.7,
        min_seconds: float = 0.4,
        max_seconds: float = 12.0,
        command_pause_seconds: float = 1.3,
        command_max_seconds: float = 30.0,
        pre_roll_seconds: float = 0.4,
        sensitivity: float = 1.0,
    ) -> None:
        self.block_seconds = block_seconds
        # sensitivity > 1: quieter speech counts (and more noise too).
        self.min_threshold = min_threshold / max(0.2, float(sensitivity))
        self.ratio = ratio
        self.start_blocks = max(1, int(start_seconds / block_seconds))
        self.end_blocks = max(1, int(end_silence_seconds / block_seconds))
        self.min_blocks = int(min_seconds / block_seconds)
        self.max_blocks = int(max_seconds / block_seconds)
        self.command_end_blocks = max(
            self.end_blocks, int(command_pause_seconds / block_seconds)
        )
        self.command_max_blocks = max(
            self.max_blocks, int(command_max_seconds / block_seconds)
        )
        # Kept before the start of a phrase so the first syllable is not cut.
        self.pre_blocks = max(1, int(pre_roll_seconds / block_seconds))
        # True while Jarvis waits for a command: longer pauses, longer phrases.
        self.patient = False
        self.floor = self.min_threshold / ratio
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
        end_blocks = self.command_end_blocks if self.patient else self.end_blocks
        max_blocks = self.command_max_blocks if self.patient else self.max_blocks
        if self._quiet >= end_blocks or len(self._phrase) >= max_blocks:
            phrase, self._phrase, self._loud = self._phrase, [], 0
            speech_blocks = len(phrase) - self._quiet
            self._quiet = 0
            if speech_blocks >= self.min_blocks:
                return phrase
        return None


class WakeListener:
    """Microphone → phrases → text, with recovery from microphone errors."""

    STALL_SECONDS = 5.0  # no audio this long from an open stream: reopen it

    def __init__(
        self,
        core: Any,
        transcribe: Transcribe,
        *,
        detector: Optional[PhraseDetector] = None,
        device: Any = None,
        retry_seconds: float = 5.0,
    ) -> None:
        self.core = core
        self.transcribe = transcribe
        self.detector = detector or PhraseDetector()
        self.device = device
        self.retry_seconds = retry_seconds
        self._blocks: "queue.Queue[bytes]" = queue.Queue(maxsize=2000)
        self._phrases: "queue.Queue[tuple]" = queue.Queue()
        self._stop = threading.Event()
        self._threads: List[threading.Thread] = []
        self.error: Optional[str] = None
        self.level = 0.0
        self.restarts = 0

    def start(self) -> None:
        for target, name in (
            (self._run, "jarvis-ears"),
            (self._transcribe_loop, "jarvis-ears-stt"),
        ):
            thread = threading.Thread(target=target, name=name, daemon=True)
            thread.start()
            self._threads.append(thread)

    def stop(self) -> None:
        self._stop.set()

    @property
    def healthy(self) -> bool:
        return self.error is None

    def _callback(self, indata, frames, time_info, status) -> None:  # noqa: ANN001
        try:
            self._blocks.put_nowait(bytes(indata))
        except queue.Full:
            pass  # segmentation fell behind (should not happen): drop audio

    def _open_stream(self):  # noqa: ANN202 - sounddevice stream
        import sounddevice as sd

        return sd.RawInputStream(
            samplerate=SAMPLE_RATE,
            channels=1,
            dtype="int16",
            blocksize=BLOCK,
            device=self.device,
            callback=self._callback,
        )

    def _run(self) -> None:
        while not self._stop.is_set():
            try:
                with self._open_stream():
                    self.error = None
                    self._loop()
            except Exception as exc:  # noqa: BLE001 - unplugged headset etc.
                self.error = f"Микрофон недоступен: {exc}"
                logger.warning(self.error)
                self.restarts += 1
                self._stop.wait(self.retry_seconds)  # the device may come back

    def _loop(self) -> None:
        last_audio = time.monotonic()
        while not self._stop.is_set():
            try:
                block = self._blocks.get(timeout=0.5)
            except queue.Empty:
                if time.monotonic() - last_audio > self.STALL_SECONDS:
                    raise RuntimeError("микрофон перестал присылать звук")
                continue
            last_audio = time.monotonic()
            self.process_block(block)

    def process_block(self, block: bytes) -> None:
        """Segment one 32 ms block; a finished phrase goes to transcription."""
        if not self.core.wants_audio():
            self.level = 0.0
            return
        self.level = rms(block)
        awaiting = getattr(self.core, "awaiting_command", None)
        self.detector.patient = bool(awaiting()) if callable(awaiting) else False
        phrase = self.detector.feed(block, self.level)
        if phrase is None:
            return
        started_at = time.time() - len(phrase) * self.detector.block_seconds
        self._phrases.put((phrase, started_at))

    def _transcribe_loop(self) -> None:
        while not self._stop.is_set():
            try:
                phrase, started_at = self._phrases.get(timeout=0.5)
            except queue.Empty:
                continue
            self.handle_phrase(phrase, started_at)

    def handle_phrase(self, phrase: List[bytes], started_at: float) -> None:
        from openjarvis.speech.voice_io import _frames_to_wav

        try:
            text = self.transcribe(_frames_to_wav(phrase, SAMPLE_RATE))
        except Exception:  # noqa: BLE001 - one bad phrase must not stop listening
            logger.debug("Transcription failed", exc_info=True)
            return
        if text and text.strip():
            # What was said is not written to the log (privacy).
            logger.debug("Heard a phrase (%d characters)", len(text))
            self.core.heard(text, started_at)


def stt_transcriber(backend: Any, language: Optional[str]) -> Transcribe:
    """Adapt a speech backend; biased towards the assistant's name."""
    lock = threading.Lock()

    def transcribe(wav: bytes) -> str:
        kwargs = {}
        if getattr(backend, "supports_hotwords", False) is True:
            kwargs["hotwords"] = "Джарвис, Jarvis, стоп, хватит, Telegram, Discord"
        with lock:
            result = backend.transcribe(wav, format="wav", language=language, **kwargs)
        return getattr(result, "text", "") or ""

    return transcribe


__all__ = ["PhraseDetector", "WakeListener", "rms", "stt_transcriber"]
