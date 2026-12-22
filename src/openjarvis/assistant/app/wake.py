"""Always-on listening: hear «Джарвис, …» without pressing anything.

One microphone stream for the whole app. A simple energy detector with an
adaptive noise floor cuts the audio into phrases; each phrase (0.4–12 s) is
transcribed by the local Whisper model on the GPU and handed to
:meth:`JarvisCore.heard`, which decides what it means:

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
    ) -> None:
        self.block_seconds = block_seconds
        self.min_threshold = min_threshold
        self.ratio = ratio
        self.start_blocks = max(1, int(start_seconds / block_seconds))
        self.end_blocks = max(1, int(end_silence_seconds / block_seconds))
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
            self._pre = (self._pre + [block])[-8:]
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
                self._stop.wait(5.0)  # try again: the device may come back

    def _loop(self) -> None:
        from openjarvis.speech.voice_io import _frames_to_wav

        while not self._stop.is_set():
            try:
                block = self._blocks.get(timeout=0.5)
            except queue.Empty:
                continue
            if not self.core.wants_audio():
                self.level = 0.0
                continue
            self.level = rms(block)
            phrase = self.detector.feed(block, self.level)
            if phrase is None:
                continue
            started_at = time.time() - len(phrase) * self.detector.block_seconds
            try:
                text = self.transcribe(_frames_to_wav(phrase, SAMPLE_RATE))
            except Exception:  # noqa: BLE001
                logger.debug("Transcription failed", exc_info=True)
                continue
            # Audio that queued up meanwhile is stale for wake detection.
            if self._blocks.qsize() > 200:
                with self._blocks.mutex:
                    self._blocks.queue.clear()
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
            kwargs["hotwords"] = "Джарвис, Jarvis, стоп, хватит"
        with lock:
            result = backend.transcribe(wav, format="wav", language=language, **kwargs)
        return getattr(result, "text", "") or ""

    return transcribe


__all__ = ["PhraseDetector", "WakeListener", "rms", "stt_transcriber"]
