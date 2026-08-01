import AppKit

final class ProgressDashboardView: NSView {
    var onDaySelected: ((String) -> Void)? {
        didSet { heatMap.onDaySelected = onDaySelected }
    }

    private let summaryLabel = NSTextField(labelWithString: "Loading work streak…")
    private let dayDetailLabel = NSTextField(
        labelWithString: "Move over a day; click it to open that usage log."
    )
    private let streakRuleLabel = NSTextField(wrappingLabelWithString: "")
    private let rewardRuleLabel = NSTextField(wrappingLabelWithString: "")
    private let penaltyRuleLabel = NSTextField(wrappingLabelWithString: "")
    private let curseStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let heatMap = WorkHeatMapView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        summaryLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        summaryLabel.lineBreakMode = .byTruncatingTail
        dayDetailLabel.font = .systemFont(ofSize: 11, weight: .medium)
        dayDetailLabel.textColor = .secondaryLabelColor
        dayDetailLabel.lineBreakMode = .byTruncatingTail
        for label in [
            streakRuleLabel,
            rewardRuleLabel,
            penaltyRuleLabel,
            curseStatusLabel,
        ] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.maximumNumberOfLines = 4
        }
        penaltyRuleLabel.textColor = .systemOrange
        curseStatusLabel.textColor = .systemPurple
        heatMap.onDayHighlighted = { [weak self] description in
            self?.dayDetailLabel.stringValue =
                description ?? "Move over a day; click it to open that usage log."
        }

        let legend = NSTextField(labelWithString: "Less  ▪ ▪ ▪ ▪ ▪  2h+")
        legend.font = .systemFont(ofSize: 10)
        legend.textColor = .tertiaryLabelColor

        let stack = NSStackView(
            views: [
                summaryLabel,
                streakRuleLabel,
                rewardRuleLabel,
                penaltyRuleLabel,
                curseStatusLabel,
                heatMap,
                dayDetailLabel,
                legend,
            ]
        )
        stack.orientation = .vertical
        stack.spacing = 8
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heatMap.widthAnchor.constraint(equalTo: stack.widthAnchor),
            dayDetailLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            streakRuleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            rewardRuleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            penaltyRuleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            curseStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(result: [String: Any]) {
        let todaySeconds = result["today_seconds"] as? Int ?? 0
        let currentStreak = result["current_streak"] as? Int ?? 0
        let bestStreak = result["best_streak"] as? Int ?? 0
        summaryLabel.stringValue =
            "🔥 \(currentStreak)-day streak · Today "
            + CompanionFormatting.duration(todaySeconds)
            + " · Best \(bestStreak)"
        let policies = result["policies"] as? [String: Any] ?? [:]
        let streak = policies["streak"] as? [String: Any] ?? [:]
        let today = (result["days"] as? [[String: Any]])?.first {
            $0["date"] as? String == Self.todayString()
        } ?? [:]
        streakRuleLabel.stringValue =
            "Streak day · \(streak["explanation"] as? String ?? "See policy")"
            + " · Today \(today["completed_sessions"] as? Int ?? 0) completed, "
            + "\(today["violations"] as? Int ?? 0) violations"

        let rewardCards = result["cards"] as? [[String: Any]] ?? []
        let rewardText = rewardCards.map { card in
            let name = card["display_name"] as? String ?? "Reward"
            let days = card["required_days"] as? Int ?? 0
            return "\(name): \(days) days"
        }.joined(separator: " · ")
        rewardRuleLabel.stringValue = "Rewards · \(rewardText)"

        let penalty = policies["penalty"] as? [String: Any] ?? [:]
        penaltyRuleLabel.stringValue =
            "Penalty · restricted activity during focus → "
            + "\(penalty["grace_seconds"] as? Int ?? 0)s grace → random Curse"

        let recovery = policies["recovery"] as? [String: Any] ?? [:]
        let activeCurses = result["active_curses"] as? [[String: Any]] ?? []
        let curseNames = activeCurses.map {
            let name = $0["display_name"] as? String ?? "Curse"
            let count = $0["balance"] as? Int ?? 1
            return count > 1 ? "\(name) ×\(count)" : name
        }.joined(separator: ", ")
        curseStatusLabel.stringValue = activeCurses.isEmpty
            ? "Curses · none active"
            : "Curses · \(curseNames) · clear progress "
                + "\(recovery["progress"] as? Int ?? 0)/"
                + "\(recovery["required"] as? Int ?? 0) clean Pomodoros"
        heatMap.update(
            days: result["days"] as? [[String: Any]] ?? [],
            threshold: result["qualifying_seconds"] as? Int ?? 7200
        )
    }

    private static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

