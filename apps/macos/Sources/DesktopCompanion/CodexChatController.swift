import AppKit

private final class CodexChatPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            orderOut(nil)
            return true
        }
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
        if modifiers == [.command],
           let key = event.charactersIgnoringModifiers?.lowercased() {
            let selector: Selector
            switch key {
            case "v": selector = #selector(NSText.paste(_:))
            case "c": selector = #selector(NSText.copy(_:))
            case "x": selector = #selector(NSText.cut(_:))
            case "a": selector = #selector(NSText.selectAll(_:))
            default: return super.performKeyEquivalent(with: event)
            }
            return NSApp.sendAction(selector, to: nil, from: nil)
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class CodexChatController: NSWindowController, NSTextViewDelegate {
    var onSubmit: ((String) -> Void)?
    var onNewConversation: (() -> Void)?

    private let transcriptView = CodexTranscriptView()
    private let inputView = NSTextView()
    private let sendButton = NSButton(title: "Send", target: nil, action: nil)
    private let newChatButton = NSButton(title: "New chat", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "Ready · GPT-5.6 Luna · medium")
    private var assistantBubble: CodexMessageBubbleView?

    init() {
        let panel = CodexChatPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Luna Conversation"
        panel.appearance = NSAppearance(named: .aqua)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.minSize = NSSize(width: 520, height: 440)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        super.init(window: panel)
        configureContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        window.makeFirstResponder(inputView)
    }

    func beginResponse() {
        assistantBubble = transcriptView.addAssistantWorking()
        setBusy(true, status: "Thinking…")
    }

    func appendAssistantDelta(_ delta: String) {
        guard !delta.isEmpty else { return }
        if assistantBubble == nil { beginResponse() }
        assistantBubble?.append(delta)
        transcriptView.scrollToLatest()
    }

    func updateProgress(_ message: String) {
        statusLabel.stringValue = message
        assistantBubble?.updateProgress(message)
    }

    func finishResponse(error: String? = nil) {
        if let error {
            assistantBubble?.finish(error: error)
            statusLabel.stringValue = "Error · ready to retry"
        } else {
            assistantBubble?.finish(error: nil)
            statusLabel.stringValue = "Ready · conversation retained"
        }
        assistantBubble = nil
        setBusy(false, status: statusLabel.stringValue)
        window?.makeFirstResponder(inputView)
    }

    private func configureContent() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(
            calibratedRed: 0.98,
            green: 0.94,
            blue: 0.84,
            alpha: 1
        ).cgColor
        content.appearance = NSAppearance(named: .aqua)

        let headerIcon = NSImageView(
            image: NSImage(
                systemSymbolName: "sparkles",
                accessibilityDescription: "Luna"
            ) ?? NSImage()
        )
        headerIcon.contentTintColor = NSColor(
            calibratedRed: 0.72,
            green: 0.31,
            blue: 0.16,
            alpha: 1
        )
        let headerTitle = NSTextField(labelWithString: "Luna")
        headerTitle.font = .systemFont(ofSize: 18, weight: .bold)
        headerTitle.textColor = NSColor(
            calibratedRed: 0.20,
            green: 0.14,
            blue: 0.10,
            alpha: 1
        )
        let modelBadge = NSTextField(labelWithString: "GPT-5.6 · medium")
        modelBadge.font = .systemFont(ofSize: 10, weight: .medium)
        modelBadge.textColor = .secondaryLabelColor
        let header = NSStackView(
            views: [headerIcon, headerTitle, modelBadge, NSView()]
        )
        header.orientation = .horizontal
        header.spacing = 7
        header.alignment = .centerY

        inputView.font = .systemFont(ofSize: 14)
        inputView.appearance = NSAppearance(named: .aqua)
        inputView.delegate = self
        inputView.isRichText = false
        inputView.allowsUndo = true
        inputView.textContainerInset = NSSize(width: 8, height: 8)
        inputView.backgroundColor = NSColor(
            calibratedRed: 1,
            green: 0.99,
            blue: 0.96,
            alpha: 1
        )
        inputView.textColor = NSColor(
            calibratedRed: 0.20,
            green: 0.14,
            blue: 0.10,
            alpha: 1
        )
        inputView.insertionPointColor = NSColor(
            calibratedRed: 0.72,
            green: 0.31,
            blue: 0.16,
            alpha: 1
        )
        let inputScroll = NSScrollView()
        inputScroll.documentView = inputView
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        inputScroll.borderType = .noBorder
        inputScroll.wantsLayer = true
        inputScroll.layer?.cornerRadius = 13
        inputScroll.layer?.borderWidth = 1
        inputScroll.layer?.borderColor = NSColor(
            calibratedRed: 0.72,
            green: 0.61,
            blue: 0.45,
            alpha: 0.48
        ).cgColor
        inputScroll.heightAnchor.constraint(equalToConstant: 100).isActive = true

        statusLabel.font = .systemFont(ofSize: 10)
        statusLabel.textColor = NSColor(
            calibratedRed: 0.38,
            green: 0.29,
            blue: 0.21,
            alpha: 1
        )
        statusLabel.lineBreakMode = .byTruncatingTail
        newChatButton.target = self
        newChatButton.action = #selector(newConversation)
        sendButton.target = self
        sendButton.action = #selector(submit)
        sendButton.keyEquivalent = "\r"
        sendButton.keyEquivalentModifierMask = []
        sendButton.bezelStyle = .rounded
        sendButton.contentTintColor = NSColor(
            calibratedRed: 0.72,
            green: 0.31,
            blue: 0.16,
            alpha: 1
        )

        let actionRow = NSStackView(
            views: [newChatButton, statusLabel, NSView(), sendButton]
        )
        actionRow.orientation = .horizontal
        actionRow.spacing = 8
        actionRow.alignment = .centerY
        let hint = NSTextField(
            labelWithString: "Return sends · Shift-Return adds a line · ⌘V pastes"
        )
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .tertiaryLabelColor

        let stack = NSStackView(
            views: [header, transcriptView, inputScroll, hint, actionRow]
        )
        stack.orientation = .vertical
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            transcriptView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            inputScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor),
            actionRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            transcriptView.heightAnchor.constraint(greaterThanOrEqualToConstant: 240),
        ])
    }

    @objc private func submit() {
        let prompt = inputView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, sendButton.isEnabled else {
            NSSound.beep()
            return
        }
        transcriptView.addUser(prompt)
        inputView.string = ""
        beginResponse()
        onSubmit?(prompt)
    }

    @objc private func newConversation() {
        transcriptView.clear()
        assistantBubble = nil
        setBusy(false, status: "New conversation · ready")
        onNewConversation?()
        window?.makeFirstResponder(inputView)
    }

    private func setBusy(_ busy: Bool, status: String) {
        sendButton.isEnabled = !busy
        newChatButton.isEnabled = !busy
        statusLabel.stringValue = status
    }

    func textView(
        _ textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else {
            return false
        }
        let modifiers = NSApp.currentEvent?.modifierFlags
            .intersection(NSEvent.ModifierFlags.deviceIndependentFlagsMask) ?? []
        if modifiers.contains(.shift) { return false }
        submit()
        return true
    }
}

