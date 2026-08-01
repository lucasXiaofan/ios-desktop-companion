from __future__ import annotations

from dataclasses import asdict, dataclass, field
from datetime import UTC, datetime
from typing import Any
from uuid import uuid4


def utc_now() -> str:
    return datetime.now(UTC).isoformat()


def new_id(prefix: str) -> str:
    return f"{prefix}_{uuid4()}"


def parse_time(value: str) -> datetime:
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    return parsed.astimezone(UTC)


@dataclass(frozen=True)
class Event:
    kind: str
    payload: dict[str, Any]
    occurred_at: str = field(default_factory=utc_now)
    id: str = field(default_factory=lambda: new_id("evt"))

    def as_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass(frozen=True)
class Grant:
    provider_id: str
    item_id: str
    item_type: str
    quantity: int
    reason_event_id: str
    metadata: dict[str, Any] = field(default_factory=dict)
    earned_at: str = field(default_factory=utc_now)
    id: str = field(default_factory=lambda: new_id("grant"))

    def as_dict(self) -> dict[str, Any]:
        return asdict(self)
