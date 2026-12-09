// swift-tools-version: 6.2
import PackageDescription

// The app's name lives in Sources/AnnouncerCore/Brand.swift only. Module names here are plain
// descriptions, so a rename never touches them.
let package = Package(
    name: "announcer",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/Fermium/fermium-kit", .upToNextMinor(from: "0.4.5")),
        .package(url: "https://github.com/Fermium/fermium-api", .upToNextMinor(from: "0.1.3")),
    ],
    targets: [
        // Requests, the queue, voice ranking and type sizes. Foundation only, so it tests without a window.
        .target(name: "AnnouncerCore"),
        // The menu bar app: overlay, chime, speech, volume, media, the local HTTP API and MCP server.
        .executableTarget(
            name: "Announcer",
            dependencies: [
                "AnnouncerCore",
                .product(name: "FermiumCore", package: "fermium-kit"),
                .product(name: "FermiumAPI", package: "fermium-api"),
                .product(name: "FermiumUI", package: "fermium-kit"),
                .product(name: "FermiumUpdates", package: "fermium-kit"),
            ]
        ),
        .testTarget(name: "AnnouncerCoreTests", dependencies: ["AnnouncerCore"]),
        .testTarget(name: "AnnouncerAppTests", dependencies: ["Announcer", "AnnouncerCore"]),
        .testTarget(name: "CopyTests", dependencies: [.product(name: "FermiumTesting", package: "fermium-kit")]),
    ],
    swiftLanguageModes: [.v6]
)
