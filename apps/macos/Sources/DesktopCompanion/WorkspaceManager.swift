import Foundation

struct CompanionWorkspaceConfiguration {
    static let schema = "desktop-companion.workspace"
    static let supportedVersion = 1

    let projectRoot: String
    let taskQuery: String
    let dailyLogDirectory: String
    let activityLogFilename: String
    let dailyReportFilename: String
    let taskLimit: Int
    let scanLimit: Int
    let taskSort: String
    let activityLogIntervalSeconds: TimeInterval
    let dailyReportHour: Int

    static let legacy = CompanionWorkspaceConfiguration(
        projectRoot: ".",
        taskQuery: "todo.md",
        dailyLogDirectory: "Daily Log",
        activityLogFilename: "{date} Computer Usage.md",
        dailyReportFilename: "{date}.md",
        taskLimit: 10,
        scanLimit: 2_000,
        taskSort: "due_desc",
        activityLogIntervalSeconds: 60,
        dailyReportHour: 20
    )

    private struct Manifest: Decodable {
        let schema: String
        let version: Int
        let projectRoot: String
        let taskQuery: String
        let dailyLogDirectory: String
        let activityLogFilename: String
        let dailyReportFilename: String
        let taskLimit: Int
        let scanLimit: Int
        let taskSort: String
        let activityLogIntervalSeconds: Double
        let dailyReportHour: Int

        enum CodingKeys: String, CodingKey {
            case schema, version
            case projectRoot = "project_root"
            case taskQuery = "task_query"
            case dailyLogDirectory = "daily_log_directory"
            case activityLogFilename = "activity_log_filename"
            case dailyReportFilename = "daily_report_filename"
            case taskLimit = "task_limit"
            case scanLimit = "scan_limit"
            case taskSort = "task_sort"
            case activityLogIntervalSeconds = "activity_log_interval_seconds"
            case dailyReportHour = "daily_report_hour"
        }
    }

    static func load(from data: Data) throws -> CompanionWorkspaceConfiguration {
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard
            manifest.schema == schema,
            manifest.version == supportedVersion,
            (1...100).contains(manifest.taskLimit),
            (1...100_000).contains(manifest.scanLimit),
            ["due_desc", "due_asc"].contains(manifest.taskSort),
            (10...86_400).contains(manifest.activityLogIntervalSeconds),
            (0...23).contains(manifest.dailyReportHour),
            manifest.activityLogFilename.contains("{date}"),
            manifest.dailyReportFilename.contains("{date}")
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return CompanionWorkspaceConfiguration(
            projectRoot: manifest.projectRoot,
            taskQuery: manifest.taskQuery,
            dailyLogDirectory: manifest.dailyLogDirectory,
            activityLogFilename: manifest.activityLogFilename,
            dailyReportFilename: manifest.dailyReportFilename,
            taskLimit: manifest.taskLimit,
            scanLimit: manifest.scanLimit,
            taskSort: manifest.taskSort,
            activityLogIntervalSeconds: manifest.activityLogIntervalSeconds,
            dailyReportHour: manifest.dailyReportHour
        )
    }
}

struct WorkspaceTask {
    let path: String
    let lineIndex: Int
    let title: String
    let taskID: String?
    let dueDate: String?

    var displayTitle: String {
        guard let dueDate else { return title }
        let cleanTitle = title.replacingOccurrences(
            of: #"\s*\(@\d{4}-\d{2}-\d{2}[^)]*\)"#,
            with: "",
            options: .regularExpression
        )
        return "\(dueDate) · \(cleanTitle)"
    }
}

final class WorkspaceManager {
    private(set) var rootURL: URL?
    private(set) var taskRootURL: URL?
    private(set) var configuration = CompanionWorkspaceConfiguration.legacy
    private var taskQueryURL: URL?
    private let bookmarkKey = "workspaceBookmark"
    private let pathKey = "workspacePath"

    init() {
        restore()
    }

    var displayPath: String {
        guard let rootURL else { return "Not selected" }
        let companionPath = rootURL.path(percentEncoded: false)
        guard
            let taskRootURL,
            taskRootURL.standardizedFileURL != rootURL.standardizedFileURL
        else { return companionPath }
        return "\(companionPath)  •  tasks: \(taskRootURL.path(percentEncoded: false))"
    }

    func select(_ url: URL) throws {
        rootURL = url
        UserDefaults.standard.set(
            url.standardizedFileURL.path(percentEncoded: false),
            forKey: pathKey
        )
        let bookmark = try url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        try configureTaskRoot()
        try withAccess { root in
            try FileManager.default.createDirectory(
                at: try safeURL(
                    relativePath: configuration.dailyLogDirectory,
                    root: root
                ),
                withIntermediateDirectories: true
            )
        }
    }

