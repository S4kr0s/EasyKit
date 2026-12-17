// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MenuBarDemo", platforms: [.macOS(.v15)],
    dependencies: [.package(name: "EasyKit", path: "../..")],
    targets: [.executableTarget(name: "MenuBarDemo", dependencies: [
        .product(name: "EasyKit", package: "EasyKit"), .product(name: "EasyUpdater", package: "EasyKit"),
    ])],
    swiftLanguageModes: [.v5]
)
