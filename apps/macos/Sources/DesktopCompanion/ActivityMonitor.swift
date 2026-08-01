import AppKit
import ApplicationServices

struct ActivityObservation {
    let bundleID: String
    let appName: String
    let windowTitle: String?
    let pageURL: String?
    let activity: String
    let detail: String?
}

final class ActivityMonitor {
    var onObservation: ((ActivityObservation) -> Void)?

    private var observer: NSObjectProtocol?
    private var timer: Timer?

    private struct BrowserPage {
        let title: String?
        let url: String?
    }

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication
            else { return }
            self?.observe(app)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) {
            [weak self] _ in
            guard let app = NSWorkspace.shared.frontmostApplication else { return }
            self?.observe(app)
        }
        if let app = NSWorkspace.shared.frontmostApplication {
            observe(app)
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        timer?.invalidate()
    }

    static func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private func observe(_ app: NSRunningApplication) {
        guard let bundleID = app.bundleIdentifier else { return }
        let appName = app.localizedName ?? bundleID
        let accessibilityTitle = focusedWindowTitle(pid: app.processIdentifier)
        let browserPage = activeBrowserPage(bundleID: bundleID)
        let title = browserPage?.title ?? accessibilityTitle
        let pageURL = browserPage?.url
        let description = Self.describe(
            bundleID: bundleID,
            appName: appName,
            title: title,
            pageURL: pageURL
        )
        onObservation?(
            ActivityObservation(
                bundleID: bundleID,
                appName: appName,
                windowTitle: title,
                pageURL: pageURL,
                activity: description.activity,
                detail: description.detail
            )
        )
    }

    private static func describe(
        bundleID: String,
        appName: String,
        title: String?,
        pageURL: String?
    ) -> (activity: String, detail: String?) {
        let names: [String: String] = [
            "com.microsoft.VSCode": "VSCode",
            "com.todesktop.230313mzl4w4u92": "VSCode",
            "com.openai.codex": "Codex",
            "md.obsidian": "Obsidian",
            "com.apple.dt.Xcode": "Xcode",
            "com.apple.Terminal": "Terminal",
            "com.googlecode.iterm2": "iTerm",
            "com.google.Chrome": "Chrome",
            "com.apple.Safari": "Safari",
        ]
        let shortName = names[bundleID] ?? appName
        let context = [title, pageURL]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        guard !context.isEmpty else {
            return (shortName, nil)
        }
        let services = [
            ("youtube", "YouTube"),
            ("instagram", "Instagram"),
            ("tiktok", "TikTok"),
            ("twitch", "Twitch"),
        ]
        if let service = services.first(where: { context.contains($0.0) }) {
            let detail = (title ?? pageURL ?? service.1)
                .replacingOccurrences(
                    of: #"\s*[-—|]\s*(YouTube|Instagram|TikTok|Twitch)\s*$"#,
                    with: "",
                    options: [.regularExpression, .caseInsensitive]
                )
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (
                "\(shortName) · \(service.1)",
                detail.isEmpty ? title : detail
            )
        }
        return (shortName, title)
    }

    /// Accessibility usually supplies the active window title, but browsers may
    /// hide it. Browser automation provides the active tab title and URL without
    /// capturing any screen pixels. macOS asks once for Automation permission.
    private func activeBrowserPage(bundleID: String) -> BrowserPage? {
        let scriptSource: String
        switch bundleID {
        case "com.google.Chrome":
            scriptSource = """
                tell application "Google Chrome"
                    if (count of windows) is 0 then return ""
                    set currentTab to active tab of front window
                    return (title of currentTab) & linefeed & (URL of currentTab)
                end tell
                """
        case "com.apple.Safari":
            scriptSource = """
                tell application "Safari"
                    if (count of windows) is 0 then return ""
                    set currentTab to current tab of front window
                    return (name of currentTab) & linefeed & (URL of currentTab)
                end tell
                """
        default:
            return nil
        }

        var error: NSDictionary?
        guard
            let output = NSAppleScript(source: scriptSource)?
                .executeAndReturnError(&error)
                .stringValue,
            !output.isEmpty
        else {
            return nil
        }
        let parts = output.split(
            separator: "\n",
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        let title = parts.first.map(String.init).flatMap(Self.nonEmpty)
        let url = parts.count > 1 ? Self.nonEmpty(String(parts[1])) : nil
        return BrowserPage(title: title, url: url)
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func focusedWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(pid)
        var windowValue: CFTypeRef?
        let windowStatus = AXUIElementCopyAttributeValue(
            application,
            kAXFocusedWindowAttribute as CFString,
            &windowValue
        )
        guard
            windowStatus == .success,
            let window = windowValue,
            CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return nil }

        var titleValue: CFTypeRef?
        let titleStatus = AXUIElementCopyAttributeValue(
            unsafeBitCast(window, to: AXUIElement.self),
            kAXTitleAttribute as CFString,
            &titleValue
        )
        guard titleStatus == .success else { return nil }
        return titleValue as? String
    }
}
