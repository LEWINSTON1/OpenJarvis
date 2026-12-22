"""Voice commands for playlists and favourite artists (stage 5).

A mixin for :class:`CommandRouter`; see :mod:`.playlists` for storage and
the player.
"""

from __future__ import annotations

import random
from typing import Optional

from openjarvis.assistant.actions import ActionResult, Level
from openjarvis.assistant.media import YANDEX_MUSIC_HINT
from openjarvis.assistant.playlists import (
    FAVORITES,
    Favorites,
    PlaylistPlayer,
    Playlists,
    app_link,
)
from openjarvis.assistant.yandex_music import YandexTrack


def _plural_tracks(n: int) -> str:
    if n % 10 == 1 and n % 100 != 11:
        return f"{n} песня"
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return f"{n} песни"
    return f"{n} песен"


class MusicCommands:
    """Handlers ``_do_playlist_*``, ``_do_favorite_*``, ``_do_play_favorite``."""

    def _music_init(self) -> None:
        self.playlists = Playlists(self.db)  # type: ignore[attr-defined]
        self.favorites = Favorites(self.personal)  # type: ignore[attr-defined]
        self.player = PlaylistPlayer(
            self._open_track_link,
            self.media,  # type: ignore[attr-defined]
            YANDEX_MUSIC_HINT,
        )

    def _open_track_link(self, link: str) -> None:
        if self.registry.find("яндекс музыка") is None:  # type: ignore[attr-defined]
            link = link.replace("yandexmusic://", "https://music.yandex.ru/")
        self.system.open(link)  # type: ignore[attr-defined]

    # -- helpers -----------------------------------------------------------------

    def _playlist_or_reply(self, name: str):
        playlist = self.playlists.find(name)
        if playlist is None:
            names = ", ".join(p.title for p in self.playlists.all())
            hint = f" Есть: {names}." if names else " Плейлистов пока нет."
            return None, ActionResult(False, f"Не нашёл плейлист «{name}».{hint}")
        return playlist, None

    def _current_track(self) -> Optional[YandexTrack]:
        """The song playing now, found in Яндекс Музыка."""
        session = self.media.find(YANDEX_MUSIC_HINT) or self.media.now_playing()  # type: ignore[attr-defined]
        if session is None or not session.title:
            return None
        if self.player.current is not None and (
            self.player.current.title.casefold() == session.title.casefold()
        ):
            return self.player.current
        query = f"{session.artist} {session.title}".strip()
        return self.yandex.find(query)  # type: ignore[attr-defined]

    # -- playlists -------------------------------------------------------------------

    def _do_playlist_list(self, text: str) -> str:
        lists = self.playlists.all()
        if not lists:
            return (
                "Плейлистов пока нет. Скажите «создай плейлист для игр» или "
                "«добавь эту песню в избранное»."
            )
        parts = []
        for p in lists:
            what = "ссылка" if p.url and not p.count else _plural_tracks(p.count)
            parts.append(f"{p.title} ({what})")
        return "Ваши плейлисты: " + ", ".join(parts) + "."

    def _do_playlist_create(self, text: str, name: str) -> ActionResult:
        if self.playlists.find(name) is not None:
            return ActionResult(True, f"Плейлист «{name}» уже есть.")

        def go() -> ActionResult:
            playlist = self.playlists.create(name)
            return ActionResult(
                True,
                f"Создал плейлист «{playlist.title}». Добавляйте: «добавь эту "
                f"песню в плейлист {playlist.title}».",
            )

        return self._run(text, "playlist_create", Level.SAFE, {"name": name}, go)  # type: ignore[attr-defined]

    def _do_playlist_delete(self, text: str, name: str) -> ActionResult:
        playlist, error = self._playlist_or_reply(name)
        if error:
            return error

        def go() -> ActionResult:
            if self.player.name == playlist.title:
                self.player.stop()
            self.playlists.delete(playlist)
            return ActionResult(True, f"Удалил плейлист «{playlist.title}».")

        return self._run(  # type: ignore[attr-defined]
            text,
            "playlist_delete",
            Level.CONFIRM,
            {"name": playlist.title, "tracks": playlist.count},
            go,
            question=(
                f"Удалить плейлист «{playlist.title}» "
                f"({_plural_tracks(playlist.count)})?"
            ),
            target=f"playlist:{playlist.id}",
        )

    def _do_playlist_show(self, text: str, name: str) -> str:
        playlist, error = self._playlist_or_reply(name)
        if error:
            return error.message
        tracks = self.playlists.tracks(playlist)
        if not tracks:
            if playlist.url:
                return f"«{playlist.title}» — ссылка на плейлист: {playlist.url}"
            return f"Плейлист «{playlist.title}» пока пуст."
        listed = "; ".join(f"{t.position}. {t.track.describe()}" for t in tracks[:15])
        more = f" И ещё {len(tracks) - 15}." if len(tracks) > 15 else ""
        count = _plural_tracks(len(tracks))
        return f"В плейлисте «{playlist.title}» {count}: {listed}.{more}"

    def _add(self, text: str, name: str, track: YandexTrack) -> ActionResult:
        def go() -> ActionResult:
            playlist = self.playlists.create(name)
            if not self.playlists.add(playlist, track):
                return ActionResult(
                    True, f"«{track.describe()}» уже есть в «{playlist.title}»."
                )
            return ActionResult(
                True, f"Добавил «{track.describe()}» в «{playlist.title}»."
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "playlist_add",
            Level.SAFE,
            {"name": name, "track": track.describe()},
            go,
        )

    def _do_playlist_add_current(
        self, text: str, name: str = FAVORITES
    ) -> ActionResult:
        track = self._current_track()
        if track is None:
            return ActionResult(
                False,
                "Не вижу, что сейчас играет в Яндекс Музыке. Скажите название: "
                f"«добавь песню … в плейлист {name}».",
            )
        return self._add(text, name, track)

    def _do_playlist_add(self, text: str, name: str, query: str) -> ActionResult:
        track = self.yandex.find(query)  # type: ignore[attr-defined]
        if track is None:
            return ActionResult(False, f"Не нашёл «{query}» в Яндекс Музыке.")
        return self._add(text, name, track)

    def _do_playlist_remove(self, text: str, name: str, query: str) -> ActionResult:
        playlist, error = self._playlist_or_reply(name)
        if error:
            return error
        if query == "эту":
            current = self._current_track()
            item = None
            if current is not None:
                item = next(
                    (
                        t
                        for t in self.playlists.tracks(playlist)
                        if t.track.track_id == current.track_id
                    ),
                    None,
                )
        else:
            item = self.playlists.find_track(playlist, query)
        if item is None:
            return ActionResult(False, f"В «{playlist.title}» нет «{query}».")

        def go() -> ActionResult:
            self.playlists.remove(item)
            return ActionResult(
                True, f"Убрал «{item.track.describe()}» из «{playlist.title}»."
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "playlist_remove",
            Level.SAFE,
            {"name": playlist.title, "track": item.track.describe()},
            go,
        )

    def _do_playlist_play(
        self, text: str, name: str, shuffle: bool = False
    ) -> ActionResult:
        playlist, error = self._playlist_or_reply(name)
        if error:
            return error
        tracks = [t.track for t in self.playlists.tracks(playlist)]

        def go() -> ActionResult:
            if not tracks and playlist.url:
                self.player.stop()
                link = app_link(playlist.url)
                if link and self.registry.find("яндекс музыка") is not None:  # type: ignore[attr-defined]
                    self.system.open(link)  # type: ignore[attr-defined]
                    self._background(self._play_when_ready)  # type: ignore[attr-defined]
                else:
                    self.system.open(playlist.url)  # type: ignore[attr-defined]
                return ActionResult(True, f"Открываю плейлист «{playlist.title}».")
            if not tracks:
                return ActionResult(
                    False,
                    f"Плейлист «{playlist.title}» пуст. Скажите «добавь эту песню "
                    f"в плейлист {playlist.title}».",
                )
            self.player.start(playlist.title, tracks, shuffle=shuffle)
            first = self.player.current
            how = " вперемешку" if shuffle else ""
            return ActionResult(
                True,
                f"Включаю плейлист «{playlist.title}»{how}: "
                f"{_plural_tracks(len(tracks))}. Первая — {first.describe()}.",
            )

        return self._run(  # type: ignore[attr-defined]
            text,
            "playlist_play",
            Level.SAFE,
            {"name": playlist.title, "shuffle": shuffle},
            go,
        )

    def _do_playlist_stop(self, text: str) -> ActionResult:
        if not self.player.active:
            return ActionResult(True, "Плейлист сейчас не играет.")
        name = self.player.name
        self.player.stop()
        self.media.control("pause", YANDEX_MUSIC_HINT)  # type: ignore[attr-defined]
        return ActionResult(True, f"Остановил плейлист «{name}».")

    def playlist_step(self, command: str) -> Optional[str]:
        """«следующий трек» while a Jarvis playlist plays: move in it."""
        if not self.player.active:
            return None
        track = self.player.next() if command == "next" else self.player.previous()
        if track is None:
            return f"Плейлист «{self.player.name}» закончился."
        return (
            f"{'Следующая' if command == 'next' else 'Предыдущая'}: {track.describe()}."
        )

    # -- favourite artists ------------------------------------------------------------

    def _do_favorite_add(self, text: str, artist: str) -> ActionResult:
        name = self.yandex.artist_name(artist) or artist  # type: ignore[attr-defined]

        def go() -> ActionResult:
            if not self.favorites.add(name):
                return ActionResult(True, f"{name} уже в любимых.")
            return ActionResult(
                True,
                f"Запомнил: {name} — среди любимых. «Включи что-нибудь из любимого» "
                "— и включу.",
            )

        return self._run(text, "favorite_add", Level.SAFE, {"artist": name}, go)  # type: ignore[attr-defined]

    def _do_favorite_remove(self, text: str, artist: str) -> ActionResult:
        def go() -> ActionResult:
            removed = self.favorites.remove(artist)
            if removed is None:
                return ActionResult(False, f"«{artist}» нет среди любимых.")
            return ActionResult(True, f"Убрал {removed} из любимых.")

        return self._run(text, "favorite_remove", Level.SAFE, {"artist": artist}, go)  # type: ignore[attr-defined]

    def _do_favorite_list(self, text: str) -> str:
        artists = self.favorites.all()
        if not artists:
            return "Любимых артистов пока нет. Скажите «мой любимый артист …»."
        return "Ваши любимые артисты: " + ", ".join(artists) + "."

    def _do_play_favorite(self, text: str) -> ActionResult:
        artists = self.favorites.all()
        if artists:
            artist = random.choice(artists)
            return self._do_yandex_play(text, artist)  # type: ignore[attr-defined]
        favorites = self.playlists.find(FAVORITES)
        if favorites is not None and favorites.count:
            return self._do_playlist_play(text, FAVORITES, shuffle=True)
        result = self._do_play_music(text)  # type: ignore[attr-defined]
        return ActionResult(
            result.success,
            result.message + " Чтобы я знал ваш вкус, скажите «мой любимый артист …».",
        )


__all__ = ["MusicCommands"]
