from __future__ import annotations

import re
from datetime import datetime
from uuid import uuid4

MARKER = re.compile(
    r"<!--\s*companion:id=(?P<id>[A-Za-z0-9_-]+)\s+spent=(?P<minutes>\d+)m\s*-->"
)
TASK = re.compile(r"^\s*[-*+]\s+\[[ xX]\]\s+")
OPEN_TASK = re.compile(r"^(?P<prefix>\s*[-*+]\s+\[)\s(?P<suffix>\]\s+)(?P<body>.*)$")
DATAVIEW_BLOCK = re.compile(
    r"```dataview\s*\n(?P<query>.*?)```", re.IGNORECASE | re.DOTALL
)
CONTAINS_TEXT = re.compile(
    r"""contains\s*\(\s*text\s*,\s*["'](?P<value>.*?)["']\s*\)""",
    re.IGNORECASE,
)
EXCLUDED_PATH = re.compile(
    r"""!\s*startswith\s*\(\s*file\.path\s*,\s*["'](?P<value>.*?)["']\s*\)""",
    re.IGNORECASE,
)
FROM_FOLDER = re.compile(r"""^\s*FROM\s+["'](?P<value>.*?)["']\s*$""", re.MULTILINE)
TASK_DATE = re.compile(r"\(@(?P<date>\d{4}-\d{2}-\d{2})")


def attach_task(markdown: str, line_index: int, task_id: str | None = None) -> dict:
    lines = markdown.splitlines(keepends=True)
    if line_index < 0 or line_index >= len(lines):
        raise ValueError("line_index is outside the document")
    line = lines[line_index]
    if not TASK.match(line):
        raise ValueError("selected line is not a Markdown checkbox task")
    existing = MARKER.search(line)
    if existing:
        return {"markdown": markdown, "task_id": existing.group("id"), "changed": False}

    task_id = task_id or f"task_{uuid4()}"
    ending = ""
    body = line
    if line.endswith("\r\n"):
        body, ending = line[:-2], "\r\n"
    elif line.endswith("\n"):
        body, ending = line[:-1], "\n"
    lines[line_index] = f"{body} <!-- companion:id={task_id} spent=0m -->{ending}"
    return {"markdown": "".join(lines), "task_id": task_id, "changed": True}


def add_time(markdown: str, task_id: str, seconds: int) -> dict:
    if seconds < 0:
        raise ValueError("seconds must be non-negative")
    added_minutes = max(1, round(seconds / 60)) if seconds else 0
    changed = False

    def replace(match: re.Match[str]) -> str:
        nonlocal changed
        if match.group("id") != task_id:
            return match.group(0)
        changed = True
        total = int(match.group("minutes")) + added_minutes
        return f"<!-- companion:id={task_id} spent={total}m -->"

    updated = MARKER.sub(replace, markdown)
    if not changed:
        raise ValueError(f"task marker not found: {task_id}")
    return {
        "markdown": updated,
        "task_id": task_id,
        "added_minutes": added_minutes,
        "changed": True,
    }


def complete_task(
    markdown: str, task_id: str | None = None, line_index: int | None = None
) -> dict:
    """Mark exactly one open Markdown task complete.

    Stable companion IDs are preferred. ``line_index`` exists for an
    unmarked task selected from a fresh workspace scan.
    """

    lines = markdown.splitlines(keepends=True)
    target_index = line_index
    if task_id:
        target_index = next(
            (index for index, line in enumerate(lines) if _line_has_id(line, task_id)),
            None,
        )
    if target_index is None or target_index < 0 or target_index >= len(lines):
        raise ValueError("task not found")
    line = lines[target_index]
    match = OPEN_TASK.match(line.rstrip("\r\n"))
    if not match:
        raise ValueError("task is not an open Markdown checkbox")
    ending = "\r\n" if line.endswith("\r\n") else "\n" if line.endswith("\n") else ""
    lines[target_index] = (
        f"{match.group('prefix')}x{match.group('suffix')}{match.group('body')}{ending}"
    )
    return {
        "markdown": "".join(lines),
        "task_id": task_id,
        "line_index": target_index,
        "changed": True,
    }


