// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EasyKit",
    platforms: [.macOS(.v15)],
    products: [
        // The UI kit, About, diagnostics and versioning. No third-party dependencies.
        .library(name: "EasyKit", targets: ["EasyKit"]),
        // Sparkle 2 updates. Only apps that link this product link Sparkle.
        .library(name: "EasyUpdater", targets: ["EasyUpdater"]),
    ],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")],
    targets: [
        .target(name: "EasyKit"),
        .target(name: "EasyUpdater", dependencies: ["EasyKit", .product(name: "Sparkle", package: "Sparkle")]),
        .target(name: "EasyTestSupport", path: "Tests/EasyTestSupport"),
        .testTarget(name: "EasyKitTests", dependencies: ["EasyKit", "EasyTestSupport"], resources: [.copy("References"), .copy("Fixtures")]),
        .testTarget(name: "EasyUpdaterTests", dependencies: ["EasyUpdater", "EasyKit", "EasyTestSupport"]),
    ]
)
