"""Steady background noise out of a phrase, before speech recognition.

A spectral gate: while nobody speaks, the listener keeps the last ~2 s of
the microphone as a noise profile (a fan, a laptop's cooler, mains hum);
in a phrase, frequencies that are not clearly above that profile are turned
down (by at most ``reduce_db``), so Whisper hears the voice, not the hum.
It cannot remove noise that changes like speech (game sounds, music, other
people) — the speech check below drops phrases that are not speech at all.

numpy only; ~5 ms per second of audio.
"""

from __future__ import annotations

import logging
from typing import Iterable, Optional

logger = logging.getLogger(__name__)

N_FFT = 512  # 32 ms at 16 kHz
HOP = 128


def _frames(x, n_fft: int = N_FFT, hop: int = HOP):
    import numpy as np

    if len(x) < n_fft:
        x = np.pad(x, (0, n_fft - len(x)))
    count = 1 + (len(x) - n_fft) // hop
    idx = np.arange(n_fft)[None, :] + hop * np.arange(count)[:, None]
    return x[idx]


def spectral_gate(
    samples,
    noise,
    *,
    reduce_db: float = 12.0,
    over: float = 1.5,
) -> "object":
    """*samples* (int16 or float) with the steady part of *noise* turned down.

    Returns float32 in the same scale as the input."""
    import numpy as np

    x = np.asarray(samples, dtype=np.float32)
    n = np.asarray(noise, dtype=np.float32)
    if x.size < N_FFT or n.size < N_FFT * 4:
        return x
    window = np.hanning(N_FFT).astype(np.float32)
    noise_mag = np.abs(np.fft.rfft(_frames(n) * window, axis=1))
    # what the noise reaches in each frequency band, with a margin
    profile = noise_mag.mean(axis=0) + over * noise_mag.std(axis=0)

    pad = N_FFT // 2
    xp = np.pad(x, (pad, pad + N_FFT))
    frames = _frames(xp)
    spec = np.fft.rfft(frames * window, axis=1)
    mag = np.abs(spec)
    floor = 10 ** (-reduce_db / 20)
    # soft mask: 1 well above the noise, `floor` at or below it
    snr = mag / np.maximum(profile[None, :], 1e-6)
    mask = np.clip((snr - 1.0) / 1.0, 0.0, 1.0)
    # smooth over time and frequency so it does not "bubble"
    kernel = np.ones(3, dtype=np.float32) / 3
    mask = np.apply_along_axis(lambda m: np.convolve(m, kernel, "same"), 0, mask)
    mask = np.apply_along_axis(lambda m: np.convolve(m, kernel, "same"), 1, mask)
    gain = floor + (1 - floor) * mask
    out_frames = np.fft.irfft(spec * gain, n=N_FFT, axis=1) * window
    out = np.zeros(len(xp), dtype=np.float32)
    norm = np.zeros(len(xp), dtype=np.float32)
    for i, frame in enumerate(out_frames):
        start = i * HOP
        out[start : start + N_FFT] += frame
        norm[start : start + N_FFT] += window * window
    out = out / np.maximum(norm, 1e-3)
    return out[pad : pad + len(x)]


def denoise_blocks(
    blocks: Iterable[bytes], noise_blocks: Iterable[bytes], **kw
) -> bytes:
    """The same, on 16-bit PCM blocks as the listener has them."""
    import numpy as np

    x = np.frombuffer(b"".join(blocks), dtype=np.int16)
    n = np.frombuffer(b"".join(noise_blocks), dtype=np.int16)
    y = spectral_gate(x, n, **kw)
    return np.clip(y, -32768, 32767).astype(np.int16).tobytes()


# -- is there any speech at all? ------------------------------------------------------

_vad_ok: Optional[bool] = None


def speech_seconds(pcm: bytes, sample_rate: int = 16000) -> Optional[float]:
    """Seconds of speech in *pcm* by the Silero model that faster-whisper
    ships; ``None`` when it is not available (then nothing is dropped)."""
    global _vad_ok
    if _vad_ok is False:
        return None
    try:
        import numpy as np
        from faster_whisper.vad import VadOptions, get_speech_timestamps
    except Exception:  # noqa: BLE001
        _vad_ok = False
        return None
    try:
        audio = np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0
        stamps = get_speech_timestamps(
            audio, VadOptions(min_speech_duration_ms=150, min_silence_duration_ms=300)
        )
        _vad_ok = True
        return sum(s["end"] - s["start"] for s in stamps) / sample_rate
    except Exception:  # noqa: BLE001
        logger.debug("Speech check failed", exc_info=True)
        _vad_ok = False
        return None


__all__ = ["spectral_gate", "denoise_blocks", "speech_seconds"]
