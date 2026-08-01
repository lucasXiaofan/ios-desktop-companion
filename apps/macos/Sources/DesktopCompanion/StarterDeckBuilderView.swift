import AppKit

final class StarterDeckBuilderView: NSView {
    var onExport: (([[String: String]]) -> Void)?

    private struct Slot {
        let id: String
        let initialCard: String
    }

    private static let slots: [Slot] =
        (0..<5).map { Slot(id: "starter.strike.\($0)", initialCard: "Strike") }
        + (0..<4).map { Slot(id: "starter.defend.\($0)", initialCard: "Defend") }
        + [Slot(id: "starter.bash.0", initialCard: "Bash")]

    private let statusLabel = NSTextField(labelWithString: "")
    private let slotStack = NSStackView()
    private let exportButton = NSButton(
        title: "Export mod-ready loadout…",
        target: nil,
        action: nil
    )
    private var pickers: [NSPopUpButton] = []
    private var collectedCards: [[String: Any]] = []
    private var selections: [String: String] =
        UserDefaults.standard.dictionary(
            forKey: "ironcladStarterDeckSelections"
        ) as? [String: String] ?? [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        slotStack.orientation = .vertical
        slotStack.spacing = 5
        slotStack.alignment = .leading

        for (index, slot) in Self.slots.enumerated() {
            let label = NSTextField(
                labelWithString: "\(index + 1). \(slot.initialCard)"
            )
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            label.widthAnchor.constraint(equalToConstant: 96).isActive = true
            let picker = NSPopUpButton()
            picker.tag = index
            picker.target = self
            picker.action = #selector(selectionChanged(_:))
            picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
            pickers.append(picker)
            let row = NSStackView(views: [label, picker])
            row.orientation = .horizontal
            row.spacing = 8
            row.alignment = .centerY
            slotStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: slotStack.widthAnchor).isActive = true
            picker.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -104)
                .isActive = true
        }

        exportButton.target = self
        exportButton.action = #selector(exportLoadout)
        let resetButton = NSButton(
            title: "Reset to starter deck",
            target: self,
            action: #selector(resetDeck)
        )
        let actions = NSStackView(views: [exportButton, resetButton])
        actions.orientation = .horizontal
        actions.distribution = .fillEqually
        actions.spacing = 8

        let stack = NSStackView(
            views: [statusLabel, slotStack, actions]
        )
        stack.orientation = .vertical
        stack.spacing = 9
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            slotStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        rebuildPickers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(cards: [[String: Any]]) {
        collectedCards = cards
        let availableIDs = Set(cards.compactMap { $0["item_id"] as? String })
        selections = selections.filter { availableIDs.contains($0.value) }
        persist()
        rebuildPickers()
    }

    private func rebuildPickers() {
        let cards = collectedCards.sorted {
            ($0["display_name"] as? String ?? "")
                < ($1["display_name"] as? String ?? "")
        }
        for (index, slot) in Self.slots.enumerated() {
            let picker = pickers[index]
            picker.removeAllItems()
            picker.addItem(withTitle: "\(slot.initialCard) (original)")
            picker.lastItem?.representedObject = nil
            for card in cards {
                guard
                    let id = card["item_id"] as? String,
                    let name = card["display_name"] as? String
                else { continue }
                let balance = card["balance"] as? Int ?? 1
                picker.addItem(
                    withTitle: balance > 1 ? "\(name) ×\(balance)" : name
                )
                picker.lastItem?.representedObject = id
            }
            if
                let selectedID = selections[slot.id],
                let item = picker.itemArray.first(
                    where: { $0.representedObject as? String == selectedID }
                )
            {
                picker.select(item)
            } else {
                picker.selectItem(at: 0)
            }
        }
        statusLabel.stringValue =
            "\(selections.count)/10 starter slots replaced · "
            + "unselected slots remain the original Ironclad cards"
        exportButton.isEnabled = true
    }

    @objc private func selectionChanged(_ sender: NSPopUpButton) {
        guard Self.slots.indices.contains(sender.tag) else { return }
        let slotID = Self.slots[sender.tag].id
        guard let itemID = sender.selectedItem?.representedObject as? String else {
            selections.removeValue(forKey: slotID)
            persist()
            rebuildPickers()
            return
        }
        let selectedCount = selections.filter {
            $0.key != slotID && $0.value == itemID
        }.count
        let balance =
            collectedCards.first {
                $0["item_id"] as? String == itemID
            }?["balance"] as? Int ?? 0
        guard selectedCount < balance else {
            NSSound.beep()
            rebuildPickers()
            return
        }
        selections[slotID] = itemID
        persist()
        rebuildPickers()
    }

    @objc private func resetDeck() {
        selections.removeAll()
        persist()
        rebuildPickers()
    }

    @objc private func exportLoadout() {
        let payload = Self.slots.compactMap { slot -> [String: String]? in
            guard let itemID = selections[slot.id] else { return nil }
            return ["slot_id": slot.id, "item_id": itemID]
        }
        onExport?(payload)
    }

    private func persist() {
        UserDefaults.standard.set(
            selections,
            forKey: "ironcladStarterDeckSelections"
        )
    }
}
