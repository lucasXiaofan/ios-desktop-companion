import CloudKit
import Combine
import DeviceActivity
import FamilyControls
import Foundation
import UserNotifications

@MainActor
final class ScreenTimeModel: ObservableObject {
    @Published var selection = SelectionStore.load()
    @Published var limitMinutes = SelectionStore.limitMinutes
    @Published var shieldEnabled = SelectionStore.shieldEnabled
    @Published var challengeEnforcementEnabled =
        SelectionStore.challengeEnforcementEnabled
    @Published var status = "Not monitoring"
    @Published private(set) var authorizationStatus =
        AuthorizationCenter.shared.authorizationStatus

    var authorizationText: String {
        switch authorizationStatus {
        case .approved: return "Approved"
        case .denied: return "Denied"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }

    var selectionSummary: String {
        let count = selection.applicationTokens.count
            + selection.categoryTokens.count
            + selection.webDomainTokens.count
        return count == 0 ? "Nothing selected" : "\(count) opaque selections"
    }

    var canMonitor: Bool {
        authorizationStatus == .approved
            && (
                !selection.applicationTokens.isEmpty
                || !selection.categoryTokens.isEmpty
                || !selection.webDomainTokens.isEmpty
            )
    }

    func refreshAuthorization() async {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
    }

    func authorize() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            authorizationStatus = AuthorizationCenter.shared.authorizationStatus
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound]
            )
            status = "Authorized"
        } catch {
            authorizationStatus = AuthorizationCenter.shared.authorizationStatus
            status = "Authorization failed: \(error.localizedDescription)"
        }
    }

    func startMonitoring() {
        do {
            try SelectionStore.save(selection)
            SelectionStore.limitMinutes = limitMinutes
            SelectionStore.shieldEnabled = shieldEnabled
            SelectionStore.challengeEnforcementEnabled = challengeEnforcementEnabled
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: 0, minute: 0),
                intervalEnd: DateComponents(hour: 23, minute: 59),
                repeats: true,
                warningTime: DateComponents(second: 10)
            )
            let budgetEvent = DeviceActivityEvent(
                applications: selection.applicationTokens,
                categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens,
                threshold: DateComponents(minute: limitMinutes)
            )
            let center = DeviceActivityCenter()
            center.stopMonitoring([CompanionShared.activity])
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [
                CompanionShared.limitEvent: budgetEvent
            ]
            if challengeEnforcementEnabled {
                events[CompanionShared.challengeLimitEvent] = DeviceActivityEvent(
                    applications: selection.applicationTokens,
                    categories: selection.categoryTokens,
                    webDomains: selection.webDomainTokens,
                    threshold: DateComponents(
                        minute: SelectionStore.challengeLimitMinutes
                    )
                )
            }
            try center.startMonitoring(
                CompanionShared.activity,
                during: schedule,
                events: events
            )
            SharedEventLog.append(
                PhoneEvent(
                    kind: "screen_time.monitoring_started",
                    payload: ["limit_minutes": String(limitMinutes)]
                )
            )
            status = "Monitoring \(selectionSummary.lowercased())"
        } catch {
            status = "Unable to monitor: \(error.localizedDescription)"
        }
    }

    func syncEvents() async {
        do {
            try await PhoneEventCloudSync.upload(SharedEventLog.readAll())
        } catch {
            status = "Local monitoring active; iCloud sync delayed"
        }
    }
}
