# Desktop Companion — Minimum Architecture Plan

Status: planning baseline, 2026-07-30.

## Product goal

Make focused work and controlled leisure produce a small, fun, real reward: cards that can later alter an Ironclad starting deck in Slay the Spire 2.

Build only phases 1–3 now:

1. A cute animated desktop sprite on macOS.
2. A lightweight Mac activity monitor, warning system, task timer, and Markdown time log.
3. An iPhone Screen Time companion distributed through TestFlight.

The game mod, AI judge, and public App Store release are later phases, but the data contract must support them now.

## Product rules

- Local-first: each device works offline; there is no developer-operated server.
- Private by default: never capture screenshots or keystrokes. Page/project titles
  are stored only in the local SQLite/workspace log when Accessibility access is
  enabled; they are never included in phone sync.
- Event log first: observations are immutable events; totals, streaks, rewards, and curses are rebuildable projections.
- Deterministic before AI: every initial reward must be explainable from a small rule file.
- Encourage recovery, not shame: warn first, count only sustained violations, and let recovery work clear minor penalties.
- Theme is replaceable: behavior must not depend on Slay the Spire artwork or card images.

## Important platform constraints

- macOS can cheaply observe the frontmost application with `NSWorkspace`. Detecting YouTube inside a browser needs an optional Accessibility permission and a window-title heuristic. Pixel inspection is intentionally deferred.
- iOS does not provide a raw feed saying “Instagram is open” or reveal whether a video is actually playing. The user selects apps, categories, or sites in `FamilyActivityPicker`; Apple represents selections with opaque tokens. `DeviceActivity` can report usage threshold crossings and `ManagedSettings` can shield selected apps.
- Screen Time requires Apple’s Family Controls entitlement. Request it early; a locally working build does not guarantee TestFlight/App Store approval.
- iPhone-to-Mac sync uses the user’s private CloudKit database. It is local-first, but not guaranteed instant delivery. Phone warnings therefore happen on the phone; the Mac receives the event eventually.
- AlarmKit can inspect alarms created by this app, not arbitrary alarms from Apple’s Clock app. A later “got up early” rule should use an app-owned alarm or permissioned HealthKit sleep data.
- Mega Crit permits non-monetized mods, but its published content policy does not clearly license game sprites for a separate commercial App Store app. Use original placeholder/mascot art for distribution unless written permission is obtained. Do not extract and ship game assets.

## Architecture

```mermaid
flowchart LR
    Mac["macOS host<br/>Swift + AppKit"] <--> Core["Companion core<br/>Python"]
    Core --> DB["Local SQLite<br/>event + reward ledger"]
    Core --> Rules["JSON rule files"]
    Mac <--> Vault["User-selected<br/>Markdown vault"]
    Phone["iOS app + Screen Time extensions<br/>Swift"] <--> Cloud["Private CloudKit"]
    Cloud <--> Mac
    Core -. "reward loadout JSON, later" .-> Mod["StS2 mod<br/>C#"]
    AI["Optional AI judge<br/>Python, later"] -. "proposed evidence verdict" .-> Core
```

### macOS host — native, deliberately thin

Use Swift/AppKit only where macOS integration requires it:

- transparent, borderless, non-activating sprite window;
- sprite-sheet rendering for `idle`, `focus`, `warn`, and `reward` states;
- frontmost-app and sleep/wake observation through `NSWorkspace`;
- optional focused-window title through Accessibility;
- security-scoped workspace selection, task picker, and atomic daily-log writes;
- configurable global shortcut monitoring and app-transition auto-start;
- notifications, permissions, menu-bar settings, and user-approved launch at login;
- CloudKit sync;
- sandbox-safe vault selection using a security-scoped bookmark;
- coordinated, atomic Markdown writes;
- launch the bundled Python core and exchange versioned JSON Lines over stdin/stdout.

The host sends state names, not animation frames. Animation stays smooth if the Python core is busy or restarting.

### Python companion core — owns product behavior

- focus timer and crash recovery;
- activity classification from bundle ID plus optional title patterns;
- idle/unlocked time accounting;
- warning and violation state machine;
- daily challenge selection;
- reward, curse, and recovery rules;
- append-only event and inventory ledger in SQLite;
- Markdown task parsing and patch generation;
- detailed local activity intervals and concise 8 PM reports;
- later AI-judge adapter;
- versioned import/export for the game mod.

