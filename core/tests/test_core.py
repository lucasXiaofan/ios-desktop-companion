from __future__ import annotations

import tempfile
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

from companion.challenges import ChallengeService
from companion.engine import CompanionEngine


ROOT = Path(__file__).resolve().parents[2]


class CompanionCoreTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.engine = CompanionEngine.from_paths(
            Path(self.temp.name) / "test.sqlite3",
            ROOT / "configs" / "rules.sts2.json",
            ROOT / "providers" / "slay-the-spire-2" / "provider.json",
        )

    def tearDown(self) -> None:
        self.engine.store.close()
        self.temp.cleanup()

    def request(self, command: str, payload: dict | None = None) -> dict:
        response = self.engine.handle(
            {"id": "test", "type": command, "payload": payload or {}}
        )
        self.assertTrue(response["ok"], response)
        return response

    def complete_focus(self, index: int) -> dict:
        start = datetime(2026, 7, 30, 8, index, tzinfo=UTC)
        self.request(
            "focus.start",
            {
                "duration_seconds": 60,
                "started_at": start.isoformat(),
                "task_id": "task_test",
            },
        )
        return self.request(
            "focus.stop",
            {"ended_at": (start + timedelta(seconds=60)).isoformat()},
        )

    def test_four_focus_blocks_issue_one_draft(self) -> None:
        for index in range(4):
            result = self.complete_focus(index)
        grants = result["result"]["grants"]
        self.assertTrue(
            any(item["item_id"] == "draft.ironclad.common" for item in grants)
        )
        self.assertEqual(
            self.engine.store.balance("companion.core", "forge_point"), 0
        )

    def test_progress_exposes_executable_rule_details(self) -> None:
        start = datetime(2026, 7, 30, tzinfo=UTC)
        progress = self.request(
            "progress.summary",
            {
                "days": [
                    {
                        "date": "2026-07-30",
                        "start": start.isoformat(),
                        "end": (start + timedelta(days=1)).isoformat(),
                        "is_today": True,
                    }
                ],
                "now": (start + timedelta(hours=12)).isoformat(),
            },
        )["result"]

        policies = progress["policies"]
        self.assertEqual(
            policies["streak"]["rule_id"], "streak.focus_quality"
        )
        self.assertGreater(len(policies["streak"]["execution"]), 0)
        self.assertGreater(len(policies["penalty"]["audit_events"]), 0)
        self.assertEqual(policies["focus_reward"]["points_per_draft"], 4)
        self.assertEqual(policies["focus_reward"]["point_balance"], 0)
        self.assertIn("states", policies["condition_model"])
        streak_conditions = {
            item["condition_id"]: item
            for item in policies["streak"]["condition_results"]
        }
        self.assertEqual(
            streak_conditions["daily.focus_seconds"]["status"], "fail"
        )
        self.assertEqual(
            streak_conditions["daily.violations"]["status"], "pass"
        )
        reward_conditions = {
            item["condition_id"]: item
            for item in policies["focus_reward"]["condition_results"]
        }
        self.assertEqual(
            reward_conditions["focus.planned_completed"]["status"], "waiting"
        )

    def test_daily_work_streak_unlocks_cards_once(self) -> None:
        base = datetime(2026, 7, 27, tzinfo=UTC)

        def days_payload(count: int) -> list[dict]:
            return [
                {
                    "date": (base + timedelta(days=index)).date().isoformat(),
                    "start": (base + timedelta(days=index)).isoformat(),
                    "end": (base + timedelta(days=index + 1)).isoformat(),
                    "is_today": index == count - 1,
                }
                for index in range(count)
            ]

        def work_two_hours(index: int) -> None:
            start = base + timedelta(days=index, hours=9)
            self.request(
                "focus.start",
                {
                    "duration_seconds": 7200,
                    "started_at": start.isoformat(),
                },
            )
            self.request(
                "focus.stop",
                {"ended_at": (start + timedelta(hours=2)).isoformat()},
            )

        work_two_hours(0)
        work_two_hours(1)
        progress = self.request(
            "progress.summary",
            {
                "days": days_payload(3),
                "now": (base + timedelta(days=2, hours=12)).isoformat(),
            },
        )
        cards = {
            card["item_id"]: card for card in progress["result"]["cards"]
        }
        all_cards = progress["result"]["all_cards"]
        self.assertGreater(len(all_cards), len(cards))
        self.assertEqual(all_cards[0]["display_name"], "Anger")
        self.assertFalse(all_cards[0]["collected"])
        self.assertTrue(cards["card.ironclad.twin_strike"]["unlocked"])
        self.assertFalse(cards["card.ironclad.sword_boomerang"]["unlocked"])
        self.assertEqual(
            self.engine.store.balance(
                "game.slay-the-spire-2",
                "card.ironclad.twin_strike",
            ),
            1,
        )

        self.request(
            "progress.summary",
            {
                "days": days_payload(3),
                "now": (base + timedelta(days=2, hours=12)).isoformat(),
            },
        )
        self.assertEqual(
            self.engine.store.balance(
                "game.slay-the-spire-2",
                "card.ironclad.twin_strike",
            ),
            1,
        )

        work_two_hours(2)
        progress = self.request(
            "progress.summary",
            {
                "days": days_payload(4),
                "now": (base + timedelta(days=3, hours=12)).isoformat(),
            },
        )["result"]
        cards = {card["item_id"]: card for card in progress["cards"]}
        self.assertTrue(cards["card.ironclad.sword_boomerang"]["unlocked"])
        self.assertEqual(progress["best_streak"], 3)
        self.assertEqual(
            self.engine.store.balance(
                "game.slay-the-spire-2",
                "card.ironclad.sword_boomerang",
            ),
            1,
        )

    def test_draft_candidates_are_deterministic(self) -> None:
        for index in range(4):
            result = self.complete_focus(index)
        draft = next(
            item
            for item in result["result"]["grants"]
            if item["item_id"] == "draft.ironclad.common"
        )
        first = self.request("reward.draft", {"grant_id": draft["id"]})
        second = self.request("reward.draft", {"grant_id": draft["id"]})
        self.assertEqual(first["result"], second["result"])
        self.assertEqual(len(first["result"]["candidates"]), 3)

    def test_redeemed_card_exports_as_generic_loadout(self) -> None:
        for index in range(4):
            result = self.complete_focus(index)
        draft = next(
            item
            for item in result["result"]["grants"]
            if item["item_id"] == "draft.ironclad.common"
        )
        candidates = self.request(
            "reward.draft", {"grant_id": draft["id"]}
        )["result"]["candidates"]
        selected = candidates[0]
        self.request(
            "reward.redeem",
            {"grant_id": draft["id"], "item_id": selected["item_id"]},
        )
        loadout = self.request(
            "export.loadout",
            {
                "profile": "ironclad",
                "selections": [
                    {
                        "slot_id": "starter.strike.0",
                        "item_id": selected["item_id"],
                    }
                ],
            },
        )["result"]
        self.assertEqual(loadout["protocol"], "desktop-companion.game-loadout")
        self.assertEqual(loadout["selections"][0]["external_id"], selected["external_id"])
        self.assertEqual(
            loadout["selections"][0]["metadata"]["replaces_external_id"], "Strike"
        )
        self.assertEqual(loadout["mandatory_items"], [])

    def test_active_curse_is_mandatory_in_exported_loadout(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        self.request(
            "focus.start",
            {"duration_seconds": 1500, "started_at": start.isoformat()},
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": start.isoformat(),
            },
        )
        violation = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=30)).isoformat(),
            },
        )["result"]["violation_grant"]

        loadout = self.request(
            "export.loadout",
            {"profile": "ironclad", "selections": []},
        )["result"]
        self.assertEqual(len(loadout["mandatory_items"]), 1)
        mandatory = loadout["mandatory_items"][0]
        self.assertEqual(mandatory["item_id"], violation["item_id"])
        self.assertEqual(mandatory["quantity"], 1)
        self.assertEqual(
            mandatory["metadata"]["application"], "add-to-starting-deck"
        )

    def test_sustained_restricted_activity_issues_one_curse(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        self.request(
            "focus.start",
            {"duration_seconds": 1500, "started_at": start.isoformat()},
        )
        warning = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": start.isoformat(),
            },
        )
        self.assertTrue(
            any(
                "30s" in effect.get("title", "")
                for effect in warning["effects"]
                if effect["type"] == "notification"
            )
        )
        ten_second_warning = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=20)).isoformat(),
            },
        )
        self.assertTrue(
            any(
                "10s" in effect.get("title", "")
                for effect in ten_second_warning["effects"]
                if effect["type"] == "notification"
            )
        )
        response = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=30)).isoformat(),
            },
        )
        curse_pool = set(
            self.engine.rules.rule_of_type("penalty")["outcome"]["pool"]
        )
        self.assertIn(
            response["result"]["violation_grant"]["item_id"], curse_pool
        )
        again = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=40)).isoformat(),
            },
        )
        self.assertIsNone(again["result"]["violation_grant"])

    def test_two_clean_pomodoros_clear_one_curse(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        self.request(
            "focus.start",
            {"duration_seconds": 1500, "started_at": start.isoformat()},
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": start.isoformat(),
            },
        )
        violation = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=30)).isoformat(),
            },
        )["result"]["violation_grant"]
        curse_id = violation["item_id"]
        self.request(
            "focus.stop",
            {"ended_at": (start + timedelta(seconds=31)).isoformat()},
        )

        for index in range(2):
            clean_start = start + timedelta(hours=index + 1)
            self.request(
                "focus.start",
                {
                    "duration_seconds": 1500,
                    "started_at": clean_start.isoformat(),
                },
            )
            result = self.request(
                "focus.stop",
                {
                    "ended_at": (
                        clean_start + timedelta(seconds=1500)
                    ).isoformat()
                },
            )["result"]

        self.assertEqual(
            self.engine.store.balance("game.slay-the-spire-2", curse_id), 0
        )
        self.assertEqual(result["curse_recovery"]["cleared_item_id"], curse_id)
        self.assertEqual(self.engine.store.event_count("curse.cleared"), 1)

    def test_streak_day_requires_zero_issued_violations(self) -> None:
        day = datetime(2026, 7, 30, tzinfo=UTC)
        start = day + timedelta(hours=8)
        self.request(
            "focus.start",
            {"duration_seconds": 7200, "started_at": start.isoformat()},
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": start.isoformat(),
            },
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "YouTube",
                "observed_at": (start + timedelta(seconds=30)).isoformat(),
            },
        )
        self.request(
            "focus.stop",
            {"ended_at": (start + timedelta(hours=2)).isoformat()},
        )
        result = self.request(
            "progress.summary",
            {
                "days": [
                    {
                        "date": "2026-07-30",
                        "start": day.isoformat(),
                        "end": (day + timedelta(days=1)).isoformat(),
                        "is_today": True,
                    }
                ],
                "now": (day + timedelta(hours=12)).isoformat(),
            },
        )["result"]
        self.assertEqual(result["days"][0]["seconds"], 7200)
        self.assertEqual(result["days"][0]["violations"], 1)
        self.assertFalse(result["days"][0]["qualified"])
        self.assertEqual(result["current_streak"], 0)

    def test_youtube_url_is_restricted_when_browser_title_is_generic(self) -> None:
        self.request(
            "focus.start",
            {"duration_seconds": 1500, "started_at": "2026-07-30T12:00:00Z"},
        )
        response = self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "app_name": "Google Chrome",
                "title": "Google Chrome",
                "url": "https://www.youtube.com/watch?v=example",
                "activity": "Chrome · YouTube",
                "observed_at": "2026-07-30T12:00:01Z",
            },
        )
        self.assertEqual(response["result"]["category"], "video")
        self.assertEqual(response["result"]["mode"], "violation")
        self.assertIn(
            {"type": "sprite.state", "state": "warn"},
            response["effects"],
        )

    def test_challenge_runs_without_focus_and_allows_ten_second_grace(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        started = self.request(
            "challenge.start",
            {
                "title": "Two days offline fun",
                "duration_days": 2,
                "grace_seconds": 10,
                "started_at": start.isoformat(),
                "constraints": [
                    {
                        "constraint_id": "no_video_or_games",
                        "label": "YouTube, Bilibili, or games",
                        "match": {
                            "categories": ["game"],
                            "terms": ["youtube", "bilibili"],
                        },
                        "max_seconds": 0,
                    }
                ],
            },
        )["result"]["challenge"]
        self.assertEqual(started["schema_version"], 2)
        self.assertEqual(started["status"], "active")

        for seconds in (0, 10):
            observed = self.request(
                "activity.observe",
                {
                    "bundle_id": "com.apple.Safari",
                    "url": "https://youtube.com/watch?v=test",
                    "observed_at": (start + timedelta(seconds=seconds)).isoformat(),
                },
            )
        self.assertEqual(observed["result"]["challenges"][-1]["status"], "active")

        left = self.request(
            "activity.observe",
            {
                "bundle_id": "com.apple.Terminal",
                "observed_at": (start + timedelta(seconds=10)).isoformat(),
            },
        )
        constraint = left["result"]["challenges"][-1]["constraints"][0]
        self.assertEqual(constraint["continuous_seconds"], 0)
        self.assertEqual(constraint["usage_seconds"], 0)

    def test_challenge_fails_after_grace_and_matches_game_category(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        self.request(
            "challenge.start",
            {
                "duration_days": 2,
                "grace_seconds": 10,
                "started_at": start.isoformat(),
                "constraints": [
                    {
                        "label": "Games",
                        "match": {"categories": ["game"]},
                        "max_seconds": 0,
                    }
                ],
            },
        )
        for seconds in (0, 6, 11):
            result = self.request(
                "activity.observe",
                {
                    "bundle_id": "com.valvesoftware.steam",
                    "observed_at": (start + timedelta(seconds=seconds)).isoformat(),
                },
            )
        self.assertEqual(result["result"]["challenges"][-1]["status"], "failed")
        self.assertEqual(self.engine.store.event_count("challenge.failed"), 1)

    def test_completed_challenge_grants_one_rare_card(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)
        self.request(
            "challenge.start",
            {
                "duration_days": 2,
                "started_at": start.isoformat(),
                "constraints": [
                    {
                        "label": "Video",
                        "match": {"terms": ["youtube"]},
                        "max_seconds": 0,
                    }
                ],
            },
        )
        challenge = self.request(
            "challenge.status",
            {"now": (start + timedelta(days=2)).isoformat()},
        )["result"]["challenges"][-1]
        self.assertEqual(challenge["status"], "completed")
        self.assertEqual(challenge["reward_item"]["rarity"], "rare")
        self.assertEqual(
            self.engine.store.balance(
                "game.slay-the-spire-2", challenge["reward_item"]["item_id"]
            ),
            1,
        )

    def test_multiple_saved_challenge_items_can_run_together(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)

        def create(title: str, match: dict) -> str:
            return self.request(
                "challenge.create",
                {
                    "title": title,
                    "duration_days": 2,
                    "grace_seconds": 10,
                    "constraints": [
                        {"label": title, "match": match, "max_seconds": 0}
                    ],
                },
            )["result"]["definition"]["definition_id"]

        games = create("No games", {"categories": ["game"]})
        video = create("No YouTube", {"terms": ["youtube"]})
        first = self.request(
            "challenge.start",
            {"definition_id": games, "started_at": start.isoformat()},
        )["result"]["run"]
        second = self.request(
            "challenge.start",
            {"definition_id": video, "started_at": start.isoformat()},
        )["result"]["run"]
        self.assertNotEqual(first["run_id"], second["run_id"])

        status = self.request("challenge.status", {"now": start.isoformat()})[
            "result"
        ]
        self.assertEqual(len(status["challenge_definitions"]), 2)
        self.assertEqual(
            len([run for run in status["challenge_runs"] if run["status"] == "active"]),
            2,
        )
        self.assertGreaterEqual(len(status["challenge_log"]), 4)

    def test_phone_threshold_fails_only_phone_enabled_challenge_runs(self) -> None:
        start = datetime(2026, 7, 30, 9, 0, tzinfo=UTC)

        def create(title: str, phone: bool) -> str:
            return self.request(
                "challenge.create",
                {
                    "title": title,
                    "duration_days": 2,
                    "constraints": [
                        {
                            "label": "Selected phone apps",
                            "match": {
                                "categories": ["social"] if not phone else [],
                                "phone_selection": phone,
                            },
                            "max_seconds": 0,
                        }
                    ],
                },
            )["result"]["definition"]["definition_id"]

        phone_id = create("No selected phone apps", True)
        desktop_id = create("No desktop social apps", False)
        for definition_id in (phone_id, desktop_id):
            self.request(
                "challenge.start",
                {"definition_id": definition_id, "started_at": start.isoformat()},
            )
        self.request(
            "event.ingest",
            {
                "id": "phone-threshold-1",
                "kind": "screen_time.challenge_limit_reached",
                "occurred_at": (start + timedelta(minutes=3)).isoformat(),
                "payload": {
                    "duration_seconds": "180",
                    "privacy_scope": "opaque_user_selection",
                },
            },
        )
        runs = self.request(
            "challenge.status", {"now": (start + timedelta(minutes=4)).isoformat()}
        )["result"]["challenge_runs"]
        statuses = {run["definition_id"]: run["status"] for run in runs}
        self.assertEqual(statuses[phone_id], "failed")
        self.assertEqual(statuses[desktop_id], "active")
        failure = self.engine.store.list_events(["challenge.failed"])[-1]
        self.assertEqual(failure["payload"]["source"], "phone")

    def test_definition_updates_do_not_rewrite_existing_run_snapshot(self) -> None:
        created = self.request(
            "challenge.create",
            {
                "title": "No games",
                "duration_days": 2,
                "constraints": [
                    {"label": "Games", "match": {"categories": ["game"]}}
                ],
            },
        )["result"]["definition"]
        run = self.request(
            "challenge.start", {"definition_id": created["definition_id"]}
        )["result"]["run"]
        updated = self.request(
            "challenge.update",
            {
                "definition_id": created["definition_id"],
                "title": "No games for a week",
                "duration_days": 7,
            },
        )["result"]["definition"]
        self.assertEqual(updated["version"], 2)
        self.assertEqual(run["definition_snapshot"]["duration_days"], 2)
        self.assertEqual(run["title"], "No games")

    def test_legacy_challenge_is_migrated_into_definition_and_run(self) -> None:
        legacy = {
            "challenge_id": "challenge_old",
            "schema_version": 1,
            "title": "Old challenge",
            "status": "active",
            "duration_days": 2,
            "grace_seconds": 10,
            "started_at": "2026-07-30T09:00:00Z",
            "ends_at": "2026-08-01T09:00:00Z",
            "constraints": [
                {
                    "constraint_id": "old.games",
                    "kind": "usage_limit",
                    "label": "Games",
                    "match": {"categories": ["game"]},
                    "max_seconds": 0,
                    "usage_seconds": 0,
                    "continuous_seconds": 0,
                }
            ],
            "reward": {
                "kind": "random_card",
                "provider_id": "game.slay-the-spire-2",
                "rarity": "rare",
            },
        }
        self.engine.store.set_state("challenge_system_version", 0)
        self.engine.store.set_state("challenge_definitions", [])
        self.engine.store.set_state("challenge_runs", [])
        self.engine.store.set_state("challenges", [legacy])
        service = ChallengeService(self.engine.store, self.engine.catalog)
        snapshot = service.snapshot()
        self.assertEqual(snapshot["challenge_system_version"], 2)
        self.assertEqual(snapshot["challenge_definitions"][0]["title"], "Old challenge")
        self.assertEqual(snapshot["challenge_runs"][0]["run_id"], "challenge_old")

    def test_markdown_contract_preserves_other_text(self) -> None:
        original = "# Today\n\n- [ ] Draft architecture\n\nKeep this.\n"
        attached = self.request(
            "markdown.attach", {"markdown": original, "line_index": 2}
        )["result"]
        updated = self.request(
            "markdown.add_time",
            {
                "markdown": attached["markdown"],
                "task_id": attached["task_id"],
                "seconds": 1500,
            },
        )["result"]["markdown"]
        self.assertIn("spent=25m", updated)
        self.assertIn("Keep this.", updated)

    def test_inventory_export_is_provider_scoped(self) -> None:
        for index in range(4):
            self.complete_focus(index)
        exported = self.request(
            "export.inventory", {"provider_id": "game.slay-the-spire-2"}
        )["result"]
        self.assertEqual(
            exported["protocol"], "desktop-companion.reward-inventory"
        )
        self.assertTrue(
            all(
                grant["provider_id"] == "game.slay-the-spire-2"
                for grant in exported["grants"]
            )
        )

    def test_phone_events_deduplicate_by_id(self) -> None:
        payload = {
            "id": "phone-event-1",
            "kind": "screen_time.limit_reached",
            "occurred_at": "2026-07-30T16:00:00Z",
            "payload": {"limit_minutes": "30"},
        }
        self.request("event.ingest", payload)
        self.request("event.ingest", payload)
        self.assertEqual(
            self.engine.store.event_count("screen_time.limit_reached"), 1
        )

    def test_phone_limit_during_focus_issues_curse(self) -> None:
        start = datetime(2026, 7, 30, 16, 0, tzinfo=UTC)
        self.request(
            "focus.start",
            {"duration_seconds": 1500, "started_at": start.isoformat()},
        )
        warning = self.request(
            "event.ingest",
            {
                "id": "phone-warning",
                "kind": "screen_time.threshold_warning",
                "occurred_at": (start + timedelta(seconds=20)).isoformat(),
                "payload": {"remaining_seconds": "10"},
            },
        )
        self.assertTrue(
            any(effect["type"] == "notification" for effect in warning["effects"])
        )
        reached = self.request(
            "event.ingest",
            {
                "id": "phone-limit",
                "kind": "screen_time.limit_reached",
                "occurred_at": (start + timedelta(seconds=30)).isoformat(),
                "payload": {"category": "phone_restricted"},
            },
        )
        self.assertEqual(
            reached["result"]["violation_grant"]["item_type"], "curse"
        )

    def test_focus_summary_includes_finished_and_active_time(self) -> None:
        day_start = datetime(2026, 7, 30, 0, 0, tzinfo=UTC)
        first = day_start + timedelta(hours=8)
        self.request(
            "focus.start",
            {"duration_seconds": 60, "started_at": first.isoformat()},
        )
        self.request(
            "focus.stop",
            {"ended_at": (first + timedelta(seconds=60)).isoformat()},
        )

        second = day_start + timedelta(hours=9)
        self.request(
            "focus.start",
            {"duration_seconds": 600, "started_at": second.isoformat()},
        )
        summary = self.request(
            "focus.summary",
            {
                "day_start": day_start.isoformat(),
                "day_end": (day_start + timedelta(days=1)).isoformat(),
                "now": (second + timedelta(seconds=20)).isoformat(),
            },
        )["result"]
        self.assertEqual(summary["ended_seconds"], 60)
        self.assertEqual(summary["active_seconds"], 20)
        self.assertEqual(summary["today_seconds"], 80)

    def test_focus_can_switch_tasks_without_stopping_timer(self) -> None:
        start = datetime(2026, 7, 30, 10, 0, tzinfo=UTC)
        self.request(
            "focus.start",
            {
                "duration_seconds": 60,
                "started_at": start.isoformat(),
                "task_id": "task_a",
                "task_path": "todo.md",
                "task_title": "First task",
                "task_line_index": 1,
            },
        )
        switched = self.request(
            "focus.task",
            {
                "changed_at": (start + timedelta(seconds=20)).isoformat(),
                "task_id": "task_b",
                "task_path": "todo.md",
                "task_title": "Second task",
                "task_line_index": 2,
            },
        )
        self.assertTrue(switched["result"]["changed"])
        self.request(
            "focus.task",
            {"changed_at": (start + timedelta(seconds=50)).isoformat()},
        )
        result = self.request(
            "focus.stop",
            {"ended_at": (start + timedelta(seconds=60)).isoformat()},
        )["result"]
        self.assertTrue(result["completed"])
        self.assertEqual(
            result["task_times"],
            [
                {
                    "task_id": "task_a",
                    "task_path": "todo.md",
                    "task_title": "First task",
                    "task_line_index": 1,
                    "seconds": 20,
                },
                {
                    "task_id": "task_b",
                    "task_path": "todo.md",
                    "task_title": "Second task",
                    "task_line_index": 2,
                    "seconds": 30,
                },
            ],
        )

    def test_workspace_scan_supports_todo_and_dataview_subset(self) -> None:
        documents = [
            {
                "path": "Dashboard.md",
                "modified_at": "2026-07-30T10:00:00Z",
                "is_task_query": True,
                "markdown": """```dataview
TASK
WHERE !completed
WHERE contains(text, "(@2026-")
WHERE !startswith(file.path, "FLOW/mdp/trajectories/TODOs")
```
""",
            },
            {
                "path": "TODO/Now.md",
                "modified_at": "2026-07-30T09:00:00Z",
                "markdown": "- [ ] Direct task\n",
            },
            {
                "path": "Projects/Alpha.md",
                "modified_at": "2026-07-30T08:00:00Z",
                "markdown": "- [ ] Recent queried task (@2026-07-30)\n",
            },
            {
                "path": "Projects/Beta.md",
                "modified_at": "2026-07-29T08:00:00Z",
                "markdown": "- [ ] Earlier queried task (@2026-07-29)\n",
            },
            {
                "path": "FLOW/mdp/trajectories/TODOs/Old.md",
                "modified_at": "2026-07-30T11:00:00Z",
                "markdown": "- [ ] Excluded task (@2026-07-31)\n",
            },
        ]
        tasks = self.request(
            "markdown.scan", {"documents": documents, "limit": 10}
        )["result"]["tasks"]
        self.assertEqual(
            [task["title"] for task in tasks],
            [
                "Recent queried task (@2026-07-30)",
                "Earlier queried task (@2026-07-29)",
            ],
        )
        self.assertEqual(tasks[0]["due_date"], "2026-07-30")
        ascending = self.request(
            "markdown.scan",
            {
                "documents": documents,
                "limit": 10,
                "sort": "due_asc",
            },
        )["result"]["tasks"]
        self.assertEqual(
            [task["due_date"] for task in ascending],
            ["2026-07-29", "2026-07-30"],
        )

        attached = self.request(
            "markdown.attach",
            {"markdown": documents[1]["markdown"], "line_index": 0},
        )["result"]
        completed = self.request(
            "markdown.complete",
            {
                "markdown": attached["markdown"],
                "task_id": attached["task_id"],
            },
        )["result"]["markdown"]
        self.assertIn("- [x] Direct task", completed)

        direct = self.request(
            "markdown.scan",
            {
                "documents": [documents[1]],
                "limit": 10,
            },
        )["result"]["tasks"]
        self.assertEqual(direct[0]["title"], "Direct task")

    def test_daily_report_separates_work_rest_and_violation(self) -> None:
        start = datetime(2026, 7, 30, 8, 0, tzinfo=UTC)
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.microsoft.VSCode",
                "app_name": "Visual Studio Code",
                "activity": "VSCode",
                "detail": "main.py — companion",
                "observed_at": start.isoformat(),
            },
        )
        self.request(
            "focus.start",
            {
                "duration_seconds": 100,
                "started_at": (start + timedelta(seconds=10)).isoformat(),
            },
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "Example - YouTube",
                "app_name": "Google Chrome",
                "activity": "Chrome · YouTube",
                "detail": "Example",
                "observed_at": (start + timedelta(seconds=30)).isoformat(),
            },
        )
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.google.Chrome",
                "title": "Example - YouTube",
                "app_name": "Google Chrome",
                "activity": "Chrome · YouTube",
                "detail": "Example",
                "observed_at": (start + timedelta(seconds=50)).isoformat(),
            },
        )
        self.request(
            "focus.stop",
            {"ended_at": (start + timedelta(seconds=60)).isoformat()},
        )
        report = self.request(
            "daily.report",
            {
                "day_start": start.replace(hour=0).isoformat(),
                "day_end": (start.replace(hour=0) + timedelta(days=1)).isoformat(),
                "now": (start + timedelta(seconds=70)).isoformat(),
            },
        )["result"]
        self.assertEqual(report["totals"], {"work": 30, "rest": 10, "violation": 30})
        self.assertIn("Chrome · YouTube", report["report_markdown"])
        self.assertIn("main.py — companion", report["log_markdown"])

    def test_activity_log_tracks_selected_and_completed_tasks(self) -> None:
        start = datetime(2026, 7, 30, 12, 0, tzinfo=UTC)
        first = {
            "task_id": "task_a",
            "task_title": "Write the task logger",
            "task_path": "todo.md",
        }
        second = {
            "task_id": "task_b",
            "task_title": "Test the task logger",
            "task_path": "todo.md",
        }
        self.request("task.select", {**first, "changed_at": start.isoformat()})
        self.request(
            "activity.observe",
            {
                "bundle_id": "com.microsoft.VSCode",
                "activity": "VSCode",
                "observed_at": start.isoformat(),
            },
        )
        self.request(
            "focus.start",
            {
                **first,
                "duration_seconds": 1500,
                "started_at": (start + timedelta(seconds=5)).isoformat(),
            },
        )
        self.request(
            "task.select",
            {
                **second,
                "changed_at": (start + timedelta(seconds=10)).isoformat(),
            },
        )
        self.request(
            "task.complete",
            {
                **second,
                "completed_at": (start + timedelta(seconds=20)).isoformat(),
            },
        )
        report = self.request(
            "daily.report",
            {
                "day_start": start.replace(hour=0).isoformat(),
                "day_end": (start.replace(hour=0) + timedelta(days=1)).isoformat(),
                "now": (start + timedelta(seconds=25)).isoformat(),
            },
        )["result"]
        self.assertEqual(
            [row["task_title"] for row in report["rows"]],
            ["", "Write the task logger", "Test the task logger", ""],
        )
        self.assertEqual(
            report["task_completions"][0]["task_title"],
            "Test the task logger",
        )
        self.assertIn("| Detail | Task | Duration |", report["log_markdown"])
        self.assertIn("## Completed tasks", report["log_markdown"])
        self.assertIn("Test the task logger", report["log_markdown"])


if __name__ == "__main__":
    unittest.main()
