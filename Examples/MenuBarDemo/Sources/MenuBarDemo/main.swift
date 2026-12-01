import AppKit
import EasyKit
import EasyUpdater
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let updater = AppUpdater()
    private var settingsWindow: NSWindow?
    private var terminationSignal: DispatchSourceSignal?

    private var about: AboutInfo {
        // Add support: [.githubSponsors("<handle>"), .kofi("<handle>")] once the handles exist.
        AboutInfo(license: "MPL-2.0", repository: URL(string: "https://github.com/S4kr0s/EasyKit")!,
                  diagnosticsFields: { [DiagnosticsField("Updates", self.updater.isAvailable ? "on" : "not set up")] })
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Quit normally on SIGTERM (`kill`), so Sparkle can install a downloaded update as on a menu Quit.
        signal(SIGTERM, SIG_IGN)
        terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminationSignal?.setEventHandler { NSApplication.shared.terminate(nil) }
        terminationSignal?.resume()
        Diagnostics.logger.notice("Launched with \(NSScreen.screens.count, privacy: .public) displays")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "shippingbox", accessibilityDescription: "MenuBarDemo")

        let menu = NSMenu()
        menu.addItem(AboutWindow.menuItem { [unowned self] in about })
        menu.addItem(updater.makeMenuItem())
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(Diagnostics.menuItem(fields: { [DiagnosticsField("Demo", "yes")] }))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        // For Scripts/check-update.sh: `-MenuBarDemoAutomaticChecks NO` sets the Settings toggle, and
        // `-MenuBarDemoCheckNow YES` checks for updates as the menu item does.
        if UserDefaults.standard.object(forKey: "MenuBarDemoAutomaticChecks") != nil {
            updater.automaticallyChecksForUpdates = UserDefaults.standard.bool(forKey: "MenuBarDemoAutomaticChecks")
        }
        if UserDefaults.standard.bool(forKey: "MenuBarDemoCheckNow") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [updater] in updater.checkForUpdates() }
        }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let view = Form {
                Section { UpdateSettings(updater) }
                Section { CopyDiagnosticsButton() }
            }.formStyle(.grouped).frame(width: 420)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Settings"
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApplication.shared.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

// Top-level code runs on the main thread; Swift 5 mode just doesn't know it.
MainActor.assumeIsolated {
    // For Scripts/check-integration.sh: `-MenuBarDemoPrintMenu YES` prints EasyKit's menu titles in the
    // language macOS picks for this app, then quits before anything starts.
    if UserDefaults.standard.bool(forKey: "MenuBarDemoPrintMenu") {
        print(AboutWindow.menuItem { AboutInfo(license: "MPL-2.0", repository: URL(string: "https://github.com/S4kr0s/EasyKit")!) }.title)
        print(Diagnostics.menuItem().title)
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
