"""Music playlists and preferences (stage 5).

Two kinds of playlists, both kept in ``assistant.db``:

- **Jarvis playlists** — tracks from Яндекс Музыка added by voice
  («добавь эту песню в плейлист для игр»). Jarvis plays them himself
  (:class:`PlaylistPlayer`): he opens one track in the Яндекс Музыка app,
  watches the Windows media session and opens the next one when it ends;
  «следующий трек» moves within the playlist; shuffle is supported.
- **Linked playlists** — a link to a playlist that lives in Яндекс Музыка or
  on YouTube; «включи плейлист …» opens it there.

Favourite artists are a preference (``music.favorites``) used by
«включи что-нибудь из любимого».
"""

from __future__ import annotations

import logging
import random
import re
import threading
import time
import urllib.parse
from dataclasses import dataclass
from typing import Any, Callable, List, Optional

from openjarvis.assistant.db import AssistantDB, utc_now
from openjarvis.assistant.yandex_music import YandexTrack

logger = logging.getLogger(__name__)

FAVORITES = "избранное"
_FILLER = {"мой", "моя", "мое", "мои", "мою", "плейлист", "плейлиста", "плейлисте"}
_ALLOWED_HOSTS = (
    "music.yandex.ru",
    "music.yandex.com",
    "music.yandex.by",
    "music.yandex.kz",
    "www.youtube.com",
    "youtube.com",
    "music.youtube.com",
    "youtu.be",
)


def playlist_key(name: str) -> str:
    text = name.lower().replace("ё", "е")
    text = re.sub(r"[^\w\s-]+", " ", text)
    words = [w for w in text.split() if w not in _FILLER]
    return " ".join(words)


def _stem(word: str) -> str:
    return word[: max(3, len(word) - 2)] if len(word) > 3 else word


def check_link(url: str) -> str:
    """Accept only Яндекс Музыка and YouTube links."""
    parsed = urllib.parse.urlparse(url.strip())
    if parsed.scheme != "https" or (parsed.hostname or "") not in _ALLOWED_HOSTS:
        raise ValueError("Подходит только ссылка https на Яндекс Музыку или YouTube.")
    return parsed.geturl()


def app_link(url: str) -> Optional[str]:
    """A Яндекс Музыка web link as a link for the desktop app."""
    parsed = urllib.parse.urlparse(url)
    if (parsed.hostname or "").startswith("music.yandex.") and parsed.path.strip("/"):
        return "yandexmusic://" + parsed.path.strip("/")
    return None


@dataclass
class Playlist:
    id: int
    key: str
    title: str
    url: str = ""
    count: int = 0


@dataclass
class PlaylistTrack:
    id: int
    position: int
    track: YandexTrack


