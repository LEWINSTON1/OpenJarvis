"""Tests for break reminders during chat."""

from __future__ import annotations

import threading

from openjarvis.cli._activity_reminders import (
    Activity,
    ActivityReminders,
    ReminderTracker,
    format_duration,
    is_video,
)
from openjarvis.core.config import JarvisConfig

MIN = 60.0


def _run(tracker: ReminderTracker, minutes: int, activity: Activity, start: int = 0):
    out = []
    for m in range(start, start + minutes + 1):
        out += [(m, msg) for msg in tracker.update(m * MIN, activity)]
    return out


def test_format_duration_russian_plurals() -> None:
    assert format_duration(120) == "2 часа"
    assert format_duration(150) == "2 часа 30 минут"
    assert format_duration(61) == "1 час 1 минуту"
    assert format_duration(300) == "5 часов"
    assert format_duration(22) == "22 минуты"
    assert format_duration(90, "en") == "1 hour 30 minutes"


def test_game_reminder_after_threshold_then_repeats() -> None:
    tracker = ReminderTracker(game_minutes=120, repeat_minutes=30)
    events = _run(tracker, 181, Activity(game="Counter-Strike 2"))
    assert [m for m, _ in events] == [120, 150, 180]
    assert "Counter-Strike 2" in events[0][1]
    assert "2 часа" in events[0][1]
    assert "перерыв" in events[0][1]


def test_short_pause_keeps_timer_long_break_resets() -> None:
    tracker = ReminderTracker(game_minutes=60, break_minutes=10)
    game = Activity(game="Dota 2")
    assert _run(tracker, 40, game) == []
    # 5-minute pause: same session continues
    _run(tracker, 5, Activity(), start=41)
    events = _run(tracker, 20, game, start=47)
    assert [m for m, _ in events] == [60]
    # 15-minute break: timer starts over
    _run(tracker, 15, Activity(), start=68)
    assert _run(tracker, 50, game, start=84) == []


def test_video_reminder_and_disabled_threshold() -> None:
    tracker = ReminderTracker(game_minutes=0, video_minutes=150)
    assert _run(tracker, 200, Activity(game="X")) == []
    tracker = ReminderTracker(video_minutes=150)
    events = _run(tracker, 150, Activity(video=True))
    assert [m for m, _ in events] == [150]
    assert "видео" in events[0][1]


def test_is_video_detection() -> None:
    assert is_video("vlc.exe", "")
    assert is_video("chrome.exe", "Funny cats - YouTube - Google Chrome")
    assert is_video("browser.exe", "Кинопоиск — фильмы")
    assert not is_video("chrome.exe", "Gmail - Google Chrome")
    assert not is_video("notepad.exe", "YouTube notes")


class _Clock:
    def __init__(self) -> None:
        self.now = 0.0

    def __call__(self) -> float:
        return self.now


def _monitor(delivered: list[str], clock: _Clock) -> ActivityReminders:
    return ActivityReminders(
        delivered.append,
        tracker=ReminderTracker(game_minutes=1, repeat_minutes=60),
        sampler=lambda: Activity(game="GTA V"),
        clock=clock,
    )


def test_reminders_wait_for_idle_chat() -> None:
    delivered: list[str] = []
    clock = _Clock()
    monitor = _monitor(delivered, clock)
    monitor.begin_turn()
    monitor.tick()
    clock.now = 61
    monitor.tick()
    monitor.flush()
    assert delivered == []  # busy: recording or answering
    monitor.end_turn()
    monitor.flush()
    assert len(delivered) == 1 and "GTA V" in delivered[0]


def test_begin_turn_waits_for_reminder_being_spoken() -> None:
    clock = _Clock()
    speaking = threading.Event()
    release = threading.Event()

    def deliver(text: str) -> None:
        speaking.set()
        release.wait(5)

    monitor = ActivityReminders(
        deliver,
        tracker=ReminderTracker(game_minutes=1),
        sampler=lambda: Activity(game="GTA V"),
        clock=clock,
    )
    monitor.end_turn()
    monitor.tick()
    clock.now = 61
    monitor.tick()
    worker = threading.Thread(target=monitor.flush)
    worker.start()
    assert speaking.wait(5)
    started = threading.Event()

    def user_turn() -> None:
        monitor.begin_turn()
        started.set()

    turn = threading.Thread(target=user_turn)
    turn.start()
    assert not started.wait(0.2)  # mic stays closed while the reminder speaks
    release.set()
    worker.join(5)
    turn.join(5)
    assert started.is_set()
    monitor.end_turn()


def test_from_config_respects_enabled_flag() -> None:
    config = JarvisConfig()
    assert ActivityReminders.from_config(config, print) is not None
    config.reminders.enabled = False
    assert ActivityReminders.from_config(config, print) is None


def test_gate_only_queues_until_turn_ends():
    from openjarvis.cli._activity_reminders import ActivityReminders

    said = []
    gate = ActivityReminders.gate_only(said.append)
    gate.tick()  # no activity tracking: nothing happens
    gate.begin_turn()
    gate.queue(["Напоминаю: позвонить маме."])
    gate.flush()
    assert said == []  # the user is talking
    gate.end_turn()
    gate.flush()
    assert said == ["Напоминаю: позвонить маме."]
