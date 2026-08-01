# Required Resources

Checked against the local machine on 2026-07-30.

## What is already available here

| Resource | Status |
|---|---|
| Apple-silicon Mac | Available |
| macOS 26.5.2 | Available |
| Python 3.14.5 | Available |
| Swift 6.3.3 and macOS SDK | Available through Command Line Tools |
| Homebrew | Available |
| Git executable | Available |
| Full Xcode and iOS SDK/simulators | **Not installed** |
| XcodeGen | **Not installed** |
| Apple signing team/profiles | Not detectable; must be supplied by the developer |

The Command Line Tools are enough to build and test the Python core and macOS Swift package. They cannot build, sign, simulate, or upload the iPhone app.

## Required for phases 1–2: Mac development

- A Mac capable of running the chosen deployment target.
- Python 3.12 or newer for development. The release app must bundle and sign its own Python runtime; end users must not install Python.
- Full Xcode is recommended even for the Mac app because it provides signing, entitlements, Instruments, Accessibility diagnostics, archive, notarization, and App Store upload tools.
- A pixel-art editor such as Aseprite, Pixelmator, or Krita is optional. The repository already includes an original generated sprite sheet.
- A real Obsidian test vault or disposable Markdown folder for file-integration testing.

No paid account is required for local Mac development.
No Obsidian plugin, Dataview installation, database server, browser extension, or
third-party hotkey library is required for the current workspace/task/log
features. Grant Accessibility permission to the running companion if you want
browser video titles and VSCode project/window detail. Global shortcuts do not
require Accessibility permission.

## Required for phase 3: iPhone Screen Time

- Full Xcode with an iOS SDK and iPhone Simulator.
- A physical iPhone. Screen Time extension behavior should not be accepted based only on Simulator testing.
- An Apple Account added to Xcode.
- Four signed targets: main iOS app, Device Activity Monitor extension, Shield Configuration extension, and Shield Action extension.
- App Groups capability so the app and extensions can exchange opaque selections/events.
- iCloud/CloudKit capability for private cross-device synchronization.
- Family Controls capability on the app and every Screen Time extension.
- Notification usage text and a privacy policy explaining what is observed and synced.

The iPhone API measures usage of user-selected opaque app/category/domain tokens. It cannot identify arbitrary apps behind those tokens or prove that a particular video/feed was playing.

## Required for TestFlight and App Store publication

- [Apple Developer Program](https://developer.apple.com/programs/whats-included/) membership: currently USD 99 per membership year, or local equivalent.
- App IDs, certificates, and provisioning profiles managed in the developer account.
- An App Store Connect app record before the first upload.
- Full Xcode for archive/validation/upload, or Transporter for a previously created archive.
- App icon, screenshots, description, support URL, privacy policy URL, age rating, and App Privacy answers.
- TestFlight beta information. The first external-testing build may require Beta App Review.
- A submitted and approved [Family Controls distribution entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) for the app **and each Screen Time extension**. The Account Holder must request it.
- Mac App Sandbox for Mac App Store distribution.
- Hardened Runtime, Developer ID Application certificate, and Apple notarization if distributing the Mac app directly outside the store.
- Written permission for Slay the Spire branding/assets, or an original neutral mascot and neutral product name. Mega Crit’s mod permission does not automatically license a separate commercial companion app.

Apple currently accepts iOS uploads built with Xcode 16 or later, but use a current stable Xcode supported by the Mac and confirm the requirement before release: [Xcode system requirements](https://developer.apple.com/xcode/system-requirements) and [upload requirements](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/).

## Required for the later Slay the Spire 2 mod

- A purchased Steam copy of Slay the Spire 2 on a development machine.
- The game’s integrated mod loader and current official/community C# mod template.
- .NET/C# tooling; JetBrains Rider or Visual Studio Code with C# support is optional.
- Steam Workshop upload tooling supplied/recommended by the game, a Steam account in good standing, preview artwork, description, and compatibility testing.
- Test profiles for every Ironclad opening Ancient/Neow choice and for game updates.

The mod must be free/non-monetized and must not imply official Mega Crit affiliation under [Mega Crit’s content policy](https://megacrit.com/content-policy/).

## Optional later resources

- HealthKit entitlement and a physical iPhone/Apple Watch for user-authorized sleep evidence.
- AlarmKit for alarms created by this app. It cannot read arbitrary Clock alarms.
- A local vision/language model and enough memory for the AI judge; no model is needed for phases 1–3.
- A browser extension only if exact YouTube/domain detection becomes more important than the MVP’s optional window-title heuristic.

## One-time setup order

1. Install current stable Xcode from the Mac App Store and launch it once to install components.
2. Run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.
3. Install XcodeGen with `brew install xcodegen`.
4. Join the Apple Developer Program before TestFlight work.
5. Choose a permanent reverse-DNS bundle-ID prefix.
6. Create the App Group and iCloud container.
7. Request Family Controls distribution access for all applicable IDs immediately.
8. Generate the Apple project, select the signing team, and test on a physical iPhone.
