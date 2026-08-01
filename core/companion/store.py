from __future__ import annotations

import json
import sqlite3
import threading
from pathlib import Path
from typing import Any

from .models import Event, Grant


class Store:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self._db = sqlite3.connect(self.path, check_same_thread=False)
        self._db.row_factory = sqlite3.Row
        self._db.execute("PRAGMA journal_mode=WAL")
        self._db.execute("PRAGMA foreign_keys=ON")
        self._migrate()

    def _migrate(self) -> None:
        with self._db:
            self._db.executescript(
                """
                CREATE TABLE IF NOT EXISTS events (
                    id TEXT PRIMARY KEY,
                    kind TEXT NOT NULL,
                    occurred_at TEXT NOT NULL,
                    payload_json TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS events_kind_time
                    ON events(kind, occurred_at);

                CREATE TABLE IF NOT EXISTS grants (
                    id TEXT PRIMARY KEY,
                    provider_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    item_type TEXT NOT NULL,
                    quantity INTEGER NOT NULL,
                    earned_at TEXT NOT NULL,
                    reason_event_id TEXT NOT NULL,
                    metadata_json TEXT NOT NULL,
                    FOREIGN KEY(reason_event_id) REFERENCES events(id)
                );
                CREATE INDEX IF NOT EXISTS grants_provider_item
                    ON grants(provider_id, item_id);

                CREATE TABLE IF NOT EXISTS state (
                    key TEXT PRIMARY KEY,
                    value_json TEXT NOT NULL
                );
                """
            )

    def close(self) -> None:
        with self._lock:
            self._db.close()

    def add_event(self, event: Event) -> Event:
        with self._lock, self._db:
            self._db.execute(
                """
                INSERT OR IGNORE INTO events(id, kind, occurred_at, payload_json)
                VALUES (?, ?, ?, ?)
                """,
                (
                    event.id,
                    event.kind,
                    event.occurred_at,
                    json.dumps(event.payload, sort_keys=True, separators=(",", ":")),
                ),
            )
        return event

    def add_grant(self, grant: Grant) -> Grant:
        with self._lock, self._db:
            self._db.execute(
                """
                INSERT OR IGNORE INTO grants(
                    id, provider_id, item_id, item_type, quantity,
                    earned_at, reason_event_id, metadata_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    grant.id,
                    grant.provider_id,
                    grant.item_id,
                    grant.item_type,
                    grant.quantity,
                    grant.earned_at,
                    grant.reason_event_id,
                    json.dumps(grant.metadata, sort_keys=True, separators=(",", ":")),
                ),
            )
        return grant

    def get_grant(self, grant_id: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._db.execute(
                "SELECT * FROM grants WHERE id = ?", (grant_id,)
            ).fetchone()
        return self._grant_row(row) if row else None

    def list_grants(self, provider_id: str | None = None) -> list[dict[str, Any]]:
        query = "SELECT * FROM grants"
        params: tuple[Any, ...] = ()
        if provider_id:
            query += " WHERE provider_id = ?"
            params = (provider_id,)
        query += " ORDER BY earned_at, id"
        with self._lock:
            rows = self._db.execute(query, params).fetchall()
        return [self._grant_row(row) for row in rows]

    @staticmethod
    def _grant_row(row: sqlite3.Row) -> dict[str, Any]:
        return {
            "id": row["id"],
            "provider_id": row["provider_id"],
            "item_id": row["item_id"],
            "item_type": row["item_type"],
            "quantity": row["quantity"],
            "earned_at": row["earned_at"],
            "reason_event_id": row["reason_event_id"],
            "metadata": json.loads(row["metadata_json"]),
        }

    def balance(self, provider_id: str, item_id: str) -> int:
        with self._lock:
            row = self._db.execute(
                """
                SELECT COALESCE(SUM(quantity), 0) AS balance
                FROM grants WHERE provider_id = ? AND item_id = ?
                """,
                (provider_id, item_id),
            ).fetchone()
        return int(row["balance"])

    def positive_grant_ids(self, provider_id: str, item_id: str) -> list[str]:
        with self._lock:
            rows = self._db.execute(
                """
                SELECT id FROM grants
                WHERE provider_id = ? AND item_id = ? AND quantity > 0
                ORDER BY earned_at, id
                """,
                (provider_id, item_id),
            ).fetchall()
        return [str(row["id"]) for row in rows]

    def get_state(self, key: str, default: Any = None) -> Any:
        with self._lock:
            row = self._db.execute(
                "SELECT value_json FROM state WHERE key = ?", (key,)
            ).fetchone()
        return json.loads(row["value_json"]) if row else default

    def set_state(self, key: str, value: Any) -> None:
        encoded = json.dumps(value, sort_keys=True, separators=(",", ":"))
        with self._lock, self._db:
            self._db.execute(
                """
                INSERT INTO state(key, value_json) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json
                """,
                (key, encoded),
            )

    def event_count(self, kind: str) -> int:
        with self._lock:
            row = self._db.execute(
                "SELECT COUNT(*) AS count FROM events WHERE kind = ?", (kind,)
            ).fetchone()
        return int(row["count"])

    def list_events(self, kinds: list[str]) -> list[dict[str, Any]]:
        if not kinds:
            return []
        placeholders = ",".join("?" for _ in kinds)
        with self._lock:
            rows = self._db.execute(
                f"""
                SELECT id, kind, occurred_at, payload_json
                FROM events
                WHERE kind IN ({placeholders})
                ORDER BY occurred_at, id
                """,
                tuple(kinds),
            ).fetchall()
        return [
            {
                "id": row["id"],
                "kind": row["kind"],
                "occurred_at": row["occurred_at"],
                "payload": json.loads(row["payload_json"]),
            }
            for row in rows
        ]
