import DeviceActivity
import ManagedSettings
import UserNotifications

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let settings = ManagedSettingsStore()

    override func eventWillReachThresholdWarning(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        let challengeEvent = event == CompanionShared.challengeLimitEvent
        emit(
            PhoneEvent(
                kind: challengeEvent
                    ? "screen_time.challenge_threshold_warning"
                    : "screen_time.threshold_warning",
                payload: [
                    "category": "phone_restricted",
                    "remaining_seconds": "10",
                    "privacy_scope": "opaque_user_selection",
                ]
            )
        )
        notify(
            challengeEvent
                ? "10 seconds left before the phone challenge limit"
                : "10 seconds left — continuing during focus can add a random Curse"
        )
    }

    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        let selection = SelectionStore.load()
        if SelectionStore.shieldEnabled {
            settings.shield.applications =
                selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
            settings.shield.applicationCategories =
                selection.categoryTokens.isEmpty
                    ? nil
                    : .specific(selection.categoryTokens)
            settings.shield.webDomains =
                selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        }
        let challengeEvent = event == CompanionShared.challengeLimitEvent
        let limitMinutes = challengeEvent
            ? SelectionStore.challengeLimitMinutes
            : SelectionStore.limitMinutes
        emit(
            PhoneEvent(
                kind: challengeEvent
                    ? "screen_time.challenge_limit_reached"
                    : "screen_time.limit_reached",
                payload: [
                    "limit_minutes": String(limitMinutes),
                    "duration_seconds": String(limitMinutes * 60),
                    "category": "phone_restricted",
                    "privacy_scope": "opaque_user_selection",
                ]
            )
        )
        notify(
            challengeEvent
                ? "Three-minute phone limit reached — linked challenges fail"
                : "Limit reached — your companion will evaluate a Curse"
        )
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        settings.clearAllSettings()
    }

    private func notify(_ title: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
        )
    }

    private func emit(_ event: PhoneEvent) {
        SharedEventLog.append(event)
        Task {
            try? await PhoneEventCloudSync.upload(event)
        }
    }
}
