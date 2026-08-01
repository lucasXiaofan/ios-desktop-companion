# Desktop Companion Codebase Index

给人和 coding agent 的最短入口。修改功能前先找到对应行，并同时检查 expectation 与列出的代码。

## 0. Change log

Newest changes go first. The dashboard watches this file and refreshes automatically; code references are clickable and open at the referenced line in VS Code.

### 2026-08-01 16:12 PDT — Restored the dashboard's cream visual system

- **Readable dashboard surfaces:** replaced appearance-dependent layer colors with one explicit companion palette, preventing Rules, Cards, and Challenge panels from becoming black while their text remains dark. Code: `apps/macos/Sources/DesktopCompanion/CompanionTheme.swift:3`, `apps/macos/Sources/DesktopCompanion/ProgressDashboardView.swift:411`, `apps/macos/Sources/DesktopCompanion/ChallengeDashboardView.swift:336`.
- **Cream from title bar to page content:** the dashboard window, title bar, page host, scrolling documents, cards, borders, and rendered changelog now consistently use the task bubble's warm cream family. Code: `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:116`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:276`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:737`, `apps/macos/Sources/DesktopCompanion/ChangelogView.swift:10`.
- **Rendered UI verification:** rebuilt and relaunched the packaged app, then visually inspected Home, Rules, Cards, Challenge, Changes, Settings, Quick Capture, and Luna Conversation; all remained readable and no overlay regression was found.

### 2026-08-01 15:59 PDT — GitHub-ready project documentation and ignore policy

- **Concise project guide:** rewrote the root README around the goal of supporting a working/learning journey through friction reduction, visible progress, monitoring, and meaningful rewards. It now covers building, first launch, workspace configuration, Obsidian integration, task syntax, diary behavior, shortcuts, privacy, Luna access, and development checks. Documentation: `README.md:1`.
- **Clean repository boundary:** added Git exclusions for the 274 MB Swift build tree, app bundles, Python caches, runtime databases/logs, secrets, scratch ImageGen output, macOS metadata, and upstream `*-original.png` visual references. Configuration: `.gitignore:1`.
- **Accurate customization notes:** updated capture/writing documentation to match the current animated pose, multiline composer, Return/Shift-Return behavior, and unified Escape dismissal. Documentation: `CUSTOMIZATION.md:49`.

### 2026-08-01 15:54 PDT — Rendered changelog, polished capture, and unified Escape

- **Rendered Markdown changelog:** Changes now presents headings, hierarchy, bullets, bold spans, inline-code pills, links, and simplified table rows without showing Markdown punctuation. Repository code references remain clickable and open at the exact VS Code line. The page and dashboard use the companion's warm light palette instead of inheriting an unreadable dark editor surface. Code: `apps/macos/Sources/DesktopCompanion/ChangelogView.swift:38`, `apps/macos/Sources/DesktopCompanion/ChangelogView.swift:161`, `apps/macos/Sources/DesktopCompanion/ChangelogView.swift:214`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:115`.
- **Polished Quick Capture:** added an explicit light composer, rounded border/buttons, high-contrast text and caret, tighter sizing, and a visible keyboard guide matching Luna's visual system. Code: `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift:175`.
- **One dismiss key:** Escape closes Quick Capture (including correct cancel/temporary screenshot cleanup), hides Luna while allowing an active turn to finish, and closes the dashboard/Changes window. Code: `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift:3`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:3`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:133`.

### 2026-08-01 15:31 PDT — Softer Luna UI and flow-first Return behavior

- **Readable conversation design:** replaced the raw dark text areas with an explicit light warm palette, rounded user/Luna message cards, a softer rounded composer, clear header/model badge, selectable message text, and cleaned internal citation markers. Code: `apps/macos/Sources/DesktopCompanion/CodexConversationView.swift:7`, `apps/macos/Sources/DesktopCompanion/CodexConversationView.swift:143`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:25`.
- **Visible agent activity:** every Luna turn immediately creates an assistant card with an animated spinner; its label changes for thinking, responding, web search, commands, connected tools, and file updates, then disappears only when the turn completes. Code: `apps/macos/Sources/DesktopCompanion/CodexConversationView.swift:7`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:74`.
- **Keyboard-first send/save:** Return now sends a Luna message or saves a quick thought; Shift-Return inserts a line; Command-V remains direct paste. Code: `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:261`, `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift:279`.

### 2026-08-01 15:19 PDT — Compact task bubble and interactive Luna conversation