final class BehaviorRulesDashboardView: NSView {
    private let snapshotLabel = NSTextField(wrappingLabelWithString: "Loading rules…")
    private let cardsStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        snapshotLabel.font = .systemFont(ofSize: 12, weight: .medium)
        snapshotLabel.textColor = .secondaryLabelColor
        snapshotLabel.maximumNumberOfLines = 3

        let note = NSTextField(
            wrappingLabelWithString:
                "First inspect the conditions: each is one measurable true/false test. A rule combines those conditions with a warning, reward, Curse, or recovery action."
        )
        note.font = .systemFont(ofSize: 10)
        note.textColor = .tertiaryLabelColor

        cardsStack.orientation = .vertical
        cardsStack.spacing = 12
        cardsStack.alignment = .leading

        let stack = NSStackView(views: [snapshotLabel, note, cardsStack])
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
            snapshotLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
            cardsStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(result: [String: Any]) {
        cardsStack.arrangedSubviews.forEach {
            cardsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let policies = result["policies"] as? [String: Any] ?? [:]
        let streak = policies["streak"] as? [String: Any] ?? [:]
        let reward = policies["focus_reward"] as? [String: Any] ?? [:]
        let penalty = policies["penalty"] as? [String: Any] ?? [:]
        let recovery = policies["recovery"] as? [String: Any] ?? [:]
        let days = result["days"] as? [[String: Any]] ?? []
        let today = days.first {
            $0["date"] as? String == Self.todayString()
        } ?? days.last ?? [:]
        let currentStreak = result["current_streak"] as? Int ?? 0
        let bestStreak = result["best_streak"] as? Int ?? 0
        let activeCurses = result["active_curses"] as? [[String: Any]] ?? []
        let conditionModel =
            policies["condition_model"] as? [String: Any] ?? [:]
        let streakConditions =
            streak["condition_results"] as? [[String: Any]] ?? []
        let rewardConditions =
            reward["condition_results"] as? [[String: Any]] ?? []
        let penaltyConditions =
            penalty["condition_results"] as? [[String: Any]] ?? []
        let recoveryConditions =
            recovery["condition_results"] as? [[String: Any]] ?? []

        snapshotLabel.stringValue =
            "Now · \(currentStreak)-day streak · "
            + "\(activeCurses.count) active Curse types · "
            + "rules evaluated locally"

        let requirements = streak["requirements"] as? [String: Any] ?? [:]
        let requiredSeconds = requirements["focus_seconds"] as? Int ?? 0
        let requiredSessions = requirements["completed_sessions"] as? Int ?? 0
        let maxViolations = requirements["max_violations"] as? Int ?? 0
        let todaySeconds = today["seconds"] as? Int ?? 0
        let todaySessions = today["completed_sessions"] as? Int ?? 0
        let todayViolations = today["violations"] as? Int ?? 0
        let todayQualified = today["qualified"] as? Bool ?? false
        let rewardCards = result["cards"] as? [[String: Any]] ?? []
        let unlockLines = rewardCards.map { card -> String in
            let name = card["display_name"] as? String ?? "Card"
            let completed = card["progress_days"] as? Int ?? 0
            let required = card["required_days"] as? Int ?? 0
            let unlocked = card["unlocked"] as? Bool ?? false
            return unlocked
                ? "✓ \(name) — unlocked permanently"
                : "\(name) — \(completed)/\(required) qualifying days"
        }
        addSectionHeading("1. Conditions", subtitle: "How the system decides true or false")
        addConditionModel(conditionModel)
        addConditionGroup(title: "Streak conditions", conditions: streakConditions)
        addConditionGroup(title: "Pomodoro reward conditions", conditions: rewardConditions)
        addConditionGroup(title: "Curse conditions", conditions: penaltyConditions)
        addConditionGroup(title: "Recovery conditions", conditions: recoveryConditions)
        addSectionHeading("2. Rules", subtitle: "What the system does after conditions match")

        addRuleCard(
            number: "01",
            accent: .systemOrange,
            kind: "STREAK → GUARANTEED CARDS",
            title: streak["title"] as? String ?? "Focused work streak",
            status: todayQualified ? "Today qualifies" : "Today is still in progress",
            description: streak["description"] as? String ?? "",
            details: [
                "Focus: \(CompanionFormatting.duration(todaySeconds)) / \(CompanionFormatting.duration(requiredSeconds))",
                "Completed Pomodoros: \(todaySessions) / \(requiredSessions)",
                "Violations: \(todayViolations) / maximum \(maxViolations)",
                "Current streak: \(Self.dayCount(currentStreak)) · Best: \(Self.dayCount(bestStreak))",
            ] + unlockLines,
            execution: Self.strings(streak["execution"]),
            events: Self.strings(streak["audit_events"])
        )

        let pointBalance = reward["point_balance"] as? Int ?? 0
        let pointsPerDraft = reward["points_per_draft"] as? Int ?? 0
        let draftBalance = reward["draft_balance"] as? Int ?? 0
        addRuleCard(
            number: "02",
            accent: .systemGreen,
            kind: "POMODORO → CARD DRAFT",
            title: reward["title"] as? String ?? "Pomodoro card draft",
            status: "\(pointBalance)/\(pointsPerDraft) Forge Points · \(draftBalance) unused drafts",
            description: reward["description"] as? String ?? "",
            details: [
                "Complete the planned timer; pressing Stop early does not grant a point.",
                "Spend the generated draft by choosing 1 of 3 common Ironclad cards.",
            ],
            execution: Self.strings(reward["execution"]),
            events: Self.strings(reward["audit_events"])
        )

        let trigger = penalty["trigger"] as? [String: Any] ?? [:]
        let categories = Self.strings(trigger["categories"])
        let grace = penalty["grace_seconds"] as? Int ?? 0
        let curseNames = Self.strings(penalty["curse_names"])
        addRuleCard(
            number: "03",
            accent: .systemRed,
            kind: "RESTRICTED ACTIVITY → CURSE",
            title: penalty["title"] as? String ?? "Restricted activity during focus",
            status: activeCurses.isEmpty
                ? "No active Curses"
                : "\(activeCurses.count) active Curse types",
            description: penalty["description"] as? String ?? "",
            details: [
                "Applies only during focus · Categories: \(categories.joined(separator: ", "))",
                "Warnings: immediately and with 10s left · Curse after \(grace)s continuous use",
                "Maximum: 1 Curse per focus session",
                "Random pool: \(curseNames.joined(separator: ", "))",
            ],
            execution: Self.strings(penalty["execution"]),
            events: Self.strings(penalty["audit_events"])
        )

        let recoveryRequirements = recovery["requirements"] as? [String: Any] ?? [:]
        let minimumSeconds = recoveryRequirements["minimum_session_seconds"] as? Int ?? 0
        let recoveryProgress = recovery["progress"] as? Int ?? 0
        let recoveryRequired = recovery["required"] as? Int ?? 0
        let curseList = activeCurses.map {
            let name = $0["display_name"] as? String ?? "Curse"
            let count = $0["balance"] as? Int ?? 1
            return count > 1 ? "\(name) ×\(count)" : name
        }
        addRuleCard(
            number: "04",
            accent: .systemPurple,
            kind: "RECOVERY → REMOVE CURSE",
            title: recovery["title"] as? String ?? "Clear a Curse",
            status: activeCurses.isEmpty
                ? "Nothing to clear"
                : "\(recoveryProgress)/\(recoveryRequired) consecutive clean Pomodoros",
            description: recovery["description"] as? String ?? "",
            details: [
                "Clean session: completed, at least \(CompanionFormatting.duration(minimumSeconds)), no issued violation",
                "Active: \(curseList.isEmpty ? "none" : curseList.joined(separator: ", "))",
                "On completion: remove the oldest active Curse",
            ],
            execution: Self.strings(recovery["execution"]),
            events: Self.strings(recovery["audit_events"])
        )
    }

    private func addRuleCard(
        number: String,
        accent: NSColor,
        kind: String,
        title: String,
        status: String,
        description: String,
        details: [String],
        execution: [String],
        events: [String]
    ) {
        let card = BehaviorRuleCardView()
        card.configure(
            number: number,
            accent: accent,
            kind: kind,
            title: title,
            status: status,
            description: description,
            details: details,
            execution: execution,
            events: events
        )
        cardsStack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
    }

    private func addSectionHeading(_ title: String, subtitle: String) {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        let subtitleLabel = NSTextField(wrappingLabelWithString: subtitle)
        subtitleLabel.font = .systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [titleLabel, subtitleLabel])
        stack.orientation = .vertical
        stack.spacing = 2
        stack.alignment = .leading
        cardsStack.addArrangedSubview(stack)
        stack.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
        subtitleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addConditionModel(_ model: [String: Any]) {
        let view = ConditionModelView()
        view.configure(model: model)
        cardsStack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
    }

    private func addConditionGroup(
        title: String,
        conditions: [[String: Any]]
    ) {
        let view = ConditionGroupView()
        view.configure(title: title, conditions: conditions)
        cardsStack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
    }

    private static func strings(_ value: Any?) -> [String] {
        if let strings = value as? [String] { return strings }
        if let values = value as? [Any] {
            return values.map { String(describing: $0) }
        }
        return []
    }

    private static func dayCount(_ value: Int) -> String {
        "\(value) day" + (value == 1 ? "" : "s")
    }

    private static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

private final class ConditionModelView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.08).cgColor
        layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.3).cgColor
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(model: [String: Any]) {
        subviews.forEach { $0.removeFromSuperview() }
        let title = NSTextField(labelWithString: "What is a condition?")
        title.font = .systemFont(ofSize: 14, weight: .bold)
        let description = NSTextField(
            wrappingLabelWithString:
                model["description"] as? String
                ?? "A condition compares one measured value with one target."
        )
        description.font = .systemFont(ofSize: 11)
        description.textColor = .secondaryLabelColor

        let states = model["states"] as? [String: String] ?? [:]
        let stateRows = [
            stateRow(
                name: "TRUE",
                color: .systemGreen,
                text: states["pass"] ?? "The comparison is satisfied."
            ),
            stateRow(
                name: "FALSE",
                color: .systemRed,
                text: states["fail"] ?? "The comparison is not satisfied."
            ),
            stateRow(
                name: "WAITING",
                color: .systemGray,
                text: states["waiting"] ?? "The relevant event has not happened."
            ),
        ]
        let stack = NSStackView(views: [title, description] + stateRows)
        stack.orientation = .vertical
        stack.spacing = 7
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 13),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
            description.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        for row in stateRows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func stateRow(name: String, color: NSColor, text: String) -> NSView {
        let badge = NSTextField(labelWithString: name)
        badge.font = .systemFont(ofSize: 9, weight: .bold)
        badge.textColor = color
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 6
        badge.layer?.backgroundColor = color.withAlphaComponent(0.12).cgColor
        badge.widthAnchor.constraint(equalToConstant: 62).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let explanation = NSTextField(wrappingLabelWithString: text)
        explanation.font = .systemFont(ofSize: 10)
        explanation.textColor = .secondaryLabelColor
        let row = NSStackView(views: [badge, explanation])
        row.orientation = .horizontal
        row.spacing = 9
        row.alignment = .centerY
        explanation.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return row
    }
}

