// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Continuum",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Continuum", targets: ["ContinuumApp"]),
        .executable(name: "ContinuumHelper", targets: ["ContinuumHelper"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.1")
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
        .executableTarget(
            name: "ContinuumApp",
            dependencies: ["ContinuumCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "ContinuumSelfTest", dependencies: ["ContinuumCore"])
    ],
    swiftLanguageModes: [.v5]
)