final class CodexLunaClient {
    var onDelta: ((String) -> Void)?
    var onProgress: ((String) -> Void)?
    var onTurnCompleted: ((String?) -> Void)?

    private let readQueue = DispatchQueue(label: "companion.codex.app-server.read")
    private let stateQueue = DispatchQueue(label: "companion.codex.app-server.state")
    private var process: Process?
    private var inputPipe: Pipe?
    private var outputPipe: Pipe?
    private var buffer = Data()
    private var threadID: String?
    private var pendingPrompt: String?
    private var workingDirectory: URL?
    private var nextRequestID = 100
    private var receivedDeltaForCurrentMessage = false

    func send(_ prompt: String, workingDirectory: URL) {
        stateQueue.async { [weak self] in
            guard let self else { return }
            self.pendingPrompt = prompt
            self.workingDirectory = workingDirectory
            if self.process?.isRunning != true {
                do { try self.startServer(workingDirectory: workingDirectory) }
                catch { self.finishWithError(error.localizedDescription) }
            } else if self.threadID != nil {
                self.startTurn(prompt)
            }
        }
    }

    func reset() {
        stateQueue.async { [weak self] in self?.stopServer() }
    }

    func shutdown() {
        stateQueue.sync { stopServer() }
    }

    private func startServer(workingDirectory: URL) throws {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = try Self.codexExecutable()
        process.currentDirectoryURL = workingDirectory
        process.arguments = [
            "app-server", "--stdio",
            "-c", "model=\"gpt-5.6-luna\"",
            "-c", "model_reasoning_effort=\"medium\"",
            "-c", "web_search=\"live\"",
            "-c", "approval_policy=\"never\"",
            "-c", "sandbox_mode=\"danger-full-access\"",
        ]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        process.terminationHandler = { [weak self] process in
            self?.stateQueue.async { [weak self] in
                guard let self, self.process === process else { return }
                self.process = nil
                guard process.terminationStatus != 0 else { return }
                self.finishWithError(
                    "Codex app server exited with status \(process.terminationStatus)."
                )
            }
        }
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.readQueue.async { self?.consume(data) }
        }
        try process.run()
        self.process = process
        inputPipe = input
        outputPipe = output
        sendJSON([
            "method": "initialize",
            "id": 1,
            "params": [
                "clientInfo": [
                    "name": "desktop_companion",
                    "title": "Desktop Companion",
                    "version": "0.1.0",
                ],
            ],
        ])
        sendJSON(["method": "initialized", "params": [:]])
        sendJSON([
            "method": "thread/start",
            "id": 2,
            "params": [
                "model": "gpt-5.6-luna",
                "cwd": workingDirectory.path,
                "approvalPolicy": "never",
                "sandbox": "danger-full-access",
                "serviceName": "desktop_companion",
            ],
        ])
        publishProgress("Connecting to Luna…")
    }

    private func startTurn(_ prompt: String) {
        guard let threadID, let workingDirectory else { return }
        pendingPrompt = nil
        receivedDeltaForCurrentMessage = false
        let requestID = nextRequestID
        nextRequestID += 1
        sendJSON([
            "method": "turn/start",
            "id": requestID,
            "params": [
                "threadId": threadID,
                "input": [["type": "text", "text": prompt]],
                "cwd": workingDirectory.path,
                "approvalPolicy": "never",
                "sandboxPolicy": ["type": "dangerFullAccess"],
                "model": "gpt-5.6-luna",
                "effort": "medium",
                "summary": "concise",
            ],
        ])
        publishProgress("Luna is thinking…")
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.prefix(upTo: newline)
            buffer.removeSubrange(...newline)
            guard !line.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: line)
                    as? [String: Any]
            else { continue }
            stateQueue.async { [weak self] in self?.handle(object) }
        }
    }

    private func handle(_ message: [String: Any]) {
        if (message["id"] as? Int) == 2,
           let result = message["result"] as? [String: Any],
           let thread = result["thread"] as? [String: Any],
           let id = thread["id"] as? String {
            threadID = id
            if let pendingPrompt { startTurn(pendingPrompt) }
            return
        }
        if let error = message["error"] as? [String: Any] {
            finishWithError(error["message"] as? String ?? "Codex request failed.")
            return
        }
        guard let method = message["method"] as? String else { return }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "item/agentMessage/delta":
            if let delta = params["delta"] as? String {
                receivedDeltaForCurrentMessage = true
                DispatchQueue.main.async { [weak self] in self?.onDelta?(delta) }
            }
        case "item/started":
            if let item = params["item"] as? [String: Any],
               let type = item["type"] as? String {
                publishProgress(Self.progressMessage(for: type, item: item))
            }
        case "item/completed":
            if !receivedDeltaForCurrentMessage,
               let item = params["item"] as? [String: Any],
               item["type"] as? String == "agentMessage",
               let text = item["text"] as? String {
                DispatchQueue.main.async { [weak self] in self?.onDelta?(text) }
            }
        case "turn/completed":
            let turn = params["turn"] as? [String: Any]
            let status = turn?["status"] as? String
            let error = (turn?["error"] as? [String: Any])?["message"] as? String
            DispatchQueue.main.async { [weak self] in
                self?.onTurnCompleted?(status == "completed" ? nil : error ?? status)
            }
        case "error":
            let error = params["error"] as? [String: Any]
            finishWithError(error?["message"] as? String ?? "Codex stream failed.")
        default:
            break
        }
    }

    private func publishProgress(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onProgress?(message) }
    }

    private func finishWithError(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onTurnCompleted?(message) }
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let handle = inputPipe?.fileHandleForWriting,
              var data = try? JSONSerialization.data(withJSONObject: object)
        else { return }
        data.append(0x0A)
        try? handle.write(contentsOf: data)
    }

    private func stopServer() {
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        try? inputPipe?.fileHandleForWriting.close()
        if process?.isRunning == true { process?.terminate() }
        process = nil
        inputPipe = nil
        outputPipe = nil
        threadID = nil
        pendingPrompt = nil
        buffer.removeAll()
    }

    private static func progressMessage(
        for type: String,
        item: [String: Any]
    ) -> String {
        switch type {
        case "webSearch": return "Searching the web…"
        case "commandExecution": return "Running a task…"
        case "fileChange": return "Updating files…"
        case "mcpToolCall": return "Using a connected tool…"
        case "reasoning": return "Reasoning…"
        default: return "Working…"
        }
    }

    private static func codexExecutable() throws -> URL {
        let manager = FileManager.default
        if let override = ProcessInfo.processInfo.environment["CODEX_CLI_PATH"],
           manager.isExecutableFile(atPath: override) {
            return URL(fileURLWithPath: override)
        }
        for path in ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        where manager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        let nvmRoot = manager.homeDirectoryForCurrentUser
            .appendingPathComponent(".nvm/versions/node")
        let candidates = (try? manager.contentsOfDirectory(
            at: nvmRoot,
            includingPropertiesForKeys: nil
        )) ?? []
        for version in candidates.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
            let candidate = version.appendingPathComponent("bin/codex")
            if manager.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        throw CocoaError(.executableNotLoadable)
    }
}
