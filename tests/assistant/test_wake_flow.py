"""«Джарвис» → «Слушаю» → the command: the wake word must never end the
voice cycle (stage: voice fix)."""

from __future__ import annotations

import queue
from pathlib import Path
from typing import List

import pytest

from openjarvis.assistant.app import wake
from openjarvis.assistant.app.wake import PhraseDetector, WakeListener, threshold_for

from .test_app import Clock, drain, make_core


def core_with_ack(tmp_path: Path):
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock=clock)
    acks: List[float] = []
    core.ack_player = lambda: acks.append(clock.t)
    return core, env, spoken, acks, clock


def test_wake_answers_at_once_and_waits_for_the_command(tmp_path: Path) -> None:
    core, env, spoken, acks, clock = core_with_ack(tmp_path)
    core.heard("Джарвис.")
    assert acks == [clock.t]  # «Слушаю» started right away, not queued
    assert spoken == []  # no slow synthesis on the way
    assert core.ears_state() == "command"
    clock.t += 2
    core.heard("Сделай громкость 55", started_at=clock.t - 1.5)
    drain(core)
    assert env.system.volume.level == 55


def test_command_said_over_the_wake_reply_is_kept(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.heard("Джарвис")
    # The user did not wait: the microphone also caught «Слушаю».
    core.heard("Слушаю. Громкость 30", started_at=clock.t + 0.1)
    drain(core)
    assert env.system.volume.level == 30


def test_echo_of_the_wake_reply_alone_is_not_a_command(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.heard("Джарвис")
    core.heard("Слушаю.", started_at=clock.t + 0.1)
    drain(core)
    assert [e["who"] for e in core.entries()] == ["jarvis"]
    assert core.ears_state() == "command"  # still waiting for the command
    clock.t += 3
    core.heard("громкость 45", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 45


def test_command_window_expires(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.command_seconds = 8
    core.heard("Джарвис")
    clock.t += 9
    core.heard("громкость 70", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 40
    assert core.ears_state() == "wake"


def test_conversation_keeps_listening_for_several_commands(tmp_path: Path) -> None:
    core, env, spoken, _, clock = core_with_ack(tmp_path)
    core.conversation_seconds = 15
    core.heard("Джарвис, громкость 20")
    drain(core)
    assert env.system.volume.level == 20
    assert core.ears_state() == "conversation"
    clock.t += 3
    core.heard("а теперь громкость 60", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 60
    clock.t += 3
    core.heard("громкость 35", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 35
    clock.t += 2
    core.heard("Отбой.", started_at=clock.t - 0.5)
    assert core.ears_state() == "wake"
    clock.t += 2
    core.heard("громкость 90", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 35


def test_conversation_can_be_turned_off(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.conversation_seconds = 0
    core.heard("Джарвис, громкость 20")
    drain(core)
    assert core.ears_state() == "wake"
    clock.t += 2
    core.heard("громкость 60", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 20


def test_own_reply_is_not_taken_as_the_next_command(tmp_path: Path) -> None:
    core, env, spoken, _, clock = core_with_ack(tmp_path)
    core.heard("Джарвис, громкость 20")
    drain(core)
    reply = spoken[-1]
    # The end of the reply, caught by the microphone while he spoke:
    core.heard(reply, started_at=clock.t - 0.8)
    drain(core)
    assert [e["who"] for e in core.entries()].count("user") == 1


def test_typed_commands_do_not_open_a_conversation(tmp_path: Path) -> None:
    core, _, _, _, _ = core_with_ack(tmp_path)
    core.submit("громкость 20", "typed")
    drain(core)
    assert core.ears_state() == "wake"


def test_push_to_talk(tmp_path: Path) -> None:
    core, env, _, acks, clock = core_with_ack(tmp_path)
    core.wake("hotkey")
    assert acks and core.ears_state() == "command"
    core.heard("громкость 15", started_at=clock.t + 0.5)
    drain(core)
    assert env.system.volume.level == 15


def test_without_cached_voice_the_reply_is_spoken(tmp_path: Path) -> None:
    clock = Clock()
    core, env, spoken = make_core(tmp_path, clock=clock)
    core.heard("Джарвис")
    drain(core)
    assert spoken == ["Слушаю"]
    clock.t += 2
    core.heard("громкость 25", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 25


def test_long_command_in_one_phrase(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.heard("Джарвис")
    core.heard(
        "найди на ютубе как устроены черные дыры в центре нашей галактики",
        started_at=clock.t + 1,
    )
    drain(core)
    assert any("youtube" in url for url in env.opened)


# -- the microphone side --------------------


class FakeCore:
    def __init__(self, ears: str = "wake") -> None:
        self.ears = ears
        self.heard_texts: List[str] = []

    def wants_audio(self) -> bool:
        return True

    def ears_state(self) -> str:
        return self.ears

    def heard(self, text: str, started_at=None) -> None:
        self.heard_texts.append(text)


QUIET, LOUD = b"\x00" * 1024, b"\x10\x27" * 512  # level 0 / 10000


def feed(listener: WakeListener, seconds: float, block: bytes) -> None:
    for _ in range(int(seconds / 0.032)):
        listener.process(block)


def make_listener(ears: str):
    core = FakeCore(ears)
    phrases: List[int] = []

    def transcribe(wav: bytes) -> str:
        phrases.append(len(wav))
        return f"фраза {len(phrases)}"

    return WakeListener(core, transcribe), core, phrases


def test_pause_in_a_command_does_not_split_it() -> None:
    listener, core, phrases = make_listener("command")
    feed(listener, 1.0, QUIET)
    feed(listener, 1.0, LOUD)  # «открой телеграм…»
    feed(listener, 1.0, QUIET)  # a breath
    feed(listener, 1.0, LOUD)  # «…и найди последнее сообщение»
    feed(listener, 1.5, QUIET)
    assert len(phrases) == 1


def test_waiting_for_the_name_phrases_end_sooner() -> None:
    listener, core, phrases = make_listener("wake")
    feed(listener, 1.0, QUIET)
    feed(listener, 0.6, LOUD)  # «Джарвис»
    feed(listener, 1.0, QUIET)
    feed(listener, 1.0, LOUD)  # the command
    feed(listener, 1.5, QUIET)
    assert len(phrases) == 2  # the name is handled before the command ends


def test_start_of_the_phrase_is_not_cut() -> None:
    det = PhraseDetector(block_seconds=0.032)
    for _ in range(40):
        det.feed(QUIET, 0.0)
    out = None
    for _ in range(20):
        det.feed(LOUD, 10000.0)
    for _ in range(40):
        out = det.feed(QUIET, 0.0) or out
    assert out is not None
    # 0.5 s of audio before the speech is kept (pre-roll).
    assert len(out) >= 15 + 20


def test_long_sentences_up_to_20_seconds() -> None:
    listener, core, phrases = make_listener("command")
    feed(listener, 15.0, LOUD)
    feed(listener, 1.5, QUIET)
    assert len(phrases) == 1
    assert phrases[0] > 15 * 16000 * 2  # all 15 s of speech went to Whisper


def test_audio_said_during_transcription_is_kept() -> None:
    listener, core, _ = make_listener("command")
    for _ in range(250):  # 8 s of audio queued while Whisper worked
        listener._blocks.put_nowait(QUIET)
    feed(listener, 1.0, LOUD)
    feed(listener, 1.5, QUIET)
    assert listener._blocks.qsize() == 250


def test_huge_backlog_is_trimmed_not_cleared() -> None:
    listener, core, _ = make_listener("command")
    for _ in range(wake.MAX_BACKLOG_BLOCKS + 10):
        listener._blocks.put_nowait(QUIET)
    feed(listener, 1.0, LOUD)
    feed(listener, 1.5, QUIET)
    assert listener._blocks.qsize() == wake.KEEP_BLOCKS


def test_silent_microphone_is_reopened(monkeypatch) -> None:
    listener, _, _ = make_listener("wake")
    monkeypatch.setattr(wake, "STALL_SECONDS", 0.6)
    with pytest.raises(RuntimeError):
        listener._loop()  # no audio arrives: the stream is reopened by _run


def test_transcription_error_keeps_listening() -> None:
    core = FakeCore("command")
    calls: List[int] = []

    def flaky(wav: bytes) -> str:
        calls.append(1)
        if len(calls) == 1:
            raise RuntimeError("GPU hiccup")
        return "громкость 10"

    listener = WakeListener(core, flaky)
    for _ in range(2):
        feed(listener, 1.0, LOUD)
        feed(listener, 1.5, QUIET)
    assert core.heard_texts == ["громкость 10"]


def test_sensitivity_scale() -> None:
    assert threshold_for(5) == 450
    assert threshold_for(10) < threshold_for(5) < threshold_for(1)
    assert threshold_for(99) == threshold_for(10)


def test_queue_type() -> None:
    listener, _, _ = make_listener("wake")
    assert isinstance(listener._blocks, queue.Queue)


# -- finding programs by what they are, not only by name --------------------


def test_telegram_opens_unigram(tmp_path: Path) -> None:
    from openjarvis.assistant.apps import AppRecord, AppRegistry

    from .test_router import RECORDS, make_router

    unigram = AppRecord(
        "unigram", "Unigram", "app", "start",
        "38833FF26BA1D.UnigramPreview_g9c9v27vpyspw!App",
    )  # fmt: skip
    env = make_router(tmp_path)
    env.router.registry = AppRegistry(
        env.router.db, discover=lambda: list(RECORDS) + [unigram]
    )
    env.router.registry.refresh()
    launched = []
    env.router.system.launch = launched.append
    reply = env.router.handle("открой телеграм")
    assert launched == [unigram]
    assert reply == "Открываю Unigram — у вас Телеграм установлен под этим именем."


def test_unknown_program_gets_suggestions_after_a_rescan(tmp_path: Path) -> None:
    from .test_router import make_router

    env = make_router(tmp_path)
    scans = []
    original = env.router.registry.refresh
    env.router.registry.refresh = lambda: scans.append(1) or original()
    reply = env.router.handle("открой стимм клиент")
    assert scans  # looked again before answering
    assert "Я проверил установленные программы" in reply
    assert "обнови список" not in reply


def test_telegram_is_never_matched_to_steam() -> None:
    from openjarvis.tools._windows_apps import best_match

    assert best_match("телеграм", ["Steam", "Discord"], cutoff=0.75) is None
    assert best_match("телеграм", ["Steam", "Unigram"], cutoff=0.75) == "Unigram"


# -- noise suppression ------------------------------------------------------------


def test_spectral_gate_turns_a_hum_down_and_keeps_the_voice() -> None:
    import numpy as np

    from openjarvis.assistant.app.denoise import spectral_gate

    rng = np.random.default_rng(1)
    t = np.arange(32000) / 16000
    hum = 2000 * np.sin(2 * np.pi * 100 * t) + 600 * rng.normal(0, 1, t.size)
    voice = np.zeros_like(t)
    voice[8000:24000] = 6000 * np.sin(2 * np.pi * 440 * t[8000:24000])
    out = spectral_gate(voice + hum, hum[:16000] * 1.0)
    quiet_before = np.sqrt(np.mean((voice + hum)[:6000] ** 2))
    quiet_after = np.sqrt(np.mean(out[:6000] ** 2))
    assert quiet_after < quiet_before / 2  # the hum alone is turned down
    loud = np.sqrt(np.mean(out[10000:22000] ** 2))
    assert loud > 0.7 * np.sqrt(np.mean(voice[10000:22000] ** 2))  # voice stays
    assert len(out) == len(voice)


def test_noise_only_phrases_are_not_transcribed() -> None:
    import numpy as np

    from openjarvis.assistant.app.wake import BLOCK, WakeListener

    heard, sent = [], []

    class Core:
        def wants_audio(self):
            return True

        def ears_state(self):
            return "wake"

        def heard(self, text, started_at):
            heard.append(text)

    ears = WakeListener(Core(), lambda wav: sent.append(wav) or "джарвис")
    ears.denoise = True
    ears.speech_check = lambda pcm: 0.0  # Silero: no speech in it
    quiet = (np.zeros(BLOCK, dtype=np.int16) + 5).tobytes()
    loud = (np.ones(BLOCK, dtype=np.int16) * 9000).tobytes()
    for block in [quiet] * 40 + [loud] * 20 + [quiet] * 40:
        ears.process(block)
    assert sent == [] and heard == [] and ears.skipped == 1
    ears.speech_check = lambda pcm: 0.6  # now it is speech
    for block in [loud] * 20 + [quiet] * 40:
        ears.process(block)
    assert len(sent) == 1 and heard == ["джарвис"]


def test_background_talk_is_only_glanced_at() -> None:
    """Waiting for «Джарвис»: a long phrase is first recognised only in its
    first seconds; without the name the rest is never transcribed."""
    import numpy as np

    from openjarvis.assistant.app.wake import BLOCK, HEAD_BYTES, WakeListener

    calls, heard = [], []

    class Core:
        state = "wake"
        _question = None

        def wants_audio(self):
            return True

        def ears_state(self):
            return self.state

        def heard(self, text, started_at):
            heard.append(text)

    def transcribe(wav, quick=False):
        calls.append((quick, len(wav)))
        return reply

    core = Core()
    ears = WakeListener(core, transcribe)
    quiet = np.zeros(BLOCK, dtype=np.int16).tobytes()
    loud = (np.ones(BLOCK, dtype=np.int16) * 9000).tobytes()
    long_phrase = [loud] * 200 + [quiet] * 40  # ~6 s of talk

    reply = "ну и вот я ему говорю"
    for block in long_phrase:
        ears.process(block)
    assert [q for q, _ in calls] == [True] and heard == []
    assert calls[0][1] < HEAD_BYTES + 100

    calls.clear()
    reply = "джарвис открой стим и включи музыку"
    for block in long_phrase:
        ears.process(block)
    assert [q for q, _ in calls] == [True, False] and len(heard) == 1

    calls.clear()
    core.state = "command"  # right after «Джарвис»: the whole phrase counts
    for block in long_phrase:
        ears.process(block)
    assert [q for q, _ in calls] == [False]


def test_phrase_begun_in_the_window_counts_even_if_recognised_late(
    tmp_path: Path,
) -> None:
    """A game slows recognition on the CPU: the phrase began inside the
    conversation window but was ready only after it closed."""
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.conversation_seconds = 15
    core.heard("Джарвис, громкость 20")
    drain(core)
    began = clock.t + 13  # said near the end of the window
    clock.t += 19  # …recognised after it
    core.heard("громкость 60", started_at=began)
    drain(core)
    assert env.system.volume.level == 60
    assert core.heard_stats.get("разговор") == 1


def test_phrase_begun_after_the_window_still_needs_the_name(tmp_path: Path) -> None:
    core, env, _, _, clock = core_with_ack(tmp_path)
    core.conversation_seconds = 15
    core.heard("Джарвис, громкость 20")
    drain(core)
    clock.t += 20
    core.heard("громкость 60", started_at=clock.t - 1)
    drain(core)
    assert env.system.volume.level == 20
    assert core.heard_stats.get("без «Джарвис»") == 1
