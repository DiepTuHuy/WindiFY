// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "WindifySpikes",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "S1Notch", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "S2LockScreen", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "S3NowPlaying", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "S4Notifications", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "S5NotchNotify", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
