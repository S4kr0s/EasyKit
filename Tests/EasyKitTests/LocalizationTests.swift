import AppKit
import Foundation
import SwiftUI
import Testing
@testable import EasyKit

@Suite @MainActor struct LocalizationTests {
    @Test func everyPhraseHasGerman() {
        for phrase in L10n.all {
            #expect(!phrase.en.isEmpty && !phrase.de.isEmpty, "\(phrase.en)")
            #expect(phrase.en.contains("%@") == phrase.de.contains("%@"), "\(phrase.en)")
        }
        let translated = L10n.all.filter { $0.en != $0.de }.count
        #expect(translated >= L10n.all.count - 1, "only Version %@ reads the same in both")
    }

    @Test func followsTheOverrideAndDefaultsToTheApp() {
        EasyLanguage.$override.withValue("de") {
            #expect(EasyLanguage.isGerman)
            #expect(L10n.quit.text == "Beenden")
            #expect(L10n.about("EasyMove") == "Über EasyMove")
            #expect(L10n.open("EasyVolume") == "EasyVolume öffnen")
        }
        EasyLanguage.$override.withValue("de-AT") { #expect(EasyLanguage.isGerman) }
        for other in ["en", "fr", "ja", "en-GB"] {
            EasyLanguage.$override.withValue(other) { #expect(L10n.quit.text == "Quit", "\(other)") }
        }
        // The test runner declares no German localization, so it stays English like an English-only app.
        #expect(EasyLanguage.current == (Bundle.main.preferredLocalizations.first ?? "en"))
        #expect(!EasyLanguage.isGerman)
    }

    @Test func menuItemsAreTitledInTheAppLanguage() {
        let version = AppVersion(name: "Demo", version: "1.0", build: "1", bundleIdentifier: "")
        EasyLanguage.$override.withValue("de") {
            #expect(Diagnostics.menuItem(version: version).title == "Diagnosedaten kopieren")
            #expect(AboutWindow.menuItem { AboutInfo(license: "MIT", repository: URL(string: "https://github.com/S4kr0s/Demo")!) }
                .title.hasPrefix("Über "))
        }
        #expect(Diagnostics.menuItem(version: version).title == "Copy Diagnostics")
    }

    /// German must reach the rendered views, not just the string table.
    @Test func germanReachesTheRenderedComponents() {
        let info = AboutInfo(license: "GPL-3.0", repository: URL(string: "https://github.com/S4kr0s/Demo")!,
                             version: AppVersion(name: "Demo", version: "1.0", build: "1", bundleIdentifier: ""),
                             notices: "Sparkle")
        func both<V: View>(_ name: String, _ view: () -> V) {
            let en = EasyLanguage.$override.withValue("en") { Rendered.bitmap(view()) }
            let de = EasyLanguage.$override.withValue("de") { Rendered.bitmap(view()) }
            #expect(Rendered.hasContent(en), "\(name) drew nothing")
            #expect(Rendered.difference(en, de) > 0.0005, "\(name) looks the same in German")
        }
        both("About") { AboutView(info, icon: NSImage(size: CGSize(width: 16, height: 16))) }
        both("CopyDiagnosticsButton") { CopyDiagnosticsButton(version: info.version) }
        both("Panel") { Panel("Demo", open: {}, settings: {}, quit: {}, hostBacked: true) { Text("1") } }
    }

    /// Labels that only VoiceOver reads. SwiftUI builds no accessibility tree for an in-process test
    /// (that needs an Accessibility grant), so the views read them from these properties.
    @Test func accessibilityLabelsAreGerman() {
        let english = [ToggleButton.stateName(true), ToggleButton.stateName(false), ToggleButton.confirmTitle,
                       ToggleButton.cancelTitle, Sparkline.accessibilityName, Meter.accessibilityName]
        let german = EasyLanguage.$override.withValue("de") {
            [ToggleButton.stateName(true), ToggleButton.stateName(false), ToggleButton.confirmTitle,
             ToggleButton.cancelTitle, Sparkline.accessibilityName, Meter.accessibilityName]
        }
        let phrases = [L10n.on, L10n.off, L10n.turnOn, L10n.cancel, L10n.history, L10n.signalLevel]
        #expect(english == phrases.map(\.en))
        #expect(german == phrases.map(\.de))
    }

    /// A backstop: user-visible strings in the components go through `L10n`, never a bare English literal.
    @Test func componentsHaveNoHardCodedLabels() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardized
        let files = try FileManager.default.subpathsOfDirectory(atPath: sources.path)
            .filter { $0.hasSuffix(".swift") && !$0.hasSuffix("Previews.swift") && !$0.hasSuffix("Localization.swift") }
        #expect(files.count >= 10)
        let ui = try NSRegularExpression(pattern:
            #"(Text|Button|Label|Toggle|Menu|Picker|\.help|accessibilityLabel|accessibilityValue|title:)\(?\s*"[^"\\]*[A-Za-z]{2}"#)
        var found: [String] = []
        for file in files {
            let text = try String(contentsOf: sources.appending(path: file), encoding: .utf8)
            for (n, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//") else { continue }
                // Brand names stay as they are in every language.
                let brands = ["title: \"GitHub Sponsors\"", "title: \"Ko-fi\""]
                guard !brands.contains(where: code.contains) else { continue }
                if ui.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil { found.append("\(file):\(n + 1)") }
            }
        }
        #expect(found.isEmpty, "\(found)")
    }

}
