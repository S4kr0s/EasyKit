import AppKit
import Combine
import EasyKit
import os
@preconcurrency import Sparkle

/// Where updates come from, read from the app's Info.plist: `SUFeedURL` (the appcast) and `SUPublicEDKey`
/// (the EdDSA public key Sparkle verifies every update with). Both are required.
public struct UpdaterConfiguration: Sendable, Equatable {
    public let feedURL: URL
    public let publicKey: String

    /// Nil unless both keys are present. The feed must be `https`; plain `http` is accepted only for a
    /// loopback host (`127.0.0.1`, `localhost`, `::1`), for local update tests.
    public init?(infoDictionary info: [String: Any]) {
        let feed = (info["SUFeedURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = (info["SUPublicEDKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, let url = URL(string: feed), let scheme = url.scheme?.lowercased(),
              let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return nil }
        guard scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host)) else { return nil }
        feedURL = url; publicKey = key
    }
}

/// The part of Sparkle that `AppUpdater` drives; a fake stands in for it in tests.
@MainActor protocol UpdaterDriver: AnyObject {
    var canCheckForUpdates: Bool { get }
    var automaticallyChecksForUpdates: Bool { get set }
    var sendsSystemProfile: Bool { get }
    func checkForUpdates()
    func observe(_ change: @escaping @MainActor () -> Void)
}

/// Sparkle 2 for an Easy app: a "Check for Updates…" menu item, the automatic-check setting and the update
/// alerts. Starts Sparkle only when the Info.plist has both `SUFeedURL` and `SUPublicEDKey`, never sends a
/// system profile, and defers `SPUUpdater.start()` to the next run-loop turn so app launch stays fast.
@MainActor public final class AppUpdater: ObservableObject {
    /// Nil when this build has no update configuration.
    public let configuration: UpdaterConfiguration?
    /// The version shown in ``UpdateSettings``.
    public let version: AppVersion
    /// Whether a check can start now (false while one runs, or without a configuration).
    @Published public private(set) var canCheckForUpdates = false

    let driver: UpdaterDriver?
    private var menuItems: [WeakItem] = []

    public convenience init(bundle: Bundle = .main) {
        let configuration = UpdaterConfiguration(infoDictionary: bundle.infoDictionary ?? [:])
        self.init(configuration: configuration, driver: configuration.map { _ in SparkleDriver(bundle: bundle) },
                  version: AppVersion(bundle: bundle))
    }

    init(configuration: UpdaterConfiguration?, driver: UpdaterDriver?, version: AppVersion) {
        self.configuration = driver == nil ? nil : configuration
        self.driver = driver; self.version = version
        driver?.observe { [weak self] in self?.refresh() }
        refresh()
    }

    /// Whether updates are set up for this build.
    public var isAvailable: Bool { driver != nil }

    /// Sparkle's "automatically check for updates" setting.
    public var automaticallyChecksForUpdates: Bool {
        get { driver?.automaticallyChecksForUpdates ?? false }
        set {
            guard let driver, driver.automaticallyChecksForUpdates != newValue else { return }
            objectWillChange.send()
            driver.automaticallyChecksForUpdates = newValue
        }
    }

    /// Whether Sparkle would send a system profile with update checks. Always false.
    public var sendsSystemProfile: Bool { driver?.sendsSystemProfile ?? false }

    /// Starts a user-initiated check, with Sparkle's progress and result windows.
    public func checkForUpdates() {
        guard canCheckForUpdates else { return }
        NSApplication.shared.activate()
        driver?.checkForUpdates()
    }

    /// A "Check for Updates…" item for the app's menu; disabled while it cannot check.
    public func makeMenuItem() -> NSMenuItem {
        let item = ActionMenuItem(title: L10n.checkForUpdates.text, enabled: { [weak self] in self?.canCheckForUpdates ?? false }) {
            [weak self] in self?.checkForUpdates()
        }
        menuItems.append(WeakItem(item: item))
        return item
    }

    private func refresh() {
        let can = driver?.canCheckForUpdates ?? false
        if can != canCheckForUpdates { canCheckForUpdates = can } else { objectWillChange.send() }
        menuItems.removeAll { $0.item == nil }
        menuItems.forEach { $0.item?.refresh() }
    }

    private struct WeakItem { weak var item: ActionMenuItem? }
}

/// Sparkle's standard updater with system profiling off and scheduled update alerts brought to the front.
@MainActor final class SparkleDriver: UpdaterDriver {
    let delegate: SparkleDelegate
    private let userDriver: SPUStandardUserDriver
    let updater: SPUUpdater
    private var observations: [NSKeyValueObservation] = []
    private var onChange: (@MainActor () -> Void)?
    private(set) var hasStarted = false

    init(bundle: Bundle) {
        let delegate = SparkleDelegate()
        let userDriver = SPUStandardUserDriver(hostBundle: bundle, delegate: delegate)
        let updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: userDriver, delegate: delegate)
        updater.sendsSystemProfile = false
        self.delegate = delegate; self.userDriver = userDriver; self.updater = updater
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.startIfNeeded() } }
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        do { try updater.start() } catch {
            // The menu item stays disabled; a broken build should not greet the user with an alert.
            Logger(subsystem: "de.sakros.EasyKit", category: "updater")
                .error("Sparkle did not start: \(error.localizedDescription, privacy: .public)")
        }
        onChange?()
    }

    var canCheckForUpdates: Bool { updater.canCheckForUpdates }
    var sendsSystemProfile: Bool { updater.sendsSystemProfile }
    var automaticallyChecksForUpdates: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() { startIfNeeded(); updater.checkForUpdates() }

    func observe(_ change: @escaping @MainActor () -> Void) {
        onChange = change
        let notify: @Sendable () -> Void = { DispatchQueue.main.async { MainActor.assumeIsolated { change() } } }
        observations = [
            updater.observe(\.canCheckForUpdates, options: [.new]) { _, _ in notify() },
            updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { _, _ in notify() },
        ]
    }
}

/// Non-isolated Sparkle delegate kept separate so `SparkleDriver` holds non-optional constants with zero IUOs.
final class SparkleDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    nonisolated func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }
    nonisolated func feedParameters(for updater: SPUUpdater, sendingSystemProfile sendingProfile: Bool) -> [[String: String]] { [] }
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                               state: SPUUserUpdateState) {
        bringUpdateAlertToFront(handleShowingUpdate: handleShowingUpdate, userInitiated: state.userInitiated)
    }

    nonisolated func bringUpdateAlertToFront(handleShowingUpdate: Bool, userInitiated: Bool,
                                             onActivated: (@MainActor @Sendable () -> Void)? = nil) {
        guard handleShowingUpdate, !userInitiated else { return }
        let bringToFront: @MainActor @Sendable () -> Void = {
            NSApplication.shared.activate()
            onActivated?()
            // Since macOS 14 a background app may not take focus, so order Sparkle's window to the front once it exists.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for window in NSApplication.shared.windows where window.isVisible && Self.isSparkleWindow(window) {
                        window.orderFrontRegardless()
                    }
                }
            }
        }
        if Thread.isMainThread { MainActor.assumeIsolated(bringToFront) }
        else { DispatchQueue.main.async { MainActor.assumeIsolated(bringToFront) } }
    }

    @MainActor private static func isSparkleWindow(_ window: NSWindow) -> Bool {
        guard let controller = window.windowController else { return false }
        let name = NSStringFromClass(type(of: controller))
        return name.hasPrefix("SU") || name.hasPrefix("SPU")
    }
}