- **Compact normal bubble:** disabled the hidden agent transcript's height constraint while that view is closed, so the task/focus bubble fits its visible controls instead of reserving a large empty response area. Code: `apps/macos/Sources/DesktopCompanion/StatusBubbleView.swift:25`.
- **Reliable macOS paste shortcuts:** thought capture and Luna chat now route Command-V, Command-C, Command-X, and Command-A directly through the active text responder, including when the accessory app has no standard Edit menu. Code: `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift:3`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:3`.
- **Interactive centered Luna chat:** replaced one-shot `codex exec` calls with one persistent Codex app-server thread and a centered, resizable conversation window. Multiple turns retain context; assistant text streams into the transcript; tool/search progress appears immediately; New chat resets the thread. Luna remains GPT-5.6 Luna with medium effort, live search, and full local task access. Code: `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:25`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:225`, `apps/macos/Sources/DesktopCompanion/AppDelegate.swift:805`.

### 2026-08-01 15:02 PDT — Thought capture, Luna chat, writing animation, and live changelog

- **Paste-friendly thought capture:** replaced the single-line field with a native multi-line editor, so pasted content can be edited and combined with new thoughts. Plain Return adds a line; Command-Return saves. Code: `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift:7`.
- **GPT-5.6 Luna companion chat:** added a configurable global shortcut (default Option-L), paste-friendly prompt window, medium reasoning, live web search, full local Codex task access, short conversation continuity, and a scrollable answer/error state in the companion bubble. Code: `apps/macos/Sources/DesktopCompanion/CodexChatController.swift:7`, `apps/macos/Sources/DesktopCompanion/GlobalShortcutManager.swift:48`, `apps/macos/Sources/DesktopCompanion/AppDelegate.swift:62`, `apps/macos/Sources/DesktopCompanion/StatusBubbleView.swift:3`.
- **Visible companion writing:** the note-capture pose now moves while ink strokes appear in the notebook; the faint pulsing pen indicator was removed. Code: `apps/macos/Sources/DesktopCompanion/SpriteView.swift:140`, `apps/macos/Sources/DesktopCompanion/SpriteView.swift:265`.
- **Live dashboard changelog/index:** added a Changes page, a Settings entry, automatic refresh when this file changes, and code links that open the exact file/line in VS Code. Code: `apps/macos/Sources/DesktopCompanion/ChangelogView.swift:3`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift:59`.
- **Durable update rule:** added repository-level instructions requiring future agents to update this log for every product/code change. Instructions: `AGENTS.md:1`.

## 1. Feature index

| Feature | Expectation | Primary code / script |
|---|---|---|
| App lifecycle & core IPC | 单实例 macOS app 启动 Python core；双方只通过 versioned JSON Lines 通信。 | `apps/macos/Sources/DesktopCompanion/main.swift`, `SingleInstanceLock.swift`, `CoreClient.swift`; `core/companion/__main__.py`, `engine.py` |
| Desktop companion UI | 透明可移动 sprite 展示 idle/focus/warn/reward；气泡和 dashboard 使用统一的 warm cream palette，并提供任务、计时、规则、进度与卡牌入口。 | `AppDelegate.swift`, `SpriteView.swift`, `StatusBubbleView.swift`, `CompanionTheme.swift`, `ControlPanelController.swift`, `ProgressDashboardView.swift` |
| Focus timer | 开始、恢复、轮询和停止 Pomodoro；完成才发奖励，异常退出后状态仍可恢复。 | `AppDelegate.swift`; `core/companion/engine.py`, `progress.py`, `store.py` |
| Activity monitoring & warnings | 低频读取前台 app；可选 Accessibility 读取浏览器标题/URL；专注时进入受限类别先警告，持续违规才加 Curse。 | `ActivityMonitor.swift`, `AppDelegate.swift`; `core/companion/config.py`, `engine.py`; `configs/rules.sts2.json` |
| Markdown tasks | 扫描配置范围内的待办；选择时加稳定 marker；计时只更新 `spent`，完成只修改对应任务。 | `WorkspaceManager.swift`, `AppDelegate.swift`; `core/companion/markdown_tasks.py` |
| Workspace, logs & reports | 用户选择 companion folder/vault；用 security-scoped bookmark 安全读写；记录活动区间并生成每日汇总。 | `WorkspaceManager.swift`, `AppDelegate.swift`; `core/companion/engine.py`; `scripts/init_companion_folder.py`, `templates/companion-folder/` |
| Global shortcuts & auto-start | 可配置快捷键控制专注、任务、面板、气泡、quick capture 和 Luna chat；进入指定工作 app 可自动开始专注。 | `apps/macos/Sources/DesktopCompanion/GlobalShortcutManager.swift`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift`, `apps/macos/Sources/DesktopCompanion/AppDelegate.swift` |
| Quick diary capture | 原生多行编辑器支持粘贴后继续写；Return/Save 写入，Shift-Return 换行。截图先弹预览/annotation，确认才写 diary 和 `attachments/`；Escape 不留临时文件。 | `apps/macos/Sources/DesktopCompanion/QuickCaptureController.swift`, `apps/macos/Sources/DesktopCompanion/DiaryStore.swift`, `apps/macos/Sources/DesktopCompanion/AppDelegate.swift` |
| Codex Luna chat | Option-L（可配置）打开屏幕中央持续对话窗口；rounded message UI 与 animated working state 流式显示 Luna 回复及 task/search progress；Return 发送，Shift-Return 换行。GPT-5.6 Luna 使用 medium effort、live web search 和本地 full Codex access。 | `apps/macos/Sources/DesktopCompanion/CodexConversationView.swift`, `apps/macos/Sources/DesktopCompanion/CodexChatController.swift`, `apps/macos/Sources/DesktopCompanion/AppDelegate.swift` |
| Changelog / code index | Dashboard Changes 页面实时读取本文件并渲染 Markdown headings/lists/bold/code/table rows；Settings 可进入；代码引用点击后在 VS Code 打开对应文件与行。 | `CODEBASE_INDEX.md`, `apps/macos/Sources/DesktopCompanion/ChangelogView.swift`, `apps/macos/Sources/DesktopCompanion/ControlPanelController.swift` |
| Rewards, Curse & recovery | 规则完全 deterministic、可解释并写入 append-only SQLite ledger；支持抽卡、赎回、连续专注恢复。 | `core/companion/engine.py`, `policy.py`, `providers.py`, `store.py`; `configs/rules.sts2.json`, `providers/slay-the-spire-2/provider.json` |
| Card/loadout export | 用户选择卡牌与 starting-deck replacements 后显式导出；core 不直接修改游戏。 | `StarterDeckBuilderView.swift`, `ProgressDashboardView.swift`, `AppDelegate.swift`; `core/companion/engine.py`; `contracts/*.json` |
| iPhone Screen Time **(scaffold)** | 用户授权 Family Controls、选择 opaque apps/sites、设置每日阈值；extension 发 warning/limit events，并可显示 shield。尚不是可靠的 Mac Pomodoro 实时联动。 | `apps/apple/CompanionPhone/`, `ActivityMonitor/`, `ShieldAction/`, `ShieldConfiguration/`, `Shared/` |
| Private CloudKit sync **(scaffold)** | iPhone 上传去重事件，Mac 定时拉取并交给同一 Python policy；离线或无 entitlement 时安全降级。 | `apps/apple/CompanionPhone/ScreenTimeModel.swift`, `apps/apple/Shared/CompanionShared.swift`, `apps/macos/Sources/DesktopCompanion/CloudEventReceiver.swift` |
| Build & verification | Python core 用 unittest 验证；macOS 本地 app 由 SwiftPM 构建、临时签名并产出稳定 bundle identity。 | `core/tests/test_core.py`, `core/pyproject.toml`, `apps/macos/Package.swift`, `scripts/build_local_macos_app.sh` |

