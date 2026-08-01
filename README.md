# Desktop Companion

Desktop Companion is a local-first macOS companion for working and learning. Its goal is to make a long journey feel supported: reduce friction when capturing thoughts and choosing tasks, make focused progress visible, and turn consistent effort into meaningful rewards.

The current app provides:

- a movable animated desktop companion with a compact task/focus bubble;
- configurable global shortcuts for focus, tasks, diary capture, screenshots, and Luna chat;
- Markdown/Obsidian task tracking, daily activity logs, and work reports;
- local activity monitoring with explainable focus warnings;
- deterministic streak, card, and Curse rewards;
- an optional continuous GPT-5.6 Luna conversation powered by the authenticated Codex CLI.

The macOS app is usable today. The iPhone Screen Time and CloudKit components are scaffolds for future development.

## Quick start

Requirements:

- macOS 13 or newer;
- Xcode command-line tools and Swift 6 (`xcode-select --install`);
- Python 3;
- optional: an installed and authenticated `codex` CLI for Luna chat.

Build and open the stable local app bundle:

```bash
./scripts/build_local_macos_app.sh
open "dist/Desktop Companion.app"
```

Right-click the companion to open the dashboard. Open **Settings**, choose a working folder, and adjust the shared shortcut modifier or individual keys. The local build uses a stable bundle identity so macOS privacy permissions remain attached to Desktop Companion.

## Set up a workspace

A workspace is a small companion configuration folder. It can point at an ordinary Markdown directory or an Obsidian vault.

```bash
python3 scripts/init_companion_folder.py \
  "/path/to/my-companion" \
  --project-root "/path/to/my-notes-or-vault"
```

Then select `/path/to/my-companion` in **Dashboard → Settings → Working folder**.

The generated folder contains:

```text
my-companion/
├── companion.json   # paths, task query, limits, logs, and report time
├── todo.md          # authoritative task query
└── Daily Log/       # generated activity logs and daily reports
```

Edit `companion.json` to configure the project root, task query, scan limits, sorting, log filenames, logging interval, and daily report hour. See [COMPANION_FOLDER.md](COMPANION_FOLDER.md) for every field.

## Use it with Obsidian

Set `project_root` in `companion.json` to your vault. Desktop Companion scans Markdown itself, so the Obsidian Dataview plugin is optional. It understands ordinary tasks and a small Dataview-compatible query subset.

Example task:

```markdown
- [ ] Review chapter 3 (@2026-08-03)
```

Selecting a task adds a stable `companion:id` marker. Focus sessions update only its `spent` value, and **Done** changes that exact task to `[x]`. Diary captures can use the workspace daily log automatically, or Settings can target another Markdown file/folder.

## Keyboard-first controls

Defaults use the Option key and can be changed in Settings:

| Action | Shortcut |
|---|---|
| Start / stop focus | `⌥F` / `⌥G` |
| Choose / complete task | `⌥T` / `⌥D` |
| Dashboard / task bubble | `⌥H` / `⌥B` |
| Capture thought / screenshot | `⌥N` / `⌥I` |
| Open continuous Luna chat | `⌥L` |
| Close the active companion surface | `Esc` |

In thought capture and Luna chat, Return saves/sends, Shift-Return adds a line, and Command-V pastes.

## Privacy and permissions

Focus state, rewards, task markers, diary entries, and activity logs stay on this Mac at the visible locations configured in Settings. Browser titles require Accessibility permission; screenshots require Screen & System Audio Recording permission. Luna is the network-backed exception: it uses your existing Codex authentication, can search online, and has full access to the selected working folder when you ask it to perform a task.

## Development

```bash
swift build --package-path apps/macos
PYTHONPATH=core python3 -m unittest discover -s core/tests -v
```

Useful references:

- [CUSTOMIZATION.md](CUSTOMIZATION.md) — UI, shortcuts, monitoring, and debugging
- [COMPANION_FOLDER.md](COMPANION_FOLDER.md) — workspace and Obsidian configuration
- [REWARD_POLICY.md](REWARD_POLICY.md) — reward, Curse, recovery, and streak rules
- [ARCHITECTURE.md](ARCHITECTURE.md) — system boundaries and design
- [CODEBASE_INDEX.md](CODEBASE_INDEX.md) — rendered in-app changelog and code index

The current reward provider and some prototype artwork reference Slay the Spire 2. Review the notes in [ART_SOURCES.md](ART_SOURCES.md) and replace branded or derivative assets before public distribution. Upstream reference images named `*-original.png` are intentionally excluded from Git.
