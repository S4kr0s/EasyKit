import Foundation
import Testing
@testable import EasyKit

@Suite struct AppVersionTests {
    @Test func readsBundleKeys() {
        let v = AppVersion(infoDictionary: ["CFBundleDisplayName": "Easy Move", "CFBundleName": "EasyMove",
                                            "CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42",
                                            "CFBundleIdentifier": "de.sakros.EasyMove"])
        #expect(v.name == "Easy Move")
        #expect(v.version == "1.2.3")
        #expect(v.build == "42")
        #expect(v.bundleIdentifier == "de.sakros.EasyMove")
        #expect(v.display == "1.2.3 (42)")
        #expect(v.nameAndVersion == "Easy Move 1.2.3 (42)")
    }

    @Test func fallsBackWithoutAnInfoPlist() {
        #expect(AppVersion(infoDictionary: ["CFBundleName": "EasyMove"]).name == "EasyMove")
        #expect(AppVersion(infoDictionary: ["CFBundleExecutable": "easymove"]).name == "easymove")
        let empty = AppVersion(infoDictionary: ["CFBundleDisplayName": "  "], fallbackName: "Demo")
        #expect(empty.name == "Demo")
        #expect(empty.version == "0.0.0")
        #expect(empty.display == "0.0.0")
        #expect(AppVersion(name: "A", version: "2.0", build: "2.0", bundleIdentifier: "").display == "2.0")
    }

    @Test func readsABundleOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "AppVersion \(UUID().uuidString)/My App.app")
        try FileManager.default.createDirectory(at: dir.appending(path: "Contents"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        let plist: [String: Any] = ["CFBundleIdentifier": "test.app.\(UUID().uuidString)", "CFBundleShortVersionString": "3.1",
                                    "CFBundleVersion": "7", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: dir.appending(path: "Contents/Info.plist"))
        let version = AppVersion(bundle: try #require(Bundle(url: dir)))
        #expect(version.name == "My App")
        #expect(version.display == "3.1 (7)")
    }
}
