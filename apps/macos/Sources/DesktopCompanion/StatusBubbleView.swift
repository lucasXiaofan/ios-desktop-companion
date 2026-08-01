import AppKit

final class StatusBubbleView: NSView {
    private static let compactWidth: CGFloat = 320
    private static let taskCharacterLimit = 50

    var onPreferredSizeChanged: ((NSSize) -> Void)?
    var onTaskSelected: ((Int?) -> Void)?
    var onStartFocus: (() -> Void)?
    var onStopFocus: (() -> Void)?
    var onCompleteTask: (() -> Void)?

    private let taskPicker = NSPopUpButton()
    private let activityLabel = NSTextField(labelWithString: "◉ Waiting")
    private let timeLabel = NSTextField(labelWithString: "⏱ Ready · Today <1m")
    private let startButton = NSButton(title: "Start", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let doneButton = NSButton(title: "Done", target: nil, action: nil)
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let agentTitleLabel = NSTextField(labelWithString: "GPT-5.6 Luna")
    private let agentTextView = NSTextView()
    private let agentScrollView = NSScrollView()
    private let agentCloseButton = NSButton(title: "Back", target: nil, action: nil)
    private var agentStack: NSStackView!
    private var agentScrollHeightConstraint: NSLayoutConstraint!
    private var contentStack: NSStackView!
    private var transientMessageID: UUID?
    private var fullTaskTitles: [String] = []
    private let cream = NSColor(
        calibratedRed: 0.98,
        green: 0.93,
        blue: 0.82,
        alpha: 0.99
    )
    private let darkBrown = NSColor(
        calibratedRed: 0.20,
        green: 0.12,
        blue: 0.07,
        alpha: 1
    )
    private let mutedBrown = NSColor(
        calibratedRed: 0.38,
        green: 0.27,
        blue: 0.18,
        alpha: 1
    )

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true

        taskPicker.font = .systemFont(ofSize: 11, weight: .semibold)
        taskPicker.appearance = NSAppearance(named: .aqua)
        taskPicker.contentTintColor = darkBrown
        taskPicker.toolTip = "Recent open tasks"
        taskPicker.target = self
        taskPicker.action = #selector(selectTask)
        taskPicker.addItem(withTitle: "No task selected")
        taskPicker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        taskPicker.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        styleTaskPickerItems()

        activityLabel.font = .systemFont(ofSize: 10)
        activityLabel.textColor = mutedBrown
        activityLabel.lineBreakMode = .byTruncatingTail

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        timeLabel.textColor = darkBrown
        timeLabel.lineBreakMode = .byTruncatingTail

        for button in [startButton, stopButton, doneButton] {
            button.appearance = NSAppearance(named: .aqua)
            button.bezelStyle = .roundRect
            button.controlSize = .small
            button.font = .systemFont(ofSize: 10, weight: .medium)
            button.contentTintColor = darkBrown
            button.attributedTitle = Self.controlTitle(
                button.title,
                color: darkBrown
            )
        }
        startButton.target = self
        startButton.action = #selector(startFocus)
        stopButton.target = self
        stopButton.action = #selector(stopFocus)
        doneButton.target = self
        doneButton.action = #selector(completeTask)
        stopButton.isHidden = true
        doneButton.isEnabled = false

        let buttons = NSStackView(views: [startButton, stopButton, doneButton])
        buttons.orientation = .horizontal
        buttons.spacing = 5
        buttons.distribution = .fillEqually

        let stack = NSStackView(
            views: [taskPicker, activityLabel, timeLabel, buttons]
        )
        contentStack = stack
        stack.orientation = .vertical
        stack.spacing = 4
        stack.alignment = .leading
        stack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        messageLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        messageLabel.textColor = darkBrown
        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 4
        messageLabel.isHidden = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(messageLabel)

        agentTitleLabel.font = .systemFont(ofSize: 12, weight: .bold)
        agentTitleLabel.textColor = darkBrown
        agentTextView.font = .systemFont(ofSize: 12)
        agentTextView.textColor = darkBrown
        agentTextView.backgroundColor = .clear
        agentTextView.isEditable = false
        agentTextView.isSelectable = true
        agentTextView.textContainerInset = NSSize(width: 2, height: 4)
        agentScrollView.documentView = agentTextView
        agentScrollView.hasVerticalScroller = true
        agentScrollView.autohidesScrollers = true
        agentScrollView.drawsBackground = false
        agentScrollView.borderType = .noBorder
        agentCloseButton.bezelStyle = .roundRect
        agentCloseButton.controlSize = .small
        agentCloseButton.target = self
        agentCloseButton.action = #selector(hideAgentMessage)
        agentStack = NSStackView(
            views: [agentTitleLabel, agentScrollView, agentCloseButton]
        )
        agentStack.orientation = .vertical
        agentStack.spacing = 5
        agentStack.alignment = .leading
        agentStack.isHidden = true
        agentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(agentStack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -14),
            taskPicker.widthAnchor.constraint(equalTo: stack.widthAnchor),
            activityLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            timeLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            messageLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -2),
            agentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            agentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            agentStack.topAnchor.constraint(equalTo: topAnchor, constant: 13),
            agentStack.bottomAnchor.constraint(
                lessThanOrEqualTo: bottomAnchor,
                constant: -15
            ),
            agentTitleLabel.widthAnchor.constraint(equalTo: agentStack.widthAnchor),
            agentScrollView.widthAnchor.constraint(equalTo: agentStack.widthAnchor),
        ])
        agentScrollHeightConstraint = agentScrollView.heightAnchor.constraint(
            equalToConstant: 240
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateTasks(_ titles: [String], selectedIndex: Int?) {
        taskPicker.removeAllItems()
        fullTaskTitles = titles
        taskPicker.addItem(withTitle: "No task")
        if titles.isEmpty {
            taskPicker.isEnabled = true
            taskPicker.selectItem(at: 0)
            taskPicker.toolTip = "No open tasks"
            doneButton.isEnabled = false
        } else {
            titles.forEach {
                taskPicker.addItem(withTitle: Self.compactTaskTitle($0))
            }
            taskPicker.isEnabled = true
            if let selectedIndex, titles.indices.contains(selectedIndex) {
                taskPicker.selectItem(at: selectedIndex + 1)
                taskPicker.toolTip = titles[selectedIndex]
                doneButton.isEnabled = true
            } else {
                taskPicker.selectItem(at: 0)
                taskPicker.toolTip = "Do not attach time to a task"
                doneButton.isEnabled = false
            }
        }
        styleTaskPickerItems()
        requestPreferredSize()
    }

    func updateActivity(activity: String, category: String, detail: String?) {
        activityLabel.stringValue = "◉ \(activity)"
        activityLabel.toolTip = detail ?? category.capitalized
        requestPreferredSize()
    }

    func updateTiming(
        active: Bool,
        remainingSeconds: Int?,
        todaySeconds: Int
    ) {
        let today = Self.workTimeString(max(0, todaySeconds))
        if active, let remainingSeconds {
            timeLabel.stringValue =
                "⏱ \(Self.timerString(max(0, remainingSeconds))) left · Today \(today)"
        } else {
            timeLabel.stringValue = "⏱ Ready · Today \(today)"
        }
        requestPreferredSize()
    }

    func updateFocus(active: Bool, hasTask: Bool) {
        startButton.isHidden = active
        stopButton.isHidden = !active
        startButton.isEnabled = !active
        taskPicker.isEnabled = true
        doneButton.isEnabled = hasTask
        requestPreferredSize()
    }

    /// Opens the native task menu. NSMenu handles Up/Down, Return, and Escape.
    func openTaskPicker() {
        taskPicker.performClick(nil)
    }

    func showTransientMessage(
        _ message: String,
        duration: TimeInterval = 5,
        completion: (() -> Void)? = nil
    ) {
        let messageID = UUID()
        transientMessageID = messageID
        messageLabel.stringValue = message
        messageLabel.isHidden = false
        contentStack.isHidden = true
        requestPreferredSize()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.transientMessageID == messageID else { return }
            self.transientMessageID = nil
            self.messageLabel.isHidden = true
            self.contentStack.isHidden = false
            self.requestPreferredSize()
            completion?()
        }
    }

    func showAgentMessage(
        _ message: String,
        title: String = "GPT-5.6 Luna"
    ) {
        transientMessageID = nil
        messageLabel.isHidden = true
        contentStack.isHidden = true
        agentTitleLabel.stringValue = title
        agentTextView.string = message
        agentScrollHeightConstraint.isActive = true
        agentStack.isHidden = false
        agentTextView.scrollToBeginningOfDocument(nil)
        requestPreferredSize()
    }

    func preferredBubbleSize() -> NSSize {
        if !agentStack.isHidden {
            return NSSize(width: Self.compactWidth, height: 300)
        }
        if !messageLabel.isHidden {
            let textRect = messageLabel.stringValue.boundingRect(
                with: NSSize(width: Self.compactWidth - 36, height: 200),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: messageLabel.font ?? NSFont.systemFont(ofSize: 13)]
            )
            return NSSize(
                width: Self.compactWidth,
                height: max(100, ceil(textRect.height) + 48)
            )
        }
        let contentHeight =
            taskPicker.intrinsicContentSize.height
            + activityLabel.intrinsicContentSize.height
            + timeLabel.intrinsicContentSize.height
            + startButton.intrinsicContentSize.height
            + 12
        return NSSize(
            width: Self.compactWidth,
            height: max(118, ceil(contentHeight) + 31)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let body = bounds.insetBy(dx: 1, dy: 1).offsetBy(dx: 0, dy: 4)
        let bodyRect = NSRect(
            x: body.minX,
            y: body.minY + 4,
            width: body.width,
            height: body.height - 8
        )
        let bubble = NSBezierPath(roundedRect: bodyRect, xRadius: 12, yRadius: 12)
        cream.setFill()
        bubble.fill()
        mutedBrown.withAlphaComponent(0.65).setStroke()
        bubble.lineWidth = 1
        bubble.stroke()

        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: bounds.midX - 8, y: bodyRect.minY + 1))
        tail.line(to: NSPoint(x: bounds.midX, y: 1))
        tail.line(to: NSPoint(x: bounds.midX + 8, y: bodyRect.minY + 1))
        tail.close()
        cream.setFill()
        tail.fill()
    }

    private func requestPreferredSize() {
        onPreferredSizeChanged?(preferredBubbleSize())
    }

    @objc private func hideAgentMessage() {
        agentScrollHeightConstraint.isActive = false
        agentStack.isHidden = true
        contentStack.isHidden = false
        requestPreferredSize()
    }

    private func styleTaskPickerItems() {
        for (index, item) in taskPicker.itemArray.enumerated() {
            item.attributedTitle = Self.controlTitle(
                item.title,
                color: darkBrown
            )
            let taskIndex = index - 1
            if fullTaskTitles.indices.contains(taskIndex) {
                item.toolTip = fullTaskTitles[taskIndex]
            }
        }
    }

    private static func compactTaskTitle(_ title: String) -> String {
        guard title.count > taskCharacterLimit else { return title }
        return String(title.prefix(taskCharacterLimit)) + "…"
    }

    private static func controlTitle(
        _ value: String,
        color: NSColor
    ) -> NSAttributedString {
        NSAttributedString(
            string: value,
            attributes: [
                .foregroundColor: color,
                .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            ]
        )
    }

    @objc private func selectTask() {
        let taskIndex = taskPicker.indexOfSelectedItem - 1
        if fullTaskTitles.indices.contains(taskIndex) {
            taskPicker.toolTip = fullTaskTitles[taskIndex]
            onTaskSelected?(taskIndex)
        } else {
            taskPicker.toolTip = "Do not attach time to a task"
            onTaskSelected?(nil)
        }
    }

    @objc private func startFocus() {
        onStartFocus?()
    }

    @objc private func stopFocus() {
        onStopFocus?()
    }

    @objc private func completeTask() {
        onCompleteTask?()
    }

    private static func timerString(_ seconds: Int) -> String {
        if seconds >= 3600 {
            return String(
                format: "%d:%02d:%02d",
                seconds / 3600,
                (seconds % 3600) / 60,
                seconds % 60
            )
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private static func workTimeString(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes >= 60 {
            return String(format: "%dh %02dm", minutes / 60, minutes % 60)
        }
        return minutes > 0 ? "\(minutes)m" : "<1m"
    }
}
