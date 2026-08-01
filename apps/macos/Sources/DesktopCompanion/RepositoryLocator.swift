import Foundation

enum RepositoryLocator {
    static func root() throws -> URL {
        if let override = ProcessInfo.processInfo.environment["COMPANION_REPO_ROOT"] {
            let url = URL(fileURLWithPath: override)
            if isRepository(url) { return url }
        }
        if
            let marker = Bundle.main.url(
                forResource: "companion-repository-root",
                withExtension: "txt"
            ),
            let path = try? String(contentsOf: marker, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !path.isEmpty
        {
            let url = URL(fileURLWithPath: path)
            if isRepository(url) { return url }
        }
        var candidate = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<6 {
            if isRepository(candidate) { return candidate }
            candidate.deleteLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    private static func isRepository(_ url: URL) -> Bool {
        FileManager.default.fileExists(
            atPath: url.appendingPathComponent("core/companion").path
        )
    }
}
