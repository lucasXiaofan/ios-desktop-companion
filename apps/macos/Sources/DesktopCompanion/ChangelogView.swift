import AppKit
import Darwin

final class ChangelogView: NSView, NSTextViewDelegate {
    private let textView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "Loading changelog…")
    private var changelogURL: URL?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var watchedFileDescriptor: Int32 = -1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(
            calibratedRed: 0.98,
            green: 0.94,
            blue: 0.84,
            alpha: 1
        ).cgColor
        configureContent()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopWatching()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { reload() }
    }

    private func configureContent() {
        let title = NSTextField(labelWithString: "Project changelog & code index")
        title.font = .systemFont(ofSize: 18, weight: .bold)
        title.textColor = Self.ink
        let explanation = NSTextField(
            wrappingLabelWithString:
                "This live view reads CODEBASE_INDEX.md. Select a code reference to open that exact file and line in VS Code."
        )
        explanation.textColor = Self.mutedInk
        let refresh = NSButton(title: "Refresh", target: self, action: #selector(reload))
        refresh.bezelStyle = .rounded
        let openSource = NSButton(
            title: "Open full index",
            target: self,
            action: #selector(openFullIndex)
        )
        openSource.bezelStyle = .rounded
        let buttons = NSStackView(views: [refresh, openSource, NSView(), statusLabel])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.alignment = .centerY
        statusLabel.textColor = Self.mutedInk
        statusLabel.font = .systemFont(ofSize: 10)

        textView.isEditable = false
        textView.isSelectable = true
        textView.delegate = self
        textView.appearance = NSAppearance(named: .aqua)
        textView.font = .systemFont(ofSize: 12)
        textView.textContainerInset = NSSize(width: 18, height: 16)
        textView.backgroundColor = NSColor(
            calibratedRed: 1,
            green: 0.985,
            blue: 0.94,
            alpha: 1
        )
        textView.textColor = Self.ink
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(
                calibratedRed: 0.64,
                green: 0.25,
                blue: 0.11,
                alpha: 1
            ),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 14
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = NSColor(
            calibratedRed: 0.72,
            green: 0.61,
            blue: 0.45,
            alpha: 0.42
        ).cgColor

        let stack = NSStackView(views: [title, explanation, buttons, scroll])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            explanation.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 420),
        ])
    }

    @objc private func reload() {
        do {
            let root = try RepositoryLocator.root()
            let url = root.appendingPathComponent("CODEBASE_INDEX.md")
            let markdown = try String(contentsOf: url, encoding: .utf8)
            changelogURL = url
            textView.textStorage?.setAttributedString(
                attributedIndex(markdown, root: root)
            )
            statusLabel.stringValue = "Updated \(Self.timeString(Date()))"
            startWatching(url)
        } catch {
            textView.string = "Unable to load CODEBASE_INDEX.md\n\n\(error.localizedDescription)"
            statusLabel.stringValue = "Unavailable"
        }
    }

    @objc private func openFullIndex() {
        guard let changelogURL else { return }
        openInVSCode(changelogURL, line: 1)
    }

    func textView(
        _ textView: NSTextView,
        clickedOnLink link: Any,
        at charIndex: Int
    ) -> Bool {
        guard
            let value = link as? String,
            value.hasPrefix("companion-code:"),
            let root = try? RepositoryLocator.root()
        else { return false }
        let reference = String(value.dropFirst("companion-code:".count))
        let parts = reference.split(separator: "|", maxSplits: 1).map(String.init)
        let relativePath = parts[0]
        let line = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
        let url = root.appendingPathComponent(relativePath).standardizedFileURL
        guard url.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            NSSound.beep()
            return true
        }
        openInVSCode(url, line: line)
        return true
    }

    private func attributedIndex(_ markdown: String, root: URL) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for rawLine in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            let headingLevel = line.prefix { $0 == "#" }.count
            if headingLevel > 0, line.dropFirst(headingLevel).first == " " {
                line = String(line.dropFirst(headingLevel + 1))
                let size: CGFloat = headingLevel == 1 ? 22 : headingLevel == 2 ? 18 : 15
                Self.appendInline(
                    line,
                    to: result,
                    root: root,
                    baseFont: .systemFont(ofSize: size, weight: .bold),
                    paragraphSpacing: headingLevel == 1 ? 13 : 9
                )
                result.append(NSAttributedString(string: "\n"))
                continue
            }
            if line.range(
                of: #"^\|?[\s:|-]+\|?$"#,
                options: .regularExpression
            ) != nil {
                continue
            }
            if line.hasPrefix("|"), line.hasSuffix("|") {
                let cells = line.dropFirst().dropLast().split(separator: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                line = cells.joined(separator: "  ·  ")
                Self.appendInline(
                    line,
                    to: result,
                    root: root,
                    baseFont: .systemFont(ofSize: 11, weight: .medium),
                    paragraphSpacing: 6
                )
                result.append(NSAttributedString(string: "\n"))
                continue
            }
            let isBullet = line.hasPrefix("- ")
            if isBullet { line = "• " + line.dropFirst(2) }
            Self.appendInline(
                line,
                to: result,
                root: root,
                baseFont: .systemFont(ofSize: 12),
                paragraphSpacing: line.isEmpty ? 4 : 6,
                bullet: isBullet
            )
            result.append(NSAttributedString(string: "\n"))
        }
        return result
    }

    private static func appendInline(
        _ text: String,
        to result: NSMutableAttributedString,
        root: URL,
        baseFont: NSFont,
        paragraphSpacing: CGFloat,
        bullet: Bool = false
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.paragraphSpacing = paragraphSpacing
        if bullet {
            paragraph.firstLineHeadIndent = 2
            paragraph.headIndent = 16
        }
        let base: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: ink,
            .paragraphStyle: paragraph,
        ]
        let pattern = #"\*\*[^*]+\*\*|`[^`]+`|\[[^\]]+\]\([^)]+\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            result.append(NSAttributedString(string: text, attributes: base))
            return
        }
        let nsText = text as NSString
        var location = 0
        for match in regex.matches(
            in: text,
            range: NSRange(location: 0, length: nsText.length)
        ) {
            if match.range.location > location {
                result.append(
                    NSAttributedString(
                        string: nsText.substring(
                            with: NSRange(
                                location: location,
                                length: match.range.location - location
                            )
                        ),
                        attributes: base
                    )
                )
            }
            let token = nsText.substring(with: match.range)
            var attributes = base
            var visible = token
            if token.hasPrefix("**") {
                visible = String(token.dropFirst(2).dropLast(2))
                attributes[.font] = NSFont.systemFont(
                    ofSize: baseFont.pointSize,
                    weight: .semibold
                )
            } else if token.hasPrefix("`") {
                visible = String(token.dropFirst().dropLast())
                attributes[.font] = NSFont.monospacedSystemFont(
                    ofSize: max(10, baseFont.pointSize - 1),
                    weight: .medium
                )
                attributes[.backgroundColor] = NSColor(
                    calibratedRed: 0.93,
                    green: 0.87,
                    blue: 0.75,
                    alpha: 1
                )
                if let reference = resolveReference(visible, root: root) {
                    attributes[.link] =
                        "companion-code:\(reference.path)|\(reference.line)"
                }
            } else if let split = token.range(of: "](") {
                visible = String(token[token.index(after: token.startIndex)..<split.lowerBound])
                let urlStart = split.upperBound
                let url = String(token[urlStart..<token.index(before: token.endIndex)])
                attributes[.link] = url
            }
            result.append(NSAttributedString(string: visible, attributes: attributes))
            location = match.range.location + match.range.length
        }
        if location < nsText.length {
            result.append(
                NSAttributedString(
                    string: nsText.substring(from: location),
                    attributes: base
                )
            )
        }
    }

    private static let ink = NSColor(
        calibratedRed: 0.20,
        green: 0.14,
        blue: 0.10,
        alpha: 1
    )

    private static let mutedInk = NSColor(
        calibratedRed: 0.43,
        green: 0.34,
        blue: 0.26,
        alpha: 1
    )

    private static func resolveReference(
        _ rawReference: String,
        root: URL
    ) -> (path: String, line: Int)? {
        let match = rawReference.range(of: #":\d+$"#, options: .regularExpression)
        let path = match.map { String(rawReference[..<$0.lowerBound]) } ?? rawReference
        let line = match.flatMap { Int(rawReference[$0].dropFirst()) } ?? 1
        let directURL = root.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: directURL.path) {
            return (path, line)
        }
        guard !path.contains("/") else { return nil }
        let matches = (FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )?.allObjects as? [URL] ?? []).filter { $0.lastPathComponent == path }
        guard matches.count == 1 else { return nil }
        let relative = matches[0].path.replacingOccurrences(
            of: root.path + "/",
            with: ""
        )
        return (relative, line)
    }

    private func openInVSCode(_ url: URL, line: Int) {
        let workspace = NSWorkspace.shared
        let bundleIDs = [
            "com.microsoft.VSCode",
            "com.todesktop.230313mzl4w4u92",
        ]
        for bundleID in bundleIDs {
            guard let appURL = workspace.urlForApplication(withBundleIdentifier: bundleID)
            else { continue }
            let cli = appURL.appendingPathComponent("Contents/Resources/app/bin/code")
            if FileManager.default.isExecutableFile(atPath: cli.path) {
                let process = Process()
                process.executableURL = cli
                process.arguments = ["--goto", "\(url.path):\(line)"]
                try? process.run()
                return
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            workspace.open(
                [url],
                withApplicationAt: appURL,
                configuration: configuration
            )
            return
        }
        workspace.open(url)
    }

    private func startWatching(_ url: URL) {
        guard changelogURL != url || fileWatcher == nil else { return }
        stopWatching()
        watchedFileDescriptor = open(url.path, O_EVTONLY)
        guard watchedFileDescriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: watchedFileDescriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in self?.reload() }
        source.setCancelHandler { [weak self] in
            guard let self, self.watchedFileDescriptor >= 0 else { return }
            close(self.watchedFileDescriptor)
            self.watchedFileDescriptor = -1
        }
        fileWatcher = source
        source.resume()
    }

    private func stopWatching() {
        fileWatcher?.cancel()
        fileWatcher = nil
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}
