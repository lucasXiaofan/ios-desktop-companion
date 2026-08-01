# Apple project setup

This directory contains the iOS app and three Screen Time extension targets. `project.yml` is an XcodeGen specification so target relationships and entitlements remain reviewable.

## Generate

1. Install full Xcode and run it once.
2. Install XcodeGen: `brew install xcodegen`.
3. Replace every `com.example.desktopcompanion` and `group.com.example.desktopcompanion` value with permanent identifiers owned by your Apple team.
4. Replace `iCloud.com.example.desktopcompanion` with the CloudKit container created for that team.
5. Run `xcodegen generate` in this directory.
6. Open `DesktopCompanion.xcodeproj`, select your team, and let Xcode manage signing.
7. Add/confirm Family Controls, App Groups, iCloud/CloudKit, and Push Notifications capabilities in every relevant target.

Development provisioning may enable Family Controls automatically. TestFlight requires a separately approved distribution entitlement for the main app and each Screen Time extension.

The app intentionally asks the user to select opaque apps/sites. Do not add code that attempts to reverse or export Screen Time tokens.

## Current MVP boundary

The extension emits privacy-preserving `screen_time.threshold_warning`,
`screen_time.limit_reached`, and `screen_time.challenge_limit_reached` events.
The challenge event fires after three minutes of aggregate frontmost use across
the user's opaque selection. Phone-enabled challenge runs fail independently of
Pomodoro state. The extension writes every event to its App Group log and also
attempts an immediate private-CloudKit upload; reopening the phone app retries
the complete local log.

This is event-driven, not a four-times-daily Screen Time scrape: Apple invokes
the extension when the threshold is crossed, while the Mac polls private
CloudKit each minute and evaluates the final synced state before granting a
challenge reward. Delivery is best-effort when the phone is offline, so this is
not tamper-proof enforcement. The app never receives or exports the identity of
the selected apps and cannot view the phone screen or Screen Time database.