def scan_workspace(
    documents: list[dict], limit: int = 10, sort_order: str = "due_desc"
) -> dict:
    """Find recent open tasks without requiring Obsidian or Dataview.

    Ordinary tasks are discovered in paths named TODO. A small, explicit
    Dataview TASK subset can additionally select tasks anywhere in the vault:
    FROM "folder", contains(text, "..."), and !startswith(file.path, "...").
    """

    if limit <= 0:
        raise ValueError("limit must be positive")
    if sort_order not in {"due_desc", "due_asc"}:
        raise ValueError("sort_order must be due_desc or due_asc")
    candidates: list[dict] = []
    queries: list[dict] = []
    has_primary_query = any(
        bool(document.get("is_task_query")) for document in documents
    )
    for document in documents:
        path = _normal_path(str(document.get("path", "")))
        markdown = str(document.get("markdown", ""))
        modified_at = str(document.get("modified_at", ""))
        if not has_primary_query or document.get("is_task_query"):
            for query_match in DATAVIEW_BLOCK.finditer(markdown):
                query = query_match.group("query")
                if re.search(r"^\s*TASK\b", query, re.IGNORECASE | re.MULTILINE):
                    queries.append(
                        {
                            "contains": [
                                match.group("value")
                                for match in CONTAINS_TEXT.finditer(query)
                            ],
                            "excluded_prefixes": [
                                _normal_path(match.group("value"))
                                for match in EXCLUDED_PATH.finditer(query)
                            ],
                            "folder": (
                                _normal_path(folder.group("value"))
                                if (folder := FROM_FOLDER.search(query))
                                else None
                            ),
                        }
                    )
        in_fence = False
        for line_index, line in enumerate(markdown.splitlines()):
            if line.lstrip().startswith("```"):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            task = OPEN_TASK.match(line)
            if not task:
                continue
            body = task.group("body")
            marker = MARKER.search(body)
            candidates.append(
                {
                    "path": path,
                    "line_index": line_index,
                    "title": _clean_title(body),
                    "task_id": marker.group("id") if marker else None,
                    "due_date": _task_due_date(body),
                    "modified_at": modified_at,
                }
            )

    selected: dict[tuple[str, int], dict] = {}
    globally_excluded = {
        prefix
        for query in queries
        for prefix in query["excluded_prefixes"]
    }
    for task in candidates:
        if not has_primary_query and _is_todo_path(task["path"]) and not any(
            task["path"].startswith(prefix) for prefix in globally_excluded
        ):
            selected[(task["path"], task["line_index"])] = task
        for query in queries:
            if _matches_query(task, query):
                selected[(task["path"], task["line_index"])] = task

    # A folder containing Markdown tasks is still useful even if the user
    # named it something other than TODO and has no Dataview block.
    if not selected:
        selected = {
            (task["path"], task["line_index"]): task for task in candidates
        }

    if sort_order == "due_desc":
        tasks = sorted(selected.values(), key=_recency_key, reverse=True)[:limit]
    else:
        tasks = sorted(selected.values(), key=_due_ascending_key)[:limit]
    return {
        "tasks": tasks,
        "query_count": len(queries),
        "sort": sort_order,
        "supported_dataview":
            "TASK, !completed, FROM folder, contains(text), !startswith(file.path)",
    }


def _line_has_id(line: str, task_id: str) -> bool:
    marker = MARKER.search(line)
    return bool(marker and marker.group("id") == task_id)


def _clean_title(body: str) -> str:
    return MARKER.sub("", body).strip()


def _normal_path(path: str) -> str:
    return path.replace("\\", "/").lstrip("./")


def _is_todo_path(path: str) -> bool:
    parts = [part.lower() for part in path.split("/")]
    return any(part == "todo" or part.startswith("todo") for part in parts)


def _matches_query(task: dict, query: dict) -> bool:
    path = task["path"]
    folder = query["folder"]
    if folder and path != folder and not path.startswith(folder.rstrip("/") + "/"):
        return False
    if any(path.startswith(prefix) for prefix in query["excluded_prefixes"]):
        return False
    lowered_title = task["title"].lower()
    return all(value.lower() in lowered_title for value in query["contains"])


def _recency_key(task: dict) -> tuple[datetime, datetime, int]:
    task_date = datetime.min
    if task.get("due_date"):
        try:
            task_date = datetime.strptime(task["due_date"], "%Y-%m-%d")
        except ValueError:
            pass
    modified = datetime.min
    raw_modified = task.get("modified_at")
    if raw_modified:
        try:
            modified = datetime.fromisoformat(str(raw_modified).replace("Z", "+00:00"))
            if modified.tzinfo:
                modified = modified.replace(tzinfo=None)
        except ValueError:
            pass
    return task_date, modified, -int(task["line_index"])


def _task_due_date(text: str) -> str | None:
    match = TASK_DATE.search(text)
    return match.group("date") if match else None


def _due_ascending_key(task: dict) -> tuple[datetime, datetime, int]:
    due, modified, line = _recency_key(task)
    return (due if task.get("due_date") else datetime.max, modified, line)
