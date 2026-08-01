from __future__ import annotations

from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

from .challenges import ChallengeService
from .config import RuleSet
from .markdown_tasks import add_time, attach_task, complete_task, scan_workspace
from .models import Event, Grant, new_id, parse_time, utc_now
from .policy import (
    condition_snapshot,
    deterministic_item,
    evaluate_streak_days,
    requirement_summary,
)
from .providers import ProviderCatalog
from .progress import focus_intervals, streaks
from .store import Store


class CompanionEngine:
    def __init__(
        self,
        store: Store,
        rules: RuleSet,
        catalog: ProviderCatalog,
    ):
        self.store = store
        self.rules = rules
        self.catalog = catalog
        self.challenges = ChallengeService(store, catalog)

    @classmethod
    def from_paths(
        cls, db_path: str | Path, rules_path: str | Path, provider_path: str | Path
    ) -> "CompanionEngine":
        return cls(
            Store(db_path),
            RuleSet.load(rules_path),
            ProviderCatalog(provider_path),
        )

    def handle(self, message: dict[str, Any]) -> dict[str, Any]:
        request_id = str(message.get("id", new_id("request")))
        command = message.get("type")
        payload = message.get("payload") or {}
        try:
            result, effects = self._dispatch(command, payload)
            return {
                "id": request_id,
                "ok": True,
                "result": result,
                "effects": effects,
            }
        except (KeyError, TypeError, ValueError) as error:
            return {
                "id": request_id,
                "ok": False,
                "error": {"code": "invalid_request", "message": str(error)},
                "effects": [],
            }

    def _dispatch(
        self, command: str, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        match command:
            case "ping":
                return {"protocol_version": 1, "time": utc_now()}, []
            case "focus.start":
                return self._focus_start(payload)
            case "focus.status":
                return self._focus_status(payload)
            case "focus.task":
                return self._focus_task(payload)
            case "focus.summary":
                return self._focus_summary(payload), []
            case "progress.summary":
                return self._progress_summary(payload)
            case "focus.stop":
                return self._focus_stop(payload)
            case "task.select":
                return self._task_select(payload)
            case "task.complete":
                return self._task_complete(payload)
            case "activity.observe":
                return self._observe_activity(payload)
            case "activity.summary":
                return self._activity_summary(payload), []
            case "challenge.status":
                return self.challenges.status(payload)
            case "challenge.create":
                return self.challenges.create_definition(payload)
            case "challenge.update":
                return self.challenges.update_definition(payload)
            case "challenge.archive":
                return self.challenges.archive_definition(payload)
            case "challenge.start":
                return self.challenges.start(payload)
            case "challenge.cancel":
                return self.challenges.cancel(payload)
            case "daily.report":
                return self._daily_report(payload), []
            case "event.ingest":
                return self._ingest_event(payload)
            case "inventory.list":
                provider = payload.get("provider_id")
                return {"grants": self.store.list_grants(provider)}, []
            case "reward.draft":
                return self._draft(payload), []
            case "reward.redeem":
                return self._redeem(payload)
            case "export.inventory":
                return self._export_inventory(payload), []
            case "export.loadout":
                return self._export_loadout(payload), []
            case "markdown.attach":
                return attach_task(
                    payload["markdown"],
                    int(payload["line_index"]),
                    payload.get("task_id"),
                ), []
            case "markdown.add_time":
                return add_time(
                    payload["markdown"], payload["task_id"], int(payload["seconds"])
                ), []
            case "markdown.complete":
                return complete_task(
                    payload["markdown"],
                    payload.get("task_id"),
                    (
                        int(payload["line_index"])
                        if payload.get("line_index") is not None
                        else None
                    ),
                ), []
            case "markdown.scan":
                return scan_workspace(
                    list(payload.get("documents") or []),
                    int(payload.get("limit", 10)),
                    str(payload.get("sort", "due_desc")),
                ), []
            case _:
                raise ValueError(f"unknown command: {command}")

    def _focus_start(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        if self.store.get_state("active_focus"):
            raise ValueError("a focus session is already active")
        started_at = payload.get("started_at", utc_now())
        session = {
            "id": new_id("focus"),
            "task_id": payload.get("task_id"),
            "planned_seconds": int(
                payload.get("duration_seconds", self.rules.focus_seconds_default)
            ),
            "started_at": started_at,
            "restricted_since": None,
            "warning_steps_issued": [],
            "violation_issued": False,
            "task_segments": [],
        }
        if session["planned_seconds"] <= 0:
            raise ValueError("duration_seconds must be positive")
        if session["task_id"]:
            session["task_segments"].append(
                self._task_segment(payload, started_at)
            )
            self.store.set_state(
                "selected_task",
                self._task_reference(payload),
            )
        # Store the session before splitting activity so the restarted interval
        # can include its selected task. Outside a focus session task fields are
        # intentionally blank, even if a task remains selected for next time.
        self.store.set_state("active_focus", session)
        self._split_current_activity(started_at, "work")
        event = self.store.add_event(
            Event(
                kind="focus.started",
                occurred_at=started_at,
                payload={
                    "session_id": session["id"],
                    "task_id": session["task_id"],
                    "planned_seconds": session["planned_seconds"],
                },
            )
        )
        return {
            "session": session,
            "event_id": event.id,
        }, [{"type": "sprite.state", "state": "focus"}]

    def _task_select(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        changed_at = str(payload.get("changed_at", utc_now()))
        selected = (
            self._task_reference(payload) if payload.get("task_id") else None
        )
        previous = self.store.get_state("selected_task")
        changed = previous != selected
        self.store.set_state("selected_task", selected)

        if changed and self.store.get_state("current_activity"):
            current = self.store.get_state("current_activity") or {}
            self._split_current_activity(
                changed_at,
                str(current.get("mode", "rest")),
            )

        focus_result = None
        if self.store.get_state("active_focus"):
            focus_result, _ = self._focus_task(
                {**payload, "changed_at": changed_at}
            )
        return {
            "selected_task": selected,
            "changed": changed,
            "focus": focus_result,
        }, []

    def _task_complete(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        task = self._task_reference(payload)
        completed_at = str(payload.get("completed_at", utc_now()))
        selected = self.store.get_state("selected_task") or {}
        if selected.get("task_id") == task["task_id"]:
            self._task_select({"changed_at": completed_at})
        event = self.store.add_event(
            Event(
                kind="task.completed",
                occurred_at=completed_at,
                payload=task,
            )
        )
        return {
            "task": task,
            "event_id": event.id,
        }, []

    def _focus_task(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        """Change the task inside a running timer without ending the timer."""

        session = self.store.get_state("active_focus")
        if not session:
            raise ValueError("no focus session is active")
        changed_at = str(payload.get("changed_at", utc_now()))
        old_task_id = session.get("task_id")
        new_task_id = payload.get("task_id")
        if old_task_id == new_task_id:
            if old_task_id and not session.get("task_segments"):
                session["task_segments"] = [
                    self._task_segment(payload, session["started_at"])
                ]
                self.store.set_state("active_focus", session)
            return {"session": session, "changed": False}, []

        segments = session.setdefault("task_segments", [])
        # Migrate a session created by an older companion version.
        if old_task_id and not segments:
            segments.append(
                {
                    "task_id": old_task_id,
                    "started_at": session["started_at"],
                }
            )
        if segments and not segments[-1].get("ended_at"):
            segments[-1]["ended_at"] = changed_at
        if new_task_id:
            segments.append(self._task_segment(payload, changed_at))
        session["task_id"] = new_task_id
        self.store.set_state("active_focus", session)
        event = self.store.add_event(
            Event(
                kind="focus.task_changed",
                occurred_at=changed_at,
                payload={
                    "session_id": session["id"],
                    "from_task_id": old_task_id,
                    "to_task_id": new_task_id,
                },
            )
        )
        return {
            "session": session,
            "changed": True,
            "event_id": event.id,
        }, []

    def _ingest_event(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        event = Event(
            id=str(payload["id"]),
            kind=str(payload["kind"]),
            occurred_at=str(payload["occurred_at"]),
            payload=dict(payload.get("payload") or {}),
        )
        self.store.add_event(event)
        session = self.store.get_state("active_focus")
        effects: list[dict[str, Any]] = []
        violation = None
        if event.kind == "screen_time.challenge_limit_reached":
            phone_payload = {
                **event.payload,
                "phone_event_id": event.id,
            }
            _, challenge_effects = self.challenges.ingest_phone_limit(
                phone_payload,
                parse_time(event.occurred_at),
            )
            effects.extend(challenge_effects)
        if session and event.kind == "screen_time.threshold_warning":
            effects = [
                {"type": "sprite.state", "state": "warn"},
                {
                    "type": "notification",
                    "title": (
                        "Phone leisure limit is close — continuing during "
                        "focus will add a random Curse"
                    ),
                },
            ]
        elif (
            session
            and event.kind == "screen_time.limit_reached"
            and not session.get("violation_issued")
        ):
            category = str(event.payload.get("category") or "phone_restricted")
            violation, curse_item = self._issue_curse(
                session=session,
                occurred_at=event.occurred_at,
                category=category,
                source="phone",
                duration_seconds=int(event.payload.get("duration_seconds") or 0),
            )
            self.store.set_state("active_focus", session)
            effects = [
                {"type": "sprite.state", "state": "warn"},
                {
                    "type": "notification",
                    "title": f"Phone violation — Curse received: {curse_item['display_name']}",
                },
            ]
        return {
            "event_id": event.id,
            "accepted": True,
            "violation_grant": violation,
        }, effects

    def _focus_status(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        session = self.store.get_state("active_focus")
        if not session:
            return {"active": False}, [{"type": "sprite.state", "state": "idle"}]
        now = payload.get("now", utc_now())
        elapsed = self._elapsed(session["started_at"], now)
        return {
            "active": True,
            "session": session,
            "elapsed_seconds": elapsed,
            "remaining_seconds": max(0, session["planned_seconds"] - elapsed),
        }, []

    def _focus_stop(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        session = self.store.get_state("active_focus")
        if not session:
            raise ValueError("no focus session is active")
        ended_at = payload.get("ended_at", utc_now())
        elapsed = self._elapsed(session["started_at"], ended_at)
        completed = bool(payload.get("completed", False)) or (
            elapsed >= session["planned_seconds"]
        )
        task_times = self._task_times(session, ended_at)
        kind = "focus.completed" if completed else "focus.abandoned"
        event = self.store.add_event(
            Event(
                kind=kind,
                occurred_at=ended_at,
                payload={
                    "session_id": session["id"],
                    "task_id": session["task_id"],
                    "planned_seconds": session["planned_seconds"],
                    "started_at": session["started_at"],
                    "ended_at": ended_at,
                    "elapsed_seconds": elapsed,
                    "task_times": task_times,
                },
            )
        )
        self.store.set_state("active_focus", None)
        current = self.store.get_state("current_activity") or {}
        self._split_current_activity(
            ended_at,
            "work" if current.get("category") == "work" else "rest",
        )
        grants: list[dict[str, Any]] = []
        effects = [{"type": "sprite.state", "state": "idle"}]
        if completed:
            point = self.store.add_grant(
                Grant(
                    provider_id=self.rules.focus_point_provider,
                    item_id=self.rules.focus_point_item,
                    item_type="point",
                    quantity=1,
                    reason_event_id=event.id,
                )
            )
            grants.append(point.as_dict())
            draft = self._maybe_issue_draft(event)
            if draft:
                grants.extend(draft)
            effects = [
                {"type": "sprite.state", "state": "reward"},
                {"type": "notification", "title": "Focus complete"},
            ]
        recovery_grants, recovery_effects, recovery_status = (
            self._update_curse_recovery(
                focus_event=event,
                session=session,
                elapsed_seconds=elapsed,
                completed=completed,
            )
        )
        grants.extend(recovery_grants)
        effects.extend(recovery_effects)
        return {
            "completed": completed,
            "elapsed_seconds": elapsed,
            "task_times": task_times,
            "event_id": event.id,
            "grants": grants,
            "curse_recovery": recovery_status,
        }, effects

    def _update_curse_recovery(
        self,
        focus_event: Event,
        session: dict[str, Any],
        elapsed_seconds: int,
        completed: bool,
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]], dict[str, Any]]:
        recovery_rule = self.rules.rule_of_type("recovery")
        requirements = dict(recovery_rule.get("requirements") or {})
        required = int(requirements.get("clean_completed_sessions", 0))
        minimum = int(requirements.get("minimum_session_seconds", 0))
        active_ids = {
            item["item_id"]
            for item in self.catalog.curse_items()
            if self.store.balance(self.catalog.provider_id, item["item_id"]) > 0
        }
        if not active_ids:
            self.store.set_state("curse_recovery", {"clean_sessions": 0})
            return [], [], {"progress": 0, "required": required}

        clean = (
            completed
            and elapsed_seconds >= minimum
            and not bool(session.get("violation_issued"))
        )
        state = self.store.get_state("curse_recovery") or {"clean_sessions": 0}
        progress = int(state.get("clean_sessions", 0)) + 1 if clean else 0
        if progress < required:
            self.store.set_state("curse_recovery", {"clean_sessions": progress})
            return [], [], {"progress": progress, "required": required}

        oldest_item_id = next(
            (
                grant["item_id"]
                for grant in self.store.list_grants(self.catalog.provider_id)
                if grant["quantity"] > 0 and grant["item_id"] in active_ids
            ),
            None,
        )
        if not oldest_item_id:
            self.store.set_state("curse_recovery", {"clean_sessions": 0})
            return [], [], {"progress": 0, "required": required}
        item = self.catalog.item(oldest_item_id)
        cleared_event = self.store.add_event(
            Event(
                kind="curse.cleared",
                occurred_at=focus_event.occurred_at,
                payload={
                    "provider_id": self.catalog.provider_id,
                    "item_id": oldest_item_id,
                    "rule_id": recovery_rule["rule_id"],
                    "focus_event_id": focus_event.id,
                },
            )
        )
        removed = self.store.add_grant(
            Grant(
                provider_id=self.catalog.provider_id,
                item_id=oldest_item_id,
                item_type="curse",
                quantity=-1,
                reason_event_id=cleared_event.id,
                earned_at=focus_event.occurred_at,
                metadata={"rule_id": recovery_rule["rule_id"]},
            )
        )
        self.store.set_state("curse_recovery", {"clean_sessions": 0})
        return (
            [removed.as_dict()],
            [
                {"type": "sprite.state", "state": "reward"},
                {
                    "type": "notification",
                    "title": f"Curse cleared: {item['display_name']}",
                },
            ],
            {
                "progress": 0,
                "required": required,
                "cleared_item_id": oldest_item_id,
            },
        )

    @staticmethod
    def _task_segment(payload: dict[str, Any], started_at: str) -> dict[str, Any]:
        segment: dict[str, Any] = {
            "task_id": payload["task_id"],
            "started_at": started_at,
        }
        for key in ("task_path", "task_title", "task_line_index"):
            if payload.get(key) is not None:
                segment[key] = payload[key]
        return segment

    @staticmethod
    def _task_reference(payload: dict[str, Any]) -> dict[str, Any]:
        task_id = payload.get("task_id")
        if not task_id:
            raise ValueError("task_id is required")
        task: dict[str, Any] = {"task_id": task_id}
        for key in ("task_path", "task_title", "task_line_index"):
            if payload.get(key) is not None:
                task[key] = payload[key]
        return task

    def _task_times(
        self, session: dict[str, Any], ended_at: str
    ) -> list[dict[str, Any]]:
        segments = list(session.get("task_segments") or [])
        if session.get("task_id") and not segments:
            segments.append(
                {
                    "task_id": session["task_id"],
                    "started_at": session["started_at"],
                }
            )
        totals: dict[str, dict[str, Any]] = {}
        order: list[str] = []
        for segment in segments:
            task_id = str(segment["task_id"])
            if task_id not in totals:
                totals[task_id] = {
                    key: value
                    for key, value in segment.items()
                    if key.startswith("task_")
                }
                totals[task_id]["seconds"] = 0
                order.append(task_id)
            segment_end = str(segment.get("ended_at") or ended_at)
            totals[task_id]["seconds"] += self._elapsed(
                str(segment["started_at"]),
                segment_end,
            )
        return [totals[task_id] for task_id in order]

    def _focus_summary(self, payload: dict[str, Any]) -> dict[str, Any]:
        day_start = parse_time(str(payload["day_start"]))
        day_end = parse_time(str(payload["day_end"]))
        now = parse_time(str(payload.get("now", utc_now())))
        if day_end <= day_start:
            raise ValueError("day_end must be after day_start")

        ended_seconds = 0
        for event in self.store.list_events(
            ["focus.completed", "focus.abandoned"]
        ):
            event_end = parse_time(
                str(event["payload"].get("ended_at", event["occurred_at"]))
            )
            elapsed = max(0, int(event["payload"].get("elapsed_seconds", 0)))
            event_start = parse_time(
                str(
                    event["payload"].get(
                        "started_at",
                        (event_end - timedelta(seconds=elapsed)).isoformat(),
                    )
                )
            )
            overlap_start = max(day_start, event_start)
            overlap_end = min(day_end, event_end)
            if overlap_end > overlap_start:
                ended_seconds += int((overlap_end - overlap_start).total_seconds())

        active_seconds = 0
        session = self.store.get_state("active_focus")
        if session:
            active_start = max(day_start, parse_time(session["started_at"]))
            active_end = min(day_end, now)
            if active_end > active_start:
                active_seconds = int(
                    (active_end - active_start).total_seconds()
                )

        return {
            "day_start": day_start.isoformat(),
            "day_end": day_end.isoformat(),
            "ended_seconds": ended_seconds,
            "active_seconds": active_seconds,
            "today_seconds": ended_seconds + active_seconds,
        }

    def _maybe_issue_draft(self, event: Event) -> list[dict[str, Any]]:
        balance = self.store.balance(
            self.rules.focus_point_provider, self.rules.focus_point_item
        )
        if balance < self.rules.points_per_draft:
            return []
        consumed = self.store.add_grant(
            Grant(
                provider_id=self.rules.focus_point_provider,
                item_id=self.rules.focus_point_item,
                item_type="point",
                quantity=-self.rules.points_per_draft,
                reason_event_id=event.id,
                metadata={"conversion": self.rules.draft_item_id},
            )
        )
        draft = self.store.add_grant(
            Grant(
                provider_id=self.rules.provider_id,
                item_id=self.rules.draft_item_id,
                item_type="draft",
                quantity=1,
                reason_event_id=event.id,
            )
        )
        return [consumed.as_dict(), draft.as_dict()]

    def _progress_summary(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        days_payload = list(payload.get("days") or [])
        if not days_payload:
            raise ValueError("progress days are required")
        now = parse_time(str(payload.get("now", utc_now())))
        streak_rule = self.rules.rule_of_type("streak")
        streak_requirements = dict(streak_rule.get("requirements") or {})
        unlock_items = self.catalog.unlock_items()
        heatmap_threshold = int(streak_requirements.get("focus_seconds", 7200))
        completed_events = self.store.list_events(["focus.completed"])
        violation_events = self.store.list_events(["self_control.violation"])
        intervals = focus_intervals(
            self.store.list_events(["focus.completed", "focus.abandoned"]),
            self.store.get_state("active_focus"),
            now,
        )
        days = evaluate_streak_days(
            days_payload,
            intervals,
            violation_events,
            completed_events,
            streak_requirements,
        )
        today_index = next(
            (
                index
                for index, day in enumerate(days_payload)
                if bool(day.get("is_today"))
            ),
            len(days) - 1,
        )
        current_streak, best_streak = streaks(days, today_index)

        challenge_runs, challenge_effects = self.challenges.refresh(now)
        challenge_state = self.challenges.snapshot(challenge_runs)
        effects: list[dict[str, Any]] = list(challenge_effects)
        cards: list[dict[str, Any]] = []
        for item in unlock_items:
            rule = item["metadata"]["unlock"]
            if rule.get("kind") != "streak":
                continue
            referenced_rule = self.rules.rule(str(rule["rule_id"]))
            item_requirements = dict(referenced_rule.get("requirements") or {})
            item_days = evaluate_streak_days(
                days_payload,
                intervals,
                violation_events,
                completed_events,
                item_requirements,
            )
            _, item_best = streaks(item_days, today_index)
            required_days = int(rule["days"])
            balance = self.store.balance(self.catalog.provider_id, item["item_id"])
            unlocked = balance > 0
            if item_best >= required_days and not unlocked:
                event = self.store.add_event(
                    Event(
                        kind="reward.unlocked",
                        occurred_at=now.isoformat(),
                        payload={
                            "provider_id": self.catalog.provider_id,
                            "item_id": item["item_id"],
                            "rule": rule,
                        },
                    )
                )
                self.store.add_grant(
                    Grant(
                        provider_id=self.catalog.provider_id,
                        item_id=item["item_id"],
                        item_type=item["item_type"],
                        quantity=1,
                        reason_event_id=event.id,
                        earned_at=now.isoformat(),
                        metadata={"unlock_kind": rule["kind"]},
                    )
                )
                balance = 1
                unlocked = True
                effects.extend(
                    [
                        {"type": "sprite.state", "state": "reward"},
                        {
                            "type": "notification",
                            "title": f"Card unlocked: {item['display_name']}",
                        },
                    ]
                )
            cards.append(
                {
                    **item,
                    "unlocked": unlocked,
                    "balance": balance,
                    "progress_days": min(item_best, required_days),
                    "required_days": required_days,
                    "seconds_per_day": int(
                        item_requirements.get("focus_seconds", 0)
                    ),
                    "rule_id": referenced_rule["rule_id"],
                    "rule_explanation": requirement_summary(item_requirements),
                }
            )

        unlock_progress = {card["item_id"]: card for card in cards}
        all_cards = []
        collected = []
        for item in self.catalog.card_items():
            balance = self.store.balance(self.catalog.provider_id, item["item_id"])
            card = {
                **item,
                "balance": balance,
                "collected": balance > 0,
                **unlock_progress.get(item["item_id"], {}),
            }
            all_cards.append(card)
            if balance > 0:
                collected.append(card)

        recovery_rule = self.rules.rule_of_type("recovery")
        recovery_requirements = dict(recovery_rule.get("requirements") or {})
        recovery_required = int(
            recovery_requirements.get("clean_completed_sessions", 0)
        )
        recovery_progress = int(
            (self.store.get_state("curse_recovery") or {}).get(
                "clean_sessions", 0
            )
        )
        active_curses = []
        for item in self.catalog.curse_items():
            balance = self.store.balance(self.catalog.provider_id, item["item_id"])
            if balance <= 0:
                continue
            active_curses.append(
                {
                    **item,
                    "balance": balance,
                    "collected": True,
                    "active": True,
                    "recovery_progress": min(
                        recovery_progress, recovery_required
                    ),
                    "recovery_required": recovery_required,
                    "recovery_explanation": recovery_rule["description"],
                }
            )

        penalty_rule = self.rules.rule_of_type("penalty")
        warning = dict(penalty_rule.get("warning") or {})
        curse_names = [
            self.catalog.item(item_id)["display_name"]
            for item_id in (penalty_rule.get("outcome") or {}).get("pool") or []
        ]
        forge_balance = self.store.balance(
            self.rules.focus_point_provider, self.rules.focus_point_item
        )
        draft_balance = self.store.balance(
            self.catalog.provider_id, self.rules.draft_item_id
        )
        active_focus = self.store.get_state("active_focus")
        current_activity = self.store.get_state("current_activity") or {}
        current_category = str(current_activity.get("category") or "none")
        restricted_seconds = 0
        if active_focus and active_focus.get("restricted_since"):
            restricted_seconds = self._elapsed(
                str(active_focus["restricted_since"]), now.isoformat()
            )

        streak_condition_definitions = list(streak_rule.get("conditions") or [])
        streak_condition_values: dict[str, tuple[Any, Any, bool]] = {
            "daily.focus_seconds": (
                int(days[today_index]["seconds"]),
                int(streak_requirements.get("focus_seconds", 0)),
                False,
            ),
            "daily.completed_sessions": (
                int(days[today_index]["completed_sessions"]),
                int(streak_requirements.get("completed_sessions", 0)),
                False,
            ),
            "daily.violations": (
                int(days[today_index]["violations"]),
                int(streak_requirements.get("max_violations", 0)),
                False,
            ),
        }
        penalty_condition_values: dict[str, tuple[Any, Any, bool]] = {
            "focus.active": (active_focus is not None, True, False),
            "activity.restricted": (
                current_category,
                sorted(self.rules.restricted_categories),
                False,
            ),
            "activity.restricted_duration": (
                restricted_seconds,
                int(warning.get("grace_seconds", 0)),
                False,
            ),
            "focus.curse_available": (
                bool(active_focus) and not bool(active_focus.get("violation_issued")),
                True,
                active_focus is None,
            ),
        }
        recovery_condition_values: dict[str, tuple[Any, Any, bool]] = {
            "inventory.active_curse": (
                sum(int(item.get("balance", 0)) for item in active_curses),
                0,
                False,
            ),
            "focus.clean_completed": (
                None,
                int(recovery_requirements.get("minimum_session_seconds", 0)),
                True,
            ),
            "recovery.clean_streak": (
                recovery_progress,
                recovery_required,
                not active_curses,
            ),
        }
        reward_condition_values: dict[str, tuple[Any, Any, bool]] = {
            "focus.planned_completed": (None, "focus.completed", True),
            "reward.forge_points": (
                forge_balance,
                self.rules.points_per_draft,
                False,
            ),
        }

        def snapshots(
            definitions: list[dict[str, Any]] | tuple[dict[str, Any], ...],
            values: dict[str, tuple[Any, Any, bool]],
        ) -> list[dict[str, Any]]:
            return [
                condition_snapshot(
                    definition,
                    values[str(definition["condition_id"])][0],
                    values[str(definition["condition_id"])][1],
                    waiting=values[str(definition["condition_id"])][2],
                )
                for definition in definitions
            ]

        return {
            "provider_id": self.catalog.provider_id,
            "days": days,
            "today_seconds": days[today_index]["seconds"],
            "current_streak": current_streak,
            "best_streak": best_streak,
            "qualifying_seconds": heatmap_threshold,
            "cards": cards,
            "all_cards": all_cards,
            "collected_cards": collected,
            "active_curses": active_curses,
            **challenge_state,
            "policies": {
                "condition_model": self.rules.condition_model,
                "streak": {
                    **streak_rule,
                    "explanation": requirement_summary(streak_requirements),
                    "condition_results": snapshots(
                        streak_condition_definitions, streak_condition_values
                    ),
                },
                "penalty": {
                    **penalty_rule,
                    "grace_seconds": int(warning.get("grace_seconds", 0)),
                    "curse_names": curse_names,
                    "condition_results": snapshots(
                        list(penalty_rule.get("conditions") or []),
                        penalty_condition_values,
                    ),
                },
                "recovery": {
                    **recovery_rule,
                    "progress": min(recovery_progress, recovery_required),
                    "required": recovery_required,
                    "condition_results": snapshots(
                        list(recovery_rule.get("conditions") or []),
                        recovery_condition_values,
                    ),
                },
                "focus_reward": {
                    "title": "Pomodoro card draft",
                    "description": (
                        "Each completed planned Pomodoro grants 1 Forge Point. "
                        f"Every {self.rules.points_per_draft} points automatically "
                        "become one Ironclad common-card draft."
                    ),
                    "point_item_id": self.rules.focus_point_item,
                    "points_per_draft": self.rules.points_per_draft,
                    "point_balance": forge_balance,
                    "draft_item_id": self.rules.draft_item_id,
                    "draft_balance": draft_balance,
                    "condition_results": snapshots(
                        self.rules.focus_reward_conditions,
                        reward_condition_values,
                    ),
                    "execution": [
                        "A session grants a point only when focus.stop records it as completed.",
                        "The core immediately converts enough points into a draft grant.",
                        "A three-card draft is deterministic and the selected card is recorded in the inventory ledger.",
                    ],
                    "audit_events": [
                        "focus.completed",
                        "reward.draft",
                        "reward.redeemed",
                    ],
                },
            },
        }, effects

    def _observe_activity(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        bundle_id = str(payload["bundle_id"])
        title = payload.get("title")
        url = payload.get("url")
        app_name = str(payload.get("app_name") or bundle_id)
        activity = str(payload.get("activity") or app_name)
        detail = str(payload.get("detail") or title or "")
        now = payload.get("observed_at", utc_now())
        category = self.rules.classify(bundle_id, title, url)
        session = self.store.get_state("active_focus")
        mode = (
            "violation"
            if session and category in self.rules.restricted_categories
            else "work"
            if session or category == "work"
            else "rest"
        )
        selected_task = (
            self.store.get_state("selected_task") if session else None
        )
        previous = self.store.get_state("current_activity")
        identity = {
            "bundle_id": bundle_id,
            "app_name": app_name,
            "activity": activity,
            "detail": detail,
            "category": category,
            "mode": mode,
            **self._task_fields(selected_task),
        }
        if not previous or any(previous.get(key) != value for key, value in identity.items()):
            if previous:
                self._close_current_activity(now)
            self.store.set_state(
                "current_activity",
                {
                    **identity,
                    "started_at": now,
                    "last_observed_at": now,
                },
            )
        else:
            previous["last_observed_at"] = now
            self.store.set_state("current_activity", previous)

        challenge_runs, challenge_effects = self.challenges.observe(
            payload=payload,
            category=category,
            now=parse_time(str(now)),
        )
        effects: list[dict[str, Any]] = list(challenge_effects)
        violation = None
        violation_status = None
        if session and category in self.rules.restricted_categories:
            if not session.get("restricted_since"):
                session["restricted_since"] = now
                session["warning_steps_issued"] = []
            restricted_seconds = self._elapsed(session["restricted_since"], now)
            effects.append({"type": "sprite.state", "state": "warn"})
            penalty_rule = self.rules.rule_of_type("penalty")
            warning = dict(penalty_rule.get("warning") or {})
            grace_seconds = int(warning.get("grace_seconds", 0))
            remaining_seconds = max(0, grace_seconds - restricted_seconds)
            violation_status = {
                "rule_id": penalty_rule["rule_id"],
                "restricted_seconds": restricted_seconds,
                "remaining_seconds": remaining_seconds,
            }
            if (
                restricted_seconds >= grace_seconds
                and not session.get("violation_issued")
            ):
                violation, curse_item = self._issue_curse(
                    session=session,
                    occurred_at=str(now),
                    category=category,
                    source="desktop",
                    duration_seconds=restricted_seconds,
                )
                effects.append(
                    {
                        "type": "notification",
                        "title": (
                            f"Curse received: {curse_item['display_name']}"
                        ),
                    }
                )
            elif not session.get("violation_issued"):
                issued = set(session.get("warning_steps_issued") or [])
                due_steps = [
                    step
                    for step in warning.get("steps") or []
                    if int(step.get("after_seconds", 0)) <= restricted_seconds
                    and int(step.get("after_seconds", 0)) not in issued
                ]
                if due_steps:
                    latest = max(
                        due_steps, key=lambda step: int(step["after_seconds"])
                    )
                    issued.update(
                        int(step.get("after_seconds", 0)) for step in due_steps
                    )
                    session["warning_steps_issued"] = sorted(issued)
                    remaining = int(
                        latest.get("remaining_seconds", remaining_seconds)
                    )
                    effects.append(
                        {
                            "type": "notification",
                            "title": (
                                f"{activity}: leave within {remaining}s "
                                "or receive a random Curse"
                            ),
                        }
                    )
            self.store.set_state("active_focus", session)
        elif session:
            session["restricted_since"] = None
            session["warning_steps_issued"] = []
            self.store.set_state("active_focus", session)
            effects.append({"type": "sprite.state", "state": "focus"})
        else:
            effects.append({"type": "sprite.state", "state": "idle"})
        return {
            "bundle_id": bundle_id,
            "category": category,
            "activity": activity,
            "detail": detail,
            "mode": mode,
            "violation_grant": violation,
            "violation_status": violation_status,
            "challenge_runs": challenge_runs,
            "challenges": challenge_runs,
        }, effects

    def _issue_curse(
        self,
        session: dict[str, Any],
        occurred_at: str,
        category: str,
        source: str,
        duration_seconds: int,
    ) -> tuple[dict[str, Any], dict[str, Any]]:
        penalty_rule = self.rules.rule_of_type("penalty")
        outcome = dict(penalty_rule.get("outcome") or {})
        violation_event = self.store.add_event(
            Event(
                kind="self_control.violation",
                occurred_at=occurred_at,
                payload={
                    "session_id": session["id"],
                    "category": category,
                    "source": source,
                    "duration_seconds": duration_seconds,
                    "rule_id": penalty_rule["rule_id"],
                },
            )
        )
        item_id = deterministic_item(
            [str(value) for value in outcome.get("pool") or []],
            violation_event.id,
        )
        curse_item = self.catalog.item(item_id)
        curse = self.store.add_grant(
            Grant(
                provider_id=str(outcome.get("provider_id") or self.rules.provider_id),
                item_id=item_id,
                item_type=str(outcome.get("item_type") or "curse"),
                quantity=1,
                reason_event_id=violation_event.id,
                earned_at=occurred_at,
                metadata={
                    "rule_id": penalty_rule["rule_id"],
                    "source": source,
                },
            )
        )
        session["violation_issued"] = True
        self.store.set_state("curse_recovery", {"clean_sessions": 0})
        return curse.as_dict(), curse_item

    def _close_current_activity(self, ended_at: str) -> None:
        previous = self.store.get_state("current_activity")
        if not previous:
            return
        observed_end = parse_time(
            str(previous.get("last_observed_at", previous["started_at"]))
        ) + timedelta(seconds=20)
        effective_end = min(parse_time(ended_at), observed_end).isoformat()
        self.store.add_event(
            Event(
                kind="activity.interval",
                occurred_at=effective_end,
                payload={
                    **previous,
                    "ended_at": effective_end,
                    "duration_seconds": self._elapsed(
                        previous["started_at"], effective_end
                    ),
                },
            )
        )

    def _split_current_activity(self, at: str, next_mode: str) -> None:
        previous = self.store.get_state("current_activity")
        if not previous:
            return
        self._close_current_activity(at)
        restarted = {
            **previous,
            "mode": (
                "violation"
                if next_mode == "work"
                and previous.get("category") in self.rules.restricted_categories
                else next_mode
            ),
            **self._task_fields(
                self.store.get_state("selected_task")
                if self.store.get_state("active_focus")
                else None
            ),
            "started_at": at,
            "last_observed_at": at,
        }
        self.store.set_state("current_activity", restarted)

    @staticmethod
    def _task_fields(task: dict[str, Any] | None) -> dict[str, Any]:
        task = task or {}
        return {
            "task_id": str(task.get("task_id") or ""),
            "task_title": str(task.get("task_title") or ""),
            "task_path": str(task.get("task_path") or ""),
        }

    def _activity_summary(self, payload: dict[str, Any]) -> dict[str, Any]:
        day_start = parse_time(str(payload["day_start"]))
        day_end = parse_time(str(payload["day_end"]))
        now = parse_time(str(payload.get("now", utc_now())))
        if day_end <= day_start:
            raise ValueError("day_end must be after day_start")

        rows: list[dict[str, Any]] = []
        for event in self.store.list_events(["activity.interval"]):
            interval = event["payload"]
            interval_end = parse_time(
                str(interval.get("ended_at", event["occurred_at"]))
            )
            elapsed = max(0, int(interval.get("duration_seconds", 0)))
            interval_start = parse_time(
                str(
                    interval.get(
                        "started_at",
                        (interval_end - timedelta(seconds=elapsed)).isoformat(),
                    )
                )
            )
            self._append_activity_overlap(
                rows, interval, interval_start, interval_end, day_start, day_end
            )

        current = self.store.get_state("current_activity")
        if current:
            heartbeat_end = parse_time(
                str(current.get("last_observed_at", current["started_at"]))
            ) + timedelta(seconds=20)
            self._append_activity_overlap(
                rows,
                current,
                parse_time(current["started_at"]),
                min(day_end, now, heartbeat_end),
                day_start,
                day_end,
            )
        rows.sort(key=lambda row: (row["started_at"], row["activity"]))

        totals = {"work": 0, "rest": 0, "violation": 0}
        usage: dict[str, int] = {}
        for row in rows:
            mode = row["mode"] if row["mode"] in totals else "rest"
            totals[mode] += row["duration_seconds"]
            usage[row["activity"]] = usage.get(row["activity"], 0) + row[
                "duration_seconds"
            ]
        top_usage = [
            {"activity": activity, "seconds": seconds}
            for activity, seconds in sorted(
                usage.items(), key=lambda item: (-item[1], item[0].lower())
            )[:5]
        ]
        task_completions = [
            {
                "completed_at": event["occurred_at"],
                "task_id": str(event["payload"].get("task_id") or ""),
                "task_title": str(event["payload"].get("task_title") or ""),
                "task_path": str(event["payload"].get("task_path") or ""),
            }
            for event in self.store.list_events(["task.completed"])
            if day_start <= parse_time(event["occurred_at"]) < day_end
        ]
        return {
            "day_start": day_start.isoformat(),
            "day_end": day_end.isoformat(),
            "rows": rows,
            "totals": totals,
            "top_usage": top_usage,
            "task_completions": task_completions,
            "log_markdown": self._activity_log_markdown(
                rows,
                task_completions,
            ),
        }

    @staticmethod
    def _append_activity_overlap(
        rows: list[dict[str, Any]],
        interval: dict[str, Any],
        interval_start: datetime,
        interval_end: datetime,
        day_start: datetime,
        day_end: datetime,
    ) -> None:
        overlap_start = max(interval_start, day_start)
        overlap_end = min(interval_end, day_end)
        if overlap_end <= overlap_start:
            return
        rows.append(
            {
                "started_at": overlap_start.isoformat(),
                "ended_at": overlap_end.isoformat(),
                "duration_seconds": int(
                    (overlap_end - overlap_start).total_seconds()
                ),
                "mode": str(interval.get("mode", "rest")),
                "category": str(interval.get("category", "unknown")),
                "activity": str(
                    interval.get("activity")
                    or interval.get("app_name")
                    or interval.get("bundle_id")
                    or "Unknown"
                ),
                "detail": str(interval.get("detail") or ""),
                "task_id": str(interval.get("task_id") or ""),
                "task_title": str(interval.get("task_title") or ""),
                "task_path": str(interval.get("task_path") or ""),
            }
        )

    def _daily_report(self, payload: dict[str, Any]) -> dict[str, Any]:
        summary = self._activity_summary(payload)
        day_start = parse_time(str(payload["day_start"]))
        day_end = parse_time(str(payload["day_end"]))
        violations = sum(
            1
            for event in self.store.list_events(["self_control.violation"])
            if day_start <= parse_time(event["occurred_at"]) < day_end
        )
        totals = summary["totals"]
        lines = [
            "## Companion daily report",
            "",
            f"- Working: {self._duration_text(totals['work'])}",
            f"- Rest: {self._duration_text(totals['rest'])}",
            (
                f"- Violations: {violations} "
                f"({self._duration_text(totals['violation'])})"
            ),
            "",
            "### Top usage",
            "",
        ]
        if summary["top_usage"]:
            lines.extend(
                f"{index}. {item['activity']} — {self._duration_text(item['seconds'])}"
                for index, item in enumerate(summary["top_usage"], start=1)
            )
        else:
            lines.append("No activity recorded.")
        lines.append("")
        return {
            **summary,
            "violation_count": violations,
            "report_markdown": "\n".join(lines),
        }

    @classmethod
    def _activity_log_markdown(
        cls,
        rows: list[dict[str, Any]],
        task_completions: list[dict[str, Any]],
    ) -> str:
        lines = [
            "# Computer usage log",
            "",
            "## Activity",
            "",
            "| Start | End | Mode | Activity | Detail | Task | Duration |",
            "|---|---|---|---|---|---|---:|",
        ]
        for row in rows:
            start = parse_time(row["started_at"]).astimezone().strftime("%H:%M:%S")
            end = parse_time(row["ended_at"]).astimezone().strftime("%H:%M:%S")
            activity = cls._markdown_cell(row["activity"])
            detail = cls._markdown_cell(row["detail"])
            task = cls._markdown_cell(row.get("task_title", ""))
            lines.append(
                f"| {start} | {end} | {row['mode']} | {activity} | "
                f"{detail} | {task} | "
                f"{cls._duration_text(row['duration_seconds'])} |"
            )
        lines.extend(
            [
                "",
                "## Completed tasks",
                "",
                "| Time | Task | Source |",
                "|---|---|---|",
            ]
        )
        for completion in task_completions:
            completed_at = (
                parse_time(completion["completed_at"])
                .astimezone()
                .strftime("%H:%M:%S")
            )
            task = cls._markdown_cell(completion["task_title"])
            path = cls._markdown_cell(completion["task_path"])
            lines.append(f"| {completed_at} | {task} | {path} |")
        if not task_completions:
            lines.append("|  |  |  |")
        lines.append("")
        return "\n".join(lines)

    @staticmethod
    def _markdown_cell(value: Any) -> str:
        return str(value).replace("|", "\\|").replace("\n", " ").strip()

    @staticmethod
    def _duration_text(seconds: int) -> str:
        seconds = max(0, int(seconds))
        hours, remainder = divmod(seconds, 3600)
        minutes, seconds = divmod(remainder, 60)
        if hours:
            return f"{hours}h {minutes:02d}m"
        if minutes:
            return f"{minutes}m {seconds:02d}s"
        return f"{seconds}s"

    def _draft(self, payload: dict[str, Any]) -> dict[str, Any]:
        grant = self.store.get_grant(str(payload["grant_id"]))
        if not grant or grant["provider_id"] != self.catalog.provider_id:
            raise ValueError("draft grant not found")
        if grant["item_type"] != "draft" or grant["quantity"] <= 0:
            raise ValueError("grant is not an available draft")
        return {
            "grant_id": grant["id"],
            "provider_id": grant["provider_id"],
            "candidates": self.catalog.candidates(grant["id"], grant["item_id"]),
        }

    def _export_inventory(self, payload: dict[str, Any]) -> dict[str, Any]:
        provider_id = str(payload.get("provider_id", self.rules.provider_id))
        grants = self.store.list_grants(provider_id)
        return {
            "protocol": "desktop-companion.reward-inventory",
            "version": 1,
            "provider_id": provider_id,
            "generated_at": utc_now(),
            "grants": grants,
        }

    def _redeem(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        grant_id = str(payload["grant_id"])
        item_id = str(payload["item_id"])
        grant = self.store.get_grant(grant_id)
        if not grant or grant["provider_id"] != self.catalog.provider_id:
            raise ValueError("draft grant not found")
        if grant["item_type"] != "draft" or grant["quantity"] <= 0:
            raise ValueError("grant is not an available draft")
        if self.store.get_state(f"redemption:{grant_id}"):
            raise ValueError("draft was already redeemed")
        candidate_ids = {
            item["item_id"]
            for item in self.catalog.candidates(grant_id, grant["item_id"])
        }
        if item_id not in candidate_ids:
            raise ValueError("selected item is not in this draft")
        item = self.catalog.item(item_id)
        event = self.store.add_event(
            Event(
                kind="reward.draft_redeemed",
                payload={
                    "draft_grant_id": grant_id,
                    "item_id": item_id,
                },
            )
        )
        consumed = self.store.add_grant(
            Grant(
                provider_id=grant["provider_id"],
                item_id=grant["item_id"],
                item_type="draft",
                quantity=-1,
                reason_event_id=event.id,
                metadata={"source_grant_id": grant_id},
            )
        )
        card = self.store.add_grant(
            Grant(
                provider_id=grant["provider_id"],
                item_id=item_id,
                item_type=item["item_type"],
                quantity=1,
                reason_event_id=event.id,
                metadata={"source_grant_id": grant_id},
            )
        )
        self.store.set_state(
            f"redemption:{grant_id}",
            {"item_id": item_id, "grant_id": card.id},
        )
        return {
            "consumed": consumed.as_dict(),
            "granted": card.as_dict(),
            "item": item,
        }, [
            {"type": "sprite.state", "state": "reward"},
            {"type": "notification", "title": f"Card earned: {item['display_name']}"},
        ]

    def _export_loadout(self, payload: dict[str, Any]) -> dict[str, Any]:
        profile_id = str(payload["profile"])
        profile = self.catalog.profile(profile_id)
        known_slots = {slot["slot_id"]: slot for slot in profile["slots"]}
        selections = payload.get("selections") or []
        counts: dict[str, int] = {}
        exported: list[dict[str, Any]] = []
        for selection in selections:
            slot_id = str(selection["slot_id"])
            item_id = str(selection["item_id"])
            if slot_id not in known_slots:
                raise ValueError(f"unknown profile slot: {slot_id}")
            item = self.catalog.item(item_id)
            if item["item_type"] != "card":
                raise ValueError(f"item cannot replace a starter card: {item_id}")
            counts[item_id] = counts.get(item_id, 0) + 1
            if self.store.balance(self.catalog.provider_id, item_id) < counts[item_id]:
                raise ValueError(f"not enough earned inventory for: {item_id}")
            source_ids = self.store.positive_grant_ids(
                self.catalog.provider_id, item_id
            )
            exported.append(
                {
                    "slot_id": slot_id,
                    "item_id": item_id,
                    "external_id": item["external_id"],
                    "source_grant_ids": source_ids[: counts[item_id]],
                    "metadata": {
                        "replaces_external_id": known_slots[slot_id]["external_id"]
                    },
                }
            )
        mandatory_items: list[dict[str, Any]] = []
        for item in self.catalog.curse_items():
            balance = self.store.balance(self.catalog.provider_id, item["item_id"])
            if balance <= 0:
                continue
            source_ids = self.store.positive_grant_ids(
                self.catalog.provider_id, item["item_id"]
            )
            mandatory_items.append(
                {
                    "item_id": item["item_id"],
                    "external_id": item["external_id"],
                    "quantity": balance,
                    # Negative recovery grants clear the oldest earned copy, so
                    # the last `balance` positive grants are the active copies.
                    "source_grant_ids": source_ids[-balance:],
                    "metadata": {
                        "item_type": "curse",
                        "application": "add-to-starting-deck",
                        "reason": "active-self-control-penalty",
                    },
                }
            )
        return {
            "protocol": "desktop-companion.game-loadout",
            "version": 1,
            "provider_id": self.catalog.provider_id,
            "profile": profile_id,
            "generated_at": utc_now(),
            "selections": exported,
            "mandatory_items": mandatory_items,
        }

    @staticmethod
    def _elapsed(start: str, end: str) -> int:
        delta = parse_time(end) - parse_time(start)
        return max(0, int(delta.total_seconds()))
