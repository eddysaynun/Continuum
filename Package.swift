// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Continuum",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Continuum", targets: ["ContinuumApp"]),
        .executable(name: "ContinuumHelper", targets: ["ContinuumHelper"])
    ],
    targets: [
        .target(
            name: "CHIDSensors",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .target(name: "ContinuumCore", dependencies: ["CHIDSensors"]),
        .executableTarget(
            name: "ContinuumHelper",
            dependencies: ["ContinuumCore"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(name: "ContinuumApp", dependencies: ["ContinuumCore"]),
        .executableTarget(name: "ContinuumSelfTest", dependencies: ["ContinuumCore"])
    ],
    swiftLanguageModes: [.v5]
)