private final class ConditionGroupView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, conditions: [[String: Any]]) {
        subviews.forEach { $0.removeFromSuperview() }
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        var views: [NSView] = [titleLabel]
        for condition in conditions {
            let row = ConditionRowView()
            row.configure(condition: condition)
            views.append(row)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 9
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
        ])
        for view in views.dropFirst() {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }
}

private final class ConditionRowView: NSView {
    func configure(condition: [String: Any]) {
        subviews.forEach { $0.removeFromSuperview() }
        let status = condition["status"] as? String ?? "waiting"
        let color: NSColor
        let statusText: String
        switch status {
        case "pass":
            color = .systemGreen
            statusText = "TRUE"
        case "fail":
            color = .systemRed
            statusText = "FALSE"
        default:
            color = .systemGray
            statusText = "WAITING"
        }

        let badge = NSTextField(labelWithString: statusText)
        badge.font = .systemFont(ofSize: 9, weight: .bold)
        badge.textColor = color
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 6
        badge.layer?.backgroundColor = color.withAlphaComponent(0.12).cgColor
        badge.widthAnchor.constraint(equalToConstant: 62).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 24).isActive = true

        let title = NSTextField(
            labelWithString: condition["title"] as? String ?? "Condition"
        )
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        let measurement = NSTextField(
            wrappingLabelWithString:
                condition["measurement"] as? String ?? "No measurement description"
        )
        measurement.font = .systemFont(ofSize: 9.5)
        measurement.textColor = .secondaryLabelColor
        let comparison = NSTextField(
            wrappingLabelWithString: Self.comparison(condition)
        )
        comparison.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
        comparison.textColor = color
        let text = NSStackView(views: [title, measurement, comparison])
        text.orientation = .vertical
        text.spacing = 2
        text.alignment = .leading
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for label in [title, measurement, comparison] {
            label.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        }

