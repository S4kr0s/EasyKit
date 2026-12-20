import AppKit
import os
import SwiftUI

private func staticURL(_ s: String) -> URL { URL(string: s) ?? URL(filePath: "/") }

public struct SupportLink: Sendable, Hashable {
    private static let githubSponsorsBase = staticURL("https://github.com/sponsors/"), kofiBase = staticURL("https://ko-fi.com/")
    public let title: String, url: URL
    public init(title: String, url: URL) { self.title = title; self.url = url }
    public static func githubSponsors(_ handle: String) -> SupportLink { SupportLink(title: "GitHub Sponsors", url: githubSponsorsBase.appending(path: handle)) }
    public static func kofi(_ handle: String) -> SupportLink { SupportLink(title: "Ko-fi", url: kofiBase.appending(path: handle)) }
}

public struct AboutInfo: Sendable {
    public static let website = staticURL("https://sakros.de")
    private enum NoticesStorage: Sendable { case bundledMain, bundledURL(URL?), explicit(String?) }
    private struct CachedNotice: Sendable { let size: Int, modified: Date?, text: String? }
    private static let noticesCache = OSAllocatedUnfairLock(initialState: (entries: [URL: CachedNotice](), reads: 0))

    public var license: String, repository: URL, support: [SupportLink], disclaimer: String?
    public var diagnosticsFields: @MainActor @Sendable () -> [DiagnosticsField], version: AppVersion
    private var noticesStorage: NoticesStorage

    public var notices: String? {
        get { switch noticesStorage { case .explicit(let t): t; case .bundledMain: Self.cachedNotices(at: Self.noticesURL(in: .main)); case .bundledURL(let u): Self.cachedNotices(at: u) } }
        set { noticesStorage = .explicit(newValue) }
    }
    public init(license: String, repository: URL, support: [SupportLink] = [], disclaimer: String? = nil,
                diagnosticsFields: @escaping @MainActor @Sendable () -> [DiagnosticsField] = { [] }, version: AppVersion = .current) {
        self.init(license: license, repository: repository, support: support, disclaimer: disclaimer, diagnosticsFields: diagnosticsFields, version: version, storage: .bundledMain)
    }
    public init(license: String, repository: URL, support: [SupportLink] = [], disclaimer: String? = nil,
                diagnosticsFields: @escaping @MainActor @Sendable () -> [DiagnosticsField] = { [] }, version: AppVersion = .current, notices: String?) {
        self.init(license: license, repository: repository, support: support, disclaimer: disclaimer, diagnosticsFields: diagnosticsFields, version: version, storage: .explicit(notices))
    }
    init(license: String, repository: URL, version: AppVersion, bundledIn bundle: Bundle) {
        self.init(license: license, repository: repository, support: [], disclaimer: nil, diagnosticsFields: { [] }, version: version, storage: .bundledURL(Self.noticesURL(in: bundle)))
    }
    private init(license: String, repository: URL, support: [SupportLink], disclaimer: String?,
                 diagnosticsFields: @escaping @MainActor @Sendable () -> [DiagnosticsField], version: AppVersion, storage: NoticesStorage) {
        self.license = license; self.repository = repository; self.support = support; self.disclaimer = disclaimer
        self.diagnosticsFields = diagnosticsFields; self.version = version; self.noticesStorage = storage
    }

    public static func bundledNotices(in bundle: Bundle = .main) -> String? { cachedNotices(at: noticesURL(in: bundle)) }
    static var noticesDiskReadCount: Int { noticesCache.withLock(\.reads) }
    enum SupportStyle: Equatable { case none, button(SupportLink), menu([SupportLink]) }
    var supportStyle: SupportStyle { support.isEmpty ? .none : (support.count == 1 ? .button(support[0]) : .menu(support)) }
    var hasNotices: Bool {
        switch noticesStorage { case .explicit(let t): t != nil; case .bundledMain: Self.hasNonEmptyFile(at: Self.noticesURL(in: .main)); case .bundledURL(let u): Self.hasNonEmptyFile(at: u) }
    }

