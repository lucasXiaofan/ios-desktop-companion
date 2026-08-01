import AppKit
import Carbon.HIToolbox

struct ShortcutSpec: Equatable {
    let modifiers: NSEvent.ModifierFlags
    let key: String

    var displayName: String {
        let symbols = [
            modifiers.contains(.control) ? "⌃" : "",
            modifiers.contains(.option) ? "⌥" : "",
            modifiers.contains(.shift) ? "⇧" : "",
            modifiers.contains(.command) ? "⌘" : "",
        ].joined()
        return symbols + key.uppercased()
    }
}

private func globalShortcutEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr else { return status }

    let manager = Unmanaged<GlobalShortcutManager>
        .fromOpaque(userData)
        .takeUnretainedValue()
    manager.handleHotKey(id: hotKeyID.id)
    return noErr
}

final class GlobalShortcutManager {
    var onStart: (() -> Void)?
    var onStop: (() -> Void)?
    var onChooseTask: (() -> Void)?
    var onCompleteTask: (() -> Void)?
    var onToggleDashboard: (() -> Void)?
    var onToggleBubble: (() -> Void)?
    var onCaptureText: (() -> Void)?
    var onCaptureImage: (() -> Void)?
    var onCodexChat: (() -> Void)?

    private static let hotKeySignature: OSType = 0x44434D50 // "DCMP"
    private static let startHotKeyID: UInt32 = 1
    private static let stopHotKeyID: UInt32 = 2
    private static let chooseTaskHotKeyID: UInt32 = 3
    private static let completeTaskHotKeyID: UInt32 = 4
    private static let dashboardHotKeyID: UInt32 = 5
    private static let bubbleHotKeyID: UInt32 = 6
    private static let captureTextHotKeyID: UInt32 = 7
    private static let captureImageHotKeyID: UInt32 = 8
    private static let codexChatHotKeyID: UInt32 = 9

