import AppKit
import CoreGraphics
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

private final class CompanionBubblePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct CompanionSpriteStyle {
        let id: String
        let resourceName: String
        let noteCaptureResourceName: String
        let horizontalAnchors: [[CGFloat]]
        let bottomBleedClip: [CGFloat]
    }

    private static let spriteStyles = [
        CompanionSpriteStyle(
            id: "ironclad",
            resourceName: "companion-sprites",
            noteCaptureResourceName: "ironclad-note-capture",
            horizontalAnchors: [
                [0.573, 0.539, 0.488, 0.437],
                [0.563, 0.515, 0.467, 0.435],
                [0.571, 0.533, 0.502, 0.459],
                [0.542, 0.506, 0.466, 0.431],
            ],
            bottomBleedClip: [0, 0, 0, 0]
        ),
        CompanionSpriteStyle(
            id: "original",
            resourceName: "original-companion-sprites",
            noteCaptureResourceName: "original-note-capture",
            horizontalAnchors: [
                [0.609, 0.555, 0.469, 0.324],
                [0.596, 0.542, 0.448, 0.313],
                [0.574, 0.563, 0.435, 0.360],
                [0.590, 0.544, 0.447, 0.373],
            ],
            bottomBleedClip: [0, 18, 28, 0]
        ),
    ]

    private struct TaskSelection {
        let id: String
        let title: String
        let path: String
        let lineIndex: Int
    }

    private let core = CoreClient()
    private let monitor = ActivityMonitor()
    private let cloudEvents = CloudEventReceiver()
    private let controlPanel = ControlPanelController()
    private let workspace = WorkspaceManager()
    private let diary = DiaryStore()
    private let shortcuts = GlobalShortcutManager()
    private let quickCapture = QuickCaptureController()
    private let codexChat = CodexChatController()
    private let luna = CodexLunaClient()
    private var panel: NSPanel!
    private var spriteView: SpriteView!
    private var bubblePanel: NSPanel?
    private var statusBubbleView: StatusBubbleView?
    private var statusItem: NSStatusItem!
    private var activityStatusItem: NSMenuItem!
    private var startFocusItem: NSMenuItem!
    private var stopFocusItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var clickThroughItem: NSMenuItem!
    private var bubbleToggleItem: NSMenuItem!
    private var taskStatusItem: NSMenuItem!
    private var focusStatusTimer: Timer?
    private var dailySummaryTimer: Timer?
    private var selectedTask: TaskSelection?
    private var recentTasks: [WorkspaceTask] = []
    private var isStoppingFocus = false
    private var isStartingFocus = false
    private var focusDurationSeconds = 1500
    private var currentFocusRemaining: Int?
    private var lastReportedFocusElapsed: Int?
    private var todayWorkSeconds = 0
    private var isFocusActive = false
    private var lastObservedBundleID: String?
    private var hasLoadedInitialFocusState = false
    private var hasLoadedWorkspaceTasks = false
    private var restoredActiveTaskID: String?
    private var selectMostRecentTaskAfterRefresh = false
    private var isQuickCaptureActive = false
    private var quickCaptureImageURL: URL?
    private var quickCaptureRestoreState: SpriteState = .idle
    private var screenshotProcess: Process?
    private var diaryErrorBubbleOriginallyVisible: Bool?
    private var diaryErrorRestoreState: SpriteState?
    private var notificationBubbleOriginallyVisible: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        createSpritePanel()
        createStatusBubble()
        configureControlPanel()
        createMenu()
        configureNotifications()
        configureCore()
        configureMonitor()
        core.start()
        updateInternalStorageUI()
        controlPanel.updateWorkspace(workspace.displayPath)
        controlPanel.updateDiarySettings(
            path: diaryTargetDisplayPath(),
            filenameTemplate: diary.filenameTemplate
        )
        refreshWorkspaceTasks()
        refreshTodayWorkTime()
        refreshProgress()
        startDailySummaryPolling()
        refreshDailyArtifacts()
        refreshFocusStatus()
        monitor.start()
        configureShortcuts()
        shortcuts.start()
        configureCloudEvents()
        cloudEvents.start()
        controlPanel.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        cloudEvents.stop()
        dailySummaryTimer?.invalidate()
        shortcuts.stop()
        luna.shutdown()
        core.stop()
    }

    private func createSpritePanel() {
        let savedID =
            UserDefaults.standard.string(forKey: "companionSpriteID")
            ?? "ironclad"
        let style =
            Self.spriteStyles.first { $0.id == savedID }
            ?? Self.spriteStyles[0]
        guard
            let resource = Bundle.module.url(
                forResource: style.resourceName,
                withExtension: "png"
            ),
            let sheet = NSImage(contentsOf: resource),
            let noteCaptureResource = Bundle.module.url(
                forResource: style.noteCaptureResourceName,
                withExtension: "png"
            ),
            let noteCaptureImage = NSImage(contentsOf: noteCaptureResource)
        else {
            fatalError("Missing companion sprite sheet")
        }
        let size = NSSize(width: 176, height: 176)
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        spriteView = SpriteView(
            frame: NSRect(origin: .zero, size: size),
            sheet: sheet,
            noteCaptureImage: noteCaptureImage,
            horizontalAnchors: style.horizontalAnchors,
            bottomBleedClip: style.bottomBleedClip
        )
        panel.contentView = spriteView

        if let saved = UserDefaults.standard.string(forKey: "spriteFrame"),
           let frame = NSRectFromString(saved) as NSRect? {
            panel.setFrame(frame, display: false)
        } else if let visible = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(
                    x: visible.maxX - size.width - 24,
                    y: visible.minY + 24
                )
            )
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            UserDefaults.standard.set(
                NSStringFromRect(window.frame),
                forKey: "spriteFrame"
            )
            self?.positionStatusBubble()
        }
        panel.orderFrontRegardless()
    }

    private func createStatusBubble() {
        let size = NSSize(width: 320, height: 118)
        let bubble = CompanionBubblePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.hasShadow = true
        bubble.level = .floating
        bubble.hidesOnDeactivate = false
        bubble.ignoresMouseEvents = false
        bubble.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        bubble.contentMinSize = NSSize(width: 320, height: 110)
        bubble.contentMaxSize = NSSize(width: 320, height: 360)
        let view = StatusBubbleView(frame: NSRect(origin: .zero, size: size))
        bubble.contentView = view
        bubblePanel = bubble
        statusBubbleView = view
        view.onPreferredSizeChanged = { [weak self] preferredSize in
            self?.resizeStatusBubble(to: preferredSize)
        }
        resizeStatusBubble(to: view.preferredBubbleSize())
        positionStatusBubble()
        setBubbleVisible(savedBubbleVisibility())
    }

    private func resizeStatusBubble(to size: NSSize) {
        guard let bubblePanel else { return }
        let compactSize = NSSize(
            width: 320,
            height: min(360, max(110, size.height))
        )
        guard
            abs(bubblePanel.frame.width - compactSize.width) >= 1
                || abs(bubblePanel.frame.height - compactSize.height) >= 1
        else { return }
        bubblePanel.setContentSize(compactSize)
        positionStatusBubble()
    }

    private func positionStatusBubble() {
        guard
            let bubblePanel,
            let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        else { return }
        let gap: CGFloat = 6
        let margin: CGFloat = 8
        let desiredX = panel.frame.midX - bubblePanel.frame.width / 2
        let x = min(
            max(desiredX, visible.minX + margin),
            visible.maxX - bubblePanel.frame.width - margin
        )
        let desiredY = panel.frame.maxY + gap
        let y = min(
            max(desiredY, visible.minY + margin),
            visible.maxY - bubblePanel.frame.height - margin
        )
        bubblePanel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func createMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "flame.fill",
            accessibilityDescription: "Desktop Companion"
        )
        let menu = NSMenu()
        let dashboard = menu.addItem(
            withTitle: "Open Dashboard…",
            action: #selector(showDashboard),
            keyEquivalent: "d"
        )
        dashboard.target = self
        activityStatusItem = menu.addItem(
            withTitle: "Activity: waiting for monitor",
            action: nil,
            keyEquivalent: ""
        )
        activityStatusItem.isEnabled = false
        menu.addItem(.separator())
        startFocusItem = menu.addItem(
            withTitle: "Start 25-minute focus",
            action: #selector(startFocus),
            keyEquivalent: "f"
        )
        startFocusItem.target = self
        stopFocusItem = menu.addItem(
            withTitle: "Stop focus",
            action: #selector(stopFocus),
            keyEquivalent: ""
        )
        stopFocusItem.target = self
        stopFocusItem.isEnabled = false
        let chooseTask = menu.addItem(
            withTitle: "Choose working folder…",
            action: #selector(chooseWorkingFolder),
            keyEquivalent: ""
        )
        chooseTask.target = self
        taskStatusItem = menu.addItem(
            withTitle: "Task: none",
            action: nil,
            keyEquivalent: ""
        )
        taskStatusItem.isEnabled = false
        menu.addItem(.separator())
        let askLuna = menu.addItem(
            withTitle: "Ask GPT-5.6 Luna…",
            action: #selector(showCodexChat),
            keyEquivalent: ""
        )
        askLuna.target = self
        menu.addItem(.separator())
        let rewards = menu.addItem(
            withTitle: "Review card reward…",
            action: #selector(reviewCardReward),
            keyEquivalent: ""
        )
        rewards.target = self
        let export = menu.addItem(
            withTitle: "Export Slay the Spire 2 loadout…",
            action: #selector(exportSlayTheSpireLoadout),
            keyEquivalent: ""
        )
        export.target = self
        menu.addItem(.separator())

        let accessibility = menu.addItem(
            withTitle: "Enable browser-title detection…",
            action: #selector(requestAccessibility),
            keyEquivalent: ""
        )
        accessibility.target = self
        clickThroughItem = menu.addItem(
            withTitle: "Click through sprite",
            action: #selector(toggleClickThrough),
            keyEquivalent: ""
        )
        clickThroughItem.target = self
        bubbleToggleItem = menu.addItem(
            withTitle: "Show status bubble",
            action: #selector(toggleStatusBubble),
            keyEquivalent: ""
        )
        bubbleToggleItem.target = self
        bubbleToggleItem.state = savedBubbleVisibility() ? .on : .off
        launchAtLoginItem = menu.addItem(
            withTitle: "Launch at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        let quit = menu.addItem(
            withTitle: "Quit Desktop Companion",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        statusItem.menu = menu
    }

    private func configureControlPanel() {
        controlPanel.onStartFocus = { [weak self] durationSeconds in
            self?.beginFocus(durationSeconds: durationSeconds)
        }
        controlPanel.onStopFocus = { [weak self] in
            self?.finishFocus()
        }
        controlPanel.onChooseWorkspace = { [weak self] in
            self?.chooseWorkingFolder()
        }
        controlPanel.onChooseDiaryFolder = { [weak self] in
            self?.chooseDiaryFolder()
        }
        controlPanel.onUseAutomaticDiary = { [weak self] in
            guard let self else { return }
            self.diary.useAutomaticTarget()
            self.controlPanel.updateDiarySettings(
                path: self.diaryTargetDisplayPath(),
                filenameTemplate: self.diary.filenameTemplate
            )
        }
        controlPanel.onRevealInternalData = { [weak self] in
            self?.revealInternalData()
        }
        controlPanel.onDiaryFilenameTemplateChanged = { [weak self] template in
            guard let self else { return }
            self.diary.filenameTemplate = template
            self.controlPanel.updateDiarySettings(
                path: self.diaryTargetDisplayPath(),
                filenameTemplate: self.diary.filenameTemplate
            )
        }
        controlPanel.onRefreshTasks = { [weak self] in
            self?.refreshWorkspaceTasks()
        }
        controlPanel.onBubbleVisibilityChanged = { [weak self] visible in
            self?.setBubbleVisible(visible)
        }
        controlPanel.onActivityDaySelected = { [weak self] date in
            self?.openActivityLog(for: date)
        }
        controlPanel.onSpriteChanged = { [weak self] id in
            self?.applySprite(id: id)
        }
        controlPanel.onExportLoadout = { [weak self] selections in
            self?.exportLoadout(selections: selections)
        }
        let finishChallengeMutation: ([String: Any]) -> Void = { [weak self] response in
            guard let self else { return }
            if response["ok"] as? Bool == true {
                self.refreshProgress()
            } else {
                let error = response["error"] as? [String: Any]
                self.notify(
                    title: error?["message"] as? String ?? "Unable to update challenge"
                )
            }
        }
        controlPanel.onCreateChallenge = { [weak self] payload in
            self?.core.send(
                type: "challenge.create",
                payload: payload,
                completion: finishChallengeMutation
            )
        }
        controlPanel.onUpdateChallenge = { [weak self] definitionID, payload in
            self?.core.send(
                type: "challenge.update",
                payload: payload.merging(["definition_id": definitionID]) { _, new in new },
                completion: finishChallengeMutation
            )
        }
        controlPanel.onStartChallenge = { [weak self] definitionID in
            self?.core.send(
                type: "challenge.start",
                payload: ["definition_id": definitionID],
                completion: finishChallengeMutation
            )
        }
        controlPanel.onCancelChallenge = { [weak self] runID in
            self?.core.send(
                type: "challenge.cancel",
                payload: ["run_id": runID],
                completion: finishChallengeMutation
            )
        }
        controlPanel.onArchiveChallenge = { [weak self] definitionID in
            self?.core.send(
                type: "challenge.archive",
                payload: ["definition_id": definitionID],
                completion: finishChallengeMutation
            )
        }
        controlPanel.onShortcutChanged = {
            [weak self] startKey, stopKey, taskKey, completeKey, dashboardKey,
            bubbleKey, captureTextKey, captureImageKey, codexChatKey, modifiers in
            self?.shortcuts.update(
                startKey: startKey,
                stopKey: stopKey,
                chooseTaskKey: taskKey,
                completeTaskKey: completeKey,
                dashboardKey: dashboardKey,
                bubbleKey: bubbleKey,
                captureTextKey: captureTextKey,
                captureImageKey: captureImageKey,
                codexChatKey: codexChatKey,
                modifierName: modifiers
            )
        }
        controlPanel.updateBubbleVisibility(savedBubbleVisibility())
        controlPanel.updateSpriteSelection(
            UserDefaults.standard.string(forKey: "companionSpriteID")
                ?? "ironclad"
        )
        spriteView.onDoubleClick = { [weak self] in
            self?.toggleBubbleVisibility()
        }
        spriteView.onRightClick = { [weak self] in
            self?.controlPanel.toggle()
        }
        statusBubbleView?.onTaskSelected = { [weak self] index in
            guard let self else { return }
            if let index {
                self.selectRecentTask(at: index)
            } else {
                self.selectedTask = nil
                self.selectCurrentTask(nil)
                self.updateTaskUI()
            }
        }
        statusBubbleView?.onStartFocus = { [weak self] in
            guard let self else { return }
            self.beginFocus(
                durationSeconds: self.controlPanel.configuredDurationSeconds
            )
        }
        statusBubbleView?.onStopFocus = { [weak self] in
            self?.finishFocus()
        }
        statusBubbleView?.onCompleteTask = { [weak self] in
            self?.completeSelectedTask()
        }
        quickCapture.onSubmit = { [weak self] text in
            self?.saveQuickCapture(text: text)
        }
        quickCapture.onCancel = { [weak self] in
            self?.cancelQuickCapture()
        }
        codexChat.onSubmit = { [weak self] prompt in
            self?.sendToLuna(prompt)
        }
        codexChat.onNewConversation = { [weak self] in
            self?.luna.reset()
        }
        luna.onDelta = { [weak self] delta in
            self?.codexChat.appendAssistantDelta(delta)
        }
        luna.onProgress = { [weak self] status in
            self?.codexChat.updateProgress(status)
        }
        luna.onTurnCompleted = { [weak self] error in
            self?.codexChat.finishResponse(error: error)
        }
    }

    private func configureCore() {
        core.onEffect = { [weak self] effect in
            guard let self else { return }
            switch effect.type {
            case "sprite.state":
                if let state = effect.state {
                    self.setSpriteState(state)
                }
            case "notification":
                self.notify(title: effect.title ?? "Desktop Companion")
            case "challenge.changed":
                self.refreshProgress()
            default:
                break
            }
        }
        core.onError = { message in
            NSLog("%@", message)
        }
    }

    private func configureMonitor() {
        monitor.onObservation = { [weak self] observation in
            guard let self else { return }
            let previousBundleID = self.lastObservedBundleID
            self.lastObservedBundleID = observation.bundleID
            var payload: [String: Any] = [
                "bundle_id": observation.bundleID,
                "app_name": observation.appName,
                "activity": observation.activity,
            ]
            if let title = observation.windowTitle {
                payload["title"] = title
            }
            if let pageURL = observation.pageURL {
                payload["url"] = pageURL
            }
            if let detail = observation.detail {
                payload["detail"] = detail
            }
            self.core.send(type: "activity.observe", payload: payload) {
                [weak self] response in
                guard
                    let self,
                    let result = response["result"] as? [String: Any],
                    let category = result["category"] as? String
                else { return }
                self.controlPanel.updateActivity(
                    activity: observation.activity,
                    category: category,
                    detail: observation.detail
                )
                self.statusBubbleView?.updateActivity(
                    activity: observation.activity,
                    category: category,
                    detail: observation.detail
                )
                self.activityStatusItem.title =
                    "Activity: \(observation.activity) · \(category.capitalized)"
                self.maybeAutoStartFocus(
                    bundleID: observation.bundleID,
                    previousBundleID: previousBundleID
                )
                if result["violation_grant"] as? [String: Any] != nil {
                    self.refreshProgress()
                }
            }
        }
    }

    private func configureShortcuts() {
        shortcuts.onStart = { [weak self] in
            guard let self else { return }
            self.beginFocus(
                durationSeconds: self.controlPanel.configuredDurationSeconds
            )
        }
        shortcuts.onStop = { [weak self] in
            guard let self, self.isFocusActive else { return }
            self.finishFocus()
        }
        shortcuts.onChooseTask = { [weak self] in
            self?.showTaskPicker()
        }
        shortcuts.onCompleteTask = { [weak self] in
            self?.completeSelectedTask()
        }
        shortcuts.onToggleDashboard = { [weak self] in
            self?.controlPanel.toggle()
        }
        shortcuts.onToggleBubble = { [weak self] in
            self?.toggleBubbleVisibility()
        }
        shortcuts.onCaptureText = { [weak self] in
            self?.beginTextCapture()
        }
        shortcuts.onCaptureImage = { [weak self] in
            self?.beginImageCapture()
        }
        shortcuts.onCodexChat = { [weak self] in
            self?.codexChat.show()
        }
    }

    private func configureCloudEvents() {
        cloudEvents.onEvent = { [weak self] event in
            self?.core.send(
                type: "event.ingest",
                payload: [
                    "id": event.id,
                    "kind": event.kind,
                    "occurred_at": event.occurredAt,
                    "payload": event.payload,
                ]
            ) { [weak self] response in
                guard
                    let result = response["result"] as? [String: Any],
                    result["violation_grant"] as? [String: Any] != nil
                else { return }
                self?.refreshProgress()
            }
        }
    }

    private func configureNotifications() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .sound]
        ) { _, _ in }
    }

    private func notify(title: String) {
        showNotificationBubble(title)
        guard Bundle.main.bundleIdentifier != nil else {
            NSSound.beep()
            NSLog("%@", title)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
        )
    }

    private func showNotificationBubble(_ message: String) {
        if notificationBubbleOriginallyVisible == nil {
            notificationBubbleOriginallyVisible = bubblePanel?.isVisible ?? false
        }
        positionStatusBubble()
        bubblePanel?.orderFrontRegardless()
        statusBubbleView?.showTransientMessage(message) { [weak self] in
            guard let self else { return }
            if self.notificationBubbleOriginallyVisible == false {
                self.bubblePanel?.orderOut(nil)
            }
            self.notificationBubbleOriginallyVisible = nil
        }
    }

    private func setSpriteState(_ value: String) {
        switch value {
        case "focus":
            spriteView.setState(.focus)
            isFocusActive = true
            isStartingFocus = false
            startFocusItem.isEnabled = false
            stopFocusItem.isEnabled = true
            startFocusPolling()
            statusBubbleView?.updateFocus(
                active: true,
                hasTask: selectedTask != nil
            )
        case "warn":
            spriteView.setState(.warn)
            isFocusActive = true
        case "reward":
            spriteView.setState(.reward)
            spriteView.playCompletionAnimation()
            isFocusActive = false
            isStartingFocus = false
            currentFocusRemaining = nil
            lastReportedFocusElapsed = nil
            startFocusItem.isEnabled = true
            stopFocusItem.isEnabled = false
            stopFocusPolling()
            controlPanel.updateFocus(active: false)
            statusBubbleView?.updateFocus(
                active: false,
                hasTask: selectedTask != nil
            )
            updateBubbleTiming()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.spriteView.setState(.idle)
            }
        default:
            spriteView.setState(.idle)
            isFocusActive = false
            isStartingFocus = false
            currentFocusRemaining = nil
            lastReportedFocusElapsed = nil
            startFocusItem.isEnabled = true
            stopFocusItem.isEnabled = false
            stopFocusPolling()
            controlPanel.updateFocus(active: false)
            statusBubbleView?.updateFocus(
                active: false,
                hasTask: selectedTask != nil
            )
            updateBubbleTiming()
        }
    }

    @objc private func startFocus() {
        beginFocus(durationSeconds: 1500)
    }

    private func beginFocus(durationSeconds: Int) {
        guard !isFocusActive, !isStartingFocus else { return }
        isStartingFocus = true
        focusDurationSeconds = durationSeconds
        var payload: [String: Any] = ["duration_seconds": durationSeconds]
        if let selectedTask {
            payload.merge(focusTaskPayload(selectedTask)) { _, new in new }
        }
        core.send(type: "focus.start", payload: payload) { [weak self] response in
            guard let self else { return }
            self.isStartingFocus = false
            guard response["ok"] as? Bool == true else { return }
            self.isFocusActive = true
            self.currentFocusRemaining = durationSeconds
            self.lastReportedFocusElapsed = 0
            self.controlPanel.updateFocus(
                active: true,
                remainingSeconds: durationSeconds
            )
            self.statusBubbleView?.updateFocus(
                active: true,
                hasTask: self.selectedTask != nil
            )
            self.updateBubbleTiming()
        }
    }

    @objc private func stopFocus() {
        finishFocus()
    }

    @objc private func requestAccessibility() {
        ActivityMonitor.requestAccessibilityPermission()
    }

    @objc private func showDashboard() {
        controlPanel.show()
    }

    @objc private func showCodexChat() {
        codexChat.show()
    }

    private func sendToLuna(_ prompt: String) {
        let workingDirectory = workspace.taskRootURL
            ?? workspace.rootURL
            ?? (try? RepositoryLocator.root())
            ?? FileManager.default.homeDirectoryForCurrentUser
        luna.send(prompt, workingDirectory: workingDirectory)
    }

    private func showTaskPicker() {
        guard let statusBubbleView else { return }
        let previousApp = NSWorkspace.shared.frontmostApplication
        setBubbleVisible(true)
        positionStatusBubble()
        NSApp.activate(ignoringOtherApps: true)
        bubblePanel?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            statusBubbleView.openTaskPicker()
            if
                let previousApp,
                previousApp.processIdentifier
                    != ProcessInfo.processInfo.processIdentifier
            {
                previousApp.activate(options: [.activateIgnoringOtherApps])
            }
        }
    }

    @objc private func toggleClickThrough() {
        let enabled = !panel.ignoresMouseEvents
        panel.ignoresMouseEvents = enabled
        clickThroughItem.state = enabled ? .on : .off
    }

    @objc private func toggleStatusBubble() {
        setBubbleVisible(bubbleToggleItem.state != .on)
    }

    private func toggleBubbleVisibility() {
        setBubbleVisible(!(bubblePanel?.isVisible ?? false))
    }

    private func setBubbleVisible(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: "showStatusBubble")
        bubbleToggleItem?.state = visible ? .on : .off
        controlPanel.updateBubbleVisibility(visible)
        if visible {
            positionStatusBubble()
            bubblePanel?.orderFrontRegardless()
        } else {
            bubblePanel?.orderOut(nil)
        }
    }

    private func savedBubbleVisibility() -> Bool {
        if UserDefaults.standard.object(forKey: "showStatusBubble") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "showStatusBubble")
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                launchAtLoginItem.state = .off
            } else {
                try SMAppService.mainApp.register()
                launchAtLoginItem.state = .on
            }
        } catch {
            notify(title: "Launch at login requires an installed app build")
        }
    }

    @objc private func reviewCardReward() {
        core.send(
            type: "inventory.list",
            payload: ["provider_id": "game.slay-the-spire-2"]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let grants = result["grants"] as? [[String: Any]]
            else { return }
            let consumed = Set(
                grants.compactMap { grant -> String? in
                    guard
                        (grant["quantity"] as? Int ?? 0) < 0,
                        let metadata = grant["metadata"] as? [String: Any]
                    else { return nil }
                    return metadata["source_grant_id"] as? String
                }
            )
            guard
                let draft = grants.last(where: {
                    ($0["item_type"] as? String) == "draft"
                        && ($0["quantity"] as? Int ?? 0) > 0
                        && !consumed.contains($0["id"] as? String ?? "")
                }),
                let grantID = draft["id"] as? String
            else {
                self.notify(title: "No card draft is ready yet")
                return
            }
            self.presentDraft(grantID: grantID)
        }
    }

    private func presentDraft(grantID: String) {
        core.send(type: "reward.draft", payload: ["grant_id": grantID]) {
            [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let candidates = result["candidates"] as? [[String: Any]]
            else {
                self?.notify(title: "Unable to open this card draft")
                return
            }
            let picker = NSPopUpButton(
                frame: NSRect(x: 0, y: 0, width: 300, height: 26)
            )
            candidates.forEach {
                picker.addItem(withTitle: $0["display_name"] as? String ?? "Unknown card")
            }
            let alert = NSAlert()
            alert.messageText = "Choose one earned card"
            alert.informativeText = "The choice is recorded in the provider-neutral inventory."
            alert.accessoryView = picker
            alert.addButton(withTitle: "Choose")
            alert.addButton(withTitle: "Later")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let candidate = candidates[picker.indexOfSelectedItem]
            guard let itemID = candidate["item_id"] as? String else { return }
            self.core.send(
                type: "reward.redeem",
                payload: ["grant_id": grantID, "item_id": itemID]
            )
        }
    }

    @objc private func exportSlayTheSpireLoadout() {
        core.send(
            type: "inventory.list",
            payload: ["provider_id": "game.slay-the-spire-2"]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let grants = result["grants"] as? [[String: Any]]
            else { return }
            var balances: [String: Int] = [:]
            var names: [String: String] = [:]
            for grant in grants where grant["item_type"] as? String == "card" {
                guard let itemID = grant["item_id"] as? String else { continue }
                balances[itemID, default: 0] += grant["quantity"] as? Int ?? 0
                names[itemID] = itemID
                    .replacingOccurrences(of: "card.ironclad.", with: "")
                    .replacingOccurrences(of: "_", with: " ")
                    .capitalized
            }
            let cards = balances.filter { $0.value > 0 }.map(\.key).sorted()
            guard !cards.isEmpty else {
                self.notify(title: "Earn and choose a card before exporting")
                return
            }
            self.presentLoadoutExport(cards: cards, names: names)
        }
    }

    private func presentLoadoutExport(cards: [String], names: [String: String]) {
        let cardPicker = NSPopUpButton(
            frame: NSRect(x: 0, y: 34, width: 300, height: 26)
        )
        cards.forEach { cardPicker.addItem(withTitle: names[$0] ?? $0) }
        let slotPicker = NSPopUpButton(
            frame: NSRect(x: 0, y: 0, width: 300, height: 26)
        )
        let slots =
            (0..<5).map { "starter.strike.\($0)" }
            + (0..<4).map { "starter.defend.\($0)" }
            + ["starter.bash.0"]
        slots.forEach { slotPicker.addItem(withTitle: $0) }
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        accessory.addSubview(cardPicker)
        accessory.addSubview(slotPicker)
        let alert = NSAlert()
        alert.messageText = "Create an Ironclad loadout"
        alert.informativeText = "Choose one earned card and one starter-deck slot."
        alert.accessoryView = accessory
        alert.addButton(withTitle: "Export…")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        exportLoadout(
            selections: [
                [
                    "slot_id": slots[slotPicker.indexOfSelectedItem],
                    "item_id": cards[cardPicker.indexOfSelectedItem],
                ]
            ]
        )
    }

    private func exportLoadout(selections: [[String: String]]) {
        core.send(
            type: "export.loadout",
            payload: ["profile": "ironclad", "selections": selections]
        ) { [weak self] response in
            guard
                let self,
                response["ok"] as? Bool == true,
                let result = response["result"] as? [String: Any],
                let data = try? JSONSerialization.data(
                    withJSONObject: result,
                    options: [.prettyPrinted, .sortedKeys]
                )
            else {
                self?.notify(title: "Unable to create the loadout")
                return
            }
            let save = NSSavePanel()
            save.nameFieldStringValue = "desktop-companion-loadout.json"
            save.allowedContentTypes = [.json]
            guard save.runModal() == .OK, let url = save.url else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                self.notify(title: "Unable to save the loadout")
            }
        }
    }

    @objc private func chooseWorkingFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose your workspace or Obsidian vault"
        panel.prompt = "Use Folder"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try workspace.select(url)
            controlPanel.updateWorkspace(workspace.displayPath)
            if !diary.hasExplicitTarget {
                controlPanel.updateDiarySettings(
                    path: diaryTargetDisplayPath(),
                    filenameTemplate: diary.filenameTemplate
                )
            }
            startDailySummaryPolling()
            refreshWorkspaceTasks()
            refreshDailyArtifacts()
        } catch {
            notify(title: "Unable to use folder: \(error.localizedDescription)")
        }
    }

    @objc private func chooseDiaryFolder() {
        _ = selectDiaryFolder()
    }

    @discardableResult
    private func selectDiaryFolder() -> Bool {
        let openPanel = NSOpenPanel()
        openPanel.title = "Choose a diary folder or one Markdown diary file"
        openPanel.prompt = "Use Diary Target"
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = true
        guard openPanel.runModal() == .OK, let url = openPanel.url else {
            return false
        }
        do {
            try diary.select(url)
            controlPanel.updateDiarySettings(
                path: diaryTargetDisplayPath(),
                filenameTemplate: diary.filenameTemplate
            )
            return true
        } catch {
            notify(title: "Unable to use diary folder: \(error.localizedDescription)")
            return false
        }
    }

    private func beginTextCapture() {
        guard prepareQuickCapture() else { return }
        quickCaptureImageURL = nil
        quickCapture.show(
            mode: .text,
            near: panel.frame,
            destination: captureDestinationDescription(image: false)
        )
    }

    private func beginImageCapture() {
        guard prepareQuickCapture() else { return }
        guard
            CGPreflightScreenCaptureAccess()
                || CGRequestScreenCaptureAccess()
        else {
            failQuickCapture(
                "Screenshot permission is off. Enable DesktopCompanion in Screen & System Audio Recording, restart it, then try again."
            )
            openScreenRecordingSettings()
            return
        }
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-companion-\(UUID().uuidString).png")
        quickCaptureImageURL = temporaryURL

        let process = Process()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = [
            "-i",
            "-x",
            "-d",
            "-tpng",
            "-Jselection",
            temporaryURL.path,
        ]
        process.standardError = errorPipe
        process.terminationHandler = { [weak self] process in
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorText =
                String(data: errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                self.screenshotProcess = nil
                let fileSize = (
                    try? temporaryURL.resourceValues(
                        forKeys: [.fileSizeKey]
                    ).fileSize
                ) ?? 0
                guard
                    process.terminationStatus == 0,
                    FileManager.default.fileExists(atPath: temporaryURL.path),
                    fileSize > 0,
                    NSImage(contentsOf: temporaryURL) != nil
                else {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    let message =
                        process.terminationStatus == 1 && errorText.isEmpty
                        ? "Screenshot cancelled — nothing was saved."
                        : "Screenshot failed"
                            + (errorText.isEmpty ? "." : ": \(errorText)")
                            + " Check Screen Recording permission and try again."
                    self.failQuickCapture(message)
                    return
                }
                // `screencapture` can terminate just before its selection UI has
                // completely returned focus. Waiting one short beat prevents the
                // caption panel from being ordered behind the previously active
                // application.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    guard
                        self.isQuickCaptureActive,
                        self.quickCaptureImageURL == temporaryURL
                    else { return }
                    self.quickCapture.show(
                        mode: .image(temporaryURL),
                        near: self.panel.frame,
                        destination: self.captureDestinationDescription(image: true)
                    )
                }
            }
        }
        do {
            screenshotProcess = process
            try process.run()
        } catch {
            screenshotProcess = nil
            try? FileManager.default.removeItem(at: temporaryURL)
            cancelQuickCapture()
            notify(title: "Unable to start screenshot capture")
        }
    }

    private func prepareQuickCapture() -> Bool {
        if isQuickCaptureActive {
            if screenshotProcess == nil {
                quickCapture.bringForward()
            }
            return false
        }
        guard diary.hasExplicitTarget || workspace.defaultDiaryURL() != nil else {
            showDiaryConfigurationRequired()
            return false
        }
        isQuickCaptureActive = true
        quickCaptureRestoreState = spriteView.spriteState
        spriteView.beginNoteCaptureAnimation()
        return true
    }

    private func showDiaryConfigurationRequired() {
        if diaryErrorBubbleOriginallyVisible == nil {
            diaryErrorBubbleOriginallyVisible = bubblePanel?.isVisible ?? false
            diaryErrorRestoreState = spriteView.spriteState
        }
        controlPanel.showSettings()
        spriteView.setState(.warn)
        positionStatusBubble()
        bubblePanel?.orderFrontRegardless()
        statusBubbleView?.showTransientMessage(
            "Quick capture needs a diary. Configure a diary file/folder or a workspace folder in Settings."
        ) { [weak self] in
            guard let self else { return }
            if let restoreState = self.diaryErrorRestoreState,
               !self.isQuickCaptureActive {
                self.spriteView.setState(restoreState)
            }
            if self.diaryErrorBubbleOriginallyVisible == false {
                self.bubblePanel?.orderOut(nil)
            }
            self.diaryErrorBubbleOriginallyVisible = nil
            self.diaryErrorRestoreState = nil
        }
    }

    private func saveQuickCapture(text: String) {
        let now = Date()
        let fallbackDiaryURL = workspace.defaultDiaryURL(at: now)
        do {
            if let imageURL = quickCaptureImageURL {
                let result = try diary.appendImage(
                    from: imageURL,
                    caption: text,
                    at: now,
                    fallbackDiaryURL: fallbackDiaryURL,
                    fallbackSecurityScopeURL: workspace.rootURL
                )
                finishQuickCapture(success: true)
                showNotificationBubble(
                    "Screenshot saved · \(result.diaryURL.lastPathComponent) · "
                    + "attachments/\(result.imageURL.lastPathComponent)"
                )
                NSLog(
                    "Screenshot saved to %@ and linked from %@",
                    result.imageURL.path,
                    result.diaryURL.path
                )
            } else {
                let diaryURL = try diary.appendText(
                    text,
                    at: now,
                    fallbackDiaryURL: fallbackDiaryURL,
                    fallbackSecurityScopeURL: workspace.rootURL
                )
                finishQuickCapture(success: true)
                showNotificationBubble(
                    "Thought saved · \(diaryURL.path(percentEncoded: false))"
                )
                NSLog("Thought saved to %@", diaryURL.path)
            }
        } catch {
            finishQuickCapture(success: false)
            notify(title: "Unable to save diary capture: \(error.localizedDescription)")
        }
    }

    private func cancelQuickCapture() {
        screenshotProcess?.terminate()
        screenshotProcess = nil
        finishQuickCapture(success: false)
    }

    private func failQuickCapture(_ message: String) {
        screenshotProcess = nil
        finishQuickCapture(success: false)
        notify(title: message)
    }

    private func captureDestinationDescription(image: Bool) -> String {
        let date = Date()
        do {
            let diaryURL = try diary.resolvedDiaryURL(
                at: date,
                fallbackDiaryURL: workspace.defaultDiaryURL(at: date)
            )
            let suffix = image ? " · image → attachments/" : ""
            return "Saves to \(diaryURL.path(percentEncoded: false))\(suffix)"
        } catch {
            return "Diary target unavailable"
        }
    }

    private func openScreenRecordingSettings() {
        guard
            let url = URL(
                string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            )
        else { return }
        NSWorkspace.shared.open(url)
    }

    private func finishQuickCapture(success: Bool) {
        let restoreState = quickCaptureRestoreState
        if let imageURL = quickCaptureImageURL {
            try? FileManager.default.removeItem(at: imageURL)
        }
        quickCaptureImageURL = nil
        isQuickCaptureActive = false
        spriteView.endNoteCaptureAnimation()
        if success {
            spriteView.setState(.reward)
            spriteView.playSavedAnimation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { [weak self] in
                guard let self, !self.isQuickCaptureActive else { return }
                self.spriteView.setState(restoreState)
            }
        } else {
            spriteView.setState(restoreState)
        }
    }

    private func diaryTargetDisplayPath() -> String {
        if let selectedURL = diary.selectedURL {
            let kind = diary.selectedIsDirectory ? "Folder" : "File"
            return "\(kind) · \(selectedURL.path(percentEncoded: false))"
        }
        if let workspaceDiary = workspace.defaultDiaryURL() {
            return "Automatic · workspace · \(workspaceDiary.path(percentEncoded: false))"
        }
        return "Unavailable · choose a workspace or diary file/folder"
    }

    private var internalDatabaseURL: URL {
        if let override = ProcessInfo.processInfo.environment["COMPANION_DB_PATH"] {
            return URL(
                fileURLWithPath: NSString(string: override).expandingTildeInPath
            )
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DesktopCompanion")
            .appendingPathComponent("companion.sqlite3")
    }

    private func updateInternalStorageUI() {
        let url = internalDatabaseURL
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        controlPanel.updateInternalStorage(
            path: url.path(percentEncoded: false),
            size: size
        )
    }

    private func revealInternalData() {
        let url = internalDatabaseURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
        updateInternalStorageUI()
    }

    private func refreshWorkspaceTasks() {
        guard workspace.rootURL != nil else {
            recentTasks = []
            selectedTask = nil
            updateTaskUI()
            return
        }
        do {
            let documents = try workspace.markdownDocuments()
            NSLog(
                "Task scan: %d documents, task root %@",
                documents.count,
                workspace.taskRootURL?.path(percentEncoded: false) ?? "none"
            )
            core.send(
                type: "markdown.scan",
                payload: [
                    "documents": documents,
                    "limit": workspace.configuration.taskLimit,
                    "sort": workspace.configuration.taskSort,
                ]
            ) { [weak self] response in
                guard
                    let self,
                    let result = response["result"] as? [String: Any],
                    let rawTasks = result["tasks"] as? [[String: Any]]
                else { return }
                self.recentTasks = rawTasks.compactMap { raw in
                    guard
                        let path = raw["path"] as? String,
                        let lineIndex = raw["line_index"] as? Int,
                        let title = raw["title"] as? String
                    else { return nil }
                    return WorkspaceTask(
                        path: path,
                        lineIndex: lineIndex,
                        title: title,
                        taskID: raw["task_id"] as? String,
                        dueDate: raw["due_date"] as? String
                    )
                }
                self.hasLoadedWorkspaceTasks = true
                NSLog(
                    "Task scan result: %d tasks%@",
                    self.recentTasks.count,
                    self.recentTasks.first.map { ", first path \($0.path)" } ?? ""
                )
                if self.selectMostRecentTaskAfterRefresh {
                    self.selectMostRecentTaskAfterRefresh = false
                    self.selectedTask = nil
                    if self.recentTasks.isEmpty {
                        self.selectCurrentTask(nil)
                        self.updateTaskUI()
                    } else {
                        self.selectRecentTask(at: 0)
                    }
                } else {
                    self.reconcileTaskSelection()
                }
            }
        } catch {
            notify(title: "Unable to scan workspace: \(error.localizedDescription)")
        }
    }

    private func selectRecentTask(at index: Int) {
        guard recentTasks.indices.contains(index) else { return }
        let task = recentTasks[index]
        do {
            let markdown = try workspace.readTask(relativePath: task.path)
            core.send(
                type: "markdown.attach",
                payload: [
                    "markdown": markdown,
                    "line_index": task.lineIndex,
                ]
            ) { [weak self] response in
                guard
                    let self,
                    let result = response["result"] as? [String: Any],
                    let updated = result["markdown"] as? String,
                    let taskID = result["task_id"] as? String
                else { return }
                do {
                    if result["changed"] as? Bool == true {
                        try self.workspace.writeTask(
                            updated,
                            relativePath: task.path
                        )
                    }
                    let selection = TaskSelection(
                        id: taskID,
                        title: task.title,
                        path: task.path,
                        lineIndex: task.lineIndex
                    )
                    self.selectedTask = selection
                    self.recentTasks[index] = WorkspaceTask(
                        path: task.path,
                        lineIndex: task.lineIndex,
                        title: task.title,
                        taskID: taskID,
                        dueDate: task.dueDate
                    )
                    self.selectCurrentTask(selection)
                    self.updateTaskUI()
                } catch {
                    self.notify(title: "Unable to attach task: \(error.localizedDescription)")
                }
            }
        } catch {
            updateTaskUI()
            notify(title: "Unable to read task file: \(error.localizedDescription)")
            NSLog("Task source read failed for %@: %@", task.path, error.localizedDescription)
        }
    }

    private func reconcileTaskSelection() {
        if
            let selected = selectedTask,
            !recentTasks.contains(where: {
                $0.path == selected.path && $0.lineIndex == selected.lineIndex
            })
        {
            selectedTask = nil
        }
        guard hasLoadedInitialFocusState, hasLoadedWorkspaceTasks else {
            updateTaskUI()
            return
        }
        if let restoredActiveTaskID {
            self.restoredActiveTaskID = nil
            updateTaskUI()
            if let index = recentTasks.firstIndex(where: {
                $0.taskID == restoredActiveTaskID
            }) {
                selectRecentTask(at: index)
            }
            return
        }
        updateTaskUI()
    }

    private func completeSelectedTask() {
        guard let selectedTask else {
            showTaskPicker()
            return
        }
        do {
            let markdown = try workspace.readTask(
                relativePath: selectedTask.path
            )
            core.send(
                type: "markdown.complete",
                payload: [
                    "markdown": markdown,
                    "task_id": selectedTask.id,
                    "line_index": selectedTask.lineIndex,
                ]
            ) { [weak self] response in
                guard
                    let self,
                    let result = response["result"] as? [String: Any],
                    let updated = result["markdown"] as? String
                else { return }
                do {
                    try self.workspace.writeTask(
                        updated,
                        relativePath: selectedTask.path
                    )
                    self.recordTaskCompletion(selectedTask)
                } catch {
                    self.notify(title: "Unable to complete task")
                }
            }
        } catch {
            notify(title: "Unable to read task file")
        }
    }

    private func updateTaskUI() {
        let selectedIndex = selectedTask.flatMap { selected in
            recentTasks.firstIndex {
                $0.path == selected.path && $0.lineIndex == selected.lineIndex
            }
        }
        statusBubbleView?.updateTasks(
            recentTasks.map(\.displayTitle),
            selectedIndex: selectedIndex
        )
        statusBubbleView?.updateFocus(
            active: isFocusActive,
            hasTask: selectedTask != nil
        )
        taskStatusItem.title = "Task: \(selectedTask?.title ?? "none")"
        controlPanel.updateTask(selectedTask?.title)
    }

    private func startFocusPolling() {
        guard focusStatusTimer == nil else { return }
        focusStatusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) {
            [weak self] _ in
            self?.core.send(type: "focus.status") { response in
                guard
                let self,
                let result = response["result"] as? [String: Any],
                result["active"] as? Bool == true,
                let remaining = result["remaining_seconds"] as? Int,
                let elapsed = result["elapsed_seconds"] as? Int
                else { return }
                if let previous = self.lastReportedFocusElapsed {
                    self.todayWorkSeconds += max(0, elapsed - previous)
                }
                self.lastReportedFocusElapsed = elapsed
                self.isFocusActive = true
                self.currentFocusRemaining = remaining
                let minutes = remaining / 60
                let seconds = remaining % 60
                self.controlPanel.updateFocus(
                    active: true,
                    remainingSeconds: remaining
                )
                self.updateBubbleTiming()
                self.stopFocusItem.title = String(
                    format: "Stop focus (%02d:%02d)",
                    minutes,
                    seconds
                )
                if remaining == 0 {
                    self.finishFocus()
                }
            }
        }
    }

    private func stopFocusPolling() {
        focusStatusTimer?.invalidate()
        focusStatusTimer = nil
        stopFocusItem.title = "Stop focus"
        isStoppingFocus = false
    }

    private func startDailySummaryPolling() {
        dailySummaryTimer?.invalidate()
        dailySummaryTimer = Timer.scheduledTimer(
            withTimeInterval:
                workspace.configuration.activityLogIntervalSeconds,
            repeats: true
        ) { [weak self] _ in
            self?.refreshTodayWorkTime()
            self?.refreshProgress()
            self?.refreshDailyArtifacts()
        }
    }

    private func refreshTodayWorkTime() {
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: Date())
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            return
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        core.send(
            type: "focus.summary",
            payload: [
                "day_start": formatter.string(from: start),
                "day_end": formatter.string(from: end),
                "now": formatter.string(from: Date()),
            ]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let seconds = result["today_seconds"] as? Int
            else { return }
            self.todayWorkSeconds = seconds
            self.updateBubbleTiming()
        }
    }

    private func updateBubbleTiming() {
        statusBubbleView?.updateTiming(
            active: isFocusActive,
            remainingSeconds: currentFocusRemaining,
            todaySeconds: todayWorkSeconds
        )
    }

    private func refreshProgress() {
        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = DateFormatter()
        date.calendar = calendar
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"

        let dayCount = 84
        let days: [[String: Any]] = (0..<dayCount).compactMap { offset in
            guard
                let start = calendar.date(
                    byAdding: .day,
                    value: offset - (dayCount - 1),
                    to: today
                ),
                let end = calendar.date(byAdding: .day, value: 1, to: start)
            else { return nil }
            return [
                "date": date.string(from: start),
                "start": iso.string(from: start),
                "end": iso.string(from: end),
                "is_today": calendar.isDate(start, inSameDayAs: today),
            ]
        }
        core.send(
            type: "progress.summary",
            payload: [
                "days": days,
                "now": iso.string(from: now),
            ]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any]
            else { return }
            self.controlPanel.updateProgress(result)
        }
    }

    private func refreshFocusStatus() {
        core.send(type: "focus.status") { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any]
            else { return }
            guard result["active"] as? Bool == true else {
                self.hasLoadedInitialFocusState = true
                self.restoredActiveTaskID = nil
                self.isFocusActive = false
                self.currentFocusRemaining = nil
                self.lastReportedFocusElapsed = nil
                self.controlPanel.updateFocus(active: false)
                self.statusBubbleView?.updateFocus(
                    active: false,
                    hasTask: self.selectedTask != nil
                )
                self.updateBubbleTiming()
                self.reconcileTaskSelection()
                return
            }
            let session = result["session"] as? [String: Any]
            self.hasLoadedInitialFocusState = true
            self.restoredActiveTaskID = session?["task_id"] as? String
            self.focusDurationSeconds =
                session?["planned_seconds"] as? Int ?? self.focusDurationSeconds
            let remaining =
                result["remaining_seconds"] as? Int ?? self.focusDurationSeconds
            self.isFocusActive = true
            self.currentFocusRemaining = remaining
            self.lastReportedFocusElapsed =
                result["elapsed_seconds"] as? Int
            self.spriteView.setState(.focus)
            self.startFocusItem.isEnabled = false
            self.stopFocusItem.isEnabled = true
            self.controlPanel.updateFocus(
                active: true,
                remainingSeconds: remaining
            )
            self.statusBubbleView?.updateFocus(
                active: true,
                hasTask: self.selectedTask != nil
            )
            self.updateBubbleTiming()
            self.startFocusPolling()
            self.reconcileTaskSelection()
        }
    }

    private func finishFocus() {
        guard isFocusActive, !isStoppingFocus else { return }
        isStoppingFocus = true
        core.send(type: "focus.stop") { [weak self] response in
            guard let self else { return }
            self.isStoppingFocus = false
            guard
                let result = response["result"] as? [String: Any],
                let elapsed = result["elapsed_seconds"] as? Int
            else { return }
            self.refreshTodayWorkTime()
            self.refreshProgress()
            self.logFocusTaskTimes(
                result["task_times"] as? [[String: Any]],
                fallbackElapsed: elapsed
            )
        }
    }

    private func selectCurrentTask(_ task: TaskSelection?) {
        core.send(
            type: "task.select",
            payload: task.map(focusTaskPayload) ?? [:]
        )
    }

    private func recordTaskCompletion(_ task: TaskSelection) {
        core.send(
            type: "task.complete",
            payload: focusTaskPayload(task)
        ) { [weak self] response in
            guard let self else { return }
            if response["ok"] as? Bool != true {
                self.notify(title: "Task completed, but its log entry failed")
            } else {
                self.notify(title: "Task completed")
            }
            self.selectedTask = nil
            self.selectMostRecentTaskAfterRefresh = true
            self.refreshWorkspaceTasks()
            self.refreshDailyArtifacts()
        }
    }

    private func focusTaskPayload(_ task: TaskSelection) -> [String: Any] {
        [
            "task_id": task.id,
            "task_path": task.path,
            "task_title": task.title,
            "task_line_index": task.lineIndex,
        ]
    }

    private func logFocusTaskTimes(
        _ rawTimes: [[String: Any]]?,
        fallbackElapsed: Int
    ) {
        var taskTimes: [(TaskSelection, Int)] = []
        for raw in rawTimes ?? [] {
            guard
                let id = raw["task_id"] as? String,
                let seconds = raw["seconds"] as? Int,
                seconds > 0
            else { continue }
            let selection: TaskSelection?
            if
                let path = raw["task_path"] as? String,
                let title = raw["task_title"] as? String,
                let lineIndex = raw["task_line_index"] as? Int
            {
                selection = TaskSelection(
                    id: id,
                    title: title,
                    path: path,
                    lineIndex: lineIndex
                )
            } else if let task = recentTasks.first(where: { $0.taskID == id }) {
                selection = TaskSelection(
                    id: id,
                    title: task.title,
                    path: task.path,
                    lineIndex: task.lineIndex
                )
            } else if selectedTask?.id == id {
                selection = selectedTask
            } else {
                selection = nil
            }
            if let selection {
                taskTimes.append((selection, seconds))
            }
        }
        if taskTimes.isEmpty, fallbackElapsed > 0, let selectedTask {
            taskTimes = [(selectedTask, fallbackElapsed)]
        }
        logTaskTimes(taskTimes, at: 0)
    }

    private func logTaskTimes(
        _ taskTimes: [(TaskSelection, Int)],
        at index: Int
    ) {
        guard taskTimes.indices.contains(index) else { return }
        let (task, seconds) = taskTimes[index]
        logTime(seconds: seconds, to: task) { [weak self] in
            self?.logTaskTimes(taskTimes, at: index + 1)
        }
    }

    private func logTime(
        seconds: Int,
        to task: TaskSelection,
        completion: @escaping () -> Void
    ) {
        guard
            let markdown = try? workspace.readTask(
                relativePath: task.path
            )
        else {
            notify(title: "Focus saved, but the Markdown file is unavailable")
            completion()
            return
        }
        core.send(
            type: "markdown.add_time",
            payload: [
                "markdown": markdown,
                "task_id": task.id,
                "seconds": seconds,
            ]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let updated = result["markdown"] as? String
            else {
                completion()
                return
            }
            do {
                try self.workspace.writeTask(
                    updated,
                    relativePath: task.path
                )
            } catch {
                self.notify(title: "Focus saved, but Markdown update failed")
            }
            completion()
        }
    }

    private func maybeAutoStartFocus(
        bundleID: String,
        previousBundleID: String?
    ) {
        guard
            !isFocusActive,
            !isStartingFocus,
            controlPanel.autoStartEnabled,
            controlPanel.selectedWorkTriggers.contains(bundleID),
            previousBundleID != bundleID
        else { return }
        beginFocus(durationSeconds: controlPanel.configuredDurationSeconds)
    }

    private func refreshDailyArtifacts() {
        guard workspace.rootURL != nil else { return }
        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            return
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        core.send(
            type: "daily.report",
            payload: [
                "day_start": iso.string(from: start),
                "day_end": iso.string(from: end),
                "now": iso.string(from: now),
            ]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let log = result["log_markdown"] as? String
            else { return }
            let dateFormatter = DateFormatter()
            dateFormatter.calendar = calendar
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let date = dateFormatter.string(from: now)
            do {
                try self.workspace.write(
                    log,
                    relativePath: self.workspace.activityLogPath(date: date)
                )
                if
                    calendar.component(.hour, from: now)
                        >= self.workspace.configuration.dailyReportHour,
                    let report = result["report_markdown"] as? String
                {
                    try self.workspace.writeDailyReport(report, date: date)
                }
            } catch {
                NSLog("Unable to write daily artifacts: %@", error.localizedDescription)
            }
        }
    }

    private func applySprite(id: String) {
        guard
            let style = Self.spriteStyles.first(where: { $0.id == id }),
            let resource = Bundle.module.url(
                forResource: style.resourceName,
                withExtension: "png"
            ),
            let sheet = NSImage(contentsOf: resource),
            let noteCaptureResource = Bundle.module.url(
                forResource: style.noteCaptureResourceName,
                withExtension: "png"
            ),
            let noteCaptureImage = NSImage(contentsOf: noteCaptureResource)
        else { return }
        spriteView.setSpriteSheet(
            sheet,
            noteCaptureImage: noteCaptureImage,
            horizontalAnchors: style.horizontalAnchors,
            bottomBleedClip: style.bottomBleedClip
        )
        UserDefaults.standard.set(style.id, forKey: "companionSpriteID")
        controlPanel.updateSpriteSelection(style.id)
    }

    private func openActivityLog(for dateText: String) {
        guard workspace.rootURL != nil else {
            notify(title: "Choose a working folder first")
            return
        }
        let calendar = Calendar.autoupdatingCurrent
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        guard
            let date = dateFormatter.date(from: dateText),
            let end = calendar.date(byAdding: .day, value: 1, to: date)
        else { return }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        core.send(
            type: "daily.report",
            payload: [
                "day_start": iso.string(from: date),
                "day_end": iso.string(from: end),
                "now": iso.string(from: min(Date(), end)),
            ]
        ) { [weak self] response in
            guard
                let self,
                let result = response["result"] as? [String: Any],
                let log = result["log_markdown"] as? String,
                let rootURL = self.workspace.rootURL
            else { return }
            let relativePath = self.workspace.activityLogPath(date: dateText)
            do {
                try self.workspace.write(log, relativePath: relativePath)
                self.openMarkdownFile(
                    rootURL.appendingPathComponent(relativePath)
                )
            } catch {
                self.notify(title: "Unable to open usage log")
            }
        }
    }

    private func openMarkdownFile(_ url: URL) {
        let workspace = NSWorkspace.shared
        if
            workspace.urlForApplication(
                withBundleIdentifier: "md.obsidian"
            ) != nil
        {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "/?&=+#")
            if
                let encodedPath = url.path.addingPercentEncoding(
                    withAllowedCharacters: allowed
                ),
                let obsidianURL = URL(
                    string: "obsidian://open?path=\(encodedPath)"
                ),
                workspace.open(obsidianURL)
            {
                return
            }
        }
        let preferredBundleIDs = [
            "com.microsoft.VSCode",
            "com.todesktop.230313mzl4w4u92",
        ]
        for bundleID in preferredBundleIDs {
            guard
                let applicationURL = workspace.urlForApplication(
                    withBundleIdentifier: bundleID
                )
            else { continue }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            workspace.open(
                [url],
                withApplicationAt: applicationURL,
                configuration: configuration
            )
            return
        }
        workspace.open(url)
    }
}