    private static func noticesURL(in bundle: Bundle) -> URL? { bundle.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md") }
    private static func hasNonEmptyFile(at url: URL?) -> Bool {
        guard let key = url?.standardizedFileURL else { return false }
        if let cached = noticesCache.withLock({ $0.entries[key] }) { return cached.text != nil }
        return ((try? key.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
    }
    private static func cachedNotices(at url: URL?) -> String? {
        guard let key = url?.standardizedFileURL else { return nil }
        let meta = try? key.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = meta?.fileSize ?? -1, modified = meta?.contentModificationDate
        if let hit = noticesCache.withLock({ s -> String?? in guard let e = s.entries[key], e.size == size, e.modified == modified else { return nil }; return .some(e.text) }) { return hit }
        let text: String? = if let raw = try? String(contentsOf: key, encoding: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { raw } else { nil }
        noticesCache.withLock { s in s.reads += 1; if s.entries.count >= 16 { s.entries.removeAll(keepingCapacity: true) }; s.entries[key] = CachedNotice(size: size, modified: modified, text: text) }
        return text
    }
}

public struct AboutView: View {
    private let info: AboutInfo, icon: NSImage, openURL: @MainActor (URL) -> Void, pasteboard: NSPasteboard
    @State private var showsNotices: Bool
    @State private var loadedNotices: String?

    public init(_ info: AboutInfo, icon: NSImage? = nil) { self.init(info, icon: icon, openURL: { NSWorkspace.shared.open($0) }, pasteboard: .general) }
    init(_ info: AboutInfo, icon: NSImage?, openURL: @escaping @MainActor (URL) -> Void, pasteboard: NSPasteboard, showsNotices: Bool = false) {
        _showsNotices = State(initialValue: showsNotices); self.info = info; self.openURL = openURL; self.pasteboard = pasteboard
        self.icon = icon ?? NSApplication.shared.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }
    public var body: some View {
        VStack(spacing: T.space3) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 96, height: 96).accessibilityLabel(info.version.name)
            VStack(spacing: T.space1) {
                Text(info.version.name).font(.title2.bold())
                Text(L10n.version(info.version.display)).foregroundStyle(T.inkSecondary).textSelection(.enabled)
            }
            Button(L10n.madeBy.text) { openURL(AboutInfo.website) }.buttonStyle(.link).help(AboutInfo.website.absoluteString)
            if let disclaimer = info.disclaimer { Text(disclaimer).font(.caption).foregroundStyle(T.inkSecondary).multilineTextAlignment(.center) }
            HStack(spacing: T.space2) {
                switch info.supportStyle {
                case .none: EmptyView()
                case .button(let link): Button(L10n.support.text, systemImage: "heart") { openURL(link.url) }.help(link.title)
                case .menu(let links): Menu(L10n.support.text, systemImage: "heart") { SupportLinkButtons(links: links, openURL: openURL) }.fixedSize()
                }
                if info.hasNotices { Button(L10n.acknowledgements.text) { if let t = info.notices { loadedNotices = t; showsNotices = true } } }
                CopyDiagnosticsButton(version: info.version, fields: info.diagnosticsFields, pasteboard: pasteboard)
            }
            HStack(spacing: T.space2) {
                Text(L10n.license(info.license)); Text("·").accessibilityHidden(true)
                Button(L10n.sourceCode.text) { openURL(info.repository) }.buttonStyle(.link).help(info.repository.absoluteString)
            }.font(.caption).foregroundStyle(T.inkSecondary)
        }.padding(T.space6).frame(width: 400).background(T.surfaceWindow).sheet(isPresented: $showsNotices) {
            if let notices = loadedNotices ?? info.notices { NoticesSheet(notices: notices) { showsNotices = false } }
        }
    }
}

struct SupportLinkButtons: View {
    let links: [SupportLink], openURL: @MainActor (URL) -> Void
    var body: some View { ForEach(links, id: \.self) { link in Button(link.title) { openURL(link.url) } } }
}

struct NoticesSheet: View {
    let notices: String, close: () -> Void
    var body: some View {
        VStack(alignment: .trailing, spacing: T.space3) {
            ScrollView {
                Text(notices).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(T.space2)
            }.background(T.surfaceCard, in: RoundedRectangle(cornerRadius: T.radiusSm))
                .accessibilityIdentifier("EasyKit.About.notices").accessibilityLabel(L10n.acknowledgements.text)
            Button(L10n.done.text, action: close).keyboardShortcut(.defaultAction)
        }.padding(T.space4).frame(width: 480, height: 360)
    }
}

@MainActor public enum AboutWindow {
    private static var window: NSWindow?
    private static let closeDelegate = CloseDelegate()
    static var currentWindow: NSWindow? { window }
    public static func show(_ info: AboutInfo, icon: NSImage? = nil) { let w = makeWindow(info, icon: icon); NSApplication.shared.activate(); w.makeKeyAndOrderFront(nil) }
    public static func menuItem(_ info: @escaping @MainActor () -> AboutInfo) -> NSMenuItem { ActionMenuItem(title: L10n.about(AppVersion.current.name)) { show(info()) } }
    static func makeWindow(_ info: AboutInfo, icon: NSImage?) -> NSWindow {
        let content = NSHostingController(rootView: AboutView(info, icon: icon)), title = L10n.about(info.version.name)
        if let window { window.contentViewController = content; window.title = title; return window }
        let w = NSWindow(contentViewController: content); w.title = title; w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false; w.delegate = closeDelegate; w.center(); self.window = w; return w
    }
    private final class CloseDelegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ n: Notification) { guard let w = n.object as? NSWindow else { return }; w.contentViewController = nil; w.delegate = nil; if AboutWindow.window === w { AboutWindow.window = nil } }
    }
}
