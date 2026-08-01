# Companion Folder Standard

The companion folder is a small configuration folder. It may live inside or
outside the Markdown project it monitors.

## Initialize

From the repository root:

```bash
python3 scripts/init_companion_folder.py \
  "/path/to/my-companion" \
  --project-root "/path/to/my-obsidian-vault"
```

Then right-click the sprite, open the dashboard, and choose
`/path/to/my-companion`.

The initializer never overwrites an existing `companion.json` or `todo.md`.
It requires only Python; Obsidian and Dataview are optional.

## Folder contract

```text
my-companion/
├── companion.json
├── todo.md
└── Daily Log/
```

`companion.json` is the versioned source of truth:

```json
{
  "schema": "desktop-companion.workspace",
  "version": 1,
  "project_root": "../my-vault",
  "task_query": "todo.md",
  "daily_log_directory": "Daily Log",
  "activity_log_filename": "{date} Computer Usage.md",
  "daily_report_filename": "{date}.md",
  "task_limit": 10,
  "scan_limit": 2000,
  "task_sort": "due_desc",
  "activity_log_interval_seconds": 60,
  "daily_report_hour": 20
}
```

- Paths may be relative to the companion folder or absolute.
- `task_sort` is `due_desc` for newest due date first or `due_asc` for earliest
  due date first.
- Both filename templates must contain `{date}`.
- `daily_report_hour` uses local time, from `0` through `23`.
- The supported task due-date syntax is `(@YYYY-MM-DD)`.

`todo.md` contains the authoritative task query. The minimum is:

````markdown
```dataview
TASK
WHERE !completed
WHERE contains(text, "(@")
```
````

The companion directly supports `TASK`, `WHERE !completed`, `FROM "folder"`,
`contains(text, "...")`, and `!startswith(file.path, "...")`. It scans the
Markdown files itself, so the Dataview plugin is not required.

## Completion behavior

Choosing a task adds a stable local marker:

```markdown
- [ ] Example task (@2026-08-01) <!-- companion:id=task_... spent=0m -->
```

Done edits that exact source task to `[x]`. Completed focus sessions update only
the marker's `spent` value.

## Existing folders

Folders without `companion.json` still support the legacy `project-root` field
inside root `todo.md`. Run the initializer once to adopt the standard manifest:

```bash
python3 scripts/init_companion_folder.py \
  "/existing/companion-folder" \
  --project-root "/existing/project-root"
```