    private var eventHandler: EventHandlerRef?
    private var startHotKey: EventHotKeyRef?
    private var stopHotKey: EventHotKeyRef?
    private var chooseTaskHotKey: EventHotKeyRef?
    private var completeTaskHotKey: EventHotKeyRef?
    private var dashboardHotKey: EventHotKeyRef?
    private var bubbleHotKey: EventHotKeyRef?
    private var captureTextHotKey: EventHotKeyRef?
    private var captureImageHotKey: EventHotKeyRef?
    private var codexChatHotKey: EventHotKeyRef?
    private(set) var startShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "f"
    )
    private(set) var stopShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "g"
    )
    private(set) var chooseTaskShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "t"
    )
    private(set) var completeTaskShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "d"
    )
    private(set) var dashboardShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "h"
    )
    private(set) var bubbleShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "b"
    )
    private(set) var captureTextShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "n"
    )
    private(set) var captureImageShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "i"
    )
    private(set) var codexChatShortcut = ShortcutSpec(
        modifiers: [.option],
        key: "l"
    )

    init() {
        load()
    }

    deinit {
        stop()
    }

    func start() {
        stop()
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            globalShortcutEventHandler,
            1,
            &eventType,
            context,
            &eventHandler
        )
        guard status == noErr else {
            NSLog("Could not install global shortcut handler: \(status)")
            return
        }
        registerHotKeys()
    }

    func stop() {
        unregisterHotKeys()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        eventHandler = nil
    }

    func update(
        startKey: String,
        stopKey: String,
        chooseTaskKey: String,
        completeTaskKey: String,
        dashboardKey: String,
        bubbleKey: String,
        captureTextKey: String,
        captureImageKey: String,
        codexChatKey: String,
        modifierName: String
    ) {
        let modifiers = Self.modifiers(named: modifierName)
        startShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: startKey.lowercased()
        )
        stopShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: stopKey.lowercased()
        )
        chooseTaskShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: chooseTaskKey.lowercased()
        )
        completeTaskShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: completeTaskKey.lowercased()
        )
        dashboardShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: dashboardKey.lowercased()
        )
        bubbleShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: bubbleKey.lowercased()
        )
        captureTextShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: captureTextKey.lowercased()
        )
        captureImageShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: captureImageKey.lowercased()
        )
        codexChatShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: codexChatKey.lowercased()
        )
        let defaults = UserDefaults.standard
        defaults.set(startShortcut.key, forKey: "startShortcutKey")
        defaults.set(stopShortcut.key, forKey: "stopShortcutKey")
        defaults.set(chooseTaskShortcut.key, forKey: "chooseTaskShortcutKey")
        defaults.set(completeTaskShortcut.key, forKey: "completeTaskShortcutKey")
        defaults.set(dashboardShortcut.key, forKey: "dashboardShortcutKey")
        defaults.set(bubbleShortcut.key, forKey: "bubbleShortcutKey")
        defaults.set(captureTextShortcut.key, forKey: "captureTextShortcutKey")
        defaults.set(captureImageShortcut.key, forKey: "captureImageShortcutKey")
        defaults.set(codexChatShortcut.key, forKey: "codexChatShortcutKey")
        defaults.set(modifierName, forKey: "shortcutModifiers")

        if eventHandler != nil {
            unregisterHotKeys()
            registerHotKeys()
        }
    }

    static let modifierNames = [
        "Option",
        "Control + Option",
        "Control + Command",
        "Option + Command",
    ]
    static let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)

    static func modifierName(for flags: NSEvent.ModifierFlags) -> String {
        if flags == [.control, .option] { return "Control + Option" }
        if flags == [.control, .command] { return "Control + Command" }
        if flags == [.option, .command] { return "Option + Command" }
        return "Option"
    }

    fileprivate func handleHotKey(id: UInt32) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if id == Self.startHotKeyID {
                self.onStart?()
            } else if id == Self.stopHotKeyID {
                self.onStop?()
            } else if id == Self.chooseTaskHotKeyID {
                self.onChooseTask?()
            } else if id == Self.completeTaskHotKeyID {
                self.onCompleteTask?()
            } else if id == Self.dashboardHotKeyID {
                self.onToggleDashboard?()
            } else if id == Self.bubbleHotKeyID {
                self.onToggleBubble?()
            } else if id == Self.captureTextHotKeyID {
                self.onCaptureText?()
            } else if id == Self.captureImageHotKeyID {
                self.onCaptureImage?()
            } else if id == Self.codexChatHotKeyID {
                self.onCodexChat?()
            }
        }
    }

    private func registerHotKeys() {
        let carbonModifiers = Self.carbonModifiers(for: startShortcut.modifiers)
        register(
            startShortcut,
            id: Self.startHotKeyID,
            modifiers: carbonModifiers,
            reference: &startHotKey
        )
        register(
            stopShortcut,
            id: Self.stopHotKeyID,
            modifiers: carbonModifiers,
            reference: &stopHotKey
        )
        register(
            chooseTaskShortcut,
            id: Self.chooseTaskHotKeyID,
            modifiers: carbonModifiers,
            reference: &chooseTaskHotKey
        )
        register(
            completeTaskShortcut,
            id: Self.completeTaskHotKeyID,
            modifiers: carbonModifiers,
            reference: &completeTaskHotKey
        )
        register(
            dashboardShortcut,
            id: Self.dashboardHotKeyID,
            modifiers: carbonModifiers,
            reference: &dashboardHotKey
        )
        register(
            bubbleShortcut,
            id: Self.bubbleHotKeyID,
            modifiers: carbonModifiers,
            reference: &bubbleHotKey
        )
        register(
            captureTextShortcut,
            id: Self.captureTextHotKeyID,
            modifiers: carbonModifiers,
            reference: &captureTextHotKey
        )
        register(
            captureImageShortcut,
            id: Self.captureImageHotKeyID,
            modifiers: carbonModifiers,
            reference: &captureImageHotKey
        )
        register(
            codexChatShortcut,
            id: Self.codexChatHotKeyID,
            modifiers: carbonModifiers,
            reference: &codexChatHotKey
        )
    }

    private func register(
        _ shortcut: ShortcutSpec,
        id: UInt32,
        modifiers: UInt32,
        reference: inout EventHotKeyRef?
    ) {
        let status = RegisterEventHotKey(
            Self.keyCode(for: shortcut.key),
            modifiers,
            EventHotKeyID(signature: Self.hotKeySignature, id: id),
            GetApplicationEventTarget(),
            0,
            &reference
        )
        if status != noErr {
            NSLog("Could not register \(shortcut.displayName): \(status)")
        }
    }

    private func unregisterHotKeys() {
        if let startHotKey { UnregisterEventHotKey(startHotKey) }
        if let stopHotKey { UnregisterEventHotKey(stopHotKey) }
        if let chooseTaskHotKey { UnregisterEventHotKey(chooseTaskHotKey) }
        if let completeTaskHotKey { UnregisterEventHotKey(completeTaskHotKey) }
        if let dashboardHotKey { UnregisterEventHotKey(dashboardHotKey) }
        if let bubbleHotKey { UnregisterEventHotKey(bubbleHotKey) }
        if let captureTextHotKey { UnregisterEventHotKey(captureTextHotKey) }
        if let captureImageHotKey { UnregisterEventHotKey(captureImageHotKey) }
        if let codexChatHotKey { UnregisterEventHotKey(codexChatHotKey) }
        startHotKey = nil
        stopHotKey = nil
        chooseTaskHotKey = nil
        completeTaskHotKey = nil
        dashboardHotKey = nil
        bubbleHotKey = nil
        captureTextHotKey = nil
        captureImageHotKey = nil
        codexChatHotKey = nil
    }

    private func load() {
        let defaults = UserDefaults.standard
        if defaults.integer(forKey: "shortcutConfigurationVersion") < 2 {
            defaults.set("Option", forKey: "shortcutModifiers")
            defaults.set(2, forKey: "shortcutConfigurationVersion")
        }
        let modifierName = defaults.string(forKey: "shortcutModifiers") ?? "Option"
        let modifiers = Self.modifiers(named: modifierName)
        startShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "startShortcutKey") ?? "f"
        )
        stopShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "stopShortcutKey") ?? "g"
        )
        chooseTaskShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "chooseTaskShortcutKey") ?? "t"
        )
        completeTaskShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "completeTaskShortcutKey") ?? "d"
        )
        dashboardShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "dashboardShortcutKey") ?? "h"
        )
        bubbleShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "bubbleShortcutKey") ?? "b"
        )
        captureTextShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "captureTextShortcutKey") ?? "n"
        )
        captureImageShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "captureImageShortcutKey") ?? "i"
        )
        codexChatShortcut = ShortcutSpec(
            modifiers: modifiers,
            key: defaults.string(forKey: "codexChatShortcutKey") ?? "l"
        )
    }

    private static func modifiers(named name: String) -> NSEvent.ModifierFlags {
        switch name {
        case "Control + Option": return [.control, .option]
        case "Control + Command": return [.control, .command]
        case "Option + Command": return [.option, .command]
        default: return [.option]
        }
    }

    private static func carbonModifiers(
        for flags: NSEvent.ModifierFlags
    ) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    private static func keyCode(for key: String) -> UInt32 {
        let keyCodes: [String: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C,
            "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
            "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I,
            "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
            "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U,
            "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        ]
        return UInt32(keyCodes[key.lowercased()] ?? kVK_ANSI_F)
    }
}
