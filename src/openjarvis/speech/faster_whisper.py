"""Faster-Whisper speech-to-text backend (local, CTranslate2-based)."""

from __future__ import annotations

import glob
import logging
import os
import site
import sys
import tempfile
from inspect import signature
from typing import List, Optional

from openjarvis.core.registry import SpeechRegistry
from openjarvis.speech._stubs import Segment, SpeechBackend, TranscriptionResult

try:
    from faster_whisper import WhisperModel
except ImportError:
    WhisperModel = None  # type: ignore[assignment, misc]

try:
    import ctranslate2
except ImportError:
    ctranslate2 = None  # type: ignore[assignment]

logger = logging.getLogger(__name__)

_CUDA_DLLS_REGISTERED = False

# Errors that mean the GPU runtime is unusable (missing cuBLAS/cuDNN DLLs,
# no CUDA driver, out of GPU memory) rather than a problem with the audio.
_CUDA_ERROR_MARKERS = ("cublas", "cudnn", "cuda", "out of memory")


def _register_cuda_dlls() -> None:
    """Make pip-installed NVIDIA runtime DLLs loadable on Windows.

    ``nvidia-cublas-cu12`` / ``nvidia-cudnn-cu12`` wheels put their DLLs in
    ``site-packages/nvidia/<lib>/bin``, which Windows does not search, so
    CTranslate2 fails with "cublas64_12.dll is not found" even though the
    library is installed. Both the DLL search path and PATH are extended:
    CTranslate2 loads cuBLAS lazily with plain ``LoadLibrary``.
    """
    global _CUDA_DLLS_REGISTERED
    if _CUDA_DLLS_REGISTERED or sys.platform != "win32":
        return
    _CUDA_DLLS_REGISTERED = True
    roots = list(site.getsitepackages())
    user_site = site.getusersitepackages()
    if isinstance(user_site, str):
        roots.append(user_site)
    for root in roots:
        for bin_dir in glob.glob(os.path.join(root, "nvidia", "*", "bin")):
            try:
                os.add_dll_directory(bin_dir)
            except OSError:
                continue
            os.environ["PATH"] = bin_dir + os.pathsep + os.environ.get("PATH", "")


def _is_cuda_error(exc: BaseException) -> bool:
    text = str(exc).lower()
    return any(marker in text for marker in _CUDA_ERROR_MARKERS)


