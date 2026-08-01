# Companion Customization and Debugging

## Run after making changes

Quit the existing companion, then run from the repository root:

```bash
./scripts/build_local_macos_app.sh
open "dist/Desktop Companion.app"
```

Use `swift run --package-path apps/macos DesktopCompanion` only for quick UI
iteration that does not need a stable macOS privacy-permission identity.

Run verification:

```bash
cd core
PYTHONPATH=. python3 -m unittest discover -s tests -v
```

## Interaction map

- Drag sprite: move it.
- Double-left-click: toggle the interactive speech bubble.
- Right-click: toggle the dashboard on or off.
- Bubble: choose a recent task, then Start, Stop, or Done.
- Flame menu: fallback controls, permissions, and quit.
- `Click through sprite`: disables all sprite mouse input.

Mouse handling is in
`apps/macos/Sources/DesktopCompanion/SpriteView.swift`.
Actions are connected in `AppDelegate.configureControlPanel()`.

## Change the sprite

Replace:

`apps/macos/Sources/DesktopCompanion/Resources/companion-sprites.png`

The sheet contract is four columns by four rows:

1. idle
2. focus
3. warning
4. reward

Use a transparent PNG whose width and height are divisible by four; 1024×1024
gives 256×256 cells. Keep the character centered and baseline-aligned in every
cell.

Quick capture is intentionally separate from those four rows. Each character
has one square transparent note-taking pose: `ironclad-note-capture.png` or
`original-note-capture.png`. The app adds a small synchronized body/hand motion
and animated notebook ink so the single source pose visibly reads as writing.

Tune `SpriteSheetLayout` in `SpriteView.swift`:

- `frameInterval`: animation speed;
- `frameSequence`: playback order;
- `horizontalAnchors`: fixes sideways drift;
- `bottomBleedClip`: masks artwork crossing row boundaries.

Change the on-screen sprite size and initial position in
`AppDelegate.createSpritePanel()`.

## Working folder, tasks, and daily logs

Initialize and configure folders using the versioned `companion.json` standard
in [COMPANION_FOLDER.md](COMPANION_FOLDER.md). Folder names, project root,
query file, task/scan limits, due-date sort direction, log filenames, log
frequency, and report hour are manifest settings rather than UI code constants.

The query file is authoritative; unrelated Dataview blocks elsewhere in the
vault are ignored. The date is placed first in the bubble so it remains visible
when a long title is truncated.
Ordinary `- [ ]` tasks under a path named `TODO` work without Obsidian.
It also recognizes Dataview `TASK` blocks with this small supported subset:

- `WHERE !completed`
- `FROM "folder"`
- `contains(text, "...")`
- `!startswith(file.path, "...")`

Dataview and an Obsidian plugin are **not required**. Checking Done changes the
checkbox in the original project-root file to `[x]`. Selecting a task adds a stable
`<!-- companion:id=... spent=0m -->` marker, and completed focus sessions update
that marker.

At the manifest's configured frequency, the app atomically refreshes the
activity-log filename template. At or after the configured local report hour it
writes a managed report section into the daily-report filename template.

The activity log contains working time, rest time, violations, app/page detail,
and the selected task during focus intervals. Break usage always has an empty
Task cell. Choose `No task` in the bubble to focus without attaching time to a
Markdown task; this also works while a timer is already running.
Successful Done actions also appear with a timestamp in its Completed tasks
section. The daily report remains concise with totals and the top five
activities. Detailed page/project titles are local-only and require
Accessibility permission.

The dashboard shows a local 70-day work heat map and consecutive qualifying-day
streak. A qualifying day currently requires 2 focused hours, at least one
completed Pomodoro, and zero issued violations. Twin Strike requires two
consecutive qualifying days; Sword Boomerang requires three. Restricted video,
social, or game activity during focus gives a 30-second warning and a 10-second
reminder, then adds at most one random Curse per session. Two consecutive clean
completed Pomodoros of at least 25 minutes remove one active Curse.

All thresholds and explanations live in `configs/rules.sts2.json`; provider
items reference those rules by ID. The complete design and loadout redemption
contract are in [REWARD_POLICY.md](REWARD_POLICY.md). Unlock grants are
idempotent and appear in Collected cards. The dashboard currently uses the original StS2 card
illustrations listed in `ART_SOURCES.md`; replace them before distribution if
your mod/art permission does not cover a standalone companion app.

Relevant code:

- `WorkspaceManager.swift`: bookmark, scan/read/write, folder layout.
- `core/companion/markdown_tasks.py`: task and Dataview-subset parsing.
- `core/companion/engine.py`: activity intervals and daily report.
- `AppDelegate.refreshDailyArtifacts()`: one-minute/8 PM scheduling.

## Change the speech bubble

Edit `apps/macos/Sources/DesktopCompanion/StatusBubbleView.swift`.

- `cream`, `darkBrown`, `mutedBrown`: colors;
- `compactWidth` and `taskCharacterLimit`: bubble width and task-title limit;
- `preferredBubbleSize()`: vertical size and padding;
- `updateTasks`, `updateActivity`, `updateTiming`: displayed text;
- `draw`: rounded body, border, and speech tail.

`AppDelegate.resizeStatusBubble()` applies the requested content size and
`positionStatusBubble()` keeps it attached to the sprite.

Short activity names and local detail extraction are in
`ActivityMonitor.describe()`. For example, the bubble shows `VSCode` or
`Chrome · YouTube`, while the log can retain the project/window or video title.

## Screen-monitor mechanism

```text
frontmost Mac app
  → ActivityMonitor.swift
  → AppDelegate sends activity.observe
  → Python engine classifies it
  → dashboard/bubble update and warning effects
```

