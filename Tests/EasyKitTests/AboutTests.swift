import AppKit
import EasyTestSupport
import Foundation
import SwiftUI
import Testing
@testable import EasyKit

@Suite(.serialized) @MainActor struct AboutTests {
    let repo = URL(string: "https://github.com/S4kr0s/EasyMove")!
    let version = AppVersion(name: "EasyMove", version: "1.0.0", build: "12", bundleIdentifier: "de.sakros.EasyMove")

    @Test func supportLinks() {
        #expect(SupportLink.githubSponsors("someone").url.absoluteString == "https://github.com/sponsors/someone")
        #expect(SupportLink.kofi("someone").url.absoluteString == "https://ko-fi.com/someone")
        #expect(AboutInfo(license: "MIT", repository: repo, version: version, notices: nil).supportStyle == .none)
        let one = SupportLink.kofi("a")
        #expect(AboutInfo(license: "MIT", repository: repo, support: [one], version: version).supportStyle == .button(one))
        let two = [one, .githubSponsors("a")]
        #expect(AboutInfo(license: "MIT", repository: repo, support: two, version: version).supportStyle == .menu(two))
        #expect(AboutInfo.website.absoluteString == "https://sakros.de")
    }

    @Test func readsBundledNotices() throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let dir = FileManager.default.temporaryDirectory.appending(path: "About \(UUID().uuidString)/Notice App.app")
        let resources = dir.appending(path: "Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.notices.\(UUID().uuidString)",
                                                              "CFBundlePackageType": "APPL"], format: .xml, options: 0)
            .write(to: dir.appending(path: "Contents/Info.plist"))
        #expect(AboutInfo.bundledNotices(in: try #require(Bundle(url: dir))) == nil)
        // Bundle caches its folder listing, so the copy with notices is a second app.
        let other = dir.deletingLastPathComponent().appending(path: "With Notices.app")
        try FileManager.default.copyItem(at: dir, to: other)
        try FileManager.default.copyItem(at: fixtures.appending(path: "THIRD_PARTY_NOTICES.md"),
                                         to: other.appending(path: "Contents/Resources/THIRD_PARTY_NOTICES.md"))
        #expect(AboutInfo.bundledNotices(in: try #require(Bundle(url: other)))?.contains("Sparkle") == true)
    }

    @Test func rendersNameVersionAndNotices() {
        let icon = NSImage(size: CGSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.systemRed.setFill(); rect.fill(); return true
        }
        func render(_ info: AboutInfo) -> NSBitmapImageRep { Rendered.bitmap(AboutView(info, icon: icon)) }
        let plain = render(AboutInfo(license: "GPL-3.0", repository: repo, version: version, notices: nil))
        #expect(Rendered.hasContent(plain))
        let newer = render(AboutInfo(license: "GPL-3.0", repository: repo,
                                     version: AppVersion(name: "EasyMove", version: "1.0.1", build: "13", bundleIdentifier: ""), notices: nil))
        #expect(Rendered.difference(plain, newer) > 0.0002, "the version is drawn")
        let renamed = render(AboutInfo(license: "GPL-3.0", repository: repo,
                                       version: AppVersion(name: "EasyMoveWWW", version: version.version, build: version.build,
                                                           bundleIdentifier: ""), notices: nil))
        #expect(Rendered.difference(plain, renamed) > 0.0002, "the app name is drawn")
        let withNotices = render(AboutInfo(license: "GPL-3.0", repository: repo, version: version, notices: "Sparkle MIT"))
        #expect(Rendered.difference(plain, withNotices) > 0.0005, "an Acknowledgements button appears")
        let withSupport = render(AboutInfo(license: "GPL-3.0", repository: repo, support: [.kofi("a")], version: version, notices: nil))
        #expect(Rendered.difference(plain, withSupport) > 0.0005, "a Support button appears")
    }

    @Test func acknowledgementsOpenTheNoticesInASheet() throws {
        let info = AboutInfo(license: "MIT", repository: repo, version: version, notices: "Sparkle MIT License")
        let window = ClickWindow(AboutView(info, icon: nil, openURL: { _ in }, pasteboard: testPasteboard()))
        defer { window.close() }
        let size = window.host.fittingSize
        let button = window.click(xs: stride(from: 20, to: Int(window.host.frame.width), by: 40),
                                  ys: stride(from: 10, to: Int(window.host.frame.height), by: 10)) {
            window.wait(seconds: 0.15) { window.window.attachedSheet != nil }
            return window.window.attachedSheet != nil
        }
        let opened = try #require(button, "clicking Acknowledgements opens a sheet")
        let sheet = try #require(window.window.attachedSheet)
        #expect(window.host.fittingSize == size, "the About window keeps its size")
        #expect(sheet.frame.height >= 300, "the notices sheet is tall enough to read")
        let shown = try #require(Self.snapshot(sheet))

        // The same click with other notices draws another sheet, so the sheet shows the app's text.
        let other = AboutInfo(license: "MIT", repository: repo, version: version,
                              notices: "Other Component\nApache License 2.0\nCopyright Someone Else")
        let second = ClickWindow(AboutView(other, icon: nil, openURL: { _ in }, pasteboard: testPasteboard()))
        defer { second.close() }
        second.click(opened)
        second.wait { second.window.attachedSheet != nil }
        let otherSheet = try #require(second.window.attachedSheet, "the same click opens the other sheet")
        #expect(try #require(Self.snapshot(otherSheet)) != shown, "the sheet draws the notices it was given")

        // Done sits at the bottom right.
        let done = window.click(xs: stride(from: Int(sheet.frame.width) - 10, to: 0, by: -20),
                                ys: stride(from: 6, to: 80, by: 6), in: sheet) {
            window.wait(seconds: 0.15) { window.window.attachedSheet == nil }
            return window.window.attachedSheet == nil
        }
        #expect(done != nil, "Done closes the sheet")
        let none = AboutInfo(license: "MIT", repository: repo, version: version, notices: nil)
        let bare = ClickWindow(AboutView(none, icon: nil, openURL: { _ in }, pasteboard: testPasteboard()))
        defer { bare.close() }
        #expect(bare.click(xs: stride(from: 20, to: Int(bare.host.frame.width), by: 40),
                           ys: stride(from: 10, to: Int(bare.host.frame.height), by: 10)) { bare.window.attachedSheet != nil } == nil,
                "no Acknowledgements without notices")
    }

    private static func snapshot(_ sheet: NSWindow) -> Data? {
        guard let view = sheet.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.tiffRepresentation
    }

    @Test func linksOpenWhenClicked() {
        let support = URL(string: "https://ko-fi.com/demo")!
        let info = AboutInfo(license: "MIT", repository: repo, support: [SupportLink(title: "Ko-fi", url: support)],
                             version: version, notices: nil)
        var opened: [URL] = []
        let window = ClickWindow(AboutView(info, icon: nil, openURL: { opened.append($0) }, pasteboard: testPasteboard()))
        defer { window.close() }
        let wanted: Set<URL> = [AboutInfo.website, repo, support]
        _ = window.click(xs: stride(from: 10, to: Int(window.host.frame.width), by: 20),
                         ys: stride(from: 6, to: Int(window.host.frame.height), by: 6)) { wanted.isSubset(of: Set(opened)) }
        #expect(Set(opened) == wanted, "made by, repository and Support each open their link: \(opened)")
    }

    /// With two support links the Support button is a menu of `SupportLinkButtons`; each entry opens its own
    /// link. AppKit's menu tracking can't run in a test, so the entries are clicked as buttons.
    @Test func supportMenuEntriesOpenTheirLinks() throws {
        let links = [SupportLink.githubSponsors("demo"), SupportLink.kofi("demo")]
        var opened: [URL] = []
        let window = ClickWindow(VStack(spacing: 12) { SupportLinkButtons(links: links, openURL: { opened.append($0) }) }
            .padding(12))
        defer { window.close() }
        var seen: [URL] = []
        _ = window.click(xs: stride(from: 10, to: Int(window.host.frame.width), by: 10),
                         ys: stride(from: 4, to: Int(window.host.frame.height), by: 4)) {
            for url in opened where !seen.contains(url) { seen.append(url) }
            return seen.count == links.count
        }
        #expect(Set(opened) == Set(links.map(\.url)), "each entry opens its link: \(opened)")
        let menu = AboutInfo(license: "MIT", repository: repo, support: links, version: version, notices: nil)
        #expect(menu.supportStyle == .menu(links))
    }

    @Test func reusesOneWindow() {
        let info = AboutInfo(license: "MIT", repository: repo, version: version, notices: nil)
        let first = AboutWindow.makeWindow(info, icon: nil)
        let second = AboutWindow.makeWindow(info, icon: nil)
        #expect(first === second)
        #expect(first.title == L10n.about("EasyMove"))
        #expect(first.styleMask.contains(.closable))
        let renamed = AppVersion(name: "EasyVolume", version: "2.0.0", build: "7", bundleIdentifier: "de.sakros.EasyVolume")
        let third = AboutWindow.makeWindow(AboutInfo(license: "MIT", repository: repo, version: renamed, notices: nil), icon: nil)
        #expect(third === first)
        #expect(third.title == L10n.about("EasyVolume"))
        first.close()
        #expect(AboutWindow.currentWindow == nil, "closing drops the static window reference")
        #expect(first.contentViewController == nil, "closing releases the hosting controller")
        let reopened = AboutWindow.makeWindow(info, icon: nil)
        #expect(reopened !== first, "opening again builds a fresh window")
        reopened.close()
    }

    @Test func loadsBundledNoticesLazilyAndCachesDiskReads() throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let root = FileManager.default.temporaryDirectory.appending(path: "LazyNotices \(UUID().uuidString)")
        let app = root.appending(path: "Lazy.app")
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/Resources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.lazy.\(UUID().uuidString)",
                                                              "CFBundlePackageType": "APPL"], format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        try FileManager.default.copyItem(at: fixtures.appending(path: "THIRD_PARTY_NOTICES.md"),
                                         to: app.appending(path: "Contents/Resources/THIRD_PARTY_NOTICES.md"))
        let bundle = try #require(Bundle(url: app))

        let readsBefore = AboutInfo.noticesDiskReadCount
        let info = AboutInfo(license: "MIT", repository: repo, version: version, bundledIn: bundle)
        #expect(AboutInfo.noticesDiskReadCount == readsBefore, "init never reads THIRD_PARTY_NOTICES.md")
        #expect(info.hasNotices, "Acknowledgements presence check uses metadata without reading contents")
        #expect(AboutInfo.noticesDiskReadCount == readsBefore)
        #expect(info.notices?.contains("Sparkle") == true)
        #expect(AboutInfo.noticesDiskReadCount == readsBefore + 1, "first open reads disk once")
        #expect(info.notices?.contains("Sparkle") == true)
        #expect(AboutInfo.noticesDiskReadCount == readsBefore + 1, "subsequent opens use cached text")
    }
}
