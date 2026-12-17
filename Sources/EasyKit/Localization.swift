import AppKit

public enum EasyLanguage {
    private static let bundleLanguage = Bundle.main.preferredLocalizations.first ?? "en"
    @TaskLocal package static var override: String?
    public static var current: String { override ?? bundleLanguage }
    public static var isGerman: Bool { current.lowercased().hasPrefix("de") }
}

package struct Phrase: Sendable, Hashable {
    package let en: String, de: String
    package init(en: String, de: String) { self.en = en; self.de = de }
    package var text: String { EasyLanguage.isGerman ? de : en }
    package func callAsFunction(_ arg: String) -> String { text.replacingOccurrences(of: "%@", with: arg) }
}

package enum L10n {
    package static let settings = Phrase(en: "Settings…", de: "Einstellungen …"), settingsHelp = Phrase(en: "Settings… (⌘,)", de: "Einstellungen … (⌘,)")
    package static let quit = Phrase(en: "Quit", de: "Beenden"), quitHelp = Phrase(en: "Quit (⌘Q)", de: "Beenden (⌘Q)")
    package static let open = Phrase(en: "Open %@", de: "%@ öffnen"), on = Phrase(en: "On", de: "Ein"), off = Phrase(en: "Off", de: "Aus")
    package static let turnOn = Phrase(en: "Turn on", de: "Einschalten"), cancel = Phrase(en: "Cancel", de: "Abbrechen")
    package static let history = Phrase(en: "History", de: "Verlauf"), signalLevel = Phrase(en: "Signal level", de: "Signalpegel")
    package static let about = Phrase(en: "About %@", de: "Über %@"), version = Phrase(en: "Version %@", de: "Version %@")
    package static let madeBy = Phrase(en: "Made by Sakros", de: "Entwickelt von Sakros"), support = Phrase(en: "Support", de: "Unterstützen")
    package static let acknowledgements = Phrase(en: "Acknowledgements", de: "Danksagungen"), done = Phrase(en: "Done", de: "Fertig")
    package static let license = Phrase(en: "License: %@", de: "Lizenz: %@"), sourceCode = Phrase(en: "Source Code on GitHub", de: "Quellcode auf GitHub")
    package static let copyDiagnostics = Phrase(en: "Copy Diagnostics", de: "Diagnosedaten kopieren"), diagnosticsCopied = Phrase(en: "Copied", de: "Kopiert")
    package static let copyDiagnosticsHelp = Phrase(en: "Copies system and app details for a bug report. Nothing is sent.",
                                                    de: "Kopiert System- und App-Angaben für einen Fehlerbericht. Es wird nichts gesendet.")
    package static let checkForUpdates = Phrase(en: "Check for Updates…", de: "Nach Updates suchen …")
    package static let automaticUpdates = Phrase(en: "Automatically check for updates", de: "Automatisch nach Updates suchen")
    package static let updatesUnavailable = Phrase(en: "Updates are not set up for this build.", de: "Updates sind für diesen Build nicht eingerichtet.")
    package static let all: [Phrase] = [
        settings, settingsHelp, quit, quitHelp, open, on, off, turnOn, cancel, history, signalLevel, about, version, madeBy,
        support, acknowledgements, done, license, sourceCode, copyDiagnostics, copyDiagnosticsHelp, diagnosticsCopied,
        checkForUpdates, automaticUpdates, updatesUnavailable,
    ]
}

@MainActor package final class ActionMenuItem: NSMenuItem, NSMenuItemValidation {
    private let handler: @MainActor () -> Void, enabledCheck: @MainActor () -> Bool
    package init(title: String, keyEquivalent: String = "", enabled: @escaping @MainActor () -> Bool = { true }, handler: @escaping @MainActor () -> Void) {
        self.handler = handler; self.enabledCheck = enabled
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent); target = self; isEnabled = enabledCheck()
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
    package func refresh() { isEnabled = enabledCheck() }
    package func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { enabledCheck() }
}
