import Foundation

enum DiaryStoreError: LocalizedError {
    case emptyText
    case noTarget

    var errorDescription: String? {
        switch self {
        case .emptyText: return "The diary thought is empty."
        case .noTarget: return "Choose a workspace or diary target first."
        }
    }
}

struct DiaryImageCaptureResult {
    let diaryURL: URL
    let imageURL: URL
}

final class DiaryStore {
    private let defaults: UserDefaults
    private let bookmarkKey = "diaryFolderBookmark"
    private let pathKey = "diaryFolderPath"
    private let targetKindKey = "diaryTargetKind"
    private let filenameTemplateKey = "diaryFilenameTemplate"
    private let attachmentsDirectory = "attachments"

    private(set) var selectedURL: URL?
    private(set) var selectedIsDirectory = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restore()
    }

    var hasExplicitTarget: Bool { selectedURL != nil }

    var displayPath: String {
        selectedURL?.path(percentEncoded: false) ?? "Automatic"
    }

    var filenameTemplate: String {
        get { defaults.string(forKey: filenameTemplateKey) ?? "{date}.md" }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(
                Self.validTemplate(cleaned) ? cleaned : "{date}.md",
                forKey: filenameTemplateKey
            )
        }
    }

    func select(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        else { throw CocoaError(.fileNoSuchFile) }

        selectedURL = url.standardizedFileURL
        selectedIsDirectory = isDirectory.boolValue
        defaults.set(
            url.standardizedFileURL.path(percentEncoded: false),
            forKey: pathKey
        )
        defaults.set(selectedIsDirectory ? "directory" : "file", forKey: targetKindKey)
        let bookmark = try url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(bookmark, forKey: bookmarkKey)
    }

    func useAutomaticTarget() {
        selectedURL = nil
        selectedIsDirectory = true
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: pathKey)
        defaults.removeObject(forKey: targetKindKey)
    }

    @discardableResult
    func appendText(
        _ text: String,
        at date: Date = Date(),
        fallbackDiaryURL: URL? = nil,
        fallbackSecurityScopeURL: URL? = nil
    ) throws -> URL {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else {
            throw DiaryStoreError.emptyText
        }
        return try withAccess(fallbackSecurityScopeURL: fallbackSecurityScopeURL) {
            let diaryURL = try resolvedDiaryURL(
                at: date,
                fallbackDiaryURL: fallbackDiaryURL
            )
            return try append(
                markdown: "- \(Self.timeString(date)) \(content)",
                to: diaryURL
            )
        }
    }

    @discardableResult
    func appendImage(
        from sourceURL: URL,
        caption: String?,
        at date: Date = Date(),
        fallbackDiaryURL: URL? = nil,
        fallbackSecurityScopeURL: URL? = nil
    ) throws -> DiaryImageCaptureResult {
        try withAccess(fallbackSecurityScopeURL: fallbackSecurityScopeURL) {
            let diaryURL = try resolvedDiaryURL(
                at: date,
                fallbackDiaryURL: fallbackDiaryURL
            )
            let attachmentRoot = diaryURL.deletingLastPathComponent()
                .appendingPathComponent(attachmentsDirectory, isDirectory: true)
            try FileManager.default.createDirectory(
                at: attachmentRoot,
                withIntermediateDirectories: true
            )
            let destination = Self.uniqueURL(
                attachmentRoot.appendingPathComponent(
                    "capture-\(Self.timestampString(date)).png"
                )
            )
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            do {
                let relativeImage =
                    "\(attachmentsDirectory)/\(destination.lastPathComponent)"
                let cleanCaption = caption?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let markdown: String
                if cleanCaption.isEmpty {
                    markdown =
                        "- \(Self.timeString(date)) ![Screenshot](\(relativeImage))"
                } else {
                    markdown =
                        "- \(Self.timeString(date)) \(cleanCaption)\n"
                        + "  ![Screenshot](\(relativeImage))"
                }
                let writtenDiaryURL = try append(markdown: markdown, to: diaryURL)
                return DiaryImageCaptureResult(
                    diaryURL: writtenDiaryURL,
                    imageURL: destination
                )
            } catch {
                try? FileManager.default.removeItem(at: destination)
                throw error
            }
        }
    }

    func resolvedDiaryURL(
        at date: Date = Date(),
        fallbackDiaryURL: URL? = nil
    ) throws -> URL {
        if let selectedURL {
            if selectedIsDirectory {
                return selectedURL.appendingPathComponent(
                    Self.filename(from: filenameTemplate, date: date)
                )
            }
            return selectedURL
        }
        if let fallbackDiaryURL {
            return fallbackDiaryURL
        }
        throw DiaryStoreError.noTarget
    }

    static func validTemplate(_ value: String) -> Bool {
        value.contains("{date}")
            && !value.hasPrefix("/")
            && !value.contains("..")
            && !value.contains("/")
    }

    private func append(markdown: String, to diaryURL: URL) throws -> URL {
        try FileManager.default.createDirectory(
            at: diaryURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let current = (try? String(contentsOf: diaryURL, encoding: .utf8)) ?? ""
        let prefix = current.isEmpty || current.hasSuffix("\n") ? "" : "\n"
        try (current + prefix + markdown + "\n").write(
            to: diaryURL,
            atomically: true,
            encoding: .utf8
        )
        return diaryURL
    }

    private func restore() {
        var stale = false
        if
            let bookmark = defaults.data(forKey: bookmarkKey),
            let resolved = try? URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
        {
            selectedURL = resolved.standardizedFileURL
            selectedIsDirectory = restoredDirectoryValue(for: resolved)
            if stale, let refreshed = try? resolved.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                defaults.set(refreshed, forKey: bookmarkKey)
            }
            return
        }
        guard let savedPath = defaults.string(forKey: pathKey) else { return }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: savedPath, isDirectory: &isDirectory) {
            selectedURL = URL(
                fileURLWithPath: savedPath,
                isDirectory: isDirectory.boolValue
            ).standardizedFileURL
            selectedIsDirectory = isDirectory.boolValue
        }
    }

    private func restoredDirectoryValue(for url: URL) -> Bool {
        if let kind = defaults.string(forKey: targetKindKey) {
            return kind == "directory"
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        else { return true }
        return isDirectory.boolValue
    }

    private func withAccess<T>(
        fallbackSecurityScopeURL: URL?,
        operation: () throws -> T
    ) throws -> T {
        let accessURL = selectedURL ?? fallbackSecurityScopeURL
        let accessed = accessURL?.startAccessingSecurityScopedResource() ?? false
        defer {
            if accessed { accessURL?.stopAccessingSecurityScopedResource() }
        }
        return try operation()
    }

    private static func filename(from template: String, date: Date) -> String {
        template.replacingOccurrences(of: "{date}", with: dateString(date))
    }

    private static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func timestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: date)
    }

    private static func uniqueURL(_ proposed: URL) -> URL {
        guard FileManager.default.fileExists(atPath: proposed.path) else {
            return proposed
        }
        let stem = proposed.deletingPathExtension().lastPathComponent
        let directory = proposed.deletingLastPathComponent()
        for suffix in 2...999 {
            let candidate = directory.appendingPathComponent("\(stem)-\(suffix).png")
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return directory.appendingPathComponent("\(stem)-\(UUID().uuidString).png")
    }
}
