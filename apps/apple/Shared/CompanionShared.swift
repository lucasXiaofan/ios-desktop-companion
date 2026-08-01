import CloudKit
import DeviceActivity
import FamilyControls
import Foundation

enum CompanionShared {
    static let appGroup = "group.com.example.desktopcompanion"
    static let selectionKey = "screenTime.selection.v1"
    static let limitKey = "screenTime.limitMinutes"
    static let shieldKey = "screenTime.shieldEnabled"
    static let challengeEnforcementKey = "screenTime.challengeEnforcementEnabled"
    static let challengeLimitMinutesKey = "screenTime.challengeLimitMinutes"
    static let activity = DeviceActivityName("companion.daily")
    static let limitEvent = DeviceActivityEvent.Name("companion.limit")
    static let challengeLimitEvent = DeviceActivityEvent.Name(
        "companion.challenge.limit"
    )
}

struct PhoneEvent: Codable, Identifiable {
    let id: UUID
    let kind: String
    let occurredAt: Date
    let payload: [String: String]

    init(kind: String, payload: [String: String] = [:]) {
        id = UUID()
        self.kind = kind
        occurredAt = Date()
        self.payload = payload
    }
}

enum SelectionStore {
    static func save(_ selection: FamilyActivitySelection) throws {
        let encoded = try PropertyListEncoder().encode(selection)
        defaults.set(encoded, forKey: CompanionShared.selectionKey)
    }

    static func load() -> FamilyActivitySelection {
        guard
            let data = defaults.data(forKey: CompanionShared.selectionKey),
            let selection = try? PropertyListDecoder().decode(
                FamilyActivitySelection.self,
                from: data
            )
        else { return FamilyActivitySelection() }
        return selection
    }

    static var limitMinutes: Int {
        get {
            let value = defaults.integer(forKey: CompanionShared.limitKey)
            return value > 0 ? value : 30
        }
        set {
            defaults.set(max(1, newValue), forKey: CompanionShared.limitKey)
        }
    }

    static var shieldEnabled: Bool {
        get {
            if defaults.object(forKey: CompanionShared.shieldKey) == nil {
                return true
            }
            return defaults.bool(forKey: CompanionShared.shieldKey)
        }
        set {
            defaults.set(newValue, forKey: CompanionShared.shieldKey)
        }
    }

    static var challengeEnforcementEnabled: Bool {
        get { defaults.bool(forKey: CompanionShared.challengeEnforcementKey) }
        set { defaults.set(newValue, forKey: CompanionShared.challengeEnforcementKey) }
    }

    static var challengeLimitMinutes: Int {
        get {
            let value = defaults.integer(
                forKey: CompanionShared.challengeLimitMinutesKey
            )
            return value > 0 ? value : 3
        }
        set {
            defaults.set(
                max(1, newValue),
                forKey: CompanionShared.challengeLimitMinutesKey
            )
        }
    }

    private static var defaults: UserDefaults {
        guard let defaults = UserDefaults(suiteName: CompanionShared.appGroup) else {
            fatalError("App Group is not configured")
        }
        return defaults
    }
}

enum SharedEventLog {
    static func append(_ event: PhoneEvent) {
        guard
            let data = try? JSONEncoder().encode(event),
            let url = logURL()
        else { return }
        var line = data
        line.append(0x0A)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? line.write(to: url, options: .atomic)
            return
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        do {
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch {
            return
        }
    }

    static func readAll() -> [PhoneEvent] {
        guard
            let url = logURL(),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        let decoder = JSONDecoder()
        return text.split(separator: "\n").compactMap {
            try? decoder.decode(PhoneEvent.self, from: Data($0.utf8))
        }
    }

    private static func logURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: CompanionShared.appGroup)?
            .appendingPathComponent("phone-events-v1.jsonl")
    }
}

enum PhoneEventCloudSync {
    static func upload(_ event: PhoneEvent) async throws {
        let recordID = CKRecord.ID(recordName: event.id.uuidString)
        let record = CKRecord(recordType: "CompanionEvent", recordID: recordID)
        record["kind"] = event.kind as CKRecordValue
        record["occurredAt"] = event.occurredAt as CKRecordValue
        let payload = try JSONEncoder().encode(event.payload)
        record["payloadJSON"] = String(decoding: payload, as: UTF8.self)
            as CKRecordValue
        do {
            _ = try await CKContainer.default().privateCloudDatabase.save(record)
        } catch let error as CKError where error.code == .serverRecordChanged {
            return
        }
    }

    static func upload(_ events: [PhoneEvent]) async throws {
        for event in events {
            try await upload(event)
        }
    }
}
