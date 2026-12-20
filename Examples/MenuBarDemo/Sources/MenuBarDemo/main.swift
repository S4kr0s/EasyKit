import AppKit
import EasyKit
import EasyUpdater
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!, settingsWindow: NSWindow?, terminationSignal: DispatchSourceSignal?
    private let updater = AppUpdater()
    private static let repo = URL(string: "https://github.com/S4kr0s/EasyKit")!

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGTERM, SIG_IGN)
        terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminationSignal?.setEventHandler { NSApplication.shared.terminate(nil) }; terminationSignal?.resume()
        Diagnostics.logger.notice("Launched with \(NSScreen.screens.count, privacy: .public) displays")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "shippingbox", accessibilityDescription: "MenuBarDemo")
        let menu = NSMenu()
        [AboutWindow.menuItem { [unowned self] in AboutInfo(license: "MPL-2.0", repository: Self.repo, diagnosticsFields: { [DiagnosticsField("Updates", self.updater.isAvailable ? "on" : "not set up")] }) },
         updater.makeMenuItem(), .separator(),
         NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ","),
         Diagnostics.menuItem(fields: { [DiagnosticsField("Demo", "yes")] }), .separator(),
         NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")].forEach(menu.addItem)
        statusItem.menu = menu
        let defs = UserDefaults.standard
        if defs.object(forKey: "MenuBarDemoAutomaticChecks") != nil { updater.automaticallyChecksForUpdates = defs.bool(forKey: "MenuBarDemoAutomaticChecks") }
        if defs.bool(forKey: "MenuBarDemoCheckNow") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [updater] in updater.checkForUpdates() } }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: Form { Section { UpdateSettings(updater) }; Section { CopyDiagnosticsButton() } }.formStyle(.grouped).frame(width: 420)))
            w.title = "Settings"; w.isReleasedWhenClosed = false; settingsWindow = w
        }
        NSApplication.shared.activate(); settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

MainActor.assumeIsolated {
    if UserDefaults.standard.bool(forKey: "MenuBarDemoPrintMenu") {
        print(AboutWindow.menuItem { AboutInfo(license: "MPL-2.0", repository: URL(string: "https://github.com/S4kr0s/EasyKit")!) }.title)
        print(Diagnostics.menuItem().title); exit(0)
    }
    let app = NSApplication.shared, delegate = AppDelegate()
    app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
}
