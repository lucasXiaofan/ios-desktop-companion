#!/usr/bin/env python3
"""Initialize a portable Desktop Companion workspace folder."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

SCHEMA = "desktop-companion.workspace"
VERSION = 1
DEFAULT_QUERY = """# Companion tasks

```dataview
TASK
WHERE !completed
WHERE contains(text, "(@")
```
"""


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(
        description="Create companion.json, a task query, and the daily-log folder."
    )
    result.add_argument("folder", type=Path, help="Companion configuration folder")
    result.add_argument(
        "--project-root",
        type=Path,
        help="Markdown vault/project to scan (default: the companion folder)",
    )
    result.add_argument("--task-query", default="todo.md")
    result.add_argument("--daily-log-directory", default="Daily Log")
    result.add_argument("--task-limit", type=int, default=10)
    result.add_argument("--scan-limit", type=int, default=2000)
    result.add_argument(
        "--task-sort",
        choices=["due_desc", "due_asc"],
        default="due_desc",
    )
    result.add_argument("--log-interval-seconds", type=int, default=60)
    result.add_argument("--daily-report-hour", type=int, default=20)
    return result


def main() -> int:
    args = parser().parse_args()
    folder = args.folder.expanduser().resolve()
    project_root = (args.project_root or folder).expanduser().resolve()
    if not project_root.is_dir():
        raise SystemExit(f"Project root is not a directory: {project_root}")
    if not 1 <= args.task_limit <= 100:
        raise SystemExit("--task-limit must be between 1 and 100")
    if not 1 <= args.scan_limit <= 100_000:
        raise SystemExit("--scan-limit must be between 1 and 100000")
    if not 10 <= args.log_interval_seconds <= 86_400:
        raise SystemExit("--log-interval-seconds must be between 10 and 86400")
    if not 0 <= args.daily_report_hour <= 23:
        raise SystemExit("--daily-report-hour must be between 0 and 23")

    folder.mkdir(parents=True, exist_ok=True)
    manifest_path = folder / "companion.json"
    if manifest_path.exists():
        raise SystemExit(
            f"Refusing to overwrite existing manifest: {manifest_path}"
        )

    project_reference = os.path.relpath(project_root, start=folder)
    manifest = {
        "schema": SCHEMA,
        "version": VERSION,
        "project_root": project_reference,
        "task_query": args.task_query,
        "daily_log_directory": args.daily_log_directory,
        "activity_log_filename": "{date} Computer Usage.md",
        "daily_report_filename": "{date}.md",
        "task_limit": args.task_limit,
        "scan_limit": args.scan_limit,
        "task_sort": args.task_sort,
        "activity_log_interval_seconds": args.log_interval_seconds,
        "daily_report_hour": args.daily_report_hour,
    }
    manifest_path.write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )

    query_path = folder / args.task_query
    query_path.parent.mkdir(parents=True, exist_ok=True)
    if not query_path.exists():
        query_path.write_text(DEFAULT_QUERY, encoding="utf-8")
    (folder / args.daily_log_directory).mkdir(parents=True, exist_ok=True)

    print(f"Initialized companion folder: {folder}")
    print(f"Task project root: {project_root}")
    print(f"Manifest: {manifest_path}")
    print(f"Task query: {query_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
