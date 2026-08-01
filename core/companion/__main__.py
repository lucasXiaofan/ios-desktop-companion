from __future__ import annotations

import json
import os
import sys
from pathlib import Path

from .engine import CompanionEngine


def repository_root() -> Path:
    override = os.environ.get("COMPANION_REPO_ROOT")
    if override:
        return Path(override).expanduser().resolve()
    return Path(__file__).resolve().parents[2]


def default_db_path() -> Path:
    override = os.environ.get("COMPANION_DB_PATH")
    if override:
        return Path(override).expanduser()
    return (
        Path.home()
        / "Library"
        / "Application Support"
        / "DesktopCompanion"
        / "companion.sqlite3"
    )


def main() -> int:
    root = repository_root()
    engine = CompanionEngine.from_paths(
        default_db_path(),
        root / "configs" / "rules.sts2.json",
        root / "providers" / "slay-the-spire-2" / "provider.json",
    )
    for line in sys.stdin:
        try:
            message = json.loads(line)
            response = engine.handle(message)
        except json.JSONDecodeError as error:
            response = {
                "id": None,
                "ok": False,
                "error": {"code": "invalid_json", "message": str(error)},
                "effects": [],
            }
        print(json.dumps(response, separators=(",", ":")), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
