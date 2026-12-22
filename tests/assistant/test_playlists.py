"""Playlists, the playlist player and favourite artists (stage 5)."""

from __future__ import annotations

from pathlib import Path
from typing import List

import pytest

from openjarvis.assistant.media import MediaSession
from openjarvis.assistant.playlists import (
    PlaylistPlayer,
    app_link,
    check_link,
    playlist_key,
)
from openjarvis.assistant.yandex_music import YandexTrack

from .test_media_pipeline import YM, FakeMedia, _router

NUMB = YandexTrack("1", "10", "Numb", "Linkin Park")
ASPHALT = YandexTrack("2", "20", "ASPHALT 8", "MACAN")
IN_END = YandexTrack("3", "30", "In the End", "Linkin Park")
TRACKS = {
    "numb": NUMB,
    "asphalt 8": ASPHALT,
    "macan": ASPHALT,
    "макан": ASPHALT,
    "in the end": IN_END,
}


class Yandex:
    def __init__(self) -> None:
        self.queries: List[str] = []

    def find(self, query: str):
        self.queries.append(query)
        q = query.lower()
        for key, track in TRACKS.items():
            if key in q:
                return track
        return None

    def artist_name(self, query: str):
        return {"скриптонита": "Скриптонит", "макана": "MACAN"}.get(query)


def make(tmp_path: Path, sessions=None):
    media = FakeMedia(sessions or [])
    env = _router(tmp_path, media)
    env.router.yandex = Yandex()
    env.router.player.media = media
    env.router.player._ensure_thread = lambda: None  # ticks are driven by hand
    return env, media


# -- names and links --------------------


def test_playlist_key() -> None:
    assert playlist_key("Мой плейлист «Для игр»!") == "для игр"
    assert playlist_key("Спорт") == "спорт"


def test_links_are_limited_to_music_sites() -> None:
    assert check_link("https://music.yandex.ru/users/me/playlists/3")
    assert check_link("https://www.youtube.com/playlist?list=PL1")
    for bad in ("http://music.yandex.ru/x", "https://evil.example/x", "file:///c:/x"):
        with pytest.raises(ValueError):
            check_link(bad)
    assert app_link("https://music.yandex.ru/users/me/playlists/3") == (
        "yandexmusic://users/me/playlists/3"
    )
    assert app_link("https://www.youtube.com/playlist?list=PL1") is None


# -- voice commands --------------------


