import AppKit
import EasyTestSupport
import Foundation
import SwiftUI
import Testing
@testable import EasyKit
@testable import EasyUpdater

/// Stands in for Sparkle; keeps the automatic-check setting in a defaults suite the way Sparkle does.
@MainActor final class FakeDriver: UpdaterDriver {
    let defaults: UserDefaults
    var checks = 0
    var canCheckForUpdates = true { didSet { change?() } }
    var automaticallyChecksForUpdates: Bool {
        get { defaults.bool(forKey: "SUEnableAutomaticChecks") }
        set { defaults.set(newValue, forKey: "SUEnableAutomaticChecks"); change?() }
    }
    let sendsSystemProfile = false
    private var change: (@MainActor () -> Void)?

    init(defaults: UserDefaults) { self.defaults = defaults }
    func checkForUpdates() { checks += 1 }
    func observe(_ change: @escaping @MainActor () -> Void) { self.change = change }
}

@Suite @MainActor struct UpdaterTests {
    let version = AppVersion(name: "Demo", version: "1.0.0", build: "5", bundleIdentifier: "de.sakros.Demo")
    let config = UpdaterConfiguration(infoDictionary: ["SUFeedURL": "https://sakros.de/demo/appcast.xml", "SUPublicEDKey": "abc="])

    func suite() -> (UserDefaults, String) {
        let name = "EasyUpdaterTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func readsTheConfiguration() {
        let ok = UpdaterConfiguration(infoDictionary: ["SUFeedURL": " https://sakros.de/a.xml ", "SUPublicEDKey": "key"])
        #expect(ok?.feedURL.absoluteString == "https://sakros.de/a.xml")
        #expect(ok?.publicKey == "key")
        #expect(UpdaterConfiguration(infoDictionary: [:]) == nil)
        #expect(UpdaterConfiguration(infoDictionary: ["SUFeedURL": "https://sakros.de/a.xml"]) == nil)
        #expect(UpdaterConfiguration(infoDictionary: ["SUPublicEDKey": "key"]) == nil)
        #expect(UpdaterConfiguration(infoDictionary: ["SUFeedURL": "http://sakros.de/a.xml", "SUPublicEDKey": "key"]) == nil)
        #expect(UpdaterConfiguration(infoDictionary: ["SUFeedURL": "not a url", "SUPublicEDKey": "key"]) == nil)
        for host in ["127.0.0.1", "localhost", "[::1]"] {
            #expect(UpdaterConfiguration(infoDictionary: ["SUFeedURL": "http://\(host):8000/a.xml", "SUPublicEDKey": "k"]) != nil, "\(host)")
        }
    }

    @Test func checksOnceFromTheMenuAndTheButtonAction() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let driver = FakeDriver(defaults: defaults)
        let updater = AppUpdater(configuration: config, driver: driver, version: version)
        #expect(updater.isAvailable)
        #expect(!updater.sendsSystemProfile)
        let item = updater.makeMenuItem()
        #expect(item.isEnabled)
        choose(item)
        #expect(driver.checks == 1)
        updater.checkForUpdates()
        #expect(driver.checks == 2)

