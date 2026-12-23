"""«Джарвис» → «Слушаю» → the command: the command must never get lost.

The bug these tests pin down: Jarvis heard his name but dropped the command
that followed, because (1) a phrase heard while he was saying «Да, сэр?»
counted only if it was «стоп», (2) a phrase that began before he finished
talking was taken for his own echo, (3) the follow-up window opened only
after the acknowledgement had been spoken, and (4) audio that queued up
while Whisper was busy was thrown away.
"""

from __future__ import annotations

import threading
import time
from pathlib import Path
from typing import List

from openjarvis.assistant.app.core import JarvisCore, is_echo, strip_echo
from openjarvis.assistant.app.wake import BLOCK, PhraseDetector, WakeListener
from openjarvis.speech.interrupt import SPEECH_STOP
from tests.assistant.test_app import Clock, drain
from tests.assistant.test_router import make_router


def make_core(tmp_path: Path, clock: Clock, **kwargs):
    env = make_router(tmp_path)
    spoken: List[str] = []
    core = JarvisCore(env.router, speaker=spoken.append, clock=clock, **kwargs)
    return core, env, spoken


def submitted(core: JarvisCore) -> List[str]:
    return [t[1] for t in list(core._tasks.queue) if t[0] == "text"]


# -- the core --------------------------------------------------------------------


def test_command_after_name_and_acknowledgement(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock)
    core.heard("Джарвис")
    drain(core)
    assert spoken == ["Слушаю, сэр."]
    clock.t += 2
    core.heard("громкость 55", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 55


def test_command_said_over_the_acknowledgement(tmp_path: Path) -> None:
    """The user does not wait for «Слушаю» to finish."""
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    SPEECH_STOP.speaking.set()  # «Слушаю, сэр.» is being synthesised/played
    try:
        core.heard("громкость 25", started_at=clock.t)
    finally:
        SPEECH_STOP.speaking.clear()
    assert "громкость 25" in submitted(core)
    drain(core)
    assert env.system.volume.level == 25


def test_command_heard_before_the_wake_task_ran(tmp_path: Path) -> None:
    """The window opens when the name is heard, not after the reply."""
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    core.heard("открой стим", started_at=clock.t)  # wake task still queued
    assert "открой стим" in submitted(core)


def test_command_that_began_before_jarvis_finished_is_not_echo(
    tmp_path: Path,
) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    drain(core)  # «Слушаю, сэр.» spoken, _spoke_at = now
    core.heard("громкость 35", started_at=clock.t - 0.3)
    drain(core)
    assert env.system.volume.level == 35


def test_own_acknowledgement_is_not_a_command(tmp_path: Path) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    drain(core)
    core.heard("Слушаю, сэр", started_at=clock.t - 0.5)  # from the speakers
    assert submitted(core) == []
    assert core.awaiting_command()  # still waiting for the real command
    core.heard("громкость 45")
    drain(core)
    assert env.system.volume.level == 45


def test_acknowledgement_glued_to_the_command(tmp_path: Path) -> None:
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    core.heard("слушаю сэр открой телеграм и найди последнее сообщение")
    assert submitted(core) == ["открой телеграм и найди последнее сообщение"]


def test_name_again_with_command_inside_the_window(tmp_path: Path) -> None:
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    core.heard("Джарвис")  # still listening, no second «Слушаю» needed
    assert core.awaiting_command()
    core.heard("Джарвис, открой дискорд")
    assert submitted(core) == ["открой дискорд"]
    assert not core.awaiting_command()


def test_command_window_expires(tmp_path: Path) -> None:
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock, command_seconds=5)
    core.heard("Джарвис")
    drain(core)
    clock.t += 6
    core.heard("громкость 70")
    assert submitted(core) == []


def test_command_window_counts_from_end_of_acknowledgement(tmp_path: Path) -> None:
    clock = Clock()
    spoken: List[str] = []

    def slow_speaker(text: str) -> None:  # cloud TTS takes a while
        spoken.append(text)
        clock.t += 4

    env = make_router(tmp_path)
    core = JarvisCore(
        env.router, speaker=slow_speaker, clock=clock, command_seconds=5
    )
    core.heard("Джарвис")
    drain(core)
    clock.t += 4  # 8 s after the name, 4 s after «Слушаю» ended
    core.heard("громкость 15")
    assert submitted(core) == ["громкость 15"]


def test_long_natural_command(tmp_path: Path) -> None:
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock)
    core.heard("Джарвис")
    long = (
        "открой телеграм найди последнее сообщение от мамы и прочитай мне его "
        "а потом напомни через час позвонить ей"
    )
    core.heard(long)
    assert submitted(core) == [long]


def test_active_conversation_after_reply(tmp_path: Path) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock)
    core.heard("Джарвис, громкость 30")
    drain(core)
    assert env.system.volume.level == 30
    clock.t += 2
    core.heard("громкость 60", started_at=clock.t - 1)  # no name needed
    drain(core)
    assert env.system.volume.level == 60
    clock.t += 2
    core.heard("громкость 65", started_at=clock.t - 1)  # and again
    drain(core)
    assert env.system.volume.level == 65