    func markdownDocuments() throws -> [[String: Any]] {
        try withTaskAccess { taskRoot in
            let keys: [URLResourceKey] = [
                .isRegularFileKey,
                .contentModificationDateKey,
            ]
            guard let enumerator = FileManager.default.enumerator(
                at: taskRoot,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { return [] }
            var documents: [[String: Any]] = []
            let formatter = ISO8601DateFormatter()
            if let taskQueryURL {
                documents.append(
                    try document(
                        at: taskQueryURL,
                        relativeTo: taskRoot,
                        formatter: formatter,
                        isTaskQuery: true,
                        pathOverride: "@companion/\(configuration.taskQuery)"
                    )
                )
            }
            for case let url as URL in enumerator {
                guard documents.count < configuration.scanLimit else { break }
                guard ["md", "markdown"].contains(url.pathExtension.lowercased()) else {
                    continue
                }
                if url.standardizedFileURL == taskQueryURL?.standardizedFileURL {
                    continue
                }
                documents.append(
                    try document(
                        at: url,
                        relativeTo: taskRoot,
                        formatter: formatter,
                        isTaskQuery: false,
                        pathOverride: nil
                    )
                )
            }
            return documents
        }
    }

    func readTask(relativePath: String) throws -> String {
        try withTaskAccess { root in
            try String(
                contentsOf: try safeURL(relativePath: relativePath, root: root),
                encoding: .utf8
            )
        }
    }

    func writeTask(_ text: String, relativePath: String) throws {
        try withTaskAccess { root in
            let url = try safeURL(relativePath: relativePath, root: root)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func read(relativePath: String) throws -> String {
        try withAccess { root in
            try String(
                contentsOf: try safeURL(relativePath: relativePath, root: root),
                encoding: .utf8
            )
        }
    }

    func write(_ text: String, relativePath: String) throws {
        try withAccess { root in
            let url = try safeURL(relativePath: relativePath, root: root)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func writeDailyReport(_ report: String, date: String) throws {
        let relativePath = dailyLogPath(
            filenameTemplate: configuration.dailyReportFilename,
            date: date
        )
        let begin = "<!-- companion:daily-report:start -->"
        let end = "<!-- companion:daily-report:end -->"
        let managed = "\(begin)\n\(report)\(end)"
        let current = (try? read(relativePath: relativePath)) ?? "# \(date)\n\n"
        let updated: String
        if
            let beginRange = current.range(of: begin),
            let endRange = current.range(
                of: end,
                range: beginRange.upperBound..<current.endIndex
            )
        {
            updated = current.replacingCharacters(
                in: beginRange.lowerBound..<endRange.upperBound,
                with: managed
            )
        } else {
            updated = current.trimmingCharacters(in: .whitespacesAndNewlines)
                + "\n\n\(managed)\n"
        }
        try write(updated, relativePath: relativePath)
    }

    func activityLogPath(date: String) -> String {
        dailyLogPath(
            filenameTemplate: configuration.activityLogFilename,
            date: date
        )
    }

    func defaultDiaryURL(at date: Date = Date()) -> URL? {
        guard let rootURL else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let relativePath = dailyLogPath(
            filenameTemplate: configuration.dailyReportFilename,
            date: formatter.string(from: date)
        )
        return rootURL.appendingPathComponent(relativePath)
    }

    private func restore() {
        var resolvedURL: URL?
        var stale = false
        if
            let bookmark = UserDefaults.standard.data(forKey: bookmarkKey),
            let resolved = try? URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
        {
            resolvedURL = resolved
        } else if let savedPath = UserDefaults.standard.string(forKey: pathKey) {
            var isDirectory: ObjCBool = false
            if
                FileManager.default.fileExists(
                    atPath: savedPath,
                    isDirectory: &isDirectory
                ),
                isDirectory.boolValue
            {
                resolvedURL = URL(fileURLWithPath: savedPath, isDirectory: true)
            }
        }
        guard let resolvedURL else { return }
        rootURL = resolvedURL
        if stale, let refreshed = try? resolvedURL.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
        }
        try? configureTaskRoot()
    }

    private func withAccess<T>(_ operation: (URL) throws -> T) throws -> T {
        guard let rootURL else { throw CocoaError(.fileNoSuchFile) }
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }
        return try operation(rootURL)
    }

    private func withTaskAccess<T>(_ operation: (URL) throws -> T) throws -> T {
        guard let taskRootURL else { throw CocoaError(.fileNoSuchFile) }
        let accessed = taskRootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { taskRootURL.stopAccessingSecurityScopedResource() }
        }
        return try operation(taskRootURL)
    }

    private func configureTaskRoot() throws {
        guard let rootURL else { throw CocoaError(.fileNoSuchFile) }
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }
        let manifestURL = rootURL.appendingPathComponent("companion.json")
        let controlFile: URL?
        if FileManager.default.fileExists(atPath: manifestURL.path) {
            configuration = try CompanionWorkspaceConfiguration.load(
                from: Data(contentsOf: manifestURL)
            )
            controlFile = try configuredURL(
                configuration.taskQuery,
                relativeTo: rootURL
            )
            taskRootURL = try configuredURL(
                configuration.projectRoot,
                relativeTo: rootURL,
                isDirectory: true
            )
            try validateTaskConfiguration()
            taskQueryURL = controlFile
            return
        }

        configuration = .legacy
        controlFile = try FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ).first {
            $0.lastPathComponent.lowercased() == configuration.taskQuery.lowercased()
        }
        taskQueryURL = controlFile
        guard
            let controlFile,
            let markdown = try? String(contentsOf: controlFile, encoding: .utf8),
            let configuredPath = Self.projectRoot(in: markdown)
        else {
            taskRootURL = rootURL
            return
        }
        let expanded = NSString(string: configuredPath).expandingTildeInPath
        let configuredRoot = URL(fileURLWithPath: expanded, isDirectory: true)
            .standardizedFileURL
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(
                atPath: configuredRoot.path(percentEncoded: false),
                isDirectory: &isDirectory
            ),
            isDirectory.boolValue
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        taskRootURL = configuredRoot
        try validateTaskConfiguration()
    }

