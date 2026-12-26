"""Microphone recording with silence detection and audio playback helpers."""

from __future__ import annotations

import io
import time
import wave
from pathlib import Path
from typing import Any

_SAMPLE_RATE = 16000
_CHANNELS = 1
_CHUNK = 1024
_SILENCE_THRESHOLD = 500  # RMS below this → silence
_SILENCE_SECONDS = 1.5  # seconds of silence before auto-stop
_STARTUP_SILENCE_SECONDS = 5.0  # give up early if speech never begins
_MAX_RECORD_SECONDS = 30  # safety ceiling


def _rms(data: bytes) -> float:
    """Compute RMS amplitude of 16-bit PCM bytes."""
    import struct

    n = len(data) // 2
    if n == 0:
        return 0.0
    shorts = struct.unpack(f"{n}h", data[: n * 2])
    return (sum(s * s for s in shorts) / n) ** 0.5


def record_until_silence(
    *,
    sample_rate: int = _SAMPLE_RATE,
    silence_threshold: int = _SILENCE_THRESHOLD,
    silence_seconds: float = _SILENCE_SECONDS,
    startup_silence_seconds: float = _STARTUP_SILENCE_SECONDS,
    max_seconds: float = _MAX_RECORD_SECONDS,
) -> bytes:
    """Record from the default microphone until silence is detected.

    Returns raw WAV bytes (16-bit mono).
    Raises RuntimeError if sounddevice is not installed.
    """
    try:
        import sounddevice as sd
    except ImportError:
        raise RuntimeError(
            "sounddevice is required for voice input. "
            "Install with: pip install sounddevice"
        )

    chunks_per_second = sample_rate / _CHUNK
    silence_chunks = int(silence_seconds * chunks_per_second)
    startup_silence_chunks = max(1, int(startup_silence_seconds * chunks_per_second))
    max_chunks = int(max_seconds * chunks_per_second)

    frames: list[bytes] = []
    silence_count = 0
    has_speech = False

    with sd.RawInputStream(
        samplerate=sample_rate,
        channels=_CHANNELS,
        dtype="int16",
        blocksize=_CHUNK,
    ) as stream:
        for _ in range(max_chunks):
            raw, _ = stream.read(_CHUNK)
            data = bytes(raw)
            frames.append(data)

            amplitude = _rms(data)
            if amplitude > silence_threshold:
                has_speech = True
                silence_count = 0
            elif not has_speech and len(frames) >= startup_silence_chunks:
                break
            elif has_speech:
                silence_count += 1
                if silence_count >= silence_chunks:
                    break

    return _frames_to_wav(frames, sample_rate)


def _frames_to_wav(frames: list[bytes], sample_rate: int) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(_CHANNELS)
        wf.setsampwidth(2)  # 16-bit
        wf.setframerate(sample_rate)
        wf.writeframes(b"".join(frames))
    return buf.getvalue()


def play_audio_file(path: str | Path) -> None:
    """Decode and play an audio file using its own sample rate.

    Decode errors propagate. Encoded or corrupt file bytes must never be
    interpreted as raw PCM, unlike the raw-audio fallback in ``play_wav``.
    """
    try:
        import sounddevice as sd
        import soundfile as sf
    except ImportError:
        raise RuntimeError(
            "sounddevice and soundfile are required for audio playback. "
            "Install with: pip install 'openjarvis[speech]'"
        ) from None

    data, sample_rate = sf.read(str(path), dtype="float32")
    try:
        sd.play(data, sample_rate)
        sd.wait()
    finally:
        sd.stop()