        driver.canCheckForUpdates = false
        #expect(!updater.canCheckForUpdates)
        #expect(!item.isEnabled)
        updater.checkForUpdates()
        #expect(driver.checks == 2)
        driver.canCheckForUpdates = true
        #expect(item.isEnabled)
    }

    @Test func automaticCheckSettingPersists() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let first = AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version)
        #expect(!first.automaticallyChecksForUpdates)
        var changes = 0
        let watch = first.objectWillChange.sink { changes += 1 }
        first.automaticallyChecksForUpdates = true
        watch.cancel()
        #expect(changes >= 1)
        let relaunched = AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version)
        #expect(relaunched.automaticallyChecksForUpdates)
        relaunched.automaticallyChecksForUpdates = false
        #expect(!AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version).automaticallyChecksForUpdates)
    }

    @Test func settingsCheckboxWritesTheSetting() throws {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let updater = AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version)
        let window = ClickWindow(UpdateSettings(updater))
        defer { window.close() }
        #expect(!updater.automaticallyChecksForUpdates)
        let height = Int(window.host.frame.height)
        let checkbox = try #require(window.click(xs: [12], ys: stride(from: 2, to: height, by: 3)) {
            updater.automaticallyChecksForUpdates
        }, "clicking the checkbox turns automatic checks on")
        #expect(AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version).automaticallyChecksForUpdates)
        #expect(window.click(xs: [Int(checkbox.x)], ys: Array(repeating: Int(checkbox.y), count: 3)) {
            !updater.automaticallyChecksForUpdates
        } != nil, "clicking it again turns them off")
    }

    @Test func checkForUpdatesButtonChecks() throws {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let driver = FakeDriver(defaults: defaults)
        let updater = AppUpdater(configuration: config, driver: driver, version: version)
        let window = ClickWindow(UpdateSettings(updater))
        defer { window.close() }
        let button = window.click(xs: stride(from: 10, to: Int(window.host.frame.width), by: 20),
                                  ys: stride(from: 4, to: Int(window.host.frame.height), by: 4)) { driver.checks > 0 }
        #expect(button != nil && driver.checks == 1, "clicking Check for Updates starts one check")
    }

    @Test func checkForUpdatesButtonFollowsAvailability() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let driver = FakeDriver(defaults: defaults)
        let updater = AppUpdater(configuration: config, driver: driver, version: version)
        let window = ClickWindow(UpdateSettings(updater))
        defer { window.close() }
        let enabled = window.snapshot()
        driver.canCheckForUpdates = false
        window.settle()
        #expect(window.snapshot() != enabled, "the button greys out while a check runs")
        driver.canCheckForUpdates = true
        window.settle()
        #expect(window.snapshot() == enabled, "and comes back when it ends")
    }

    @Test func settingsAreGermanInAGermanApp() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let updater = AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version)
        func drawn(_ language: String) -> Data {
            EasyLanguage.$override.withValue(language) {
                let host = NSHostingView(rootView: UpdateSettings(updater))
                host.frame = CGRect(origin: .zero, size: CGSize(width: 420, height: 120))
                host.layoutSubtreeIfNeeded()
                let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: rep)
                return rep.tiffRepresentation!
            }
        }
        #expect(drawn("en") == drawn("en"))
        #expect(drawn("de") != drawn("en"), "the checkbox, button and version label are German")
    }

    @Test func settingsShowTheAppsVersion() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        func drawn(_ version: AppVersion) -> Data {
            let updater = AppUpdater(configuration: config, driver: FakeDriver(defaults: defaults), version: version)
            let host = NSHostingView(rootView: UpdateSettings(updater))
            host.frame = CGRect(origin: .zero, size: CGSize(width: 420, height: 120))
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            return rep.tiffRepresentation!
        }
        let other = AppVersion(name: "Demo", version: "4.5.6", build: "77", bundleIdentifier: "de.sakros.Demo")
        #expect(drawn(version) == drawn(version))
        #expect(drawn(version) != drawn(other), "Settings shows the version the updater was given")
    }

    @Test func withoutConfigurationItIsUnavailable() {
        let updater = AppUpdater(configuration: nil, driver: nil, version: version)
        #expect(!updater.isAvailable)
        #expect(updater.configuration == nil)
        #expect(!updater.canCheckForUpdates)
        updater.automaticallyChecksForUpdates = true
        #expect(!updater.automaticallyChecksForUpdates)
        let item = updater.makeMenuItem()
        #expect(!item.isEnabled)
        #expect(item.title == "Check for Updates…")
        EasyLanguage.$override.withValue("de") { #expect(updater.makeMenuItem().title == "Nach Updates suchen …") }
        #expect(updater.version.display == "1.0.0 (5)")
    }

    @Test func sparkleRunsForTheBundleItWasGiven() async throws {
        let id = "de.sakros.EasyKitTests.Configured"
        let root = FileManager.default.temporaryDirectory.appending(path: "EasyUpdater \(UUID().uuidString)")
        let app = root.appending(path: "Configured.app")
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": id, "CFBundleName": "Configured", "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "1", "CFBundlePackageType": "APPL", "SUEnableAutomaticChecks": false,
            "SUFeedURL": "http://127.0.0.1:9/appcast.xml", "SUPublicEDKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        defer {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        let bundle = try #require(Bundle(url: app))

        let updater = AppUpdater(bundle: bundle)
        #expect(updater.isAvailable)
        let sparkle = try #require(updater.driver as? SparkleDriver)
        #expect(!sparkle.hasStarted, "SPUUpdater.start() is deferred off synchronous init")
        #expect(sparkle.updater.hostBundle.bundleURL.standardizedFileURL == app.standardizedFileURL)
        #expect(!updater.sendsSystemProfile)
        // Automatic checks work even before deferred start fires, and start completes on the next run-loop turn.
        updater.automaticallyChecksForUpdates = true
        #expect(updater.automaticallyChecksForUpdates)
        for _ in 0..<50 where !sparkle.hasStarted { try await Task.sleep(for: .milliseconds(20)) }
        #expect(sparkle.hasStarted, "deferred Sparkle startup runs on the next main run-loop turn")
    }

    @Test func sparkleDelegateHandlesOffMainCallbackSafely() async {
        let delegate = SparkleDelegate()
        let activated = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                #expect(!Thread.isMainThread)
                delegate.bringUpdateAlertToFront(handleShowingUpdate: true, userInitiated: false) {
                    #expect(Thread.isMainThread)
                    continuation.resume(returning: true)
                }
            }
        }
        #expect(activated)
    }

    @Test func theTestHostHasNoFeedSoSparkleStaysOff() {
        let updater = AppUpdater()
        #expect(!updater.isAvailable)
        #expect(!updater.sendsSystemProfile)
    }
}