The core never asks for OS permissions and never edits arbitrary paths directly. The Mac host reads a chosen Markdown file, asks Python for a patch, then performs the write.

### Challenge subsystem

Challenges are a first-class core subsystem with three separate records:

- a **definition** is a reusable, editable, versioned challenge item;
- a **run** snapshots one definition version and evaluates independently, so
  several runs can be active at once and later definition edits cannot rewrite history;
- lifecycle **events** (`started`, `failed`, `completed`, and `cancelled`) form
  the append-only challenge log and link earned rewards to the exact run.

Definitions and runs use versioned schemas in `contracts/`. Constraint kinds are
extensible; the initial `usage_limit` constraint matches app categories, bundle
IDs, and title/URL terms with a configurable allowance and grace period.
An optional `phone_selection` matcher links a run to the user's opaque iOS
Family Activity selection. A three-minute Device Activity threshold emits a
private CloudKit event; receipt fails only runs carrying that matcher. Apple
does not reveal the selected app identity or phone-screen contents to the core.

### iOS app — native because Screen Time requires it

One Xcode project contains:

- SwiftUI app for onboarding, budgets, status, and sync;
- Device Activity Monitor extension for schedules and thresholds;
- Shield Configuration/Action extensions for a friendly warning screen;
- Family Activity picker for user-selected distracting apps/sites;
- an App Group shared by the app and its extensions;
- local event cache and private CloudKit sync from the main app.

The user labels an opaque selection, for example “short video.” Rules operate on that label; they must not assume the app can recover Instagram’s bundle ID.

### Data contract

Keep three append-only record types with UUIDs:

- `event`: device, timestamp, kind, category, duration, rule version;
- `ledger_delta`: card/curse ID, quantity, reason event IDs;
- `proof`: type, local asset reference, verdict, judge version (unused until phase 5).

Settings use last-modified wins. Events and ledger deltas deduplicate by UUID. Derived daily totals are caches and may be deleted/rebuilt.

Raw screenshots and proof photos remain local. Cloud sync contains only proof metadata unless the user explicitly opts in later.

### Game-neutral reward boundary

The focus engine never calls or edits a game. It issues inventory grants scoped by `provider_id`. A provider is declarative JSON containing drafts, items, external adapter IDs, profiles, and replaceable slots. It is not downloaded executable code.

The public boundary has three versioned schemas in `contracts/`:

- `reward-provider`: describes one game’s catalog and adapter capabilities;
- `reward-inventory`: records what the user earned and why;
- `game-loadout`: records an explicit user choice for an external mod/adapter.

Adding another game means adding a provider manifest and a separate adapter that consumes `game-loadout`; timer, monitoring, and reward accounting do not change. Slay the Spire 2 is simply the first provider.

### Markdown task contract

Only mutate tasks carrying a companion marker:

```md
- [ ] Draft architecture <!-- companion:id=01J... spent=50m -->
```

On first selection, add the stable ID. On each completed session, update only `spent`. Preserve all other bytes, make an atomic replacement, and retain a one-write backup. Do not attempt to understand every Obsidian plugin syntax in the MVP.

## Initial reward and self-control rules

Use actual card IDs only in the inventory; rules award rarity/category so balance patches do not rewrite the reward engine.

| Behavior | Initial result |
|---|---|
| Finish one 25-minute focus block | +1 forge point |
| Earn 4 forge points in one day | Choose 1 of 3 common Ironclad cards |
| Complete 3 clean focus days | Choose 1 uncommon card |
| Complete a 7-day challenge | Choose 1 rare card |
| Use planned leisure without exceeding its limit | +1 control point; 3 points can erase one minor curse |
| Open a restricted app during focus, then leave within 30 seconds | Warning only |
| Remain there for 2 minutes or return twice | One violation; queue a thematic curse such as Doubt |
| Exceed a leisure budget by 10 minutes | Queue Shame |
| Complete a 10-minute recovery block immediately | Clear that session’s first minor violation |

Example rotating challenges:

