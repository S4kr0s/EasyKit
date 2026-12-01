import AppKit
import os

/// The language EasyKit's own strings use: the app's UI language, so an English-only app never shows German
/// EasyKit labels on a German Mac. The same rule as `MetricFormat.appLocale`.
///
/// `Bundle.main.preferredLocalizations` only reports `de` when the app bundle declares German, either with
/// `CFBundleLocalizations` (`en`, `de`) in its Info.plist or with a `de.lproj` folder. Sparkle's own windows
/// follow the same rule.
public enum EasyLanguage {
    /// A language forced for the current task, for tests and previews: `EasyLanguage.$override.withValue("de") { … }`.
    @TaskLocal package static var override: String?

    /// The language code EasyKit components use right now, such as `en` or `de`.
    public static var current: String {
        override ?? Bundle.main.preferredLocalizations.first ?? "en"
    }

    /// Whether EasyKit strings come out in German.
    public static var isGerman: Bool { current.lowercased().hasPrefix("de") }
}

/// One user-visible EasyKit string in every language EasyKit ships.
package struct Phrase: Sendable, Hashable {
    package let en: String
    package let de: String

    package init(en: String, de: String) {
        self.en = en
        self.de = de
    }

    package var text: String { EasyLanguage.isGerman ? de : en }

    /// The phrase with `%@` replaced by `argument`.
    package func callAsFunction(_ argument: String) -> String { text.replacingOccurrences(of: "%@", with: argument) }
}

/// Every user-visible string of the shared components. Code, not a resource bundle: hand-built `.app`
/// bundles have no place for SwiftPM's resource bundle, and `Bundle.module` traps when it is missing.
package enum L10n {
    // Panel
    package static let settings = Phrase(en: "Settings…", de: "Einstellungen …")
    package static let settingsHelp = Phrase(en: "Settings… (⌘,)", de: "Einstellungen … (⌘,)")
    package static let quit = Phrase(en: "Quit", de: "Beenden")
    package static let quitHelp = Phrase(en: "Quit (⌘Q)", de: "Beenden (⌘Q)")
    package static let open = Phrase(en: "Open %@", de: "%@ öffnen")
    // ToggleButton
    package static let on = Phrase(en: "On", de: "Ein")
    package static let off = Phrase(en: "Off", de: "Aus")
    package static let turnOn = Phrase(en: "Turn on", de: "Einschalten")
    package static let cancel = Phrase(en: "Cancel", de: "Abbrechen")
    // Data views
    package static let history = Phrase(en: "History", de: "Verlauf")
    package static let signalLevel = Phrase(en: "Signal level", de: "Signalpegel")
    // About
    package static let about = Phrase(en: "About %@", de: "Über %@")
    package static let version = Phrase(en: "Version %@", de: "Version %@")
    package static let madeBy = Phrase(en: "Made by Sakros", de: "Entwickelt von Sakros")
    package static let support = Phrase(en: "Support", de: "Unterstützen")
    package static let acknowledgements = Phrase(en: "Acknowledgements", de: "Danksagungen")
    package static let done = Phrase(en: "Done", de: "Fertig")
    package static let license = Phrase(en: "License: %@", de: "Lizenz: %@")
    package static let sourceCode = Phrase(en: "Source Code on GitHub", de: "Quellcode auf GitHub")
    // Diagnostics
    package static let copyDiagnostics = Phrase(en: "Copy Diagnostics", de: "Diagnosedaten kopieren")
    package static let copyDiagnosticsHelp = Phrase(
        en: "Copies system and app details for a bug report. Nothing is sent.",
        de: "Kopiert System- und App-Angaben für einen Fehlerbericht. Es wird nichts gesendet.")
    package static let diagnosticsCopied = Phrase(en: "Copied", de: "Kopiert")
    // Updater
    package static let checkForUpdates = Phrase(en: "Check for Updates…", de: "Nach Updates suchen …")
    package static let automaticUpdates = Phrase(en: "Automatically check for updates", de: "Automatisch nach Updates suchen")
    package static let updatesUnavailable = Phrase(en: "Updates are not set up for this build.",
                                                   de: "Updates sind für diesen Build nicht eingerichtet.")

    /// Every phrase, for completeness tests.
    package static let all: [Phrase] = [
        settings, settingsHelp, quit, quitHelp, open, on, off, turnOn, cancel, history, signalLevel, about, version,
        madeBy, support, acknowledgements, done, license, sourceCode, copyDiagnostics,
        copyDiagnosticsHelp, diagnosticsCopied, checkForUpdates, automaticUpdates, updatesUnavailable,
    ]
}

/// An `NSMenuItem` that runs a closure and asks a closure whether it is enabled. It is its own target, so it
/// keeps working in a menu that nobody else retains a target for.
@MainActor package final class ActionMenuItem: NSMenuItem, NSMenuItemValidation {
    private let handler: @MainActor () -> Void
    private let enabledCheck: @MainActor () -> Bool

    package init(title: String, keyEquivalent: String = "", enabled: @escaping @MainActor () -> Bool = { true },
                 handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        self.enabledCheck = enabled
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
        isEnabled = enabledCheck()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func fire() { handler() }

    /// Re-reads the enabled state, for menus with `autoenablesItems` off.
    package func refresh() { isEnabled = enabledCheck() }

    package func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { enabledCheck() }
}
