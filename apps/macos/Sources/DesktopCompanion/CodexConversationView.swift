import AppKit

private final class CodexFlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class CodexMessageBubbleView: NSView {
    enum Speaker {
        case user
        case luna
    }

    private let textLabel = NSTextField(wrappingLabelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let progressLabel = NSTextField(labelWithString: "")
    private var rawText = ""

    init(speaker: Speaker, text: String, working: Bool = false) {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        layer?.borderWidth = speaker == .luna ? 1 : 0
        layer?.borderColor = NSColor(
            calibratedRed: 0.72,
            green: 0.61,
            blue: 0.45,
            alpha: 0.38
        ).cgColor
        layer?.backgroundColor = speaker == .user
            ? NSColor(
                calibratedRed: 0.72,
                green: 0.31,
                blue: 0.16,
                alpha: 1
            ).cgColor
            : NSColor(
                calibratedRed: 1,
                green: 0.98,
                blue: 0.92,
                alpha: 1
            ).cgColor

        let role = NSTextField(
            labelWithString: speaker == .user ? "YOU" : "LUNA"
        )
        role.font = .systemFont(ofSize: 9, weight: .bold)
        role.textColor = speaker == .user
            ? NSColor.white.withAlphaComponent(0.78)
            : NSColor(
                calibratedRed: 0.53,
                green: 0.25,
                blue: 0.12,
                alpha: 1
            )

        textLabel.font = .systemFont(ofSize: 13)
        textLabel.textColor = speaker == .user ? .white : Self.ink
        textLabel.isSelectable = true
        textLabel.maximumNumberOfLines = 0
        textLabel.preferredMaxLayoutWidth = 470
        textLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        rawText = text
        textLabel.stringValue = Self.clean(text)

        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressLabel.font = .systemFont(ofSize: 11, weight: .medium)
        progressLabel.textColor = NSColor(
            calibratedRed: 0.45,
            green: 0.34,
            blue: 0.24,
            alpha: 1
        )
        let progressRow = NSStackView(views: [progressIndicator, progressLabel])
        progressRow.orientation = .horizontal
        progressRow.spacing = 6
        progressRow.alignment = .centerY
        progressRow.isHidden = !working

        let content = NSStackView(views: [role, textLabel, progressRow])
        content.orientation = .vertical
        content.spacing = 6
        content.alignment = .leading
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
            textLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 470),
        ])
        if working {
            updateProgress("Luna is thinking…")
            progressIndicator.startAnimation(nil)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func append(_ delta: String) {
        rawText += delta
        textLabel.stringValue = Self.clean(rawText)
        updateProgress("Luna is responding…")
    }

    func updateProgress(_ message: String) {
        guard let row = progressLabel.superview else { return }
        row.isHidden = false
        progressLabel.stringValue = message
        progressIndicator.startAnimation(nil)
    }

    func finish(error: String?) {
        if let error, !error.isEmpty {
            rawText += rawText.isEmpty ? error : "\n\n\(error)"
            textLabel.stringValue = Self.clean(rawText)
        }
        progressIndicator.stopAnimation(nil)
        progressLabel.superview?.isHidden = true
    }

    private static let ink = NSColor(
        calibratedRed: 0.20,
        green: 0.14,
        blue: 0.10,
        alpha: 1
    )

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"�cite�[^�]+�"#,
            with: "",
            options: .regularExpression
        )
    }
}

final class CodexTranscriptView: NSView {
    private let scrollView = NSScrollView()
    private let document = CodexFlippedView()
    private let messageStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(
            calibratedRed: 0.95,
            green: 0.90,
            blue: 0.80,
            alpha: 1
        ).cgColor
        layer?.cornerRadius = 16
        layer?.masksToBounds = true

        messageStack.orientation = .vertical
        messageStack.spacing = 10
        messageStack.alignment = .leading
        messageStack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(messageStack)
        document.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = document
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            messageStack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 12),
            messageStack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -12),
            messageStack.topAnchor.constraint(equalTo: document.topAnchor, constant: 12),
            messageStack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -12),
            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])
        addWelcomeMessage()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func addUser(_ text: String) {
        addRow(speaker: .user, text: text, working: false)
    }

    func addAssistantWorking() -> CodexMessageBubbleView {
        addRow(speaker: .luna, text: "", working: true)
    }

    func clear() {
        for view in messageStack.arrangedSubviews {
            messageStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        addWelcomeMessage()
    }

    func scrollToLatest() {
        layoutSubtreeIfNeeded()
        document.layoutSubtreeIfNeeded()
        document.scroll(
            NSPoint(x: 0, y: max(0, document.bounds.maxY - scrollView.contentView.bounds.height))
        )
    }

    @discardableResult
    private func addRow(
        speaker: CodexMessageBubbleView.Speaker,
        text: String,
        working: Bool
    ) -> CodexMessageBubbleView {
        let row = NSView()
        let bubble = CodexMessageBubbleView(
            speaker: speaker,
            text: text,
            working: working
        )
        row.translatesAutoresizingMaskIntoConstraints = false
        bubble.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bubble)
        let horizontal: [NSLayoutConstraint]
        if speaker == .user {
            horizontal = [
                bubble.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                bubble.leadingAnchor.constraint(greaterThanOrEqualTo: row.leadingAnchor, constant: 70),
            ]
        } else {
            horizontal = [
                bubble.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                bubble.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -45),
            ]
        }
        NSLayoutConstraint.activate(horizontal + [
            bubble.topAnchor.constraint(equalTo: row.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 510),
        ])
        messageStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: messageStack.widthAnchor).isActive = true
        scrollToLatest()
        return bubble
    }

    private func addWelcomeMessage() {
        let welcome = addRow(
            speaker: .luna,
            text: "What would you like to work on? I can answer, search, or work in your selected folder.",
            working: false
        )
        welcome.finish(error: nil)
    }
}
