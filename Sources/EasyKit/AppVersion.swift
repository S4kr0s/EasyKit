import Foundation

public struct AppVersion: Sendable, Hashable {
    public var name: String, version: String, build: String, bundleIdentifier: String
    public init(name: String, version: String, build: String, bundleIdentifier: String) {
        self.name = name; self.version = version; self.build = build; self.bundleIdentifier = bundleIdentifier
    }
    public init(bundle: Bundle) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:], fallbackName: bundle.bundleURL.deletingPathExtension().lastPathComponent)
    }
    public init(infoDictionary info: [String: Any], fallbackName: String = "App") {
        let v: (String) -> String? = { let s = (info[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; return s.isEmpty ? nil : s }
        name = v("CFBundleDisplayName") ?? v("CFBundleName") ?? v("CFBundleExecutable") ?? fallbackName
        version = v("CFBundleShortVersionString") ?? "0.0.0"; build = v("CFBundleVersion") ?? ""; bundleIdentifier = v("CFBundleIdentifier") ?? ""
    }
    public static var current: AppVersion { AppVersion(bundle: .main) }
    public var display: String { build.isEmpty || build == version ? version : "\(version) (\(build))" }
    public var nameAndVersion: String { "\(name) \(display)" }
}
