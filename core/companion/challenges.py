from __future__ import annotations

from copy import deepcopy
from datetime import datetime, timedelta
from typing import Any

from .models import Event, Grant, new_id, parse_time, utc_now
from .policy import deterministic_item
from .providers import ProviderCatalog
from .store import Store


CHALLENGE_EVENT_KINDS = [
    "challenge.definition_created",
    "challenge.definition_updated",
    "challenge.definition_archived",
    "challenge.started",
    "challenge.completed",
    "challenge.failed",
    "challenge.cancelled",
]


class ChallengeService:
    """Owns reusable challenge definitions, independent runs, and audit history."""

    def __init__(self, store: Store, catalog: ProviderCatalog):
        self.store = store
        self.catalog = catalog
        self._migrate_legacy_state()

    def status(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        now = parse_time(str(payload.get("now", utc_now())))
        runs, effects = self.refresh(now)
        return self.snapshot(runs), effects

    def create_definition(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        now = parse_time(str(payload.get("created_at", utc_now()))).isoformat()
        definition = self._definition_from_payload(payload, now=now)
        definitions = self._definitions()
        definitions.append(definition)
        self.store.set_state("challenge_definitions", definitions)
        self.store.add_event(
            Event(
                kind="challenge.definition_created",
                occurred_at=now,
                payload={
                    "definition_id": definition["definition_id"],
                    "title": definition["title"],
                },
            )
        )
        return {
            "definition": definition,
            **self.snapshot(),
        }, [{"type": "challenge.changed"}]

    def update_definition(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        definition_id = str(payload["definition_id"])
        definitions = self._definitions()
        previous = next(
            (item for item in definitions if item["definition_id"] == definition_id),
            None,
        )
        if not previous:
            raise ValueError("challenge definition not found")
        now = parse_time(str(payload.get("updated_at", utc_now()))).isoformat()
        updated = self._definition_from_payload(
            {**previous, **payload},
            now=now,
            definition_id=definition_id,
            version=int(previous.get("version", 1)) + 1,
            created_at=str(previous["created_at"]),
        )
        updated["archived"] = bool(previous.get("archived", False))
        definitions[definitions.index(previous)] = updated
        self.store.set_state("challenge_definitions", definitions)
        self.store.add_event(
            Event(
                kind="challenge.definition_updated",
                occurred_at=now,
                payload={"definition_id": definition_id, "version": updated["version"]},
            )
        )
        return {"definition": updated, **self.snapshot()}, [
            {"type": "challenge.changed"}
        ]

    def archive_definition(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        definition_id = str(payload["definition_id"])
        definitions = self._definitions()
        target = next(
            (item for item in definitions if item["definition_id"] == definition_id),
            None,
        )
        if not target:
            raise ValueError("challenge definition not found")
        target["archived"] = True
        target["updated_at"] = parse_time(
            str(payload.get("archived_at", utc_now()))
        ).isoformat()
        self.store.set_state("challenge_definitions", definitions)
        self.store.add_event(
            Event(
                kind="challenge.definition_archived",
                occurred_at=target["updated_at"],
                payload={"definition_id": definition_id},
            )
        )
        return {"definition": target, **self.snapshot()}, [
            {"type": "challenge.changed"}
        ]

    def start(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        definition_id = payload.get("definition_id")
        if definition_id:
            definition = next(
                (
                    item
                    for item in self._definitions()
                    if item["definition_id"] == str(definition_id)
                ),
                None,
            )
            if not definition or definition.get("archived"):
                raise ValueError("active challenge definition not found")
        else:
            # Backward-compatible inline creation becomes a reusable item.
            created, _ = self.create_definition(payload)
            definition = created["definition"]
        started = parse_time(str(payload.get("started_at", utc_now())))
        run = {
            "run_id": new_id("challenge_run"),
            "definition_id": definition["definition_id"],
            "definition_version": definition["version"],
            "schema_version": 2,
            "title": definition["title"],
            "status": "active",
            "started_at": started.isoformat(),
            "ends_at": (
                started + timedelta(days=int(definition["duration_days"]))
            ).isoformat(),
            "duration_days": definition["duration_days"],
            "grace_seconds": definition["grace_seconds"],
            "constraints": [
                {
                    **deepcopy(constraint),
                    "usage_seconds": 0,
                    "continuous_seconds": 0,
                    "last_matched_at": None,
                    "warning_issued": False,
                }
                for constraint in definition["constraints"]
            ],
            "reward": deepcopy(definition["reward"]),
            "definition_snapshot": deepcopy(definition),
        }
        event = self.store.add_event(
            Event(
                kind="challenge.started",
                occurred_at=started.isoformat(),
                payload={
                    "run_id": run["run_id"],
                    "definition_id": definition["definition_id"],
                    "definition_version": definition["version"],
                    "title": definition["title"],
                },
            )
        )
        run["started_event_id"] = event.id
        runs = self._runs()
        runs.append(run)
        self.store.set_state("challenge_runs", runs)
        return {"run": run, "challenge": run, **self.snapshot(runs)}, [
            {"type": "challenge.changed"},
            {"type": "notification", "title": f"Challenge started: {run['title']}"},
        ]

    def cancel(
        self, payload: dict[str, Any]
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        run_id = str(payload.get("run_id") or payload.get("challenge_id") or "")
        runs = self._runs()
        target = next(
            (
                item
                for item in runs
                if item.get("status") == "active"
                and (not run_id or item.get("run_id") == run_id)
            ),
            None,
        )
        if not target:
            raise ValueError("active challenge run not found")
        cancelled = parse_time(
            str(payload.get("cancelled_at", utc_now()))
        ).isoformat()
        target["status"] = "cancelled"
        target["cancelled_at"] = cancelled
        self.store.add_event(
            Event(
                kind="challenge.cancelled",
                occurred_at=cancelled,
                payload={
                    "run_id": target["run_id"],
                    "definition_id": target["definition_id"],
                    "title": target["title"],
                },
            )
        )
        self.store.set_state("challenge_runs", runs)
        return {"run": target, **self.snapshot(runs)}, [
            {"type": "challenge.changed"}
        ]

    def ingest_phone_limit(
        self, payload: dict[str, Any], now: datetime
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        """Fail active runs that explicitly include the opaque phone selection."""
        runs, effects = self.refresh(now)
        changed = False
        for run in [item for item in runs if item.get("status") == "active"]:
            phone_constraint = next(
                (
                    constraint
                    for constraint in run.get("constraints") or []
                    if bool((constraint.get("match") or {}).get("phone_selection"))
                ),
                None,
            )
            if not phone_constraint:
                continue
            run["status"] = "failed"
            run["failed_at"] = now.isoformat()
            run["failed_constraint_id"] = phone_constraint["constraint_id"]
            event = self.store.add_event(
                Event(
                    kind="challenge.failed",
                    occurred_at=now.isoformat(),
                    payload={
                        "run_id": run["run_id"],
                        "definition_id": run["definition_id"],
                        "title": run["title"],
                        "constraint_id": phone_constraint["constraint_id"],
                        "source": "phone",
                        "phone_event_id": str(payload.get("phone_event_id") or ""),
                        "duration_seconds": int(payload.get("duration_seconds") or 0),
                    },
                )
            )
            run["failed_event_id"] = event.id
            changed = True
            effects.extend(
                [
                    {"type": "sprite.state", "state": "warn"},
                    {"type": "challenge.changed"},
                    {
                        "type": "notification",
                        "title": f"Phone limit failed challenge: {run['title']}",
                    },
                ]
            )
        if changed:
            self.store.set_state("challenge_runs", runs)
        return runs, effects

    def observe(
        self, payload: dict[str, Any], category: str, now: datetime
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        runs, effects = self.refresh(now)
        changed = False
        for run in [item for item in runs if item.get("status") == "active"]:
            grace = int(run.get("grace_seconds", 0))
            failed_constraint = None
            for constraint in run.get("constraints") or []:
                matches = self._constraint_matches(constraint, payload, category)
                last = constraint.get("last_matched_at")
                if matches:
                    delta = 0
                    if last:
                        delta = min(
                            30,
                            max(0, self._elapsed(str(last), now.isoformat())),
                        )
                    constraint["usage_seconds"] = (
                        int(constraint.get("usage_seconds", 0)) + delta
                    )
                    constraint["continuous_seconds"] = (
                        int(constraint.get("continuous_seconds", 0)) + delta
                    )
                    constraint["last_matched_at"] = now.isoformat()
                    maximum = int(constraint.get("max_seconds", 0))
                    measured = (
                        int(constraint["continuous_seconds"])
                        if maximum == 0
                        else int(constraint["usage_seconds"])
                    )
                    remaining = maximum + grace - measured
                    if measured > maximum + grace:
                        failed_constraint = constraint
                        break
                    warning_due = maximum == 0 or measured > maximum
                    if warning_due and not bool(constraint.get("warning_issued")):
                        constraint["warning_issued"] = True
                        effects.append(
                            {
                                "type": "notification",
                                "title": (
                                    f"{run['title']}: leave {constraint['label']} "
                                    f"within {max(0, remaining)}s"
                                ),
                            }
                        )
                    changed = True
                else:
                    if constraint.get("last_matched_at") is not None:
                        changed = True
                    constraint["last_matched_at"] = None
                    constraint["continuous_seconds"] = 0
                    if int(constraint.get("max_seconds", 0)) == 0:
                        constraint["usage_seconds"] = 0
                        constraint["warning_issued"] = False
            if failed_constraint:
                run["status"] = "failed"
                run["failed_at"] = now.isoformat()
                run["failed_constraint_id"] = failed_constraint["constraint_id"]
                event = self.store.add_event(
                    Event(
                        kind="challenge.failed",
                        occurred_at=now.isoformat(),
                        payload={
                            "run_id": run["run_id"],
                            "definition_id": run["definition_id"],
                            "title": run["title"],
                            "constraint_id": failed_constraint["constraint_id"],
                        },
                    )
                )
                run["failed_event_id"] = event.id
                changed = True
                effects.extend(
                    [
                        {"type": "sprite.state", "state": "warn"},
                        {"type": "challenge.changed"},
                        {
                            "type": "notification",
                            "title": f"Challenge failed: {run['title']}",
                        },
                    ]
                )
        if changed:
            self.store.set_state("challenge_runs", runs)
        return runs, effects

    def refresh(
        self, now: datetime
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        runs = self._runs()
        effects: list[dict[str, Any]] = []
        changed = False
        for run in runs:
            if run.get("status") != "active":
                continue
            if now < parse_time(str(run["ends_at"])):
                continue
            rarity = str((run.get("reward") or {}).get("rarity") or "rare")
            pool = self.catalog.card_items_of_rarity(rarity)
            if not pool:
                raise ValueError(f"provider has no {rarity} card rewards")
            item_id = deterministic_item(
                [str(item["item_id"]) for item in pool], str(run["run_id"])
            )
            item = self.catalog.item(item_id)
            completed_at = now.isoformat()
            event = self.store.add_event(
                Event(
                    kind="challenge.completed",
                    occurred_at=completed_at,
                    payload={
                        "run_id": run["run_id"],
                        "definition_id": run["definition_id"],
                        "title": run["title"],
                        "reward_item_id": item_id,
                    },
                )
            )
            grant = self.store.add_grant(
                Grant(
                    provider_id=self.catalog.provider_id,
                    item_id=item_id,
                    item_type=item["item_type"],
                    quantity=1,
                    reason_event_id=event.id,
                    earned_at=completed_at,
                    metadata={
                        "challenge_run_id": run["run_id"],
                        "challenge_definition_id": run["definition_id"],
                        "rarity": rarity,
                    },
                )
            )
            run["status"] = "completed"
            run["completed_at"] = completed_at
            run["reward_grant_id"] = grant.id
            run["reward_item"] = item
            changed = True
            effects.extend(
                [
                    {"type": "sprite.state", "state": "reward"},
                    {"type": "challenge.changed"},
                    {
                        "type": "notification",
                        "title": (
                            f"Challenge complete — rare card: {item['display_name']}"
                        ),
                    },
                ]
            )
        if changed:
            self.store.set_state("challenge_runs", runs)
        return runs, effects

    def snapshot(
        self, runs: list[dict[str, Any]] | None = None
    ) -> dict[str, Any]:
        runs = runs if runs is not None else self._runs()
        events = self.store.list_events(CHALLENGE_EVENT_KINDS)
        return {
            "challenge_system_version": 2,
            "challenge_definitions": self._definitions(),
            "challenge_runs": runs,
            "challenge_log": events[-100:],
            # Compatibility for older dashboard clients.
            "challenges": runs,
        }

    def _definition_from_payload(
        self,
        payload: dict[str, Any],
        *,
        now: str,
        definition_id: str | None = None,
        version: int = 1,
        created_at: str | None = None,
    ) -> dict[str, Any]:
        title = str(payload.get("title") or "Custom challenge").strip()
        duration_days = int(payload.get("duration_days", 2))
        grace_seconds = int(payload.get("grace_seconds", 10))
        if not title:
            raise ValueError("challenge title is required")
        if not 1 <= duration_days <= 365:
            raise ValueError("duration_days must be between 1 and 365")
        if not 0 <= grace_seconds <= 300:
            raise ValueError("grace_seconds must be between 0 and 300")
        constraints = self._normalized_constraints(list(payload.get("constraints") or []))
        return {
            "definition_id": definition_id or new_id("challenge_definition"),
            "schema_version": 2,
            "version": version,
            "title": title,
            "description": str(payload.get("description") or ""),
            "duration_days": duration_days,
            "grace_seconds": grace_seconds,
            "constraints": constraints,
            "reward": {
                "kind": "random_card",
                "provider_id": self.catalog.provider_id,
                "rarity": str(
                    (payload.get("reward") or {}).get("rarity")
                    or payload.get("reward_rarity")
                    or "rare"
                ).lower(),
            },
            "created_at": created_at or now,
            "updated_at": now,
            "archived": False,
        }

    @staticmethod
    def _normalized_constraints(
        raw_constraints: list[dict[str, Any]],
    ) -> list[dict[str, Any]]:
        if not raw_constraints:
            raise ValueError("at least one challenge constraint is required")
        constraints: list[dict[str, Any]] = []
        for index, raw in enumerate(raw_constraints):
            match = dict(raw.get("match") or {})
            categories = sorted(
                {
                    str(value).strip().lower()
                    for value in match.get("categories") or []
                    if str(value).strip()
                }
            )
            terms = sorted(
                {
                    str(value).strip().lower()
                    for value in match.get("terms") or []
                    if str(value).strip()
                }
            )
            bundle_ids = sorted(
                {
                    str(value).strip().lower()
                    for value in match.get("bundle_ids") or []
                    if str(value).strip()
                }
            )
            phone_selection = bool(match.get("phone_selection", False))
            if not categories and not terms and not bundle_ids and not phone_selection:
                raise ValueError("each constraint needs a category, term, or bundle ID")
            maximum = int(raw.get("max_seconds", 0))
            if maximum < 0:
                raise ValueError("constraint max_seconds cannot be negative")
            constraints.append(
                {
                    "constraint_id": str(
                        raw.get("constraint_id") or f"constraint.{index + 1}"
                    ),
                    "kind": "usage_limit",
                    "label": str(raw.get("label") or "Usage limit"),
                    "match": {
                        "categories": categories,
                        "terms": terms,
                        "bundle_ids": bundle_ids,
                        "phone_selection": phone_selection,
                    },
                    "max_seconds": maximum,
                }
            )
        return constraints

    @staticmethod
    def _constraint_matches(
        constraint: dict[str, Any], payload: dict[str, Any], category: str
    ) -> bool:
        match = dict(constraint.get("match") or {})
        categories = {str(value).lower() for value in match.get("categories") or []}
        bundles = {str(value).lower() for value in match.get("bundle_ids") or []}
        terms = {str(value).lower() for value in match.get("terms") or []}
        haystack = " ".join(
            str(payload.get(key) or "")
            for key in ("bundle_id", "app_name", "activity", "title", "url", "detail")
        ).lower()
        return (
            category.lower() in categories
            or str(payload.get("bundle_id") or "").lower() in bundles
            or any(term in haystack for term in terms)
        )

    def _migrate_legacy_state(self) -> None:
        if int(self.store.get_state("challenge_system_version", 0)) >= 2:
            return
        legacy = list(self.store.get_state("challenges", []))
        definitions = self._definitions()
        runs = self._runs()
        for old in legacy:
            old_id = str(old.get("challenge_id") or new_id("legacy_challenge"))
            definition_id = f"challenge_definition.migrated.{old_id}"
            constraints = self._normalized_constraints(
                list(old.get("constraints") or [])
            )
            definition = {
                "definition_id": definition_id,
                "schema_version": 2,
                "version": 1,
                "title": str(old.get("title") or "Migrated challenge"),
                "description": "Migrated from the original single-challenge system.",
                "duration_days": int(old.get("duration_days", 2)),
                "grace_seconds": int(old.get("grace_seconds", 10)),
                "constraints": constraints,
                "reward": deepcopy(old.get("reward") or {}),
                "created_at": str(old.get("started_at") or utc_now()),
                "updated_at": utc_now(),
                "archived": False,
            }
            if not any(item["definition_id"] == definition_id for item in definitions):
                definitions.append(definition)
            run = {
                **deepcopy(old),
                "run_id": old_id,
                "definition_id": definition_id,
                "definition_version": 1,
                "schema_version": 2,
                "definition_snapshot": deepcopy(definition),
            }
            run.pop("challenge_id", None)
            if not any(item["run_id"] == old_id for item in runs):
                runs.append(run)
        self.store.set_state("challenge_definitions", definitions)
        self.store.set_state("challenge_runs", runs)
        self.store.set_state("challenge_system_version", 2)

    def _definitions(self) -> list[dict[str, Any]]:
        return list(self.store.get_state("challenge_definitions", []))

    def _runs(self) -> list[dict[str, Any]]:
        return list(self.store.get_state("challenge_runs", []))

    @staticmethod
    def _elapsed(start: str, end: str) -> int:
        return max(0, int((parse_time(end) - parse_time(start)).total_seconds()))
