// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DesktopCompanionMac",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "DesktopCompanion", targets: ["DesktopCompanion"])
    ],
    targets: [
        .executableTarget(
            name: "DesktopCompanion",
            resources: [.process("Resources")]
        )
    ],
    swiftLanguageModes: [.v5]
)
