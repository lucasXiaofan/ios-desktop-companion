import AppKit

final class ChallengeDashboardView: NSView {
    var onCreate: (([String: Any]) -> Void)?
    var onUpdate: ((String, [String: Any]) -> Void)?
    var onStart: ((String) -> Void)?
    var onCancel: ((String) -> Void)?
    var onArchive: ((String) -> Void)?

    private let definitionsStack = NSStackView()
    private let activeRunsStack = NSStackView()
    private let logStack = NSStackView()
    private let titleField = NSTextField(
        string: "2 days without YouTube, Bilibili, or games"
    )
    private let daysField = NSTextField(string: "2")
    private let graceField = NSTextField(string: "10")
    private let termsField = NSTextField(string: "youtube, youtu.be, bilibili")
    private let allowedMinutesField = NSTextField(string: "0")
    private let gamesCheckbox = NSButton(
        checkboxWithTitle: "Games", target: nil, action: nil
    )
    private let videoCheckbox = NSButton(
        checkboxWithTitle: "All video", target: nil, action: nil
    )
    private let socialCheckbox = NSButton(
        checkboxWithTitle: "Social", target: nil, action: nil
    )
    private let phoneCheckbox = NSButton(
        checkboxWithTitle: "Selected phone apps (3-minute limit)",
        target: nil,
        action: nil
    )
    private let saveButton = NSButton(
        title: "Add challenge item", target: nil, action: nil
    )
    private let cancelEditButton = NSButton(
        title: "Cancel edit", target: nil, action: nil
    )
    private var editingDefinitionID: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        gamesCheckbox.state = .on
        saveButton.target = self
        saveButton.action = #selector(saveDefinition)
        cancelEditButton.target = self
        cancelEditButton.action = #selector(cancelEditing)
        cancelEditButton.isHidden = true