        let row = NSStackView(views: [badge, text])
        row.orientation = .horizontal
        row.spacing = 10
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private static func comparison(_ condition: [String: Any]) -> String {
        let status = condition["status"] as? String ?? "waiting"
        let operation = condition["operator"] as? String ?? "=="
        let actual = value(condition["actual"], condition: condition)
        let target = value(condition["target"], condition: condition)
        if status == "waiting" && operation == "event" {
            return "Evaluated when event occurs · \(target)"
        }
        if status == "waiting" && condition["actual"] is NSNull {
            return "Waiting for the next eligible event · target \(target)"
        }
        return "Measured \(actual)  \(operation)  target \(target)"
    }

    private static func value(
        _ value: Any?,
        condition: [String: Any]
    ) -> String {
        guard let value, !(value is NSNull) else { return "—" }
        if let values = value as? [String] {
            return "[\(values.joined(separator: ", "))]"
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            let integer = number.intValue
            let id = condition["condition_id"] as? String ?? ""
            if id.contains("seconds") || id == "focus.clean_completed" {
                if integer >= 60 {
                    return CompanionFormatting.duration(integer)
                }
                return "\(integer)s"
            }
            return String(integer)
        }
        return String(describing: value)
    }
}

private final class BehaviorRuleCardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        number: String,
        accent: NSColor,
        kind: String,
        title: String,
        status: String,
        description: String,
        details: [String],
        execution: [String],
        events: [String]
    ) {
        subviews.forEach { $0.removeFromSuperview() }
        layer?.borderColor = accent.withAlphaComponent(0.45).cgColor

        let numberLabel = label(number, size: 12, weight: .bold, color: accent)
        numberLabel.alignment = .center
        numberLabel.wantsLayer = true
        numberLabel.layer?.cornerRadius = 7
        numberLabel.layer?.backgroundColor = accent.withAlphaComponent(0.14).cgColor
        numberLabel.widthAnchor.constraint(equalToConstant: 34).isActive = true
        numberLabel.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let kindLabel = wrappingLabel(kind, size: 9, weight: .bold, color: accent)
        let titleLabel = wrappingLabel(title, size: 16, weight: .bold)
        let heading = NSStackView(views: [kindLabel, titleLabel])
        heading.orientation = .vertical
        heading.spacing = 2
        heading.alignment = .leading
        let header = NSStackView(views: [numberLabel, heading])
        header.orientation = .horizontal
        header.spacing = 9
        header.alignment = .centerY
        header.distribution = .fill

        let statusLabel = wrappingLabel(status, size: 12, weight: .semibold, color: accent)
        let descriptionLabel = wrappingLabel(description, size: 11, color: .secondaryLabelColor)
        var views: [NSView] = [header, statusLabel, descriptionLabel]

        views.append(sectionLabel("Outcome & current progress"))
        views.append(bulletList(details, numbered: false))
        views.append(sectionLabel("How the system executes it"))
        views.append(bulletList(execution, numbered: true))
        if !events.isEmpty {
            let eventLabel = wrappingLabel(
                "Audit events · " + events.joined(separator: "  ·  "),
                size: 9,
                weight: .medium,
                color: .tertiaryLabelColor
            )
            eventLabel.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
            views.append(eventLabel)
        }

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 7
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        for view in views where view !== header {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        label(text.uppercased(), size: 9, weight: .bold, color: .tertiaryLabelColor)
    }

    private func bulletList(_ items: [String], numbered: Bool) -> NSTextField {
        let lines = items.enumerated().map { index, item in
            numbered ? "\(index + 1).  \(item)" : "•  \(item)"
        }
        return wrappingLabel(lines.joined(separator: "\n"), size: 10.5)
    }

    private func label(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor = .labelColor
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func wrappingLabel(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor = .labelColor
    ) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.maximumNumberOfLines = 0
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
}

final class CardCatalogView: NSView {
    enum Mode {
        case all
        case collected
        case merged
    }

    var onExportLoadout: (([[String: String]]) -> Void)?

    private let mode: Mode
    private let summaryLabel = NSTextField(labelWithString: "")
    private let cardsStack = NSStackView()
    private let deckBuilder = StarterDeckBuilderView()

    init(mode: Mode) {
        self.mode = mode
        super.init(frame: .zero)

        summaryLabel.font = .systemFont(ofSize: 12, weight: .medium)
        summaryLabel.textColor = .secondaryLabelColor
        cardsStack.orientation = .vertical
        cardsStack.spacing = 9
        cardsStack.alignment = .leading

        var views: [NSView] = [summaryLabel]
        if mode == .collected || mode == .merged {
            let heading = NSTextField(labelWithString: "Ironclad starter deck")
            heading.font = .systemFont(ofSize: 13, weight: .bold)
            views.append(contentsOf: [heading, deckBuilder, separator()])
            deckBuilder.onExport = { [weak self] selections in
                self?.onExportLoadout?(selections)
            }
        }
        views.append(cardsStack)
        let stack = NSStackView(views: views)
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
            summaryLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            cardsStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        if mode == .collected || mode == .merged {
            deckBuilder.widthAnchor.constraint(equalTo: stack.widthAnchor)
                .isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(result: [String: Any]) {
        cardsStack.arrangedSubviews.forEach {
            cardsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        let allCards = result["all_cards"] as? [[String: Any]] ?? []
        let cards: [[String: Any]]
        switch mode {
        case .all:
            cards = allCards
            let collected = allCards.filter {
                ($0["collected"] as? Bool ?? false)
            }.count
            summaryLabel.stringValue =
                "\(allCards.count) provider cards · \(collected) collected"
        case .collected:
            let collectedCards =
                result["collected_cards"] as? [[String: Any]] ?? []
            let activeCurses = result["active_curses"] as? [[String: Any]] ?? []
            cards = activeCurses + collectedCards
            deckBuilder.update(cards: collectedCards)
            summaryLabel.stringValue =
                "\(collectedCards.count) reward cards · "
                + "\(activeCurses.count) active Curse types"
        case .merged:
            let collectedCards = result["collected_cards"] as? [[String: Any]] ?? []
            let activeCurses = result["active_curses"] as? [[String: Any]] ?? []
            cards = activeCurses + allCards
            deckBuilder.update(cards: collectedCards)
            summaryLabel.stringValue =
                "\(collectedCards.count)/\(allCards.count) collected · "
                + "\(activeCurses.count) active Curse types"
        }
        for card in cards {
            if mode == .merged {
                let row = CompactCardRowView()
                row.update(card: card)
                cardsStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: cardsStack.widthAnchor).isActive = true
                continue
            }
            let cardView = RewardCardView()
            cardView.update(card: card)
            cardView.onOpen = { [weak self] in
                self?.presentCard(card)
            }
            cardsStack.addArrangedSubview(cardView)
            cardView.widthAnchor.constraint(
                equalTo: cardsStack.widthAnchor
            ).isActive = true
        }
    }

    private func presentCard(_ card: [String: Any]) {
        let name = card["display_name"] as? String ?? "Card"
        let itemType = card["item_type"] as? String ?? "card"
        let metadata = card["metadata"] as? [String: Any] ?? [:]
        let cost = metadata["cost"].map { String(describing: $0) } ?? "?"
        let effect =
            metadata["effect"] as? String
            ?? "Card details are not yet available in this provider."

        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 10
        imageView.layer?.masksToBounds = true
        imageView.image = Self.cardImage(card)
        let titleText = itemType == "curse"
            ? "\(name) · Curse"
            : "\(name) · Cost \(cost)"
        let title = NSTextField(labelWithString: titleText)
        title.font = .systemFont(ofSize: 18, weight: .bold)
        title.alignment = .center
        let description = NSTextField(wrappingLabelWithString: effect)
        description.font = .systemFont(ofSize: 13, weight: .medium)
        description.alignment = .center
        description.maximumNumberOfLines = 4

        let content = NSStackView(views: [imageView, title, description])
        content.orientation = .vertical
        content.spacing = 10
        content.alignment = .centerX
        content.frame = NSRect(x: 0, y: 0, width: 360, height: 500)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 340),
            imageView.heightAnchor.constraint(equalToConstant: 400),
            title.widthAnchor.constraint(equalToConstant: 340),
            description.widthAnchor.constraint(equalToConstant: 340),
        ])
        let alert = NSAlert()
        alert.messageText = name
        alert.informativeText = "Full card preview"
        alert.accessoryView = content
        alert.addButton(withTitle: "Close")
        alert.runModal()
    }

    fileprivate static func cardImage(_ card: [String: Any]) -> NSImage? {
        let metadata = card["metadata"] as? [String: Any] ?? [:]
        if
            let asset = metadata["art_asset"] as? String,
            let url = Bundle.module.url(forResource: asset, withExtension: "png")
        {
            return NSImage(contentsOf: url)
        }
        if card["item_type"] as? String == "curse" {
            return NSImage(
                systemSymbolName: "exclamationmark.triangle.fill",
                accessibilityDescription: card["display_name"] as? String
            )
        }
        return NSImage(
            systemSymbolName: "rectangle.portrait",
            accessibilityDescription: card["display_name"] as? String
        )
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return box
    }
}

