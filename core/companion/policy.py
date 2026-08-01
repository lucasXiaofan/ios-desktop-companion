from __future__ import annotations

import hashlib
from datetime import datetime
from typing import Any

from .models import parse_time
from .progress import daily_focus


def deterministic_item(pool: list[str], seed: str) -> str:
    if not pool:
        raise ValueError("random-item policy pool cannot be empty")
    digest = hashlib.sha256(seed.encode("utf-8")).digest()
    return pool[int.from_bytes(digest[:8], "big") % len(pool)]


def condition_snapshot(
    definition: dict[str, Any],
    actual: Any,
    target: Any,
    *,
    waiting: bool = False,
) -> dict[str, Any]:
    """Return an explainable truth value for a configured condition."""

    operator = str(definition.get("operator") or "==")
    if waiting or operator == "event":
        status = "waiting"
    elif operator == ">=":
        status = "pass" if actual >= target else "fail"
    elif operator == "<=":
        status = "pass" if actual <= target else "fail"
    elif operator == ">":
        status = "pass" if actual > target else "fail"
    elif operator == "in":
        status = "pass" if actual in target else "fail"
    elif operator == "==":
        status = "pass" if actual == target else "fail"
    else:
        raise ValueError(f"unsupported condition operator: {operator}")
    return {
        **definition,
        "actual": actual,
        "target": target,
        "status": status,
    }


def evaluate_streak_days(
    days: list[dict[str, Any]],
    intervals: list[tuple[datetime, datetime]],
    violation_events: list[dict[str, Any]],
    completed_events: list[dict[str, Any]],
    requirements: dict[str, Any],
) -> list[dict[str, Any]]:
    focus_seconds = max(0, int(requirements.get("focus_seconds", 0)))
    required_sessions = max(0, int(requirements.get("completed_sessions", 0)))
    max_violations = max(0, int(requirements.get("max_violations", 0)))
    result = daily_focus(days, intervals, focus_seconds)

    for index, day in enumerate(days):
        start = parse_time(str(day["start"]))
        end = parse_time(str(day["end"]))
        violations = sum(
            1
            for event in violation_events
            if start <= parse_time(str(event["occurred_at"])) < end
        )
        completed_sessions = sum(
            1
            for event in completed_events
            if start <= parse_time(str(event["occurred_at"])) < end
        )
        result[index].update(
            {
                "violations": violations,
                "completed_sessions": completed_sessions,
                "qualified": (
                    result[index]["seconds"] >= focus_seconds
                    and completed_sessions >= required_sessions
                    and violations <= max_violations
                ),
            }
        )
    return result


def requirement_summary(requirements: dict[str, Any]) -> str:
    seconds = int(requirements.get("focus_seconds", 0))
    hours = seconds / 3600
    hours_text = f"{hours:g}h focus"
    sessions = int(requirements.get("completed_sessions", 0))
    violations = int(requirements.get("max_violations", 0))
    return (
        f"{hours_text} + {sessions} completed Pomodoro"
        + ("s" if sessions != 1 else "")
        + f" + at most {violations} violation"
        + ("s" if violations != 1 else "")
    )