        for stack in [definitionsStack, activeRunsStack, logStack] {
            stack.orientation = .vertical
            stack.spacing = 8
            stack.alignment = .leading
        }
        for field in [titleField, daysField, graceField, termsField, allowedMinutesField] {
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        daysField.alignment = .right
        graceField.alignment = .right
        allowedMinutesField.alignment = .right

        let architectureNote = NSTextField(
            wrappingLabelWithString:
                "Challenge items are reusable definitions. Start one whenever you want; each start creates an independent run and permanent result in the log. Several runs may be active together."
        )
        architectureNote.font = .systemFont(ofSize: 12)
        architectureNote.textColor = .secondaryLabelColor

        let categories = NSStackView(
            views: [gamesCheckbox, videoCheckbox, socialCheckbox]
        )
        categories.orientation = .horizontal
        categories.spacing = 12
        let form = NSStackView(
            views: [
                formRow("Name", titleField),
                formRow("Days", daysField),
                formRow("Grace seconds", graceField),
                formRow("Apps/sites", termsField),
                formRow("Categories", categories),
                formRow("Phone", phoneCheckbox),
                formRow("Allowed minutes", allowedMinutesField),
            ]
        )
        form.orientation = .vertical
        form.spacing = 8
        form.alignment = .leading

        let hint = NSTextField(
            wrappingLabelWithString:
                "Comma-separated app names, bundle IDs, or website terms. Allowed minutes = 0 creates a zero-use rule. Successful runs grant a random rare card."
        )
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        let formButtons = NSStackView(views: [saveButton, cancelEditButton])
        formButtons.orientation = .horizontal
        formButtons.spacing = 8

        let stack = NSStackView(
            views: [
                heading("Challenge items"),
                architectureNote,
                definitionsStack,
                separator(),
                heading("Active runs"),
                activeRunsStack,
                separator(),
                heading("Create or edit an item"),
                form,
                hint,
                formButtons,
                separator(),
                heading("Challenge run log"),
                logStack,
            ]
        )
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            architectureNote.widthAnchor.constraint(equalTo: stack.widthAnchor),
            definitionsStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            activeRunsStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            form.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor),
            logStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        definitions: [[String: Any]],
        runs: [[String: Any]],
        log: [[String: Any]]
    ) {
        clear(definitionsStack)
        let visibleDefinitions = definitions.filter {
            !($0["archived"] as? Bool ?? false)
        }
        for definition in visibleDefinitions {
            let row = ChallengeDefinitionRow()
            row.update(definition: definition)
            row.onStart = { [weak self] in
                guard let id = definition["definition_id"] as? String else { return }
                self?.onStart?(id)
            }
            row.onEdit = { [weak self] in self?.beginEditing(definition) }
            row.onArchive = { [weak self] in
                guard let id = definition["definition_id"] as? String else { return }
                self?.onArchive?(id)
            }
            definitionsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: definitionsStack.widthAnchor).isActive = true
        }
        addEmptyLabelIfNeeded(
            definitionsStack,
            text: "No saved challenge items yet. Add one below."
        )

        clear(activeRunsStack)
        let activeRuns = runs.filter { $0["status"] as? String == "active" }
        for run in activeRuns {
            let row = ChallengeRunRow()
            row.update(run: run, active: true)
            row.onCancel = { [weak self] in
                guard let id = run["run_id"] as? String else { return }
                self?.onCancel?(id)
            }
            activeRunsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: activeRunsStack.widthAnchor).isActive = true
        }
        addEmptyLabelIfNeeded(activeRunsStack, text: "No challenge runs are active.")

        clear(logStack)
        let finished = runs.filter { $0["status"] as? String != "active" }
        for run in finished.suffix(12).reversed() {
            let row = ChallengeRunRow()
            row.update(run: run, active: false)
            logStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: logStack.widthAnchor).isActive = true
        }
        addEmptyLabelIfNeeded(logStack, text: "No finished challenge runs yet.")
    }

    private func beginEditing(_ definition: [String: Any]) {
        editingDefinitionID = definition["definition_id"] as? String
        titleField.stringValue = definition["title"] as? String ?? ""
        daysField.integerValue = definition["duration_days"] as? Int ?? 2
        graceField.integerValue = definition["grace_seconds"] as? Int ?? 10
        let constraint = (definition["constraints"] as? [[String: Any]])?.first ?? [:]
        allowedMinutesField.integerValue = (constraint["max_seconds"] as? Int ?? 0) / 60
        let match = constraint["match"] as? [String: Any] ?? [:]
        let terms = match["terms"] as? [String] ?? []
        let categories = Set(match["categories"] as? [String] ?? [])
        termsField.stringValue = terms.joined(separator: ", ")
        gamesCheckbox.state = categories.contains("game") ? .on : .off
        videoCheckbox.state = categories.contains("video") ? .on : .off
        socialCheckbox.state = categories.contains("social") ? .on : .off
        phoneCheckbox.state = (match["phone_selection"] as? Bool ?? false) ? .on : .off
        saveButton.title = "Save item changes"
        cancelEditButton.isHidden = false
    }

    @objc private func saveDefinition() {
        guard let payload = formPayload() else {
            NSSound.beep()
            return
        }
        if let editingDefinitionID {
            onUpdate?(editingDefinitionID, payload)
        } else {
            onCreate?(payload)
        }
        resetForm()
    }

    @objc private func cancelEditing() {
        resetForm()
    }

    private func formPayload() -> [String: Any]? {
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let days = min(365, max(1, daysField.integerValue))
        let grace = min(300, max(0, graceField.integerValue))
        let allowedMinutes = max(0, allowedMinutesField.integerValue)
        let terms = termsField.stringValue
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        var categories: [String] = []
        if gamesCheckbox.state == .on { categories.append("game") }
        if videoCheckbox.state == .on { categories.append("video") }
        if socialCheckbox.state == .on { categories.append("social") }
        let phoneSelection = phoneCheckbox.state == .on
        guard
            !title.isEmpty,
            !terms.isEmpty || !categories.isEmpty || phoneSelection
        else { return nil }
        return [
            "title": title,
            "duration_days": days,
            "grace_seconds": grace,
            "reward_rarity": "rare",
            "constraints": [
                [
                    "constraint_id": "custom.usage_limit",
                    "label": terms.isEmpty
                        ? categories.joined(separator: ", ")
                        : terms.joined(separator: ", "),
                    "kind": "usage_limit",
                    "match": [
                        "categories": categories,
                        "terms": terms,
                        "phone_selection": phoneSelection,
                    ],
                    "max_seconds": allowedMinutes * 60,
                ]
            ],
        ]
    }

    private func resetForm() {
        editingDefinitionID = nil
        titleField.stringValue = "Custom challenge"
        daysField.integerValue = 2
        graceField.integerValue = 10
        termsField.stringValue = ""
        allowedMinutesField.integerValue = 0
        gamesCheckbox.state = .off
        videoCheckbox.state = .off
        socialCheckbox.state = .off
        phoneCheckbox.state = .off
        saveButton.title = "Add challenge item"
        cancelEditButton.isHidden = true
    }

    private func formRow(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.textColor = .secondaryLabelColor
        label.widthAnchor.constraint(equalToConstant: 105).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        return row
    }

    private func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .bold)
        return label
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return box
    }

    private func clear(_ stack: NSStackView) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
    }

    private func addEmptyLabelIfNeeded(_ stack: NSStackView, text: String) {
        guard stack.arrangedSubviews.isEmpty else { return }
        let label = NSTextField(labelWithString: text)
        label.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(label)
    }
}

