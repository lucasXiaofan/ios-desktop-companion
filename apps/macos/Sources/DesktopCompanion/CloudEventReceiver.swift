import CloudKit
import Foundation
import Security

final class CloudEventReceiver {
    struct RemoteEvent {
        let id: String
        let kind: String
        let occurredAt: String
        let payload: [String: String]
    }

    var onEvent: ((RemoteEvent) -> Void)?
    private var timer: Timer?
    private var database: CKDatabase?
    private var seen: Set<String> = []

    func start() {
        guard let containerIdentifier = Self.iCloudContainerIdentifier() else {
            NSLog("CloudKit event sync disabled: no iCloud container entitlement")
            return
        }
        database = CKContainer(
            identifier: containerIdentifier
        ).privateCloudDatabase
        seen = Set(
            UserDefaults.standard.stringArray(forKey: "cloud.seenEventIDs") ?? []
        )
        fetch()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) {
            [weak self] _ in
            self?.fetch()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func fetch() {
        guard let database else { return }
        Task {
            do {
                let query = CKQuery(
                    recordType: "CompanionEvent",
                    predicate: NSPredicate(value: true)
                )
                let response = try await database.records(
                    matching: query,
                    resultsLimit: 100
                )
                for (recordID, recordResult) in response.matchResults {
                    guard !seen.contains(recordID.recordName) else { continue }
                    let record = try recordResult.get()
                    guard
                        let kind = record["kind"] as? String,
                        let date = record["occurredAt"] as? Date
                    else { continue }
                    let payload: [String: String]
                    if
                        let payloadJSON = record["payloadJSON"] as? String,
                        let data = payloadJSON.data(using: .utf8),
                        let decoded = try? JSONDecoder().decode(
                            [String: String].self,
                            from: data
                        )
                    {
                        payload = decoded
                    } else {
                        payload = [:]
                    }
                    let event = RemoteEvent(
                        id: recordID.recordName,
                        kind: kind,
                        occurredAt: ISO8601DateFormatter().string(from: date),
                        payload: payload
                    )
                    await MainActor.run {
                        self.onEvent?(event)
                        self.seen.insert(recordID.recordName)
                    }
                }
                await MainActor.run {
                    UserDefaults.standard.set(
                        Array(self.seen.suffix(5_000)),
                        forKey: "cloud.seenEventIDs"
                    )
                }
            } catch {
                NSLog("CloudKit event sync delayed: %@", error.localizedDescription)
            }
        }
    }

    private static func iCloudContainerIdentifier() -> String? {
        guard
            let task = SecTaskCreateFromSelf(nil),
            let value = SecTaskCopyValueForEntitlement(
                task,
                "com.apple.developer.icloud-container-identifiers" as CFString,
                nil
            ),
            let identifiers = value as? [String]
        else { return nil }
        return identifiers.first { !$0.isEmpty }
    }
}