class Playlists:
    def __init__(self, db: AssistantDB) -> None:
        self.db = db

    # -- playlists ---------------------------------------------------------

    def all(self) -> List[Playlist]:
        rows = self.db.query(
            "SELECT p.id, p.key, p.title, p.url, COUNT(t.id) AS n FROM playlists p"
            " LEFT JOIN playlist_tracks t ON t.playlist_id = p.id"
            " GROUP BY p.id ORDER BY p.title"
        )
        return [Playlist(r["id"], r["key"], r["title"], r["url"], r["n"]) for r in rows]

    def find(self, name: str) -> Optional[Playlist]:
        key = playlist_key(name)
        if not key:
            return None
        lists = self.all()
        for playlist in lists:
            if playlist.key == key:
                return playlist
        stems = [_stem(w) for w in key.split()]
        matches = [
            p
            for p in lists
            if all(any(w.startswith(s) for w in p.key.split()) for s in stems)
        ]
        return matches[0] if len(matches) == 1 else None

    def create(self, name: str) -> Playlist:
        existing = self.find(name)
        if existing is not None:
            return existing
        key = playlist_key(name)
        if not key:
            raise ValueError("У плейлиста должно быть название.")
        title = " ".join(w for w in name.split() if w.lower() not in _FILLER).strip()
        now = utc_now()
        self.db.execute(
            "INSERT INTO playlists (key, title, created_at, updated_at)"
            " VALUES (?,?,?,?)",
            (key, title or key, now, now),
        )
        found = self.find(key)
        assert found is not None
        return found

    def delete(self, playlist: Playlist) -> None:
        self.db.execute(
            "DELETE FROM playlist_tracks WHERE playlist_id = ?", (playlist.id,)
        )
        self.db.execute("DELETE FROM playlists WHERE id = ?", (playlist.id,))

    def link(self, name: str, url: str) -> Playlist:
        url = check_link(url)
        playlist = self.create(name)
        self.db.execute(
            "UPDATE playlists SET url = ?, updated_at = ? WHERE id = ?",
            (url, utc_now(), playlist.id),
        )
        playlist.url = url
        return playlist

    # -- tracks --------------------------------------------------------------

    def tracks(self, playlist: Playlist) -> List[PlaylistTrack]:
        rows = self.db.query(
            "SELECT * FROM playlist_tracks WHERE playlist_id = ? ORDER BY position, id",
            (playlist.id,),
        )
        return [
            PlaylistTrack(
                r["id"],
                i + 1,
                YandexTrack(
                    r["track_id"],
                    r["album_id"],
                    r["title"],
                    r["artists"],
                    float(r.get("duration") or 0),
                ),
            )
            for i, r in enumerate(rows)
        ]

    def add(self, playlist: Playlist, track: YandexTrack) -> bool:
        """False when the track is already there."""
        rows = self.db.query(
            "SELECT 1 FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?",
            (playlist.id, track.track_id),
        )
        if rows:
            return False
        last = self.db.query(
            "SELECT COALESCE(MAX(position), 0) AS p FROM playlist_tracks"
            " WHERE playlist_id = ?",
            (playlist.id,),
        )[0]["p"]
        self.db.execute(
            "INSERT INTO playlist_tracks (playlist_id, position, track_id, album_id,"
            " title, artists, duration, added_at) VALUES (?,?,?,?,?,?,?,?)",
            (playlist.id, last + 1, track.track_id, track.album_id, track.title,
             track.artists, track.duration, utc_now()),
        )  # fmt: skip
        return True

    def find_track(self, playlist: Playlist, query: str) -> Optional[PlaylistTrack]:
        from openjarvis.assistant.intents import number_ref

        tracks = self.tracks(playlist)
        index = number_ref(query)
        if index == -1:
            return tracks[-1] if tracks else None
        if index is not None:
            return tracks[index - 1] if 1 <= index <= len(tracks) else None
        q = playlist_key(query)
        for item in tracks:
            if q and q in playlist_key(item.track.describe()):
                return item
        return None

    def remove(self, item: PlaylistTrack) -> None:
        self.db.execute("DELETE FROM playlist_tracks WHERE id = ?", (item.id,))


# -- favourite artists --------------------


class Favorites:
    PREF = "music.favorites"

    def __init__(self, personal: Any) -> None:
        self.personal = personal

    def all(self) -> List[str]:
        raw = self.personal.get_pref(self.PREF) or ""
        return [a for a in (x.strip() for x in raw.split(";")) if a]

    def add(self, artist: str) -> bool:
        artists = self.all()
        if any(a.casefold() == artist.casefold() for a in artists):
            return False
        self.personal.set_pref(self.PREF, ";".join(artists + [artist]))
        return True

    def remove(self, artist: str) -> Optional[str]:
        artists = self.all()
        key = playlist_key(artist)
        for a in artists:
            if playlist_key(a) == key or (key and _stem(key) in playlist_key(a)):
                artists.remove(a)
                self.personal.set_pref(self.PREF, ";".join(artists))
                return a
        return None


# -- playing a Jarvis playlist --------------------