private final class ChallengeDefinitionRow: NSView {
    var onStart: (() -> Void)?
    var onEdit: (() -> Void)?
    var onArchive: (() -> Void)?
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.spacing = 2
        let start = button("Start", #selector(startRun))
        let edit = button("Edit", #selector(editItem))
        let archive = button("Archive", #selector(archiveItem))
        let row = NSStackView(views: [text, NSView(), start, edit, archive])
        row.orientation = .horizontal
        row.spacing = 7
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(definition: [String: Any]) {
        title.stringValue = definition["title"] as? String ?? "Challenge"
        let days = definition["duration_days"] as? Int ?? 0
        let grace = definition["grace_seconds"] as? Int ?? 0
        let version = definition["version"] as? Int ?? 1
        detail.stringValue = "\(days) days · \(grace)s grace · rare-card reward · v\(version)"
    }

    private func button(_ text: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: text, target: self, action: action)
        button.controlSize = .small
        return button
    }

    @objc private func startRun() { onStart?() }
    @objc private func editItem() { onEdit?() }
    @objc private func archiveItem() { onArchive?() }
}

private final class ChallengeRunRow: NSView {
    var onCancel: (() -> Void)?
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        cancelButton.target = self
        cancelButton.action = #selector(cancelRun)
        cancelButton.controlSize = .small
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.spacing = 1
        let row = NSStackView(views: [text, NSView(), cancelButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(run: [String: Any], active: Bool) {
        let status = run["status"] as? String ?? "unknown"
        title.stringValue = "\(Self.symbol(status)) \(run["title"] as? String ?? "Challenge")"
        if active {
            detail.stringValue = "Active · ends \(Self.displayDate(run["ends_at"] as? String))"
        } else {
            let reward = (run["reward_item"] as? [String: Any])?["display_name"] as? String
            detail.stringValue = status.capitalized + (reward.map { " · earned \($0)" } ?? "")
        }
        cancelButton.isHidden = !active
    }

    @objc private func cancelRun() { onCancel?() }

    private static func symbol(_ status: String) -> String {
        switch status {
        case "completed": "✓"
        case "failed": "✕"
        case "cancelled": "–"
        default: "●"
        }
    }

    private static func displayDate(_ value: String?) -> String {
        guard let value else { return "soon" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = formatter.date(from: value) else { return value }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