class _OneStream:
    """One output stream kept open between the pieces of a reply.

    Opening a new stream for every piece cost a pause and sometimes a click
    each time; pieces now follow each other without a gap. The stream closes
    itself after a few seconds of silence."""

    IDLE_SECONDS = 3.0
    BLOCK = 2048  # frames per write: ~45 ms, so «стоп» still cuts at once

    def __init__(self) -> None:
        import threading

        self._lock = threading.Lock()
        self._stream: Any = None
        self._key: Any = None
        self._last = 0.0
        self._closer: Any = None
        self.broken = False

    def play(self, sd: Any, np: Any, data: Any, sr: int, stop_event: Any) -> bool:
        """Play *data*; False if a stream could not be used (play the old way)."""
        if self.broken:
            return False
        channels = 1 if data.ndim == 1 else int(data.shape[1])
        frames = data.reshape(-1, channels).astype("float32", copy=False)
        with self._lock:
            try:
                stream = self._open(sd, int(sr), channels)
                for start in range(0, len(frames), self.BLOCK):
                    if stop_event.is_set():
                        self._close()  # drop what is still in the buffer
                        return True
                    stream.write(frames[start : start + self.BLOCK])
            except Exception:  # noqa: BLE001 - no device, odd driver: old way
                self.broken = True
                self._close()
                return False
            self._last = time.monotonic()
        self._schedule_close()
        return True

    def _open(self, sd: Any, sr: int, channels: int) -> Any:
        key = (sr, channels)
        if self._stream is not None and self._key == key:
            return self._stream
        self._close()
        stream = sd.OutputStream(
            samplerate=sr, channels=channels, dtype="float32", latency="high"
        )
        stream.start()
        self._stream, self._key = stream, key
        return stream

    def _close(self) -> None:
        stream, self._stream, self._key = self._stream, None, None
        if stream is not None:
            try:
                stream.abort()
                stream.close()
            except Exception:  # noqa: BLE001
                pass

    def _schedule_close(self) -> None:
        import threading

        def later() -> None:
            while True:
                time.sleep(self.IDLE_SECONDS)
                with self._lock:
                    if time.monotonic() - self._last < self.IDLE_SECONDS - 0.05:
                        continue  # a new piece played meanwhile: wait again
                    if self._stream is not None:
                        try:
                            self._stream.stop()  # lets the buffer play out
                        except Exception:  # noqa: BLE001
                            pass
                    self._close()
                    return

        if self._closer is None or not self._closer.is_alive():
            self._closer = threading.Thread(target=later, daemon=True)
            self._closer.start()


_STREAM = _OneStream()


def play_wav(audio: bytes, sample_rate: int = 24000, stop_event: Any = None) -> None:
    """Play raw WAV bytes through the default output device.

    If the bytes are a valid WAV file, sample rate is read from the header;
    otherwise ``sample_rate`` is used as a fallback.
    """
    try:
        import numpy as np
        import sounddevice as sd
        import soundfile as sf
    except ImportError:
        raise RuntimeError(
            "sounddevice, numpy, and soundfile are required for voice output. "
            "Install with: pip install sounddevice numpy soundfile"
        )

    buf = io.BytesIO(audio)
    try:
        data, sr = sf.read(buf, dtype="float32")
    except Exception:
        # Fall back: treat as raw PCM
        import struct

        n = len(audio) // 2
        data = (
            np.array(struct.unpack(f"{n}h", audio[: n * 2]), dtype="float32") / 32768.0
        )
        sr = sample_rate

    if stop_event is not None and _STREAM.play(sd, np, data, sr, stop_event):
        return
    # A bigger output buffer: with a game and speech recognition on the CPU
    # the default low latency ran dry and the voice stuttered.
    try:
        sd.play(data, sr, latency="high")
    except TypeError:  # an older sounddevice
        sd.play(data, sr)
    if stop_event is None:
        sd.wait()
        return
    # Poll instead of sd.wait() so a stop request cuts the sentence short.
    duration = len(data) / float(sr or 1)
    deadline = time.monotonic() + duration + 1.0
    while time.monotonic() < deadline:
        if stop_event.is_set():
            sd.stop()
            return
        try:
            if not sd.get_stream().active:
                return
        except Exception:  # noqa: BLE001 - stream already gone
            return
        time.sleep(0.03)


__all__ = ["play_audio_file", "play_wav", "record_until_silence"]
