"""Music playback, YouTube, now playing, and multi-command phrases."""

from __future__ import annotations

from pathlib import Path
from typing import List, Optional

import pytest

from openjarvis.assistant import intents
from openjarvis.assistant.interpreter import CommandInterpreter
from openjarvis.assistant.media import MediaSession, MediaSessions
from openjarvis.assistant.pipeline import handle_utterance
from openjarvis.assistant.youtube import first_video_url

from .test_router import make_router

YM = "A025C540.Yandex.Music_vfvw9svesycw6!App"


class FakeMedia(MediaSessions):
    def __init__(self, sessions: Optional[List[MediaSession]] = None) -> None:
        self._factory = object()  # "available"
        self._sessions = list(sessions or [])
        self.commands: List[tuple[str, str]] = []

    def sessions(self) -> List[MediaSession]:
        return list(self._sessions)

    def control(self, command: str, hint: str = "") -> bool:
        self.commands.append((command, hint))
        for s in self._sessions:
            if hint in s.app_id.lower() and command == "play":
                s.status = "playing"
        return True

    def wait_for(self, hint: str, timeout: float = 20.0, **_) -> Optional[MediaSession]:
        return self.find(hint)


def _router(tmp_path: Path, media: MediaSessions, youtube=lambda q: None):
    env = make_router(tmp_path)
    env.router.media = media
    env.router._youtube = youtube
    env.background: list = []
    env.router._background = env.background.append
    return env


# -- intents -----------------------------------------------------------------


@pytest.mark.parametrize(
    "text",
    [
        "включи музыку",
        "запусти музыку",
        "врубай музон",
        "включи какую-нибудь музыку",
        "хочу послушать музыку",
        "поставь мою музыку",
    ],
)
def test_play_music_phrases(text: str) -> None:
    assert intents.parse(text).name == "play_music"


def test_open_yandex_music_still_only_opens() -> None:
    assert intents.parse("открой яндекс музыку").name == "open"


@pytest.mark.parametrize(
    "text,query",
    [
        ("включи на ютубе лофи", "лофи"),
        ("поставь котиков на ютубе", "котиков"),
        ("включи что-нибудь на ютубе про космос", "космос"),
    ],
)
def test_youtube_play_phrases(text: str, query: str) -> None:
    intent = intents.parse(text)
    assert intent.name == "youtube_play" and intent.args["query"] == query


def test_youtube_search_stays_a_search() -> None:
    assert intents.parse("найди на ютубе котиков").name == "web_search"


@pytest.mark.parametrize(
    "text", ["что сейчас играет", "какая песня играет", "что за трек"]
)
def test_now_playing_phrases(text: str) -> None:
    assert intents.parse(text).name == "now_playing"


@pytest.mark.parametrize(
    "text,parts",
    [
        ("открой гугл и перейди в ютуб", ["открой гугл", "перейди в ютуб"]),
        ("открой стим, потом запусти контру", ["открой стим", "запусти контру"]),
        (
            "сделай погромче и включи следующий трек",
            ["сделай погромче", "включи следующий трек"],
        ),
    ],
)
def test_split_commands(text: str, parts: List[str]) -> None:
    assert intents.split_commands(text) == parts


@pytest.mark.parametrize("text", ["найди файл отчет и счета", "как дела и что нового"])
def test_split_keeps_non_commands_whole(text: str) -> None:
    assert intents.split_commands(text) == [text]


# -- router ------------------------------------------------------------------


def test_play_music_resumes_paused_yandex_music(tmp_path: Path) -> None:
    media = FakeMedia([MediaSession(YM, "paused", "Terminal C", "MACAN")])
    env = _router(tmp_path, media)
    reply = env.router.handle("включи музыку")
    assert reply == "Включаю: MACAN — Terminal C."
    assert media.commands == [("play", "yandex.music")]
    assert env.opened == []


def test_play_music_when_already_playing(tmp_path: Path) -> None:
    media = FakeMedia([MediaSession(YM, "playing", "Song", "Artist")])
    env = _router(tmp_path, media)
    assert env.router.handle("включи музыку") == "Уже играет: Artist — Song."
    assert media.commands == []


def test_play_music_launches_app_then_plays(tmp_path: Path) -> None:
    media = FakeMedia([])
    env = _router(tmp_path, media)
    reply = env.router.handle("включи музыку")
    assert reply.startswith("Открываю Яндекс.Музыка")
    assert env.opened == ["shell:AppsFolder\\" + YM]
    # the app now publishes its session; the background job presses play
    media._sessions.append(MediaSession(YM, "paused"))
    env.background[0]()
    assert media.commands == [("play", "yandex.music")]


def test_youtube_play_opens_first_video(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia(), youtube=lambda q: "https://yt/watch?v=x")
    assert env.router.handle("включи на ютубе лофи") == "Включаю на YouTube: лофи."
    assert env.opened == ["https://yt/watch?v=x"]


def test_youtube_play_falls_back_to_search(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia(), youtube=lambda q: None)
    env.router.handle("включи на ютубе лофи")
    assert env.opened[0].startswith("https://www.youtube.com/results?search_query=")


def test_now_playing(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia([MediaSession(YM, "playing", "T", "A")]))
    assert env.router.handle("что сейчас играет") == "Сейчас играет: A — T."
    env = _router(tmp_path / "b", FakeMedia([]))
    assert env.router.handle("что играет") == "Сейчас ничего не играет."