Edit `configs/rules.sts2.json` to add bundle IDs or change categories and
warning times. Browser detection uses the active tab title and URL. Allow the
one-time macOS Automation request for Chrome/Safari; Accessibility remains the
fallback for window titles. The MVP does not capture screen pixels and detects
an active YouTube page, not whether its video is currently playing.

Rule notifications always appear temporarily in the companion bubble. A signed
`.app` also sends a macOS notification; an unbundled `swift run` development
process cannot use Notification Center reliably, so it beeps and uses the bubble.

## Shortcuts and auto-start

The dashboard configures one modifier and separate letters for Start, Stop,
Choose task, Complete task, Dashboard, Bubble, Capture thought, and Capture
screenshot. Capture defaults are `Option + N` and `Option + I`; if the shared
modifier is set to Control + Command, they become `⌃⌘N` and `⌃⌘I`.
Choose task opens the bubble's native task menu:
use Up/Down, Return, or Escape without touching the mouse. Complete task checks
the Markdown task and selects the most recent remaining task automatically.
Existing shortcut choices are preserved.
They are registered as macOS system hotkeys, so they do not type Option
characters into the active app and do not require Accessibility permission.

## Quick diary capture

No separate diary setup is required when a workspace is already selected. In
automatic mode, captures use that workspace's configured daily diary
(`Daily Log/{date}.md` in the legacy layout). If neither a workspace nor an
explicit diary target exists, the companion shows a temporary speech-bubble
error and opens Settings; no hidden diary is created.

Settings → Quick-capture diary can instead select either a folder or one exact
Markdown file. A selected file is always appended at its bottom. A selected
folder uses `{date}.md` by default; the template can be changed in the same
section and must contain `{date}`. **Use automatic** removes the override.

- Capture thought opens a paste-friendly multiline composer. Return appends
  `- HH:mm thought`; Shift-Return inserts a newline.
- Capture screenshot starts macOS's interactive area/window capture, then opens
  an optional caption box with an image preview and visible diary destination.
  Return appends the image and caption. macOS Screen Recording permission is
  checked first; cancellation, permission denial, and invalid output all show a
  companion-bubble result instead of failing silently.
- Escape cancels either flow. It also hides Luna chat and the dashboard. No
  diary entry or temporary image remains; an active Luna turn continues safely
  and is visible when chat is reopened.
- Screenshots are stored under `attachments/` inside the selected diary folder
  and linked with portable Markdown.

The sprite enters a dedicated note-capture state while capture is active and
plays a green saved animation after the diary write succeeds. It does not reuse
the focus row, rotate, translate, or advance character frames. The two static
transparent poses are `ironclad-note-capture.png` and
`original-note-capture.png`; replace either with another square PNG while
keeping the character centered.
Storage and bookmark handling are in `DiaryStore.swift`; the popup is in
`QuickCaptureController.swift`; orchestration is in the quick-capture methods in
`AppDelegate.swift`.

For a stable macOS Screen Recording permission entry, build and launch the
local app bundle instead of using the unbundled Swift executable:

```bash
./scripts/build_local_macos_app.sh
open "dist/Desktop Companion.app"
```

Then enable **Desktop Companion** in System Settings → Privacy & Security →
Screen & System Audio Recording and reopen the app. The local build is ad-hoc
signed for testing and continues to use this repository's SwiftPM build
resources and Python core. Distribution still requires a proper Xcode app
target and Apple Developer certificate.

Auto-start is off by default. Enable it and select work apps in the dashboard.
A focus session starts only when you enter a selected app from another app. It
does not restart every 10-second monitor tick, and Stop will not immediately
restart until you leave and re-enter the work app.

Edit:

- `GlobalShortcutManager.swift` for key matching/defaults;
- `ControlPanelController.workTriggerOptions` for the work-app list;
- `AppDelegate.maybeAutoStartFocus()` for transition behavior.

## Timer, daily time, and Markdown

- Mac timer polling: `AppDelegate.startFocusPolling()`.
- Daily total request: `AppDelegate.refreshTodayWorkTime()`.
- Daily-total calculation: `core/companion/engine.py`, command
  `focus.summary`.
- SQLite queries/state: `core/companion/store.py`.
- Markdown markers: `core/companion/markdown_tasks.py`.

Today's work includes completed and stopped focus time overlapping the local
calendar day, plus an active focus session. The database is:

`~/Library/Application Support/DesktopCompanion/companion.sqlite3`

The task picker and Done button remain enabled while the timer runs. Switching
or completing a task creates a timed segment inside the same focus session, so
each task receives its own elapsed time when the session ends.

The Markdown task format is:

```markdown
- [ ] Example task <!-- companion:id=task_... spent=25m -->
```

## Main architecture

- `AppDelegate.swift`: UI coordination and command wiring.
- `SpriteView.swift`: animation and mouse gestures.
- `ControlPanelController.swift`: dashboard.
- `StatusBubbleView.swift`: compact HUD.
- `ActivityMonitor.swift`: foreground app and optional window title.
- `WorkspaceManager.swift`: user-selected folder and Markdown/report writes.
- `GlobalShortcutManager.swift`: configurable start/stop hotkeys.
- `CoreClient.swift`: JSON-lines bridge to Python.
- `core/companion/engine.py`: focus, monitoring, rewards, and summaries.
- `configs/rules.sts2.json`: user-tunable behavior.
- `providers/`: game-neutral reward definitions.

If two sprites appear, check:

```bash
pgrep -fl DesktopCompanion
```

The current build uses `SingleInstanceLock.swift` to reject a second process.