    private func document(
        at url: URL,
        relativeTo root: URL,
        formatter: ISO8601DateFormatter,
        isTaskQuery: Bool,
        pathOverride: String?
    ) throws -> [String: Any] {
        let values = try url.resourceValues(
            forKeys: [.isRegularFileKey, .contentModificationDateKey]
        )
        guard values.isRegularFile == true else {
            throw CocoaError(.fileReadUnknown)
        }
        return [
            "path": try pathOverride ?? relativePath(for: url, root: root),
            "markdown": try String(contentsOf: url, encoding: .utf8),
            "modified_at": formatter.string(
                from: values.contentModificationDate ?? .distantPast
            ),
            "is_task_query": isTaskQuery,
        ]
    }

    private static func projectRoot(in markdown: String) -> String? {
        let pattern = #"(?m)^project-root:\s*(?:"([^"]+)"|'([^']+)'|([^\r\n#]+))\s*$"#
        guard
            let expression = try? NSRegularExpression(pattern: pattern),
            let match = expression.firstMatch(
                in: markdown,
                range: NSRange(markdown.startIndex..., in: markdown)
            )
        else { return nil }
        for index in 1...3 {
            let range = match.range(at: index)
            if
                range.location != NSNotFound,
                let swiftRange = Range(range, in: markdown)
            {
                let value = markdown[swiftRange]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private func safeURL(relativePath: String, root: URL) throws -> URL {
        guard
            !relativePath.isEmpty,
            !relativePath.hasPrefix("/"),
            !relativePath.hasPrefix("~")
        else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let candidate = root.appendingPathComponent(relativePath).standardizedFileURL
        let rootPath = normalizedDirectoryPath(root)
        let candidatePath = candidate.path(percentEncoded: false)
        guard candidatePath.hasPrefix(rootPath + "/") else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return candidate
    }

    private func configuredURL(
        _ path: String,
        relativeTo root: URL,
        isDirectory: Bool = false
    ) throws -> URL {
        guard !path.isEmpty, !path.hasPrefix("~") else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: isDirectory)
                .standardizedFileURL
        }
        return URL(
            fileURLWithPath: path,
            isDirectory: isDirectory,
            relativeTo: root
        ).standardizedFileURL
    }

    private func validateTaskConfiguration() throws {
        guard let taskRootURL, let taskQueryURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(
                atPath: taskRootURL.path(percentEncoded: false),
                isDirectory: &isDirectory
            ),
            isDirectory.boolValue,
            FileManager.default.fileExists(
                atPath: taskQueryURL.path(percentEncoded: false)
            )
        else {
            throw CocoaError(.fileNoSuchFile)
        }
    }

    private func dailyLogPath(
        filenameTemplate: String,
        date: String
    ) -> String {
        let filename = filenameTemplate.replacingOccurrences(
            of: "{date}",
            with: date
        )
        return "\(configuration.dailyLogDirectory)/\(filename)"
    }

    private func relativePath(for url: URL, root: URL) throws -> String {
        let rootPath = normalizedDirectoryPath(root)
        let fullPath = url.standardizedFileURL.path(percentEncoded: false)
        guard fullPath.hasPrefix(rootPath + "/") else {
            throw CocoaError(.fileReadNoPermission)
        }
        return String(fullPath.dropFirst(rootPath.count + 1))
    }

    private func normalizedDirectoryPath(_ url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