## 2. Language responsibilities

| Language / format | Responsibility |
|---|---|
| **Python** | 产品规则与持久化：focus 状态机、活动分类、违规/奖励/恢复、SQLite ledger、Markdown task patch、报告和版本化 IPC。它不申请系统权限，也不直接操作任意用户路径。 |
| **Swift** | Apple 平台能力：AppKit/SwiftUI UI、sprite 动画、快捷键、前台 app/Accessibility、Screen Time extensions、CloudKit、通知、权限和 security-scoped 文件写入。 |
| **JSON** | 可审查的数据边界：规则、provider manifest、workspace manifest、inventory/loadout schemas；行为不应硬编码进 UI。 |
| **Shell** | 本地构建、签名和 `.app` 打包；不承载产品逻辑。 |
| **Markdown** | 用户任务、diary、活动报告和项目说明；写入必须保持局部、可读、可恢复。 |

## 3. Future plan

- **Full Xcode project:** 用 `apps/apple/project.yml` + XcodeGen 生成工程；Xcode 负责 Apple Team signing、Family Controls、App Groups、CloudKit、Push Notifications、真机与 TestFlight。详见 `apps/apple/README.md`。
- **Reliable phone ↔ Mac coordination:** 将 Mac Pomodoro start/stop 同步到 iPhone，并让 extension events 无需重新打开手机 app 就能可靠上传；仍保持 local-first/private CloudKit。
- **Slay the Spire 2 adapter:** 以后用 C# mod 只消费 `game-loadout-v1`；未知版本/卡牌必须 fail closed，core 仍不碰游戏文件。
- **AI judge:** 以后在 Python 增加只返回 `approve` / `deny` / `needs_user` 的 Judge adapter；deterministic core 最终验证并写 ledger，模型不得执行代码或直接改账本。
- **Distribution:** 最终用 Xcode archive/notarization/TestFlight 取代本地临时签名，并打包 Python runtime；公开发布前保持原创素材与最小权限。
