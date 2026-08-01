import AppKit

private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class ControlPanelController: NSWindowController {
    static let workTriggerOptions: [(String, String)] = [
        ("VSCode", "com.microsoft.VSCode"),
        ("Codex", "com.openai.codex"),
        ("Xcode", "com.apple.dt.Xcode"),
        ("Obsidian", "md.obsidian"),
        ("Terminal", "com.apple.Terminal"),
        ("iTerm", "com.googlecode.iterm2"),
    ]

    var onStartFocus: ((Int) -> Void)?
    var onStopFocus: (() -> Void)?
    var onChooseWorkspace: (() -> Void)?
    var onChooseDiaryFolder: (() -> Void)?
    var onUseAutomaticDiary: (() -> Void)?
    var onRevealInternalData: (() -> Void)?
    var onDiaryFilenameTemplateChanged: ((String) -> Void)?
    var onRefreshTasks: (() -> Void)?
    var onBubbleVisibilityChanged: ((Bool) -> Void)?
    var onShortcutChanged:
        ((String, String, String, String, String, String, String, String, String, String) -> Void)?
    var onShowChangelog: (() -> Void)?
    var onAutoStartChanged: ((Bool, Set<String>) -> Void)?
    var onActivityDaySelected: ((String) -> Void)?
    var onSpriteChanged: ((String) -> Void)?
    var onExportLoadout: (([[String: String]]) -> Void)?
    var onCreateChallenge: (([String: Any]) -> Void)?
    var onUpdateChallenge: ((String, [String: Any]) -> Void)?
    var onStartChallenge: ((String) -> Void)?
    var onCancelChallenge: ((String) -> Void)?
    var onArchiveChallenge: ((String) -> Void)?

    private let monitorStatusLabel = NSTextField(labelWithString: "● Monitor starting…")
    private let activityLabel = NSTextField(labelWithString: "Waiting for activity")
    private let activityDetailLabel = NSTextField(labelWithString: "")
    private let timerLabel = NSTextField(labelWithString: "25:00")
    private let focusStateLabel = NSTextField(labelWithString: "Ready to focus")
    private let durationField = NSTextField(string: "25")
    private let startButton = NSButton(title: "Start focus", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let taskLabel = NSTextField(labelWithString: "No task selected")
    private let homeTaskLabel = NSTextField(labelWithString: "No task selected")
    private let homeWorkspaceLabel = NSTextField(labelWithString: "No working folder")
    private let homeProgressLabel = NSTextField(labelWithString: "Loading progress…")
    private let workspaceLabel = NSTextField(labelWithString: "Not selected")
    private let diaryFolderLabel = NSTextField(labelWithString: "Not selected")
    private let diaryFilenameField = NSTextField(string: "{date}.md")
    private let internalDataLabel = NSTextField(labelWithString: "Loading…")
    private let progressView = ProgressDashboardView()
    private let rulesView = BehaviorRulesDashboardView()
    private let cardsView = CardCatalogView(mode: .merged)
    private let challengeView = ChallengeDashboardView()
    private let navigation = NSSegmentedControl(
        labels: ["Home", "Rules", "Cards", "Challenge", "Changes", "Settings"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let pageHost = NSView()
    private var pages: [NSView] = []
    private var dashboardKeyMonitor: Any?
    private let bubbleCheckbox = NSButton(
        checkboxWithTitle: "Show task bubble",
        target: nil,
        action: nil
    )
    private let spritePicker = NSPopUpButton()
    private let autoStartCheckbox = NSButton(
        checkboxWithTitle: "Auto-start when entering a selected work app",
        target: nil,
        action: nil
    )
    private let modifierPicker = NSPopUpButton()
    private let startKeyPicker = NSPopUpButton()
    private let stopKeyPicker = NSPopUpButton()
    private let chooseTaskKeyPicker = NSPopUpButton()
    private let completeTaskKeyPicker = NSPopUpButton()
    private let dashboardKeyPicker = NSPopUpButton()
    private let bubbleKeyPicker = NSPopUpButton()
    private let captureTextKeyPicker = NSPopUpButton()
    private let captureImageKeyPicker = NSPopUpButton()
    private let codexChatKeyPicker = NSPopUpButton()
    private let stopModifierLabel = NSTextField(labelWithString: "Option")
    private let chooseTaskModifierLabel = NSTextField(labelWithString: "Option")
    private let completeTaskModifierLabel = NSTextField(labelWithString: "Option")
    private let dashboardModifierLabel = NSTextField(labelWithString: "Option")
    private let bubbleModifierLabel = NSTextField(labelWithString: "Option")
    private let captureTextModifierLabel = NSTextField(labelWithString: "Option")
    private let captureImageModifierLabel = NSTextField(labelWithString: "Option")
    private let codexChatModifierLabel = NSTextField(labelWithString: "Option")
    private var triggerCheckboxes: [String: NSButton] = [:]

    var configuredDurationSeconds: Int {
        durationSeconds()
    }

    var autoStartEnabled: Bool {
        autoStartCheckbox.state == .on
    }

    var selectedWorkTriggers: Set<String> {
        Set(
            triggerCheckboxes.compactMap { bundleID, checkbox in
                checkbox.state == .on ? bundleID : nil
            }
        )
    }

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Desktop Companion"
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = CompanionTheme.cream
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.minSize = NSSize(width: 520, height: 620)
        window.maxSize = NSSize(width: 900, height: 1_200)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.center()
        super.init(window: window)
        configureContent()
        restoreSettings()
        dashboardKeyMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown
        ) { [weak self] event in
            if event.keyCode == 53,
               event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
               self?.window?.isKeyWindow == true {
                self?.window?.orderOut(nil)
                return nil
            }
            guard
                let self,
                self.window?.isKeyWindow == true,
                event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    == .command,
                let value = event.charactersIgnoringModifiers,
                let number = Int(value),
                (1...self.pages.count).contains(number)
            else { return event }
            self.showPage(number - 1)
            return nil
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let dashboardKeyMonitor {
            NSEvent.removeMonitor(dashboardKeyMonitor)
        }
    }

    func show() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func showSettings() {
        show()
        showPage(5)
    }

    func showChangelog() {
        show()
        showPage(4)
    }

    func toggle() {
        if window?.isVisible == true {
            window?.orderOut(nil)
        } else {
            show()
        }
    }

    func updateActivity(activity: String, category: String, detail: String?) {
        monitorStatusLabel.stringValue = "● Monitoring locally"
        monitorStatusLabel.textColor = .systemGreen
        activityLabel.stringValue = "\(activity) · \(category.capitalized)"
        activityDetailLabel.stringValue =
            detail?.isEmpty == false ? detail! : "No page/project detail"
        activityDetailLabel.toolTip = detail
    }

    func updateTask(_ title: String?) {
        taskLabel.stringValue = title ?? "No task selected"
        taskLabel.toolTip = title
        homeTaskLabel.stringValue = title ?? "No task selected"
        homeTaskLabel.toolTip = title
    }

    func updateWorkspace(_ path: String) {
        workspaceLabel.stringValue = path
        workspaceLabel.toolTip = path
        homeWorkspaceLabel.stringValue = path
        homeWorkspaceLabel.toolTip = path
    }

    func updateDiarySettings(path: String, filenameTemplate: String) {
        diaryFolderLabel.stringValue = path
        diaryFolderLabel.toolTip = path
        diaryFilenameField.stringValue = filenameTemplate
    }

    func updateInternalStorage(path: String, size: String) {
        internalDataLabel.stringValue = "Internal state · \(size)\n\(path)"
        internalDataLabel.toolTip = path
    }

    func updateBubbleVisibility(_ visible: Bool) {
        bubbleCheckbox.state = visible ? .on : .off
    }

    func updateFocus(active: Bool, remainingSeconds: Int? = nil) {
        if active {
            timerLabel.stringValue = Self.timeString(
                max(0, remainingSeconds ?? durationSeconds())
            )
            focusStateLabel.stringValue = "Focus session running"
            startButton.isEnabled = false
            stopButton.isEnabled = true
            durationField.isEnabled = false
        } else {
            timerLabel.stringValue = Self.timeString(durationSeconds())
            focusStateLabel.stringValue = "Ready to focus"
            startButton.isEnabled = true
            stopButton.isEnabled = false
            durationField.isEnabled = true
        }
    }

    func updateProgress(_ result: [String: Any]) {
        progressView.update(result: result)
        rulesView.update(result: result)
        cardsView.update(result: result)
        challengeView.update(
            definitions: result["challenge_definitions"] as? [[String: Any]] ?? [],
            runs: result["challenge_runs"] as? [[String: Any]] ?? [],
            log: result["challenge_log"] as? [[String: Any]] ?? []
        )
        let today = result["today_seconds"] as? Int ?? 0
        let streak = result["current_streak"] as? Int ?? 0
        let allCards = result["all_cards"] as? [[String: Any]] ?? []
        let collected = result["collected_cards"] as? [[String: Any]] ?? []
        let curses = result["active_curses"] as? [[String: Any]] ?? []
        homeProgressLabel.stringValue =
            "Today \(CompanionFormatting.duration(today)) · "
            + "\(streak)-day streak · \(collected.count)/\(allCards.count) cards · "
            + "\(curses.count) active curses"
    }

    func updateSpriteSelection(_ id: String) {
        spritePicker.selectItem(
            withTitle: id == "original" ? "Original Companion" : "Ironclad"
        )
    }

    private func configureContent() {
        guard let content = window?.contentView else { return }
        content.appearance = NSAppearance(named: .aqua)
        content.wantsLayer = true
        content.layer?.backgroundColor = CompanionTheme.cream.cgColor
        monitorStatusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        monitorStatusLabel.textColor = .secondaryLabelColor
        activityLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        activityLabel.lineBreakMode = .byTruncatingTail
        activityLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        activityDetailLabel.font = .systemFont(ofSize: 11)
        activityDetailLabel.textColor = .secondaryLabelColor
        activityDetailLabel.lineBreakMode = .byTruncatingMiddle
        activityDetailLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )

        timerLabel.font = .monospacedDigitSystemFont(ofSize: 36, weight: .semibold)
        timerLabel.alignment = .center
        focusStateLabel.alignment = .center
        focusStateLabel.textColor = .secondaryLabelColor
        durationField.alignment = .right
        durationField.widthAnchor.constraint(equalToConstant: 52).isActive = true
        startButton.target = self
        startButton.action = #selector(startFocus)
        startButton.keyEquivalent = "\r"
        stopButton.target = self
        stopButton.action = #selector(stopFocus)
        stopButton.isEnabled = false

        let chooseWorkspace = NSButton(
            title: "Choose working folder…",
            target: self,
            action: #selector(chooseWorkspace)
        )
        let refreshTasks = NSButton(
            title: "Refresh tasks",
            target: self,
            action: #selector(refreshTasks)
        )
        let workspaceButtons = horizontal(
            [chooseWorkspace, refreshTasks],
            equal: true
        )
        workspaceLabel.lineBreakMode = .byTruncatingMiddle
        workspaceLabel.textColor = .secondaryLabelColor
        workspaceLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        let chooseDiaryFolder = NSButton(
            title: "Choose diary folder or file…",
            target: self,
            action: #selector(chooseDiaryFolder)
        )
        let automaticDiary = NSButton(
            title: "Use automatic",
            target: self,
            action: #selector(useAutomaticDiary)
        )
        let diaryTargetButtons = horizontal(
            [chooseDiaryFolder, automaticDiary],
            equal: true
        )
        diaryFolderLabel.lineBreakMode = .byTruncatingMiddle
        diaryFolderLabel.textColor = .secondaryLabelColor
        diaryFolderLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        diaryFilenameField.placeholderString = "{date}.md"
        diaryFilenameField.target = self
        diaryFilenameField.action = #selector(diaryFilenameChanged)
        let diaryFilenameRow = horizontal(
            [
                NSTextField(labelWithString: "Daily filename"),
                diaryFilenameField,
            ]
        )
        internalDataLabel.lineBreakMode = .byTruncatingMiddle
        internalDataLabel.maximumNumberOfLines = 2
        internalDataLabel.textColor = .secondaryLabelColor
        internalDataLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        let revealInternalData = NSButton(
            title: "Reveal internal state in Finder",
            target: self,
            action: #selector(revealInternalData)
        )
        for label in [taskLabel, homeTaskLabel, homeWorkspaceLabel] {
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(
                .defaultLow,
                for: .horizontal
            )
        }
        homeWorkspaceLabel.font = .systemFont(ofSize: 10)
        homeWorkspaceLabel.textColor = .tertiaryLabelColor
        homeProgressLabel.font = .systemFont(ofSize: 13, weight: .medium)

        let durationRow = horizontal(
            [
                NSTextField(labelWithString: "Duration"),
                durationField,
                NSTextField(labelWithString: "minutes"),
            ]
        )
        let focusButtons = horizontal([startButton, stopButton], equal: true)

        modifierPicker.addItems(withTitles: GlobalShortcutManager.modifierNames)
        startKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        stopKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        chooseTaskKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        completeTaskKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        dashboardKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        bubbleKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        captureTextKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        captureImageKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        codexChatKeyPicker.addItems(withTitles: GlobalShortcutManager.keys)
        for picker in [
            modifierPicker,
            startKeyPicker,
            stopKeyPicker,
            chooseTaskKeyPicker,
            completeTaskKeyPicker,
            dashboardKeyPicker,
            bubbleKeyPicker,
            captureTextKeyPicker,
            captureImageKeyPicker,
            codexChatKeyPicker,
        ] {
            picker.target = self
            picker.action = #selector(shortcutChanged)
        }
        for label in [
            stopModifierLabel,
            chooseTaskModifierLabel,
            completeTaskModifierLabel,
            dashboardModifierLabel,
            bubbleModifierLabel,
            captureTextModifierLabel,
            captureImageModifierLabel,
            codexChatModifierLabel,
        ] {
            label.textColor = .secondaryLabelColor
        }
        let startShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Start"),
                modifierPicker,
                NSTextField(labelWithString: "+"),
                startKeyPicker,
            ]
        )
        let stopShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Stop"),
                stopModifierLabel,
                NSTextField(labelWithString: "+"),
                stopKeyPicker,
            ]
        )
        let chooseTaskShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Choose task"),
                chooseTaskModifierLabel,
                NSTextField(labelWithString: "+"),
                chooseTaskKeyPicker,
            ]
        )
        let completeTaskShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Complete task"),
                completeTaskModifierLabel,
                NSTextField(labelWithString: "+"),
                completeTaskKeyPicker,
            ]
        )
        let dashboardShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Show dashboard"),
                dashboardModifierLabel,
                NSTextField(labelWithString: "+"),
                dashboardKeyPicker,
            ]
        )
        let bubbleShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Toggle bubble"),
                bubbleModifierLabel,
                NSTextField(labelWithString: "+"),
                bubbleKeyPicker,
            ]
        )
        let captureTextShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Capture thought"),
                captureTextModifierLabel,
                NSTextField(labelWithString: "+"),
                captureTextKeyPicker,
            ]
        )
        let captureImageShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Capture screenshot"),
                captureImageModifierLabel,
                NSTextField(labelWithString: "+"),
                captureImageKeyPicker,
            ]
        )
        let codexChatShortcutRow = horizontal(
            [
                NSTextField(labelWithString: "Ask GPT-5.6 Luna"),
                codexChatModifierLabel,
                NSTextField(labelWithString: "+"),
                codexChatKeyPicker,
            ]
        )

        autoStartCheckbox.target = self
        autoStartCheckbox.action = #selector(autoStartChanged)
        let triggerButtons = Self.workTriggerOptions.map { name, bundleID in
            let checkbox = NSButton(
                checkboxWithTitle: name,
                target: self,
                action: #selector(autoStartChanged)
            )
            triggerCheckboxes[bundleID] = checkbox
            return checkbox
        }
        let triggerGrid = NSGridView(views: stride(from: 0, to: triggerButtons.count, by: 3).map {
            Array(triggerButtons[$0..<min($0 + 3, triggerButtons.count)])
        })
        triggerGrid.columnSpacing = 10
        triggerGrid.rowSpacing = 4

        bubbleCheckbox.target = self
        bubbleCheckbox.action = #selector(toggleBubble)
        spritePicker.addItems(withTitles: ["Ironclad", "Original Companion"])
        spritePicker.target = self
        spritePicker.action = #selector(spriteChanged)
        let spriteRow = horizontal(
            [
                NSTextField(labelWithString: "Character"),
                spritePicker,
            ]
        )
        let privacyNote = NSTextField(
            wrappingLabelWithString:
                "Window/project details and usage logs stay on this Mac. Browser titles require Accessibility permission; shortcuts do not."
        )
        privacyNote.font = .systemFont(ofSize: 10)
        privacyNote.textColor = .tertiaryLabelColor
        privacyNote.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )

        progressView.onDaySelected = { [weak self] date in
            self?.onActivityDaySelected?(date)
        }
        cardsView.onExportLoadout = { [weak self] selections in
            self?.onExportLoadout?(selections)
        }
        challengeView.onCreate = { [weak self] payload in
            self?.onCreateChallenge?(payload)
        }
        challengeView.onUpdate = { [weak self] definitionID, payload in
            self?.onUpdateChallenge?(definitionID, payload)
        }
        challengeView.onStart = { [weak self] definitionID in
            self?.onStartChallenge?(definitionID)
        }
        challengeView.onCancel = { [weak self] runID in
            self?.onCancelChallenge?(runID)
        }
        challengeView.onArchive = { [weak self] definitionID in
            self?.onArchiveChallenge?(definitionID)
        }
        let home = scrollPage(
            views: [
                section(
                    title: "Focus now",
                    views: [timerLabel, focusStateLabel, durationRow, focusButtons]
                ),
                separator(),
                section(
                    title: "Current task",
                    views: [homeTaskLabel, homeWorkspaceLabel]
                ),
                separator(),
                section(
                    title: "On screen",
                    views: [monitorStatusLabel, activityLabel, activityDetailLabel]
                ),
                separator(),
                section(title: "Today", views: [homeProgressLabel]),
                separator(),
                section(title: "Work streak & activity", views: [progressView]),
                NSTextField(
                    wrappingLabelWithString:
                        "Each square is one day. Select it to generate and open that day's computer-usage Markdown."
                ),
            ]
        )
        let cards = scrollPage(
            views: [
                section(
                    title: "Cards & collection",
                    views: [cardsView]
                )
            ]
        )
        let rules = scrollPage(
            views: [
                section(
                    title: "Reward & self-control rules",
                    views: [rulesView]
                )
            ]
        )
        let challenge = scrollPage(
            views: [
                section(
                    title: "Challenges",
                    views: [challengeView]
                )
            ]
        )
        let openChangelog = NSButton(
            title: "Open changelog",
            target: self,
            action: #selector(showChangelogPage)
        )
        let settings = scrollPage(
            views: [
                section(
                    title: "Project changelog & code index",
                    views: [
                        openChangelog,
                        NSTextField(
                            wrappingLabelWithString:
                                "Review every companion change and jump from its code links directly into VS Code."
                        ),
                    ]
                ),
                separator(),
                section(
                    title: "Working folder",
                    views: [workspaceLabel, workspaceButtons, taskLabel]
                ),
                separator(),
                section(
                    title: "Quick-capture diary",
                    views: [
                        diaryFolderLabel,
                        diaryTargetButtons,
                        diaryFilenameRow,
                        NSTextField(
                            wrappingLabelWithString:
                                "Automatic uses the visible workspace diary. With no workspace or explicit target, capture is disabled. A selected Markdown file is always appended directly; {date} only applies to folders."
                        ),
                    ]
                ),
                separator(),
                section(
                    title: "Global shortcuts",
                    views: [
                        startShortcutRow,
                        stopShortcutRow,
                        chooseTaskShortcutRow,
                        completeTaskShortcutRow,
                        dashboardShortcutRow,
                        bubbleShortcutRow,
                        captureTextShortcutRow,
                        captureImageShortcutRow,
                        codexChatShortcutRow,
                    ]
                ),
                separator(),
                section(
                    title: "Auto-start work apps",
                    views: [autoStartCheckbox, triggerGrid]
                ),
                separator(),
                section(
                    title: "Companion",
                    views: [spriteRow, bubbleCheckbox]
                ),
                separator(),
                section(
                    title: "Storage transparency",
                    views: [
                        internalDataLabel,
                        revealInternalData,
                        NSTextField(
                            wrappingLabelWithString:
                                "This SQLite file stores focus/reward state. Diary captures, screenshots, activity logs, and daily reports stay only at the visible targets above."
                        ),
                    ]
                ),
                privacyNote,
            ]
        )
        let changelog = ChangelogView()
        pages = [home, rules, cards, challenge, changelog, settings]

        navigation.selectedSegment = 0
        navigation.appearance = NSAppearance(named: .aqua)
        navigation.target = self
        navigation.action = #selector(navigationChanged)
        navigation.segmentDistribution = .fillEqually
        navigation.toolTip = "Pages · keyboard shortcuts ⌘1 through ⌘6"
        navigation.translatesAutoresizingMaskIntoConstraints = false
        pageHost.translatesAutoresizingMaskIntoConstraints = false
        pageHost.wantsLayer = true
        pageHost.layer?.backgroundColor = CompanionTheme.cream.cgColor
        content.addSubview(navigation)
        content.addSubview(pageHost)
        for page in pages {
            page.translatesAutoresizingMaskIntoConstraints = false
            pageHost.addSubview(page)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
                page.topAnchor.constraint(equalTo: pageHost.topAnchor),
                page.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),
            ])
        }

        NSLayoutConstraint.activate([
            navigation.leadingAnchor.constraint(
                equalTo: content.leadingAnchor,
                constant: 12
            ),
            navigation.trailingAnchor.constraint(
                equalTo: content.trailingAnchor,
                constant: -12
            ),
            navigation.topAnchor.constraint(
                equalTo: content.topAnchor,
                constant: 12
            ),
            navigation.heightAnchor.constraint(equalToConstant: 30),
            pageHost.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pageHost.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pageHost.topAnchor.constraint(
                equalTo: navigation.bottomAnchor,
                constant: 8
            ),
            pageHost.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        showPage(0)
    }

    private func scrollPage(views: [NSView]) -> NSScrollView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 14
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let document = FlippedDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.wantsLayer = true
        document.layer?.backgroundColor = CompanionTheme.cream.cgColor
        document.addSubview(stack)
        let scroll = NSScrollView()
        scroll.documentView = document
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = CompanionTheme.cream
        scroll.contentView.drawsBackground = true
        scroll.contentView.backgroundColor = CompanionTheme.cream
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(
                equalTo: document.leadingAnchor,
                constant: 20
            ),
            stack.trailingAnchor.constraint(
                equalTo: document.trailingAnchor,
                constant: -20
            ),
            stack.topAnchor.constraint(
                equalTo: document.topAnchor,
                constant: 14
            ),
            stack.bottomAnchor.constraint(
                equalTo: document.bottomAnchor,
                constant: -18
            ),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        return scroll
    }

    private func showPage(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        navigation.selectedSegment = index
        for (pageIndex, page) in pages.enumerated() {
            page.isHidden = pageIndex != index
        }
    }

    private func restoreSettings() {
        let defaults = UserDefaults.standard
        if defaults.integer(forKey: "shortcutConfigurationVersion") < 2 {
            defaults.set("Option", forKey: "shortcutModifiers")
            defaults.set(2, forKey: "shortcutConfigurationVersion")
        }
        autoStartCheckbox.state = defaults.bool(forKey: "autoStartWork") ? .on : .off
        let savedTriggers = Set(
            defaults.stringArray(forKey: "workTriggerBundleIDs")
                ?? ["com.microsoft.VSCode"]
        )
        for (bundleID, checkbox) in triggerCheckboxes {
            checkbox.state = savedTriggers.contains(bundleID) ? .on : .off
        }
        modifierPicker.selectItem(
            withTitle: defaults.string(forKey: "shortcutModifiers")
                ?? "Option"
        )
        stopModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        chooseTaskModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        completeTaskModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        dashboardModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        bubbleModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        captureTextModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        captureImageModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        codexChatModifierLabel.stringValue =
            modifierPicker.titleOfSelectedItem ?? "Option"
        startKeyPicker.selectItem(
            withTitle: (defaults.string(forKey: "startShortcutKey") ?? "f").uppercased()
        )
        stopKeyPicker.selectItem(
            withTitle: (defaults.string(forKey: "stopShortcutKey") ?? "g").uppercased()
        )
        chooseTaskKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "chooseTaskShortcutKey") ?? "t").uppercased()
        )
        completeTaskKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "completeTaskShortcutKey") ?? "d").uppercased()
        )
        dashboardKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "dashboardShortcutKey") ?? "h").uppercased()
        )
        bubbleKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "bubbleShortcutKey") ?? "b").uppercased()
        )
        captureTextKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "captureTextShortcutKey") ?? "n").uppercased()
        )
        captureImageKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "captureImageShortcutKey") ?? "i").uppercased()
        )
        codexChatKeyPicker.selectItem(
            withTitle:
                (defaults.string(forKey: "codexChatShortcutKey") ?? "l").uppercased()
        )
        updateSpriteSelection(
            defaults.string(forKey: "companionSpriteID") ?? "ironclad"
        )
    }

    private func section(title: String, views: [NSView]) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .bold)
        let stack = NSStackView(views: [heading] + views)
        stack.orientation = .vertical
        stack.spacing = 6
        stack.alignment = .leading
        for view in views {
            view.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor).isActive = true
        }
        if views.contains(where: { $0 === timerLabel }) {
            timerLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            focusStateLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for expansiveView in [
            progressView,
            rulesView,
            cardsView,
            challengeView,
        ] {
            if views.contains(where: { $0 === expansiveView }) {
                expansiveView.widthAnchor.constraint(
                    equalTo: stack.widthAnchor
                ).isActive = true
            }
        }
        return stack
    }

    private func horizontal(_ views: [NSView], equal: Bool = false) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        if equal { stack.distribution = .fillEqually }
        return stack
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return box
    }

    private func durationSeconds() -> Int {
        let minutes = min(240, max(1, durationField.integerValue))
        durationField.integerValue = minutes
        return minutes * 60
    }

    private static func timeString(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    @objc private func startFocus() {
        onStartFocus?(durationSeconds())
    }

    @objc private func stopFocus() {
        onStopFocus?()
    }

    @objc private func chooseWorkspace() {
        onChooseWorkspace?()
    }

    @objc private func chooseDiaryFolder() {
        onChooseDiaryFolder?()
    }

    @objc private func useAutomaticDiary() {
        onUseAutomaticDiary?()
    }

    @objc private func revealInternalData() {
        onRevealInternalData?()
    }

    @objc private func diaryFilenameChanged() {
        let value = diaryFilenameField.stringValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if DiaryStore.validTemplate(value) {
            onDiaryFilenameTemplateChanged?(value)
        } else {
            NSSound.beep()
            diaryFilenameField.stringValue = "{date}.md"
            onDiaryFilenameTemplateChanged?("{date}.md")
        }
    }

    @objc private func refreshTasks() {
        onRefreshTasks?()
    }

    @objc private func toggleBubble() {
        onBubbleVisibilityChanged?(bubbleCheckbox.state == .on)
    }

    @objc private func shortcutChanged() {
        let modifier = modifierPicker.titleOfSelectedItem ?? "Option"
        for label in [
            stopModifierLabel,
            chooseTaskModifierLabel,
            completeTaskModifierLabel,
            dashboardModifierLabel,
            bubbleModifierLabel,
            captureTextModifierLabel,
            captureImageModifierLabel,
            codexChatModifierLabel,
        ] {
            label.stringValue = modifier
        }
        onShortcutChanged?(
            startKeyPicker.titleOfSelectedItem ?? "F",
            stopKeyPicker.titleOfSelectedItem ?? "G",
            chooseTaskKeyPicker.titleOfSelectedItem ?? "T",
            completeTaskKeyPicker.titleOfSelectedItem ?? "D",
            dashboardKeyPicker.titleOfSelectedItem ?? "H",
            bubbleKeyPicker.titleOfSelectedItem ?? "B",
            captureTextKeyPicker.titleOfSelectedItem ?? "N",
            captureImageKeyPicker.titleOfSelectedItem ?? "I",
            codexChatKeyPicker.titleOfSelectedItem ?? "L",
            modifier
        )
    }

    @objc private func autoStartChanged() {
        let defaults = UserDefaults.standard
        defaults.set(autoStartEnabled, forKey: "autoStartWork")
        defaults.set(Array(selectedWorkTriggers), forKey: "workTriggerBundleIDs")
        onAutoStartChanged?(autoStartEnabled, selectedWorkTriggers)
    }

    @objc private func navigationChanged() {
        showPage(navigation.selectedSegment)
    }

    @objc private func showChangelogPage() {
        showChangelog()
        onShowChangelog?()
    }

    @objc private func spriteChanged() {
        let id = spritePicker.titleOfSelectedItem == "Original Companion"
            ? "original"
            : "ironclad"
        onSpriteChanged?(id)
    }
}
