from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class RuleSet:
    provider_id: str
    focus_seconds_default: int
    focus_point_provider: str
    focus_point_item: str
    points_per_draft: int
    draft_item_id: str
    app_categories: dict[str, str]
    title_categories: dict[str, str]
    behavior_rules: tuple[dict[str, Any], ...]
    condition_model: dict[str, Any]
    focus_reward_conditions: tuple[dict[str, Any], ...]

    @classmethod
    def load(cls, path: str | Path) -> "RuleSet":
        raw: dict[str, Any] = json.loads(Path(path).read_text(encoding="utf-8"))
        behavior_rules = tuple(raw.get("behavior_rules") or [])
        rule_ids = [str(rule.get("rule_id") or "") for rule in behavior_rules]
        if not rule_ids or any(not rule_id for rule_id in rule_ids):
            raise ValueError("behavior rules require rule_id")
        if len(rule_ids) != len(set(rule_ids)):
            raise ValueError("behavior rule IDs must be unique")
        rules = cls(
            provider_id=raw["provider_id"],
            focus_seconds_default=int(raw["focus_seconds_default"]),
            focus_point_provider=raw["focus_reward"]["provider_id"],
            focus_point_item=raw["focus_reward"]["item_id"],
            points_per_draft=int(raw["draft_threshold"]["points"]),
            draft_item_id=raw["draft_threshold"]["item_id"],
            app_categories={
                key.lower(): value for key, value in raw["app_categories"].items()
            },
            title_categories={
                key.lower(): value for key, value in raw["title_categories"].items()
            },
            behavior_rules=behavior_rules,
            condition_model=dict(raw.get("condition_model") or {}),
            focus_reward_conditions=tuple(
                raw.get("focus_reward", {}).get("conditions") or []
            ),
        )
        for required_type in ("streak", "penalty", "recovery"):
            rules.rule_of_type(required_type)
        condition_ids = [
            str(condition.get("condition_id") or "")
            for rule in behavior_rules
            for condition in rule.get("conditions") or []
        ] + [
            str(condition.get("condition_id") or "")
            for condition in rules.focus_reward_conditions
        ]
        if any(not condition_id for condition_id in condition_ids):
            raise ValueError("conditions require condition_id")
        if len(condition_ids) != len(set(condition_ids)):
            raise ValueError("condition IDs must be unique")
        return rules

    def rule(self, rule_id: str) -> dict[str, Any]:
        rule = next(
            (rule for rule in self.behavior_rules if rule["rule_id"] == rule_id),
            None,
        )
        if not rule:
            raise ValueError(f"unknown behavior rule: {rule_id}")
        return rule

    def rule_of_type(self, rule_type: str) -> dict[str, Any]:
        rule = next(
            (
                rule
                for rule in self.behavior_rules
                if rule.get("rule_type") == rule_type
            ),
            None,
        )
        if not rule:
            raise ValueError(f"missing {rule_type} behavior rule")
        return rule

    @property
    def restricted_categories(self) -> frozenset[str]:
        trigger = self.rule_of_type("penalty").get("trigger") or {}
        return frozenset(str(value) for value in trigger.get("categories") or [])

    def classify(
        self,
        bundle_id: str,
        title: str | None = None,
        url: str | None = None,
    ) -> str:
        lowered_bundle = bundle_id.lower()
        context = " ".join(value for value in (title, url) if value).lower()
        if context:
            for needle, category in self.title_categories.items():
                if needle in context:
                    return category
        if lowered_bundle in self.app_categories:
            return self.app_categories[lowered_bundle]
        for candidate, category in self.app_categories.items():
            if candidate.endswith("*") and lowered_bundle.startswith(candidate[:-1]):
                return category
        return "unknown"
