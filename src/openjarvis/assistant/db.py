"""Local SQLite store for the assistant (``~/.openjarvis/assistant.db``).

One file holds everything the assistant remembers between restarts. Schema
changes are applied as numbered migrations, so later stages add tables
without touching existing data.
"""

from __future__ import annotations

import json
import sqlite3
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional

from openjarvis.core.paths import get_config_dir

# Each entry upgrades the schema by one version. Never edit a shipped entry:
# append a new one instead.
MIGRATIONS: List[str] = [
    # 1 — action log, permission grants, app registry and aliases
    """
    CREATE TABLE action_log (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        ts          TEXT    NOT NULL,
        source      TEXT    NOT NULL,
        utterance   TEXT    NOT NULL DEFAULT '',
        action      TEXT    NOT NULL,
        params      TEXT    NOT NULL DEFAULT '{}',
        level       TEXT    NOT NULL,
        decision    TEXT    NOT NULL,
        success     INTEGER NOT NULL DEFAULT 0,
        result      TEXT    NOT NULL DEFAULT ''
    );
    CREATE INDEX idx_action_log_ts ON action_log(ts);

    CREATE TABLE permission_grants (
        action      TEXT NOT NULL,
        target      TEXT NOT NULL DEFAULT '*',
        decision    TEXT NOT NULL,
        created_at  TEXT NOT NULL,
        PRIMARY KEY (action, target)
    );

    CREATE TABLE apps (
        key         TEXT PRIMARY KEY,
        name        TEXT NOT NULL,
        kind        TEXT NOT NULL,
        source      TEXT NOT NULL,
        target      TEXT NOT NULL,
        exe         TEXT NOT NULL DEFAULT '',
        install_dir TEXT NOT NULL DEFAULT '',
        last_seen   TEXT NOT NULL
    );

    CREATE TABLE app_aliases (
        alias       TEXT PRIMARY KEY,
        app_key     TEXT NOT NULL,
        created_at  TEXT NOT NULL
    );

    CREATE TABLE site_aliases (
        alias       TEXT PRIMARY KEY,
        url         TEXT NOT NULL,
        created_at  TEXT NOT NULL
    );
    """,
    # 2 — personal memory: reminders, birthdays, events, tasks, notes;
    #     preferences and settings
    """
    CREATE TABLE items (
        id              INTEGER PRIMARY KEY AUTOINCREMENT,
        kind            TEXT    NOT NULL CHECK (kind IN
                            ('reminder', 'birthday', 'event', 'task', 'note')),
        title           TEXT    NOT NULL,
        details         TEXT    NOT NULL DEFAULT '',
        due_at          TEXT,               -- UTC ISO-8601, NULL = no date
        all_day         INTEGER NOT NULL DEFAULT 0,
        recurrence      TEXT    NOT NULL DEFAULT ''
                            CHECK (recurrence IN
                            ('', 'daily', 'weekly', 'monthly', 'yearly')),
        advance_minutes INTEGER NOT NULL DEFAULT 0,
        status          TEXT    NOT NULL DEFAULT 'active'
                            CHECK (status IN ('active', 'done', 'cancelled')),
        notified_for    TEXT,               -- occurrence already announced
        source          TEXT    NOT NULL DEFAULT '',
        created_at      TEXT    NOT NULL,
        updated_at      TEXT    NOT NULL
    );
    CREATE INDEX idx_items_kind_status ON items(kind, status);
    CREATE INDEX idx_items_due ON items(due_at);

    CREATE TABLE preferences (
        key         TEXT PRIMARY KEY,
        value       TEXT NOT NULL,
        updated_at  TEXT NOT NULL
    );
    """,
    # 3 — notifications already shown, so nothing is announced twice
    """
    CREATE TABLE notifications (
        key         TEXT PRIMARY KEY,
        shown_at    TEXT NOT NULL,
        text        TEXT NOT NULL DEFAULT ''
    );
    """,
    # 4 — activity: time per program per day and game/video sessions.
    #     Only program names and durations; no window titles, no content.
    """
    CREATE TABLE activity_daily (
        day         TEXT    NOT NULL,       -- local date, YYYY-MM-DD
        app         TEXT    NOT NULL,
        kind        TEXT    NOT NULL DEFAULT 'app',  -- app | game | video
        seconds     INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, app)
    );
    CREATE TABLE activity_sessions (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        kind        TEXT    NOT NULL,       -- game | video
        app         TEXT    NOT NULL,
        started_at  TEXT    NOT NULL,       -- UTC
        ended_at    TEXT    NOT NULL,
        seconds     INTEGER NOT NULL
    );
    CREATE INDEX idx_activity_sessions_started ON activity_sessions(started_at);
    """,
    # 5 — music: Jarvis playlists (tracks from Яндекс Музыка) and playlists
    #     linked by URL (a Яндекс Музыка or YouTube playlist)
    """
    CREATE TABLE playlists (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        key         TEXT    NOT NULL UNIQUE,    -- normalised name
        title       TEXT    NOT NULL,
        url         TEXT    NOT NULL DEFAULT '',
        created_at  TEXT    NOT NULL,
        updated_at  TEXT    NOT NULL
    );
    CREATE TABLE playlist_tracks (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        position    INTEGER NOT NULL,
        track_id    TEXT    NOT NULL,
        album_id    TEXT    NOT NULL,
        title       TEXT    NOT NULL,
        artists     TEXT    NOT NULL DEFAULT '',
        added_at    TEXT    NOT NULL,
        UNIQUE (playlist_id, track_id)
    );
    CREATE INDEX idx_playlist_tracks ON playlist_tracks(playlist_id, position);
    """,
    # 6 — track length: Яндекс Музыка does not tell Windows where in the
    #     track it is, so the player measures play time against this
    """
    ALTER TABLE playlist_tracks ADD COLUMN duration REAL NOT NULL DEFAULT 0;
    """,
]


