"""Stop Jarvis while he is speaking.

Three ways, all ending in :data:`SPEECH_STOP`:

* say «стоп», «хватит», «замолчи»… (or «Джарвис, …» with a new command,
  which is then run next) — the microphone is watched during playback and a
  short phrase is transcribed only when someone actually speaks;
* press any key in the Jarvis window;
* press the global hotkey (Ctrl+Alt+S by default), e.g. from inside a game.

Spoken checks need words, not just noise: with speakers instead of
headphones Jarvis would otherwise stop himself by hearing his own voice.
"""

from __future__ import annotations

import logging
import re
import sys
import threading
from contextlib import contextmanager
from typing import Callable, Iterator, Optional

logger = logging.getLogger(__name__)

STOP_WORDS = re.compile(
    r"\b(?:стоп|хватит|замолчи|замолчи\w*|молчи|помолчи|тихо|тише|достаточно|"
    r"перестань|прекрати|заткнись|отмена|отмени|остановись|"
    r"stop|enough|shut up|quiet)\b"
)
WAKE = re.compile(r"^(?:эй\s+)?(?:джарвис|жарвис|джарви|jarvis)\b[\s,.!]*")


def _norm(text: str) -> str:
    text = text.lower().replace("ё", "е")
    text = re.sub(r"[^\w\s]+", " ", text)
    return " ".join(text.split())


def classify(text: str) -> tuple[bool, Optional[str]]:
    """Return (stop?, new command) for a phrase heard during playback.

    «стоп» → (True, None); «Джарвис, открой стим» → (True, "открой стим");
    «Джарвис» alone → (True, None); anything else → (False, None).
    """
    norm = _norm(text)
    if not norm:
        return False, None
    wake = WAKE.match(norm)
    rest = norm[wake.end() :].strip() if wake else ""
    if wake:
        if not rest or STOP_WORDS.fullmatch(rest) or STOP_WORDS.match(rest):
            return True, None
        return True, rest
    words = norm.split()
    # A short phrase that is (mostly) a stop word. Long sentences that merely
    # contain «тихо» are not commands to stop.
    if len(words) <= 3 and STOP_WORDS.search(norm):
        return True, None
    return False, None


class SpeechInterrupt:
    """A stop flag shared by playback, the keyboard, the hotkey and the GUI."""

    def __init__(self) -> None:
        self._event = threading.Event()
        self._lock = threading.Lock()
        self.reason: str = ""
        self.pending_command: Optional[str] = None
        self.speaking = threading.Event()

    def request(self, reason: str = "", command: Optional[str] = None) -> None:
        with self._lock:
            self.reason = reason
            if command:
                self.pending_command = command
        self._event.set()

    def is_set(self) -> bool:
        return self._event.is_set()

    def clear(self) -> None:
        self._event.clear()
        self.reason = ""

    def take_command(self) -> Optional[str]:
        with self._lock:
            command, self.pending_command = self.pending_command, None
        return command

    def wait(self, timeout: float) -> bool:
        return self._event.wait(timeout)


SPEECH_STOP = SpeechInterrupt()


# -- watchers --------------------------------------------------------------------


def _watch_keyboard(done: threading.Event, interrupt: SpeechInterrupt) -> None:
    if sys.platform != "win32":
        return
    try:
        import msvcrt
    except ImportError:  # pragma: no cover
        return
    # Drop keys pressed before Jarvis started talking.
    while msvcrt.kbhit():
        msvcrt.getwch()
    while not done.is_set():
        if msvcrt.kbhit():
            msvcrt.getwch()
            interrupt.request("keyboard")
            return
        done.wait(0.05)


Transcribe = Callable[[bytes], str]


def _watch_microphone(
    done: threading.Event,
    interrupt: SpeechInterrupt,
    transcribe: Transcribe,
    *,
    sample_rate: int = 16000,
    block: int = 1024,
    min_threshold: float = 700.0,
) -> None:
    """Transcribe short bursts of speech heard while Jarvis talks."""
    try:
        import sounddevice as sd

        from openjarvis.speech.voice_io import _frames_to_wav, _rms
    except Exception:  # noqa: BLE001 - no audio stack: keyboard still works
        return

    per_second = sample_rate / block
    calibration = int(0.4 * per_second)
    start_blocks = 3  # ~0.2 s of sound before we start listening
    silence_end = int(0.6 * per_second)
    max_blocks = int(3.0 * per_second)
    floor: list[float] = []
    pre_roll: list[bytes] = []
    burst: list[bytes] = []
    loud = quiet = 0
    try:
        with sd.RawInputStream(
            samplerate=sample_rate, channels=1, dtype="int16", blocksize=block
        ) as stream:
            while not done.is_set() and not interrupt.is_set():
                raw, _ = stream.read(block)
                data = bytes(raw)
                level = _rms(data)
                if len(floor) < calibration:
                    floor.append(level)
                    continue
                threshold = max(min_threshold, 3.0 * (sum(floor) / len(floor)))
                if not burst:
                    pre_roll = (pre_roll + [data])[-5:]
                    loud = loud + 1 if level > threshold else 0
                    if loud >= start_blocks:
                        burst = list(pre_roll)
                        quiet = 0
                    continue
                burst.append(data)
                quiet = quiet + 1 if level <= threshold else 0
                if quiet >= silence_end or len(burst) >= max_blocks:
                    try:
                        text = transcribe(_frames_to_wav(burst, sample_rate))
                    except Exception:  # noqa: BLE001
                        logger.debug("Barge-in transcription failed", exc_info=True)
                        text = ""
                    burst, loud = [], 0
                    stop, command = classify(text)
                    if stop:
                        interrupt.request("voice", command)
                        return
    except Exception:  # noqa: BLE001 - device busy etc.
        logger.debug("Barge-in microphone unavailable", exc_info=True)