private final class CompactCardRowView: NSView {
    private let status = NSTextField(labelWithString: "")
    private let name = NSTextField(labelWithString: "")
    private let rarity = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        status.font = .systemFont(ofSize: 13, weight: .bold)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        rarity.font = .systemFont(ofSize: 11)
        rarity.textColor = .secondaryLabelColor
        let spacer = NSView()
        let row = NSStackView(views: [status, name, spacer, rarity])
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 10),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(card: [String: Any]) {
        let collected = card["collected"] as? Bool ?? false
        let type = card["item_type"] as? String ?? "card"
        status.stringValue = type == "curse" ? "☠︎" : (collected ? "✓" : "○")
        status.textColor = type == "curse"
            ? .systemRed
            : (collected ? .systemGreen : .tertiaryLabelColor)
        name.stringValue = card["display_name"] as? String ?? "Unknown card"
        let rarityText = card["rarity"] as? String ?? type
        let balance = card["balance"] as? Int ?? 0
        rarity.stringValue = rarityText.capitalized + (balance > 1 ? " · ×\(balance)" : "")
    }
}

private final class WorkHeatMapView: NSView {
    var onDaySelected: ((String) -> Void)?
    var onDayHighlighted: ((String?) -> Void)?

    private struct DayCell {
        let rect: NSRect
        let date: String
        let seconds: Int
    }