def default_db_path() -> Path:
    return get_config_dir() / "assistant.db"


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


class AssistantDB:
    """Thread-safe wrapper around the assistant's SQLite file."""

    def __init__(self, path: Optional[Path | str] = None) -> None:
        self.path = Path(path) if path is not None else default_db_path()
        if str(self.path) != ":memory:":
            self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(str(self.path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        with self._lock:
            self._conn.execute("PRAGMA foreign_keys = ON")
            if str(self.path) != ":memory:":
                self._conn.execute("PRAGMA journal_mode = WAL")
            self._migrate()

    # -- schema --------------------------------------------------------------

    def _migrate(self) -> None:
        version = self._conn.execute("PRAGMA user_version").fetchone()[0]
        for number, script in enumerate(MIGRATIONS, start=1):
            if number <= version:
                continue
            with self._conn:
                self._conn.executescript(script)
                self._conn.execute(f"PRAGMA user_version = {number}")

    @property
    def schema_version(self) -> int:
        with self._lock:
            return int(self._conn.execute("PRAGMA user_version").fetchone()[0])

    # -- generic helpers -------------------------------------------------------

    def execute(self, sql: str, params: Iterable[Any] = ()) -> sqlite3.Cursor:
        with self._lock, self._conn:
            return self._conn.execute(sql, tuple(params))

    def executemany(self, sql: str, rows: Iterable[Iterable[Any]]) -> None:
        with self._lock, self._conn:
            self._conn.executemany(sql, [tuple(r) for r in rows])

    def replace_rows(
        self, delete_sql: str, insert_sql: str, rows: Iterable[Iterable[Any]]
    ) -> None:
        """Delete and re-insert in one transaction, so readers never see an
        empty table mid-refresh."""
        with self._lock, self._conn:
            self._conn.execute(delete_sql)
            self._conn.executemany(insert_sql, [tuple(r) for r in rows])

    def query(self, sql: str, params: Iterable[Any] = ()) -> List[Dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(sql, tuple(params)).fetchall()
        return [dict(row) for row in rows]

    def close(self) -> None:
        with self._lock:
            self._conn.close()

    # -- action log --------------------------------------------------------------

    def log_action(
        self,
        *,
        source: str,
        utterance: str,
        action: str,
        params: Dict[str, Any],
        level: str,
        decision: str,
        success: bool,
        result: str,
    ) -> None:
        self.execute(
            "INSERT INTO action_log (ts, source, utterance, action, params, level,"
            " decision, success, result) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                utc_now(),
                source,
                utterance[:500],
                action,
                json.dumps(params, ensure_ascii=False, default=str)[:2000],
                level,
                decision,
                1 if success else 0,
                result[:1000],
            ),
        )

    def recent_actions(self, limit: int = 20) -> List[Dict[str, Any]]:
        return self.query(
            "SELECT * FROM action_log ORDER BY id DESC LIMIT ?", (int(limit),)
        )

    # -- permission grants ---------------------------------------------------------

    def get_grant(self, action: str, target: str) -> Optional[str]:
        rows = self.query(
            "SELECT decision FROM permission_grants"
            " WHERE action = ? AND target IN (?, '*')"
            " ORDER BY target = '*' LIMIT 1",
            (action, target),
        )
        return rows[0]["decision"] if rows else None

    def set_grant(self, action: str, target: str, decision: str) -> None:
        self.execute(
            "INSERT INTO permission_grants (action, target, decision, created_at)"
            " VALUES (?, ?, ?, ?) ON CONFLICT(action, target) DO UPDATE SET"
            " decision = excluded.decision, created_at = excluded.created_at",
            (action, target, decision, utc_now()),
        )

    def clear_grants(self) -> None:
        self.execute("DELETE FROM permission_grants")


__all__ = ["AssistantDB", "MIGRATIONS", "default_db_path", "utc_now"]