- **Perfected Strike:** finish three blocks on one task.
- **Barricade:** complete all focus blocks without a restricted-app warning.
- **Calculated Gamble:** schedule leisure in advance and stop on time.

Rewards should never silently alter a game deck. The user chooses a loadout before export.

## Delivery phases and acceptance criteria

### Phase 1 — desktop sprite

- Original 64–128 px sprite sheet with four states and a small manifest.
- Movable transparent window; remembers position per display.
- Click opens a minimal menu; optional click-through mode.
- User-controlled launch at login.
- No monitor, timer, database, cloud, or game assets yet.

### Phase 2 — Mac monitor, timer, and rewards

- Record active category changes without screen capture.
- Optional browser-title heuristic can distinguish YouTube.
- Focus/custom timer drives sprite states and warnings.
- SQLite event ledger survives restart without double-counting.
- One marked Markdown task receives correct accumulated time.
- Deterministic rule simulation can explain every ledger change.

### Phase 3 — iPhone/TestFlight

- User authorizes Family Controls and selects distracting apps/sites.
- A daily budget produces a warning and optional shield at its threshold.
- Phone events appear on the Mac after CloudKit sync and deduplicate correctly.
- Denied permission, disabled iCloud, offline use, and delayed sync fail safely.
- TestFlight build includes clear privacy disclosure and entitlement approval.

### Phase 4 — Slay the Spire 2 mod

Use the game’s integrated mod loader and C# tooling. The bridge is a versioned `loadout.json`, exported by explicit user action. Interpret “starting hand” as **starting deck**, not the first combat draw.

Apply replacements only after the base Ironclad deck and the initial Ancient/Neow choice are resolved. Never mutate global card definitions. If a card ID disappeared after a game patch, keep the original starter card and show an error. Test every current opening relic/blessing, especially those that inspect or transform Strike/Defend, before Workshop upload. Modded and unmodded saves must remain separate.

### Phase 5 — AI judge

Add a Python `Judge` interface that returns `approve`, `deny`, or `needs_user`, plus reasons and confidence. AI proposes a ledger event; the deterministic core validates caps and commits it. Begin with local/manual review. Never let model output execute code or directly edit the ledger.

### Phase 6 — distribution

- First distribute a signed/notarized Mac beta and an iOS TestFlight beta.
- Then target the Mac/iOS App Stores with sandboxing enabled.
- Bundle the Python runtime and all rule code; do not download executable code.
- Keep vault access user-selected and permission-scoped.
- Replace fan/game art or obtain a written license before public distribution.

## Repository shape

```text
apps/apple/          # one Xcode workspace: macOS app, iOS app, extensions
core/companion/      # Python package: timer, rules, ledger, Markdown patcher
contracts/           # JSON schemas and IPC examples
assets/original/     # distributable sprite theme
tests/               # Python unit/contract tests
mod/                 # added only in phase 4
```

Do not add a web backend, browser extension, screenshot/OCR pipeline, plugin framework, or AI dependency before phases 1–3 prove the loop is useful.

## Primary references

- Apple: [frontmost application and workspace notifications](https://developer.apple.com/documentation/appkit/nsworkspace)
- Apple: [Screen Time frameworks](https://developer.apple.com/documentation/screentimeapidocumentation), [privacy-preserving Family Activity picker](https://developer.apple.com/documentation/familycontrols/familyactivitypicker), and [Device Activity monitor](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor)
- Apple: [macOS sandbox file access and security-scoped bookmarks](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
- Apple: [user-approved login items](https://developer.apple.com/documentation/servicemanagement/smappservice)
- Apple: [private CloudKit sync](https://developer.apple.com/documentation/coredata/mirroring-a-core-data-store-with-cloudkit) and [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- Apple: [TestFlight](https://developer.apple.com/testflight/) and [AlarmKit ownership limits](https://developer.apple.com/documentation/alarmkit/alarmmanager/alarms)
- Mega Crit: [Slay the Spire 2 FAQ](https://www.megacrit.com/faq/) and [content/mod policy](https://megacrit.com/content-policy/)
- Steam: [Slay the Spire 2 Workshop](https://steamcommunity.com/workshop/browse/?appid=2868840) and [Workshop implementation model](https://partner.steamgames.com/doc/features/workshop/implementation)
