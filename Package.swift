// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ActivitySwitchboard",
    platforms: [.macOS(.v12)],
    targets: [
        // Privileged helper for the fan (plain C, about 50 KB).
        .executableTarget(
            name: "FanHelper",
            path: "Sources/FanHelper",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "ActivitySwitchboard",
            path: "Sources/ActivitySwitchboard",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        )
    ]
)