def test_first_video_url_parses_search_page() -> None:
    html = 'xx "videoId":"dQw4w9WgXcQ" yy "videoId":"aaaaaaaaaaa"'
    assert first_video_url("q", fetch=lambda url: html) == (
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    )
    assert first_video_url("q", fetch=lambda url: "nothing") is None

    def offline(url: str) -> str:
        raise OSError("offline")

    assert first_video_url("q", fetch=offline) is None


# -- pipeline ----------------------------------------------------------------


def test_compound_phrase_runs_each_command(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia())
    reply = handle_utterance(env.router, "открой стим и сделай погромче")
    assert "Steam" in reply and "Громкость 50%" in reply
    assert env.opened == ["shell:AppsFolder\\{7C5A}\\Steam\\steam.exe"]


def test_unknown_app_is_reinterpreted_by_model(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia(), youtube=lambda q: "https://yt/v")
    seen: List[str] = []

    def model(system: str, user: str) -> str:
        seen.append(user)
        return "включи на ютубе музыка"

    reply = handle_utterance(
        env.router,
        "открой гугл и перейди в ютуб включи какую то музыку",
        CommandInterpreter(model),
    )
    assert seen == ["перейди в ютуб включи какую то музыку"]
    assert "Включаю на YouTube: музыка." in reply
    assert env.opened[-1] == "https://yt/v"


def test_plain_chat_is_not_a_command(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia())
    model_calls: List[str] = []

    def model(system: str, user: str) -> str:
        model_calls.append(user)
        return "НЕТ"

    assert handle_utterance(env.router, "как дела", CommandInterpreter(model)) is None
    assert model_calls == []


def test_interpreter_multiple_lines() -> None:
    interp = CommandInterpreter(lambda s, u: "открой стим\nтише на 10\nчушь")
    assert interp.interpret_all("открой стим и сделай потише") == [
        "открой стим",
        "тише на 10",
    ]


# -- Яндекс Музыка: artist / song ---------------------------------------------

from openjarvis.assistant.yandex_music import YandexMusicSearch, YandexTrack  # noqa: E402

ASPHALT = YandexTrack("112632320", "25361122", "ASPHALT 8", "MACAN")


class FakeYandex(YandexMusicSearch):
    def __init__(self, track=ASPHALT):
        self.track = track
        self.queries: List[str] = []

    def find(self, query):
        self.queries.append(query)
        return self.track


@pytest.mark.parametrize(
    "text,query",
    [
        ("включи через яндекс музыку макана", "макана"),
        ("включи макана в яндекс музыке", "макана"),
        ("поставь песню asphalt 8", "asphalt 8"),
        ("включи музыку макана", "макана"),
        ("найди в яндекс музыке мияги", "мияги"),
    ],
)
def test_yandex_play_phrases(text: str, query: str) -> None:
    intent = intents.parse(text)
    assert intent.name == "yandex_play" and intent.args["query"] == query


def test_yandex_music_without_artist_is_plain_music() -> None:
    assert intents.parse("включи музыку").name == "play_music"
    assert intents.parse("включи яндекс музыку").name == "play_music"


def test_yandex_play_opens_track_in_app_not_youtube(tmp_path: Path) -> None:
    media = FakeMedia([MediaSession(YM, "paused", "ASPHALT 8", "MACAN")])
    env = _router(tmp_path, media, youtube=lambda q: pytest.fail("not YouTube"))
    env.router.yandex = FakeYandex()
    reply = env.router.handle("включи через яндекс музыку макана")
    assert reply == "Включаю в Яндекс Музыке: MACAN — ASPHALT 8."
    assert env.opened == ["yandexmusic://album/25361122/track/112632320"]
    env.background[0]()  # the app loaded the track paused -> play
    assert media.commands == [("play", "yandex.music")]


def test_yandex_play_does_not_resume_a_different_track(tmp_path: Path) -> None:
    import openjarvis.assistant.router as router_mod

    media = FakeMedia([MediaSession(YM, "paused", "Terminal C", "MACAN")])
    env = _router(tmp_path, media)
    env.router.yandex = FakeYandex()
    env.router.handle("включи макана в яндекс музыке")
    sleeps: List[float] = []
    real_sleep = __import__("time").sleep
    __import__("time").sleep = sleeps.append
    try:
        env.background[0]()
    finally:
        __import__("time").sleep = real_sleep
    assert media.commands == []
    assert router_mod is not None


def test_yandex_play_not_found(tmp_path: Path) -> None:
    env = _router(tmp_path, FakeMedia())
    env.router.yandex = FakeYandex(track=None)
    reply = env.router.handle("включи песню абракадабра")
    assert reply.startswith("Не нашёл «абракадабра» в Яндекс Музыке")
    assert env.opened == []


def test_yandex_search_parsing() -> None:
    responses = {
        "search": {"result": {"best": {"type": "artist", "result": {"id": 7}}}},
        "artists/7/tracks": {
            "result": {
                "tracks": [
                    {
                        "id": 1,
                        "title": "Gone",
                        "available": False,
                        "albums": [{"id": 2}],
                    },
                    {
                        "id": 3,
                        "title": "Hit",
                        "artists": [{"name": "A"}],
                        "albums": [{"id": 4}],
                    },
                ]
            }
        },
    }

    def fetch(url: str):
        for key, value in responses.items():
            if key in url:
                return value
        raise AssertionError(url)

    track = YandexMusicSearch(fetch).find("a")
    assert track.link == "yandexmusic://album/4/track/3"
    assert track.describe() == "A — Hit"

    def offline(url: str):
        raise OSError("offline")

    assert YandexMusicSearch(offline).find("a") is None
