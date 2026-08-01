from __future__ import annotations

from datetime import datetime, timedelta
from typing import Any

from .models import parse_time


def focus_intervals(
    events: list[dict[str, Any]],
    active_session: dict[str, Any] | None,
    now: datetime,
) -> list[tuple[datetime, datetime]]:
    """Return persisted and active focus intervals without UI-specific rules."""

    intervals: list[tuple[datetime, datetime]] = []
    for event in events:
        payload = event["payload"]
        ended_at = parse_time(str(payload.get("ended_at", event["occurred_at"])))
        elapsed = max(0, int(payload.get("elapsed_seconds", 0)))
        started_at = parse_time(
            str(
                payload.get(
                    "started_at",
                    (ended_at - timedelta(seconds=elapsed)).isoformat(),
                )
            )
        )
        if ended_at > started_at:
            intervals.append((started_at, ended_at))

    if active_session:
        started_at = parse_time(str(active_session["started_at"]))
        if now > started_at:
            intervals.append((started_at, now))
    return intervals


def daily_focus(
    days: list[dict[str, Any]],
    intervals: list[tuple[datetime, datetime]],
    threshold_seconds: int,
) -> list[dict[str, Any]]:
    result: list[dict[str, Any]] = []
    for day in days:
        day_start = parse_time(str(day["start"]))
        day_end = parse_time(str(day["end"]))
        if day_end <= day_start:
            raise ValueError("progress day end must be after start")
        seconds = 0
        for interval_start, interval_end in intervals:
            overlap_start = max(day_start, interval_start)
            overlap_end = min(day_end, interval_end)
            if overlap_end > overlap_start:
                seconds += int((overlap_end - overlap_start).total_seconds())
        result.append(
            {
                "date": str(day["date"]),
                "seconds": seconds,
                "qualified": seconds >= threshold_seconds,
            }
        )
    return result


def streaks(days: list[dict[str, Any]], today_index: int) -> tuple[int, int]:
    """Return current and best qualifying-day streaks.

    An unfinished today does not erase yesterday's current streak.
    """

    best = 0
    running = 0
    for day in days:
        if day["qualified"]:
            running += 1
            best = max(best, running)
        else:
            running = 0

    index = min(max(today_index, 0), len(days) - 1) if days else -1
    if index >= 0 and not days[index]["qualified"]:
        index -= 1
    current = 0
    while index >= 0 and days[index]["qualified"]:
        current += 1
        index -= 1
    return current, best