def test_active_conversation_can_be_turned_off(tmp_path: Path) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock, conversation_seconds=0)
    core.heard("Джарвис, громкость 30")
    drain(core)
    clock.t += 2
    core.heard("громкость 60", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 30


def test_own_reply_is_not_taken_for_a_command(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock)
    core.heard("Джарвис, громкость 30")
    drain(core)
    reply = spoken[-1]
    # The speakers' tail, transcribed a moment after he stopped talking:
    core.heard(reply, started_at=clock.t + 0.5)
    assert submitted(core) == []


def test_sequence_of_commands(tmp_path: Path) -> None:
    clock = Clock()
    core, env, _ = make_core(tmp_path, clock)
    for level in (11, 22, 33):
        core.heard("Джарвис")
        drain(core)
        clock.t += 1
        core.heard(f"громкость {level}")
        drain(core)
        assert env.system.volume.level == level
        clock.t += 30  # conversation window closed


def test_push_to_talk(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock, listen_mode="push_to_talk")
    assert not core.wants_audio()  # the microphone is not transcribed
    core.wake("hotkey")
    assert core.wants_audio()
    drain(core)
    assert spoken == ["Слушаю, сэр."]
    core.heard("громкость 12")
    drain(core)
    assert env.system.volume.level == 12


def test_unaddressed_speech_still_ignored(tmp_path: Path) -> None:
    clock = Clock()
    core, _, _ = make_core(tmp_path, clock)
    core.heard("открой стим")
    assert submitted(core) == []


def test_echo_helpers() -> None:
    assert is_echo("слушаю сэр", "Слушаю, сэр.")
    assert not is_echo("открой телеграм", "Слушаю, сэр.")
    assert strip_echo("Слушаю, сэр, открой стим", "Слушаю, сэр.") == "открой стим"
    assert strip_echo("открой стим", "Слушаю, сэр.") == "открой стим"


# -- the detector ----------------------------------------------------------------

LOUD = b"\x00\x10" * BLOCK  # int16 4096
QUIET = b"\x00\x00" * BLOCK


def feed(detector: PhraseDetector, pattern: List[tuple]) -> List[List[bytes]]:
    phrases = []
    for block, seconds in pattern:
        for _ in range(int(seconds / detector.block_seconds)):
            phrase = detector.feed(block)
            if phrase is not None:
                phrases.append(phrase)
    return phrases


def test_pause_inside_command_does_not_cut_it() -> None:
    pattern = [(QUIET, 0.5), (LOUD, 1.0), (QUIET, 1.0), (LOUD, 1.5), (QUIET, 2.0)]
    hasty = PhraseDetector()
    assert len(feed(hasty, pattern)) == 2  # ordinary listening: two phrases
    patient = PhraseDetector()
    patient.patient = True  # waiting for a command
    assert len(feed(patient, pattern)) == 1  # one whole command


def test_long_command_is_not_cut_at_twelve_seconds() -> None:
    detector = PhraseDetector()
    detector.patient = True
    phrases = feed(detector, [(LOUD, 20.0), (QUIET, 2.0)])
    assert len(phrases) == 1
    assert len(phrases[0]) * detector.block_seconds >= 20.0


def test_first_syllable_kept() -> None:
    detector = PhraseDetector()
    phrases = feed(detector, [(QUIET, 1.0), (LOUD, 1.0), (QUIET, 1.0)])
    assert len(phrases) == 1
    # Pre-roll: the phrase starts with ~0.4 s from before the voice rose.
    assert phrases[0][:3] == [QUIET, QUIET, QUIET]


# -- the listener ----------------------------------------------------------------


class FakeCore:
    def __init__(self) -> None:
        self.heard_texts: List[str] = []
        self.awaiting = False

    def wants_audio(self) -> bool:
        return True

    def awaiting_command(self) -> bool:
        return self.awaiting

    def heard(self, text: str, started_at=None) -> None:  # noqa: ANN001
        self.heard_texts.append(text)
        if text == "джарвис":
            self.awaiting = True


def test_command_not_lost_while_whisper_is_busy() -> None:
    """Slow transcription of «Джарвис» must not swallow the command."""
    core = FakeCore()
    texts = iter(["джарвис", "открой телеграм"])
    release = threading.Event()

    def slow_transcribe(wav: bytes) -> str:
        release.wait(2.0)  # Whisper busy with «Джарвис»
        return next(texts)

    listener = WakeListener(core, slow_transcribe)
    threading.Thread(target=listener._transcribe_loop, daemon=True).start()
    try:
        for block, seconds in [(LOUD, 0.6), (QUIET, 1.0), (LOUD, 1.5), (QUIET, 2)]:
            for _ in range(int(seconds / listener.detector.block_seconds)):
                listener.process_block(block)
        release.set()
        deadline = time.time() + 3
        while len(core.heard_texts) < 2 and time.time() < deadline:
            time.sleep(0.01)
    finally:
        listener.stop()
    assert core.heard_texts == ["джарвис", "открой телеграм"]


def test_microphone_failure_is_retried() -> None:
    core = FakeCore()
    listener = WakeListener(core, lambda wav: "", retry_seconds=0.01)
    attempts = []

    class Stream:
        def __enter__(self):  # noqa: ANN204
            return self

        def __exit__(self, *exc):  # noqa: ANN002, ANN204
            return False

    def open_stream():  # noqa: ANN202
        attempts.append(1)
        if len(attempts) < 3:
            raise OSError("device unplugged")
        listener.stop()  # third time lucky: stop the test there
        return Stream()

    listener._open_stream = open_stream
    listener._run()
    assert len(attempts) == 3
    assert listener.restarts == 2
    assert listener.error is None
