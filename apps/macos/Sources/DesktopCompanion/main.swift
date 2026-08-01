import AppKit

private func migrateLegacyPreferencesIfNeeded() {
    guard
        Bundle.main.bundleIdentifier == "com.xiaofanlu.desktopcompanion.local"
    else { return }
    let defaults = UserDefaults.standard
    let migrationKey = "didMigrateLegacySwiftRunPreferences"
    guard !defaults.bool(forKey: migrationKey) else { return }
    if let legacy = defaults.persistentDomain(forName: "DesktopCompanion") {
        for (key, value) in legacy {
            defaults.set(value, forKey: key)
        }
    }
    defaults.set(true, forKey: migrationKey)
}

guard let instanceLock = SingleInstanceLock.acquire() else {
    FileHandle.standardError.write(
        Data(
            "Desktop Companion is already running. Click the existing sprite to open it.\n"
                .utf8
        )
    )
    exit(EXIT_SUCCESS)
}

migrateLegacyPreferencesIfNeeded()
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
withExtendedLifetime(instanceLock) {
    application.run()
}
