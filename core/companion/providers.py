from __future__ import annotations

import hashlib
import json
import random
from pathlib import Path
from typing import Any


class ProviderCatalog:
    def __init__(self, manifest_path: str | Path):
        self.manifest_path = Path(manifest_path)
        self.manifest: dict[str, Any] = json.loads(
            self.manifest_path.read_text(encoding="utf-8")
        )
        if self.manifest.get("protocol") != "desktop-companion.reward-provider":
            raise ValueError("unsupported reward provider manifest")
        if self.manifest.get("version") != 1:
            raise ValueError("unsupported reward provider version")

    @property
    def provider_id(self) -> str:
        return str(self.manifest["provider_id"])

    def candidates(self, grant_id: str, draft_item_id: str) -> list[dict[str, Any]]:
        draft = next(
            (
                item
                for item in self.manifest["drafts"]
                if item["item_id"] == draft_item_id
            ),
            None,
        )
        if not draft:
            raise ValueError(f"unknown draft item: {draft_item_id}")
        eligible = [
            item
            for item in self.manifest["items"]
            if item["item_type"] == draft["select_item_type"]
            and item.get("rarity") == draft["rarity"]
            and "unlock" not in item.get("metadata", {})
        ]
        count = min(int(draft["choice_count"]), len(eligible))
        digest = hashlib.sha256(
            f"{self.provider_id}:{grant_id}:{draft_item_id}".encode()
        ).digest()
        rng = random.Random(int.from_bytes(digest[:8]))
        return rng.sample(eligible, count)

    def item(self, item_id: str) -> dict[str, Any]:
        item = next(
            (item for item in self.manifest["items"] if item["item_id"] == item_id),
            None,
        )
        if not item:
            raise ValueError(f"unknown provider item: {item_id}")
        return item

    def unlock_items(self) -> list[dict[str, Any]]:
        return [
            item
            for item in self.manifest["items"]
            if isinstance(item.get("metadata", {}).get("unlock"), dict)
        ]

    def card_items(self) -> list[dict[str, Any]]:
        return [
            item for item in self.manifest["items"] if item["item_type"] == "card"
        ]

    def card_items_of_rarity(self, rarity: str) -> list[dict[str, Any]]:
        return [
            item
            for item in self.card_items()
            if str(item.get("rarity") or "").lower() == rarity.lower()
        ]

    def curse_items(self) -> list[dict[str, Any]]:
        return [
            item for item in self.manifest["items"] if item["item_type"] == "curse"
        ]

    def profile(self, profile_id: str) -> dict[str, Any]:
        profile = next(
            (
                profile
                for profile in self.manifest.get("profiles", [])
                if profile["profile_id"] == profile_id
            ),
            None,
        )
        if not profile:
            raise ValueError(f"unknown provider profile: {profile_id}")
        return profile