@SpeechRegistry.register("faster-whisper")
class FasterWhisperBackend(SpeechBackend):
    """Local speech-to-text using Faster-Whisper (CTranslate2)."""

    backend_id = "faster-whisper"
    supports_hotwords = True

    def __init__(
        self,
        model_size: str = "base",
        device: str = "auto",
        compute_type: str = "float16",
    ) -> None:
        self._model_size = model_size
        self._device = device
        self._compute_type = compute_type
        self._model: Optional[WhisperModel] = None
        self._last_error: Optional[str] = None

    def _resolve_compute_type(self) -> str:
        """Pick a CTranslate2 compute type supported by the configured device."""
        if ctranslate2 is None:
            return self._compute_type

        try:
            supported = set(ctranslate2.get_supported_compute_types(self._device))
        except Exception as exc:
            logger.debug(
                "Could not inspect CTranslate2 compute types for %s: %s",
                self._device,
                exc,
            )
            return self._compute_type

        if self._compute_type in supported:
            return self._compute_type

        preferences = (
            ("int8", "float32", "int8_float32", "int16")
            if self._compute_type == "float16"
            else ("float32", "int8", "int8_float32", "int16")
        )
        fallback = next((value for value in preferences if value in supported), None)
        if fallback is None:
            return self._compute_type

        logger.warning(
            "CTranslate2 compute_type=%r is not supported on device=%r; "
            "using %r instead",
            self._compute_type,
            self._device,
            fallback,
        )
        return fallback

    def _ensure_model(self) -> WhisperModel:
        """Lazy-load the Whisper model on first use."""
        if self._model is None:
            if WhisperModel is None:
                self._last_error = (
                    "faster-whisper is not installed. "
                    "Install with: uv sync --extra desktop"
                )
                raise ImportError(self._last_error)
            if self._device != "cpu":
                _register_cuda_dlls()
            compute_type = self._resolve_compute_type()
            try:
                self._model = WhisperModel(
                    self._model_size,
                    device=self._device,
                    compute_type=compute_type,
                )
            except Exception as exc:
                if self._device == "cpu" or not _is_cuda_error(exc):
                    raise
                self._fall_back_to_cpu(exc)
                self._model = WhisperModel(
                    self._model_size,
                    device=self._device,
                    compute_type=self._compute_type,
                )
        self._last_error = None
        return self._model

    def _fall_back_to_cpu(self, exc: BaseException) -> None:
        """Switch to CPU after a GPU failure so voice input keeps working."""
        logger.warning(
            "Speech recognition on the GPU failed (%s); using the CPU instead. "
            "Install the CUDA libraries with: uv sync --extra speech-gpu",
            exc,
        )
        self._device = "cpu"
        self._compute_type = "int8"
        self._model = None

    @staticmethod
    def _pick_language(model, path: str, languages: list) -> str:
        """The first of *languages* unless another is clearly more likely
        (twice as likely): short Russian commands are often taken for other
        languages, so Russian wins every close call."""
        try:
            from faster_whisper import decode_audio

            _, _, probs = model.detect_language(decode_audio(path))
            p = dict(probs)
            first = languages[0]
            best = max(languages, key=lambda code: p.get(code, 0.0))
            if best != first and p.get(best, 0.0) > 2 * p.get(first, 0.0):
                return best
            return first
        except Exception:  # noqa: BLE001 - older faster-whisper: stay on the first
            logger.debug("Language detection failed", exc_info=True)
            return languages[0]

    def transcribe(
        self,
        audio: bytes,
        *,
        format: str = "wav",
        language: Optional[str] = None,
        hotwords: Optional[str] = None,
    ) -> TranscriptionResult:
        """Transcribe audio bytes using Faster-Whisper."""
        try:
            model = self._ensure_model()

            # Write audio to a temp file (faster-whisper needs a file path).
            # delete=False + manual unlink: on Windows an open
            # NamedTemporaryFile holds an exclusive handle, so PyAV's reopen
            # of tmp.name inside model.transcribe() fails with EACCES.
            suffix = f".{format}" if not format.startswith(".") else format
            tmp = tempfile.NamedTemporaryFile(suffix=suffix, delete=False)
            try:
                with tmp:
                    tmp.write(audio)

                kwargs: dict = {}
                if language and "+" in language:
                    # «ru+en»: Russian unless the phrase is clearly in English.
                    kwargs["language"] = self._pick_language(
                        model, tmp.name, language.split("+")
                    )
                elif language:
                    kwargs["language"] = language
                # Older supported Faster-Whisper releases lack this keyword.
                if hotwords and "hotwords" in signature(model.transcribe).parameters:
                    # A vocabulary hint fixes names Whisper otherwise
                    # mishears ("Jarvis" -> "Charis", "Service"). On its own
                    # it can make the model "hear" the hinted word in noise,
                    # so it always comes with the VAD filter (#1301).
                    kwargs["hotwords"] = hotwords
                    kwargs["vad_filter"] = True

                try:
                    segments_iter, info = model.transcribe(tmp.name, **kwargs)
                    segments_list = list(segments_iter)
                except Exception as exc:
                    # cuBLAS/cuDNN load lazily, so a broken GPU setup shows
                    # up on the first transcription, not at model load.
                    if self._device == "cpu" or not _is_cuda_error(exc):
                        raise
                    self._fall_back_to_cpu(exc)
                    model = self._ensure_model()
                    segments_iter, info = model.transcribe(tmp.name, **kwargs)
                    segments_list = list(segments_iter)
            finally:
                try:
                    os.unlink(tmp.name)
                except OSError as unlink_exc:
                    logger.debug(
                        "Could not remove temp audio file %s: %s",
                        tmp.name,
                        unlink_exc,
                    )
        except Exception as exc:
            self._last_error = str(exc)
            raise

        # Build result
        text = "".join(seg.text for seg in segments_list).strip()
        segments = [
            Segment(
                text=seg.text.strip(),
                start=seg.start,
                end=seg.end,
                confidence=None,
            )
            for seg in segments_list
        ]

        self._last_error = None
        return TranscriptionResult(
            text=text,
            language=getattr(info, "language", None),
            confidence=getattr(info, "language_probability", None),
            duration_seconds=getattr(info, "duration", 0.0),
            segments=segments,
        )

    def health(self) -> bool:
        """Check if model is loaded or loadable."""
        try:
            self._ensure_model()
            return True
        except Exception as exc:
            self._last_error = str(exc)
            logger.debug("Faster-Whisper health check failed: %s", exc)
            return False

    def last_error(self) -> Optional[str]:
        """Return the last model load or transcription error, if any."""
        return self._last_error

    def supported_formats(self) -> List[str]:
        """Supported audio formats (same as ffmpeg/Whisper)."""
        return ["wav", "mp3", "m4a", "ogg", "flac", "webm"]
