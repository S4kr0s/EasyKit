import AppKit
import Combine
import EasyKit
import os
@preconcurrency import Sparkle

public struct UpdaterConfiguration: Sendable, Equatable {
    public let feedURL: URL, publicKey: String
    public init?(infoDictionary info: [String: Any]) {
        let feed = (info["SUFeedURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = (info["SUPublicEDKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, let url = URL(string: feed), let scheme = url.scheme?.lowercased(),
              let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty,
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host)) else { return nil }
        feedURL = url; publicKey = key
    }
}

@MainActor protocol UpdaterDriver: AnyObject {
    var canCheckForUpdates: Bool { get }; var automaticallyChecksForUpdates: Bool { get set }; var sendsSystemProfile: Bool { get }
    func checkForUpdates(); func observe(_ change: @escaping @MainActor () -> Void)
}

@MainActor public final class AppUpdater: ObservableObject {
    public let configuration: UpdaterConfiguration?, version: AppVersion
    @Published public private(set) var canCheckForUpdates = false
    let driver: UpdaterDriver?; private var menuItems: [WeakItem] = []

    public convenience init(bundle: Bundle = .main) {
        let cfg = UpdaterConfiguration(infoDictionary: bundle.infoDictionary ?? [:])
        self.init(configuration: cfg, driver: cfg.map { _ in SparkleDriver(bundle: bundle) }, version: AppVersion(bundle: bundle))
    }
    init(configuration: UpdaterConfiguration?, driver: UpdaterDriver?, version: AppVersion) {
        self.configuration = driver == nil ? nil : configuration; self.driver = driver; self.version = version
        driver?.observe { [weak self] in self?.refresh() }; refresh()
    }
    public var isAvailable: Bool { driver != nil }
    public var sendsSystemProfile: Bool { driver?.sendsSystemProfile ?? false }
    public var automaticallyChecksForUpdates: Bool {
        get { driver?.automaticallyChecksForUpdates ?? false }
        set { guard let driver, driver.automaticallyChecksForUpdates != newValue else { return }; objectWillChange.send(); driver.automaticallyChecksForUpdates = newValue }
    }
    public func checkForUpdates() { guard canCheckForUpdates else { return }; NSApplication.shared.activate(); driver?.checkForUpdates() }
    public func makeMenuItem() -> NSMenuItem {
        let item = ActionMenuItem(title: L10n.checkForUpdates.text, enabled: { [weak self] in self?.canCheckForUpdates ?? false }) { [weak self] in self?.checkForUpdates() }
        menuItems.append(WeakItem(item: item)); return item
    }
    private func refresh() {
        let can = driver?.canCheckForUpdates ?? false
        if can != canCheckForUpdates { canCheckForUpdates = can } else { objectWillChange.send() }
        menuItems.removeAll { $0.item == nil }; menuItems.forEach { $0.item?.refresh() }
    }
    private struct WeakItem { weak var item: ActionMenuItem? }
}

@MainActor final class SparkleDriver: UpdaterDriver {
    let delegate: SparkleDelegate, updater: SPUUpdater; private let userDriver: SPUStandardUserDriver
    private var observations: [NSKeyValueObservation] = [], onChange: (@MainActor () -> Void)?
    private(set) var hasStarted = false

    init(bundle: Bundle) {
        let d = SparkleDelegate(), ud = SPUStandardUserDriver(hostBundle: bundle, delegate: d)
        let u = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: ud, delegate: d)
        u.sendsSystemProfile = false; delegate = d; userDriver = ud; updater = u
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.startIfNeeded() } }
    }
    func startIfNeeded() {
        guard !hasStarted else { return }; hasStarted = true
        do { try updater.start() } catch { Logger(subsystem: "de.sakros.EasyKit", category: "updater").error("Sparkle did not start: \(error.localizedDescription, privacy: .public)") }
        onChange?()
    }
    var canCheckForUpdates: Bool { updater.canCheckForUpdates }; var sendsSystemProfile: Bool { updater.sendsSystemProfile }
    var automaticallyChecksForUpdates: Bool { get { updater.automaticallyChecksForUpdates } set { updater.automaticallyChecksForUpdates = newValue } }
    func checkForUpdates() { startIfNeeded(); updater.checkForUpdates() }
    func observe(_ change: @escaping @MainActor () -> Void) {
        onChange = change
        let notify: @Sendable () -> Void = { DispatchQueue.main.async { MainActor.assumeIsolated { change() } } }
        observations = [updater.observe(\.canCheckForUpdates, options: [.new]) { _, _ in notify() },
                        updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { _, _ in notify() }]
    }
}

final class SparkleDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    nonisolated func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }
    nonisolated func feedParameters(for updater: SPUUpdater, sendingSystemProfile sendingProfile: Bool) -> [[String: String]] { [] }
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { true }
    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        bringUpdateAlertToFront(handleShowingUpdate: handleShowingUpdate, userInitiated: state.userInitiated)
    }
    nonisolated func bringUpdateAlertToFront(handleShowingUpdate: Bool, userInitiated: Bool, onActivated: (@MainActor @Sendable () -> Void)? = nil) {
        guard handleShowingUpdate, !userInitiated else { return }
        let run: @MainActor @Sendable () -> Void = {
            NSApplication.shared.activate(); onActivated?()
            DispatchQueue.main.async { MainActor.assumeIsolated {
                for w in NSApplication.shared.windows where w.isVisible {
                    let n = w.windowController.map { NSStringFromClass(type(of: $0)) } ?? ""
                    if n.hasPrefix("SU") || n.hasPrefix("SPU") { w.orderFrontRegardless() }
                }
            } }
        }
        if Thread.isMainThread { MainActor.assumeIsolated(run) } else { DispatchQueue.main.async { MainActor.assumeIsolated(run) } }
    }
}