def test_create_add_show_and_list(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    r = env.router
    assert "Создал плейлист «для игр»" in r.handle("создай плейлист для игр")
    assert r.handle("добавь в плейлист для игр песню asphalt 8") == (
        "Добавил «MACAN — ASPHALT 8» в «для игр»."
    )
    assert r.handle("добавь песню numb в плейлист для игры") == (
        "Добавил «Linkin Park — Numb» в «для игр»."
    )  # "игры" finds "игр"
    assert "уже есть" in r.handle("добавь песню numb в плейлист для игр")
    shown = r.handle("что в плейлисте для игр")
    assert "2 песни" in shown and "1. MACAN — ASPHALT 8" in shown
    assert r.handle("какие у меня плейлисты") == "Ваши плейлисты: для игр (2 песни)."


def test_add_current_song_to_favourites(tmp_path: Path) -> None:
    env, _ = make(tmp_path, [MediaSession(YM, "playing", "Numb", "Linkin Park")])
    r = env.router
    assert r.handle("добавь эту песню") == "Добавил «Linkin Park — Numb» в «избранное»."
    assert r.yandex.queries[-1] == "Linkin Park Numb"
    assert "избранное (1 песня)" in r.handle("какие у меня плейлисты")


def test_add_current_when_nothing_plays(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    assert env.router.handle("добавь эту песню в плейлист спорт").startswith(
        "Не вижу, что сейчас играет"
    )


def test_remove_by_number_and_delete_needs_confirmation(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    r = env.router
    r.handle("добавь песню numb в плейлист спорт")
    r.handle("добавь песню asphalt 8 в плейлист спорт")
    assert r.handle("удали первую песню из плейлиста спорт") == (
        "Убрал «Linkin Park — Numb» из «спорт»."
    )
    reply = r.handle("удали плейлист спорт")  # no answer -> nothing deleted
    assert env.asked and "Удалить плейлист «спорт» (1 песня)?" in env.asked[-1]
    assert r.playlists.find("спорт") is not None
    assert "Хорошо" in reply or "не" in reply.lower()


def test_delete_playlist_confirmed(tmp_path: Path) -> None:
    from .test_router import make_router

    env = make_router(tmp_path, answers=["да"])
    env.router.yandex = Yandex()
    env.router.handle("добавь песню numb в плейлист спорт")
    assert env.router.handle("удали плейлист спорт") == "Удалил плейлист «спорт»."
    assert env.router.playlists.all() == []


def test_unknown_playlist_lists_what_exists(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    env.router.handle("создай плейлист спорт")
    assert env.router.handle("включи плейлист джаз") == (
        "Не нашёл плейлист «джаз». Есть: спорт."
    )


# -- playing --------------------


class Clock:
    def __init__(self) -> None:
        self.t = 1000.0

    def __call__(self) -> float:
        return self.t


def test_play_playlist_opens_first_track_and_presses_play(tmp_path: Path) -> None:
    env, media = make(tmp_path)
    r = env.router
    r.handle("добавь песню numb в плейлист спорт")
    r.handle("добавь песню asphalt 8 в плейлист спорт")
    reply = r.handle("включи плейлист спорт")
    assert reply == ("Включаю плейлист «спорт»: 2 песни. Первая — Linkin Park — Numb.")
    assert env.opened[-1] == NUMB.link
    media._sessions = [MediaSession(YM, "paused", "Numb", "Linkin Park", 0, 180)]
    r.player.tick()
    assert media.commands[-1] == ("play", "yandex.music")


def test_player_advances_when_a_track_ends(tmp_path: Path) -> None:
    clock = Clock()
    opened: List[str] = []
    media = FakeMedia()
    player = PlaylistPlayer(opened.append, media, "yandex.music", clock=clock)
    player._ensure_thread = lambda: None
    finished: List[str] = []
    player.on_finish = finished.append
    player.start("спорт", [NUMB, ASPHALT])
    assert opened == [NUMB.link]
    for pos in (10, 90, 170):
        clock.t += 2
        media._sessions = [MediaSession(YM, "playing", "Numb", "LP", pos, 180)]
        player.tick()
    assert opened == [NUMB.link]
    # Numb ended; the app went on to its own recommendation:
    clock.t += 2
    media._sessions = [MediaSession(YM, "playing", "Something else", "X", 3, 200)]
    player.tick()
    assert opened == [NUMB.link, ASPHALT.link]
    clock.t += 2
    media._sessions = [MediaSession(YM, "playing", "ASPHALT 8", "MACAN", 200, 210)]
    player.tick()
    clock.t += 2
    media._sessions = [MediaSession(YM, "stopped", "ASPHALT 8", "MACAN", 210, 210)]
    player.tick()
    assert not player.active and finished == ["спорт"]


def test_player_lets_the_user_take_over(tmp_path: Path) -> None:
    clock = Clock()
    opened: List[str] = []
    media = FakeMedia()
    player = PlaylistPlayer(opened.append, media, "yandex.music", clock=clock)
    player._ensure_thread = lambda: None
    player.start("спорт", [NUMB, ASPHALT])
    media._sessions = [MediaSession(YM, "playing", "Numb", "LP", 40, 180)]
    player.tick()
    media._sessions = [MediaSession(YM, "playing", "Another song", "X", 1, 200)]
    player.tick()  # switched mid-song by hand
    assert not player.active and opened == [NUMB.link]


def test_paused_track_is_not_skipped(tmp_path: Path) -> None:
    clock = Clock()
    opened: List[str] = []
    media = FakeMedia()
    player = PlaylistPlayer(opened.append, media, "yandex.music", clock=clock)
    player._ensure_thread = lambda: None
    player.start("спорт", [NUMB, ASPHALT])
    media._sessions = [MediaSession(YM, "playing", "Numb", "LP", 60, 180)]
    player.tick()
    for _ in range(30):
        clock.t += 2
        media._sessions = [MediaSession(YM, "paused", "Numb", "LP", 60, 180)]
        player.tick()
    assert player.active and opened == [NUMB.link]


def test_next_track_moves_within_the_playlist(tmp_path: Path) -> None:
    env, media = make(tmp_path)
    r = env.router
    for song in ("numb", "asphalt 8", "in the end"):
        r.handle(f"добавь песню {song} в плейлист спорт")
    r.handle("включи плейлист спорт")
    assert r.handle("следующий трек") == "Следующая: MACAN — ASPHALT 8."
    assert r.handle("предыдущий трек") == "Предыдущая: Linkin Park — Numb."
    assert env.keys == []  # no global media key was pressed
    r.handle("включи в яндекс музыке макана")  # something else: stop following
    assert not r.player.active
    assert r.handle("следующий трек") == "Следующий трек."


def test_shuffle_keeps_every_track(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    r = env.router
    for song in ("numb", "asphalt 8", "in the end"):
        r.handle(f"добавь песню {song} в плейлист спорт")
    assert "вперемешку" in r.handle("включи плейлист спорт вперемешку")
    assert sorted(t.track_id for t in r.player.tracks) == ["1", "2", "3"]


def test_linked_playlist_opens_in_the_app(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    r = env.router
    r.playlists.link("спорт", "https://music.yandex.ru/users/me/playlists/3")
    assert r.handle("включи плейлист спорт") == "Открываю плейлист «спорт»."
    assert env.opened[-1] == "yandexmusic://users/me/playlists/3"
    r.playlists.link("лофи", "https://www.youtube.com/playlist?list=PL1")
    r.handle("включи плейлист лофи")
    assert env.opened[-1] == "https://www.youtube.com/playlist?list=PL1"


# -- favourite artists --------------------


def test_favourite_artists(tmp_path: Path) -> None:
    env, _ = make(tmp_path)
    r = env.router
    assert r.handle("какие у меня любимые артисты").startswith(
        "Любимых артистов пока нет"
    )
    assert r.handle("добавь скриптонита в любимые").startswith("Запомнил: Скриптонит")
    r.handle("мой любимый артист макан")
    assert r.handle("какие у меня любимые артисты") == (
        "Ваши любимые артисты: Скриптонит, макан."
    )
    assert r.handle("удали скриптонита из любимых") == "Убрал Скриптонит из любимых."
    # «включи что-нибудь из любимого» plays a favourite in Яндекс Музыка
    reply = r.handle("включи что-нибудь из любимого")
    assert reply == "Включаю в Яндекс Музыке: MACAN — ASPHALT 8."
    assert r.yandex.queries[-1] == "макан"


def test_play_favourite_without_favourites_says_how(tmp_path: Path) -> None:
    env, media = make(tmp_path, [MediaSession(YM, "paused", "Numb", "LP")])
    reply = env.router.handle("включи любимую музыку")
    assert "мой любимый артист" in reply


# -- the window --------------------


def test_music_api(tmp_path: Path) -> None:
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    env, media = make(tmp_path, [MediaSession(YM, "playing", "Numb", "Linkin Park")])
    core = JarvisCore(env.router)
    client = TestClient(
        create_app(Services(core=core, router=env.router), "t"),
        base_url="http://127.0.0.1",
        headers={"X-Jarvis-Token": "t"},
    )
    assert client.post("/api/music/create", json={"name": "спорт"}).json()["ok"]
    assert client.post(
        "/api/music/add", json={"name": "спорт", "current": True}
    ).json()["ok"]
    added = client.post("/api/music/add", json={"name": "спорт", "query": "asphalt 8"})
    assert added.json()["message"] == "Добавил «MACAN — ASPHALT 8» в «спорт»."
    data = client.get("/api/music").json()
    assert data["now"]["title"] == "Numb" and data["now"]["yandex"]
    tracks = data["playlists"][0]["tracks"]
    assert [t["title"] for t in tracks] == ["Numb", "ASPHALT 8"]
    assert client.delete(f"/api/music/tracks/{tracks[0]['id']}").json()["ok"]
    bad = client.post(
        "/api/music/link", json={"name": "x", "url": "https://evil.example/"}
    )
    assert bad.status_code == 400
    assert client.post("/api/music/volume", json={"percent": 25}).json()["ok"]
    assert env.system.volume.level == 25
    assert (
        client.post("/api/music/control", json={"command": "rm -rf"}).status_code == 400
    )
    pid = data["playlists"][0]["id"]
    assert client.delete(f"/api/music/playlists/{pid}").json()["ok"]
    assert client.get("/api/music").json()["playlists"] == []


def test_player_without_timeline_uses_track_length() -> None:
    """Яндекс Музыка reports position 0 and length 0 to Windows."""
    clock = Clock()
    opened: List[str] = []
    media = FakeMedia()
    song = YandexTrack("9", "90", "Short", "X", duration=60)
    player = PlaylistPlayer(opened.append, media, "yandex.music", clock=clock)
    player._ensure_thread = lambda: None
    player.start("p", [song, NUMB])
    for _ in range(26):  # 52 s of playing
        clock.t += 2
        media._sessions = [MediaSession(YM, "playing", "Short", "X")]
        player.tick()
    clock.t += 2
    media._sessions = [MediaSession(YM, "playing", "Recommended", "Y")]
    player.tick()
    assert opened == [song.link, NUMB.link]


def test_player_without_timeline_user_switch_mid_song() -> None:
    clock = Clock()
    opened: List[str] = []
    media = FakeMedia()
    song = YandexTrack("9", "90", "Long", "X", duration=240)
    player = PlaylistPlayer(opened.append, media, "yandex.music", clock=clock)
    player._ensure_thread = lambda: None
    player.start("p", [song, NUMB])
    for _ in range(20):  # 40 s
        clock.t += 2
        media._sessions = [MediaSession(YM, "playing", "Long", "X")]
        player.tick()
    clock.t += 2
    media._sessions = [MediaSession(YM, "playing", "Something I chose", "Y")]
    player.tick()
    assert not player.active and opened == [song.link]


def test_track_length_is_stored(tmp_path: Path) -> None:
    from openjarvis.assistant.db import AssistantDB
    from openjarvis.assistant.playlists import Playlists

    pl = Playlists(AssistantDB(tmp_path / "x.db"))
    p = pl.create("тест")
    pl.add(p, YandexTrack("5", "50", "T", "A", duration=135.5))
    assert pl.tracks(p)[0].track.duration == 135.5


def test_yandex_artist_name_uses_best_result() -> None:
    from openjarvis.assistant.yandex_music import YandexMusicSearch

    def fetch(url):
        assert "type=all" in url
        return {
            "result": {"best": {"type": "artist", "result": {"name": "Скриптонит"}}}
        }

    assert YandexMusicSearch(fetch).artist_name("скриптонита") == "Скриптонит"
