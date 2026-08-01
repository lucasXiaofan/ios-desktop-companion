import AppKit

private final class QuickCapturePanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            onEscape?()
            return true
        }
        if Self.routeEditingShortcut(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private static func routeEditingShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
        guard modifiers == [.command],
              let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        let selector: Selector
        switch key {
        case "v": selector = #selector(NSText.paste(_:))
        case "c": selector = #selector(NSText.copy(_:))
        case "x": selector = #selector(NSText.cut(_:))
        case "a": selector = #selector(NSText.selectAll(_:))
        default: return false
        }
        return NSApp.sendAction(selector, to: nil, from: nil)
    }
}

final class QuickCaptureController:
    NSWindowController,
    NSTextViewDelegate,
    NSWindowDelegate
{
    enum Mode {
        case text
        case image(URL)
    }

    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?

    private let promptLabel = NSTextField(labelWithString: "")
    private let targetLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView()
    private let textScrollView = NSScrollView()
    private let imageView = NSImageView()
    private let saveButton = NSButton(title: "Save", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var mode: Mode = .text
    private var submitted = false
    private var submissionArmed = false
    private var presentationID = 0

    init() {
        let panel = QuickCapturePanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 138),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Quick Capture"
        panel.appearance = NSAppearance(named: .aqua)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = NSColor(
            calibratedRed: 0.98,
            green: 0.93,
            blue: 0.80,
            alpha: 1
        )
        super.init(window: panel)
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.cancel() }
        configureContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(mode: Mode, near anchor: NSRect, destination: String) {
        guard let window else { return }
        self.mode = mode
        submitted = false
        submissionArmed = false
        presentationID += 1
        let currentPresentationID = presentationID
        textView.string = ""
        saveButton.isEnabled = false
        targetLabel.stringValue = destination
        targetLabel.toolTip = destination
        switch mode {
        case .text:
            promptLabel.stringValue = "What are you thinking right now?"
            imageView.image = nil
            imageView.isHidden = true
            window.setContentSize(NSSize(width: 540, height: 218))
        case .image(let url):
            promptLabel.stringValue = "Add an optional note for this screenshot"
            imageView.image = NSImage(contentsOf: url)
            imageView.isHidden = false
            window.setContentSize(NSSize(width: 540, height: 338))
        }
        position(window: window, near: anchor)
        present(window)
        armSubmission(afterScreenshotInputFor: currentPresentationID)
    }

    func bringForward() {
        guard let window else { return }
        present(window)
    }

    private func present(_ window: NSWindow) {
        // The system screenshot UI gives focus back asynchronously. Ordering the
        // panel only once can leave an accessory app's window behind the app that
        // was active before capture, so activate and focus it again on the next
        // run-loop turn.
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKey()
        window.makeFirstResponder(textView)
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, window.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.orderFrontRegardless()
            window.makeKey()
            window.makeFirstResponder(self.textView)
        }
    }

    private func armSubmission(afterScreenshotInputFor expectedPresentationID: Int) {
        // The key or mouse-up that completes macOS's interactive screenshot can
        // be delivered after this panel appears. Do not let that same gesture
        // activate the text field's Return action or the default Save button.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard
                let self,
                self.presentationID == expectedPresentationID,
                self.window?.isVisible == true
            else { return }
            guard !self.isScreenshotCompletionInputPressed else {
                self.armSubmission(
                    afterScreenshotInputFor: expectedPresentationID
                )
                return
            }
            self.submissionArmed = true
            self.saveButton.isEnabled = true
            NSLog("Quick capture caption input armed")
        }
    }

    private var isScreenshotCompletionInputPressed: Bool {
        let source = CGEventSourceStateID.combinedSessionState
        return CGEventSource.keyState(source, key: 36)
            || CGEventSource.keyState(source, key: 76)
            || CGEventSource.buttonState(source, button: .left)
            || CGEventSource.buttonState(source, button: .right)
    }

    private func configureContent() {
        guard let content = window?.contentView else { return }
        content.appearance = NSAppearance(named: .aqua)
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(
            calibratedRed: 0.98,
            green: 0.93,
            blue: 0.80,
            alpha: 1
        ).cgColor

        promptLabel.font = .systemFont(ofSize: 17, weight: .bold)
        promptLabel.textColor = NSColor(calibratedWhite: 0.18, alpha: 1)
        promptLabel.alignment = .left
        targetLabel.font = .systemFont(ofSize: 10, weight: .medium)
        targetLabel.textColor = NSColor(calibratedWhite: 0.32, alpha: 1)
        targetLabel.lineBreakMode = .byTruncatingMiddle
        targetLabel.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        textView.font = .systemFont(ofSize: 14)
        textView.appearance = NSAppearance(named: .aqua)
        textView.delegate = self
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.allowsUndo = true
        textView.textContainerInset = NSSize(width: 7, height: 7)
        textView.backgroundColor = NSColor(
            calibratedRed: 1,
            green: 0.99,
            blue: 0.96,
            alpha: 1
        )
        textView.textColor = NSColor(
            calibratedRed: 0.20,
            green: 0.14,
            blue: 0.10,
            alpha: 1
        )
        textView.insertionPointColor = NSColor(
            calibratedRed: 0.72,
            green: 0.31,
            blue: 0.16,
            alpha: 1
        )
        textView.toolTip =
            "Paste or type. Press Return to save; Shift-Return adds a line."
        textScrollView.documentView = textView
        textScrollView.hasVerticalScroller = true
        textScrollView.autohidesScrollers = true
        textScrollView.borderType = .noBorder
        textScrollView.wantsLayer = true
        textScrollView.layer?.cornerRadius = 13
        textScrollView.layer?.borderWidth = 1
        textScrollView.layer?.borderColor = NSColor(
            calibratedRed: 0.72,
            green: 0.61,
            blue: 0.45,
            alpha: 0.48
        ).cgColor
        textScrollView.heightAnchor.constraint(equalToConstant: 82).isActive = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 7
        imageView.layer?.masksToBounds = true
        imageView.heightAnchor.constraint(equalToConstant: 112).isActive = true

        saveButton.target = self
        saveButton.action = #selector(submit)
        saveButton.keyEquivalent = "\r"
        saveButton.keyEquivalentModifierMask = []
        saveButton.bezelStyle = .rounded
        saveButton.contentTintColor = NSColor(
            calibratedRed: 0.72,
            green: 0.31,
            blue: 0.16,
            alpha: 1
        )
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.bezelStyle = .rounded
        cancelButton.contentTintColor = NSColor(
            calibratedRed: 0.30,
            green: 0.23,
            blue: 0.17,
            alpha: 1
        )

        let hint = NSTextField(
            labelWithString: "Return saves · Shift-Return adds a line · Esc closes"
        )
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = NSColor(
            calibratedRed: 0.43,
            green: 0.34,
            blue: 0.26,
            alpha: 1
        )
        let buttons = NSStackView(
            views: [hint, NSView(), cancelButton, saveButton]
        )
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.alignment = .centerY
        let stack = NSStackView(
            views: [promptLabel, targetLabel, imageView, textScrollView, buttons]
        )
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -14),
            targetLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func position(window: NSWindow, near anchor: NSRect) {
        guard let visible = NSScreen.main?.visibleFrame else {
            window.center()
            return
        }
        let x = min(
            max(anchor.midX - window.frame.width / 2, visible.minX + 12),
            visible.maxX - window.frame.width - 12
        )
        let preferredY = anchor.maxY + 12
        let y = preferredY + window.frame.height <= visible.maxY
            ? preferredY
            : max(visible.minY + 12, anchor.minY - window.frame.height - 12)
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    @objc private func submit() {
        guard submissionArmed, window?.isVisible == true else {
            NSLog("Ignored screenshot completion event before caption input armed")
            return
        }
        if case .text = mode,
           textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            NSSound.beep()
            return
        }
        submitted = true
        submissionArmed = false
        saveButton.isEnabled = false
        window?.orderOut(nil)
        onSubmit?(textView.string)
    }

    @objc private func cancel() {
        submitted = false
        submissionArmed = false
        saveButton.isEnabled = false
        presentationID += 1
        window?.orderOut(nil)
        onCancel?()
    }

    func windowWillClose(_ notification: Notification) {
        guard !submitted else { return }
        onCancel?()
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
