// swift-tools-version: 6.0
import PackageDescription

// The integration EasyKit's README describes, as a running app. A real app uses the GitHub URL with an exact
// version instead of the path:
//     .package(url: "https://github.com/S4kr0s/EasyKit.git", exact: "1.0.0")
let package = Package(
    name: "MenuBarDemo",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "EasyKit", path: "../..")],
    targets: [
        .executableTarget(name: "MenuBarDemo", dependencies: [
            .product(name: "EasyKit", package: "EasyKit"),
            .product(name: "EasyUpdater", package: "EasyKit"),
        ]),
    ],
    swiftLanguageModes: [.v5]
)
