import Foundation

/// The app's name and version as its bundle states them. About, the updater settings and diagnostics all
/// read this, so they never disagree.
public struct AppVersion: Sendable, Hashable {
    /// `CFBundleDisplayName`, else `CFBundleName`, else the executable name.
    public var name: String
    /// `CFBundleShortVersionString`, such as `1.0.0`.
    public var version: String
    /// `CFBundleVersion`, the build number Sparkle compares.
    public var build: String
    public var bundleIdentifier: String

    public init(name: String, version: String, build: String, bundleIdentifier: String) {
        self.name = name
        self.version = version
        self.build = build
        self.bundleIdentifier = bundleIdentifier
    }

    public init(bundle: Bundle) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:],
                  fallbackName: bundle.bundleURL.deletingPathExtension().lastPathComponent)
    }

    /// Reads the standard keys; missing ones (a `swift run` build has no Info.plist) fall back to readable values.
    public init(infoDictionary info: [String: Any], fallbackName: String = "App") {
        func value(_ key: String) -> String? {
            (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        name = value("CFBundleDisplayName") ?? value("CFBundleName") ?? value("CFBundleExecutable") ?? fallbackName
        version = value("CFBundleShortVersionString") ?? "0.0.0"
        build = value("CFBundleVersion") ?? ""
        bundleIdentifier = value("CFBundleIdentifier") ?? ""
    }

    /// The running app's version.
    public static var current: AppVersion { AppVersion(bundle: .main) }

    /// `1.0.0 (42)`, or `1.0.0` when the build is missing or equal to the version.
    public var display: String { build.isEmpty || build == version ? version : "\(version) (\(build))" }

    /// `EasyMove 1.0.0 (42)`.
    public var nameAndVersion: String { "\(name) \(display)" }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