    private var days: [[String: Any]] = []
    private var threshold = 7200
    private var cells: [DayCell] = []
    private var tracking: NSTrackingArea?
    private var hoveredDate: String?

    override var intrinsicContentSize: NSSize {
        NSSize(width: 430, height: 222)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    func update(days: [[String: Any]], threshold: Int) {
        self.days = days
        self.threshold = max(1, threshold)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let cell = cells.first { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }
        guard cell?.date != hoveredDate else { return }
        hoveredDate = cell?.date
        if let cell {
            onDayHighlighted?(
                "\(CompanionFormatting.longDate(cell.date)) · "
                    + CompanionFormatting.duration(cell.seconds)
                    + " — click to open"
            )
        } else {
            onDayHighlighted?(nil)
        }
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hoveredDate = nil
        onDayHighlighted?(nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let cell = cells.first(where: { $0.rect.contains(point) }) else {
            return
        }
        onDaySelected?(cell.date)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        cells.removeAll(keepingCapacity: true)
        guard !days.isEmpty else { return }

        let calendar = Calendar.autoupdatingCurrent
        let weekdayWidth: CGFloat = 30
        let headerHeight: CGFloat = 22
        let gap: CGFloat = 4
        let firstDate = CompanionFormatting.parseDate(
            days.first?["date"] as? String ?? ""
        )
        let leadingDays = firstDate.map {
            calendar.component(.weekday, from: $0) - 1
        } ?? 0
        let columnCount = Int(
            ceil(Double(leadingDays + days.count) / 7.0)
        )
        let square = min(
            22,
            floor(
                (bounds.width - weekdayWidth - CGFloat(columnCount - 1) * gap)
                    / CGFloat(columnCount)
            )
        )
        let columnWidth = square + gap
        let gridHeight = square * 7 + gap * 6
        let originY = max(0, bounds.height - headerHeight - gridHeight)

        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .medium),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]
        let weekdays = calendar.shortWeekdaySymbols
        for row in 0..<7 {
            let label = String(weekdays[row].prefix(2))
            label.draw(
                at: NSPoint(
                    x: 0,
                    y: originY + gridHeight - square - CGFloat(row) * columnWidth + 4
                ),
                withAttributes: labelAttributes
            )
        }

        var lastMonth = ""
        for (index, day) in days.enumerated() {
            let gridIndex = leadingDays + index
            let column = gridIndex / 7
            let row = gridIndex % 7
            let date = day["date"] as? String ?? ""
            let seconds = day["seconds"] as? Int ?? 0
            let rect = NSRect(
                x: weekdayWidth + CGFloat(column) * columnWidth,
                y: originY + gridHeight - square - CGFloat(row) * columnWidth,
                width: square,
                height: square
            )
            cells.append(DayCell(rect: rect, date: date, seconds: seconds))

            let intensity = min(1, CGFloat(seconds) / CGFloat(threshold))
            let color: NSColor
            switch intensity {
            case 0:
                color = NSColor.separatorColor.withAlphaComponent(0.35)
            case ..<0.25:
                color = NSColor.systemRed.withAlphaComponent(0.35)
            case ..<0.5:
                color = NSColor.systemOrange.withAlphaComponent(0.55)
            case ..<0.75:
                color = NSColor.systemOrange.withAlphaComponent(0.82)
            case ..<1:
                color = NSColor.systemYellow.withAlphaComponent(0.88)
            default:
                color = NSColor.systemGreen.withAlphaComponent(0.9)
            }
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            if date == hoveredDate {
                NSColor.labelColor.setStroke()
                let outline = NSBezierPath(
                    roundedRect: rect.insetBy(dx: -1.5, dy: -1.5),
                    xRadius: 4,
                    yRadius: 4
                )
                outline.lineWidth = 2
                outline.stroke()
            }

            if row == 0 || index == 0 {
                let month = CompanionFormatting.shortMonth(date)
                if month != lastMonth {
                    month.draw(
                        at: NSPoint(
                            x: rect.minX,
                            y: bounds.height - 14
                        ),
                        withAttributes: labelAttributes
                    )
                    lastMonth = month
                }
            }
        }
    }
}

