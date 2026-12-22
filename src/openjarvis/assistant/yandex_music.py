"""Find artists and songs in Яндекс Музыка and open them in the desktop app.

The public search endpoint of ``api.music.yandex.net`` answers without
signing in. The Windows app registers the ``yandexmusic:`` link protocol and
opens ``yandexmusic://album/<album>/track/<track>`` on that track.

For an artist, Jarvis opens the artist's most popular track, so music starts
instead of an artist page.
"""

from __future__ import annotations

import json
import logging
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any, Callable, Dict, Optional

logger = logging.getLogger(__name__)

API = "https://api.music.yandex.net"
_HEADERS = {
    "User-Agent": "Yandex-Music-API",
    "X-Yandex-Music-Client": "YandexMusicAndroid/24023621",
    "Accept-Language": "ru",
}

FetchJson = Callable[[str], Dict[str, Any]]


def _fetch_json(url: str) -> Dict[str, Any]:
    request = urllib.request.Request(url, headers=_HEADERS)
    with urllib.request.urlopen(request, timeout=8) as response:  # noqa: S310
        return json.load(response)


@dataclass
class YandexTrack:
    track_id: str
    album_id: str
    title: str
    artists: str
    duration: float = 0.0  # seconds, 0 when unknown

    @property
    def link(self) -> str:
        return f"yandexmusic://album/{self.album_id}/track/{self.track_id}"

    @property
    def web_link(self) -> str:
        return f"https://music.yandex.ru/album/{self.album_id}/track/{self.track_id}"

    def describe(self) -> str:
        return f"{self.artists} — {self.title}" if self.artists else self.title


def _track_from(data: Dict[str, Any]) -> Optional[YandexTrack]:
    albums = data.get("albums") or []
    if not data.get("id") or not albums or data.get("available") is False:
        return None
    artists = ", ".join(a.get("name", "") for a in data.get("artists") or [])
    try:
        duration = float(data.get("durationMs") or 0) / 1000
    except (TypeError, ValueError):
        duration = 0.0
    return YandexTrack(
        str(data["id"]),
        str(albums[0].get("id")),
        data.get("title", ""),
        artists,
        duration,
    )


class YandexMusicSearch:
    def __init__(self, fetch: FetchJson = _fetch_json) -> None:
        self._fetch = fetch

    def _search(self, query: str, kind: str) -> Dict[str, Any]:
        url = f"{API}/search?" + urllib.parse.urlencode(
            {"text": query, "type": kind, "page": 0, "nocorrect": "false"}
        )
        return (self._fetch(url) or {}).get("result") or {}

    def top_track(self, artist_id: str) -> Optional[YandexTrack]:
        url = f"{API}/artists/{artist_id}/tracks?page=0&page-size=5"
        tracks = ((self._fetch(url) or {}).get("result") or {}).get("tracks") or []
        for data in tracks:
            track = _track_from(data)
            if track is not None:
                return track
        return None

    def artist_name(self, query: str) -> Optional[str]:
        """The artist's proper name: «скриптонита» → «Скриптонит»."""
        try:
            # "all" understands inflected names («скриптонита»); "artist" alone
            # does not.
            result = self._search(query, "all")
            best = result.get("best") or {}
            if best.get("type") == "artist" and (best.get("result") or {}).get("name"):
                return str(best["result"]["name"])
            for data in (result.get("artists") or {}).get("results") or []:
                if data.get("name"):
                    return str(data["name"])
        except Exception:  # noqa: BLE001
            logger.debug("Yandex Music artist search failed", exc_info=True)
        return None

    def find(self, query: str) -> Optional[YandexTrack]:
        """The track to play for *query*: a song, or an artist's top song."""
        try:
            result = self._search(query, "all")
            best = result.get("best") or {}
            kind, data = best.get("type"), best.get("result") or {}
            if kind == "track":
                track = _track_from(data)
                if track is not None:
                    return track
            if kind == "artist" and data.get("id"):
                track = self.top_track(str(data["id"]))
                if track is not None:
                    return track
            if kind == "album" and data.get("id"):
                album_url = f"{API}/albums/{data['id']}/with-tracks"
                album = (self._fetch(album_url) or {}).get("result") or {}
                for volume in album.get("volumes") or []:
                    for item in volume:
                        track = _track_from(item)
                        if track is not None:
                            return track
            for data in (result.get("tracks") or {}).get("results") or []:
                track = _track_from(data)
                if track is not None:
                    return track
        except Exception:  # noqa: BLE001 - offline, blocked, changed API
            logger.debug("Yandex Music search failed", exc_info=True)
        return None


__all__ = ["YandexMusicSearch", "YandexTrack"]
