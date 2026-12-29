// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-studio",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        // Fast also in a debug build: it goes through millions of dots
        .target(name: "StudioCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .executableTarget(name: "NovrinStudio", dependencies: [
            "StudioCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        .testTarget(name: "StudioCoreTests", dependencies: ["StudioCore"]),
    ],
    swiftLanguageModes: [.v6]
)