class PlaylistPlayer:
    """Plays a list of tracks one after another in the Яндекс Музыка app.

    The app cannot be given a queue, so Jarvis keeps it: every few seconds he
    looks at the app's media session. When the current track has played to
    its end and the app moved on (to its own recommendation), he opens the
    next track. If the user switches the track by hand in the middle, Jarvis
    stops following the playlist instead of fighting him.
    """

    END_MARGIN = 20.0  # seconds before the end that count as "played out"
    APPEAR_TIMEOUT = 30.0

    def __init__(
        self,
        open_link: Callable[[str], None],
        media: Any,
        hint: str,
        *,
        clock: Callable[[], float] = time.monotonic,
        interval: float = 2.0,
        on_finish: Optional[Callable[[str], None]] = None,
    ) -> None:
        self._open = open_link
        self.media = media
        self.hint = hint
        self._clock = clock
        self.interval = interval
        self.on_finish = on_finish
        self.name = ""
        self.tracks: List[YandexTrack] = []
        self.index = 0
        self.active = False
        self._lock = threading.RLock()
        self._thread: Optional[threading.Thread] = None
        self._reset_track_state()

    def _reset_track_state(self) -> None:
        self._started = self._clock()
        self._seen = False
        self._pressed = False
        self._was_playing = False
        self._played = 0.0  # seconds heard playing, for apps without a timeline
        self._last_tick: Optional[float] = None
        self._last_pos = 0.0
        self._last_dur = 0.0

    @property
    def current(self) -> Optional[YandexTrack]:
        if self.active and 0 <= self.index < len(self.tracks):
            return self.tracks[self.index]
        return None

    def start(
        self, name: str, tracks: List[YandexTrack], shuffle: bool = False
    ) -> None:
        with self._lock:
            self.name = name
            self.tracks = list(tracks)
            if shuffle:
                random.shuffle(self.tracks)
            self.active = bool(self.tracks)
            if self.active:
                self._play(0)
        self._ensure_thread()

    def stop(self) -> None:
        with self._lock:
            self.active = False

    def _play(self, index: int) -> None:
        self.index = index
        self._reset_track_state()
        self._open(self.tracks[index].link)

    def next(self) -> Optional[YandexTrack]:
        with self._lock:
            if not self.active:
                return None
            if self.index + 1 >= len(self.tracks):
                self.active = False
                return None
            self._play(self.index + 1)
            return self.tracks[self.index]

    def previous(self) -> Optional[YandexTrack]:
        with self._lock:
            if not self.active:
                return None
            self._play(max(0, self.index - 1))
            return self.tracks[self.index]

    def _ensure_thread(self) -> None:
        if self._thread is not None and self._thread.is_alive():
            return
        self._thread = threading.Thread(
            target=self._loop, name="jarvis-playlist", daemon=True
        )
        self._thread.start()

    def _loop(self) -> None:
        while self.active:
            time.sleep(self.interval)
            try:
                self.tick()
            except Exception:  # noqa: BLE001
                logger.debug("Playlist tick failed", exc_info=True)

    def tick(self) -> None:
        with self._lock:
            track = self.current
            if track is None:
                return
            session = self.media.find(self.hint)
            waited = self._clock() - self._started
            if session is None:
                if waited > self.APPEAR_TIMEOUT:
                    self.active = False  # the app was closed
                return
            now = self._clock()
            step = 0.0 if self._last_tick is None else now - self._last_tick
            self._last_tick = now
            if session.title.casefold() == track.title.casefold():
                self._seen = True
                self._last_pos, self._last_dur = session.position, session.duration
                if session.playing:
                    self._was_playing = True
                    self._played += min(step, self.interval * 3)
                    return
                ended = self._was_playing and (
                    session.status == "stopped"
                    or (self._last_dur > 0 and self._last_pos >= self._last_dur - 1)
                    or (track.duration > 0 and self._played >= track.duration - 5)
                )
                if ended:
                    self._advance()
                elif not self._was_playing and not self._pressed and waited < 20:
                    # The app opened the track paused: start it once.
                    self.media.control("play", self.hint)
                    self._pressed = True
                return
            if not self._seen:
                if waited > self.APPEAR_TIMEOUT:
                    self.active = False  # our track never showed up
                return
            if self._last_dur > 0:
                near_end = self._last_pos >= self._last_dur - self.END_MARGIN
            elif track.duration > 0:
                # No timeline from the app: compare what we heard with the
                # track's length (ticks are a few seconds apart).
                near_end = self._played >= track.duration - self.END_MARGIN
            else:
                near_end = self._played >= 60  # length unknown: a fair guess
            if near_end:
                self._advance()
            else:
                self.active = False  # the user picked something else

    def _advance(self) -> None:
        if self.index + 1 < len(self.tracks):
            self._play(self.index + 1)
            return
        self.active = False
        if self.on_finish is not None:
            self.on_finish(self.name)


__all__ = [
    "FAVORITES",
    "Favorites",
    "Playlist",
    "PlaylistPlayer",
    "PlaylistTrack",
    "Playlists",
    "app_link",
    "check_link",
    "playlist_key",
]