@contextmanager
def interruptible(
    interrupt: SpeechInterrupt = SPEECH_STOP,
    *,
    transcribe: Optional[Transcribe] = None,
    keyboard: bool = True,
) -> Iterator[SpeechInterrupt]:
    """Watch the keyboard and microphone while the block plays speech."""
    interrupt.clear()
    interrupt.speaking.set()
    done = threading.Event()
    threads = []
    if keyboard:
        threads.append(
            threading.Thread(
                target=_watch_keyboard, args=(done, interrupt), daemon=True
            )
        )
    if transcribe is not None:
        threads.append(
            threading.Thread(
                target=_watch_microphone,
                args=(done, interrupt, transcribe),
                daemon=True,
            )
        )
    for thread in threads:
        thread.start()
    try:
        yield interrupt
    finally:
        done.set()
        interrupt.speaking.clear()
        for thread in threads:
            thread.join(timeout=0.5)


# -- global hotkey (Windows) -------------------------------------------------------

_MODS = {"ctrl": 0x0002, "alt": 0x0001, "shift": 0x0004, "win": 0x0008}


def parse_hotkey(spec: str) -> Optional[tuple[int, int]]:
    """ "ctrl+alt+s" → (modifiers, virtual key)."""
    mods = 0
    key = 0
    for part in (p.strip().lower() for p in spec.split("+") if p.strip()):
        if part in _MODS:
            mods |= _MODS[part]
        elif len(part) == 1 and part.isalnum():
            key = ord(part.upper())
        elif part.startswith("f") and part[1:].isdigit():
            key = 0x6F + int(part[1:])  # F1 = 0x70
        elif part in ("pause", "break"):
            key = 0x13
        elif part in ("esc", "escape"):
            key = 0x1B
        else:
            return None
    return (mods, key) if key else None


_hotkey_started = False  # the stop hotkey
_hotkeys: set = set()  # every registered spec
_hotkey_ids = iter(range(1, 1000))


def start_global_hotkey(
    spec: str = "ctrl+alt+s",
    on_press: Optional[Callable[[], None]] = None,
) -> bool:
    """Register a system-wide hotkey (by default: stop speech). Windows only.

    Several hotkeys can be registered (stop, push-to-talk), each once."""
    global _hotkey_started
    if sys.platform != "win32" or spec in _hotkeys:
        return False
    parsed = parse_hotkey(spec)
    if parsed is None:
        logger.warning("Bad hotkey %r", spec)
        return False
    mods, key = parsed
    callback = on_press or (lambda: SPEECH_STOP.request("hotkey"))
    ready = threading.Event()
    ok: dict[str, bool] = {}
    hotkey_id = next(_hotkey_ids)

    def loop() -> None:
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.windll.user32
        MOD_NOREPEAT = 0x4000
        ok["value"] = bool(
            user32.RegisterHotKey(None, hotkey_id, mods | MOD_NOREPEAT, key)
        )
        ready.set()
        if not ok["value"]:
            return
        msg = wintypes.MSG()
        while user32.GetMessageW(ctypes.byref(msg), None, 0, 0) != 0:
            if msg.message == 0x0312:  # WM_HOTKEY
                try:
                    callback()
                except Exception:  # noqa: BLE001
                    logger.debug("Hotkey callback failed", exc_info=True)

    threading.Thread(target=loop, name="jarvis-hotkey", daemon=True).start()
    ready.wait(2.0)
    registered = bool(ok.get("value"))
    if registered:
        _hotkeys.add(spec)
        if on_press is None:
            _hotkey_started = True
    return registered


__all__ = [
    "SPEECH_STOP",
    "SpeechInterrupt",
    "classify",
    "interruptible",
    "parse_hotkey",
    "start_global_hotkey",
]
