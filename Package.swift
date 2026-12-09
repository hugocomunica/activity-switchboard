// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CentralitaActividad",
    platforms: [.macOS(.v13)],
    targets: [
        // Componente de administrador para el ventilador (C puro, unos 50 KB).
        .executableTarget(
            name: "CentralitaVentilador",
            path: "Sources/CentralitaVentilador",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "CentralitaActividad",
            path: "Sources/CentralitaActividad",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        )
    ]
)