private final class RewardCardView: NSView {
    var onOpen: (() -> Void)?
    private let artView = NSImageView()
    private let clickButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let effectLabel = NSTextField(wrappingLabelWithString: "")
    private let conditionLabel = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
        toolTip = "Click to enlarge this card"

        artView.imageScaling = .scaleProportionallyUpOrDown
        artView.wantsLayer = true
        artView.layer?.cornerRadius = 7
        artView.layer?.masksToBounds = true
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        effectLabel.font = .systemFont(ofSize: 11)
        effectLabel.textColor = .secondaryLabelColor
        effectLabel.maximumNumberOfLines = 2
        conditionLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        conditionLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, effectLabel, conditionLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(
                .defaultLow,
                for: .horizontal
            )
        }
        progress.style = .bar
        progress.controlSize = .small
        progress.isIndeterminate = false

        let text = NSStackView(
            views: [titleLabel, effectLabel, conditionLabel, progress]
        )
        text.orientation = .vertical
        text.spacing = 4
        text.alignment = .leading
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [artView, text])
        row.orientation = .horizontal
        row.spacing = 11
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        clickButton.title = ""
        clickButton.isBordered = false
        clickButton.isTransparent = true
        clickButton.focusRingType = .none
        clickButton.target = self
        clickButton.action = #selector(openCard)
        clickButton.toolTip = "Click to enlarge this card"
        clickButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(clickButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 100),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            artView.widthAnchor.constraint(equalToConstant: 82),
            artView.heightAnchor.constraint(equalToConstant: 82),
            titleLabel.widthAnchor.constraint(equalTo: text.widthAnchor),
            effectLabel.widthAnchor.constraint(equalTo: text.widthAnchor),
            conditionLabel.widthAnchor.constraint(equalTo: text.widthAnchor),
            progress.widthAnchor.constraint(equalTo: text.widthAnchor),
            clickButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            clickButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            clickButton.topAnchor.constraint(equalTo: topAnchor),
            clickButton.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onOpen?()
    }

    @objc private func openCard() {
        onOpen?()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    func update(card: [String: Any]) {
        let collected =
            card["collected"] as? Bool
            ?? card["unlocked"] as? Bool
            ?? false
        let name = card["display_name"] as? String ?? "Unknown card"
        let itemType = card["item_type"] as? String ?? "card"
        let metadata = card["metadata"] as? [String: Any] ?? [:]
        let cost = metadata["cost"].map { String(describing: $0) } ?? "?"
        let balance = card["balance"] as? Int ?? 0
        titleLabel.stringValue = itemType == "curse"
            ? "☠︎ \(name)" + (balance > 1 ? " ×\(balance)" : "")
            : (collected ? "✓ " : "") + "\(name) · \(cost) energy"
        effectLabel.stringValue =
            metadata["effect"] as? String
            ?? (card["rarity"] as? String ?? "Card").capitalized

        if itemType == "curse" {
            let completed = card["recovery_progress"] as? Int ?? 0
            let required = card["recovery_required"] as? Int ?? 0
            conditionLabel.stringValue =
                "Active penalty · clear progress \(completed)/\(required) clean Pomodoros"
            progress.isHidden = false
            progress.maxValue = Double(max(1, required))
            progress.doubleValue = Double(completed)
        } else if let required = card["required_days"] as? Int {
            let completed = card["progress_days"] as? Int ?? 0
            let seconds = card["seconds_per_day"] as? Int ?? 7200
            conditionLabel.stringValue = collected
                ? "Unlocked · collected"
                : "🔒 \(completed)/\(required) days · \(seconds / 3600)h focus/day"
            progress.isHidden = collected
            progress.maxValue = Double(required)
            progress.doubleValue = Double(completed)
        } else {
            conditionLabel.stringValue = collected
                ? "Collected from a focus card draft"
                : "Available from focus card drafts"
            progress.isHidden = true
        }
        artView.alphaValue = itemType == "curse" || collected ? 1 : 0.55

        artView.image = CardCatalogView.cardImage(card)
    }
}

enum CompanionFormatting {
    private static let storageDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func parseDate(_ text: String) -> Date? {
        storageDate.date(from: text)
    }

    static func longDate(_ text: String) -> String {
        guard let date = parseDate(text) else { return text }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    static func shortMonth(_ text: String) -> String {
        guard let date = parseDate(text) else { return "" }
        return date.formatted(.dateTime.month(.abbreviated))
    }

    static func duration(_ seconds: Int) -> String {
        let hours = max(0, seconds) / 3600
        let minutes = (max(0, seconds) % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
