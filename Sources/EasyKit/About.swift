import AppKit
import SwiftUI

/// A tip link in the About window, such as GitHub Sponsors or Ko-fi.
public struct SupportLink: Sendable, Hashable {
    public let title: String
    public let url: URL

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }

    /// `https://github.com/sponsors/<handle>`.
    public static func githubSponsors(_ handle: String) -> SupportLink {
        SupportLink(title: "GitHub Sponsors", url: URL(string: "https://github.com/sponsors/")!.appending(path: handle))
    }

    /// `https://ko-fi.com/<handle>`.
    public static func kofi(_ handle: String) -> SupportLink {
        SupportLink(title: "Ko-fi", url: URL(string: "https://ko-fi.com/")!.appending(path: handle))
    }
}

/// What the About window shows besides the bundle's own name, version and icon.
public struct AboutInfo: Sendable {
    /// The author's website, linked from "Made by Sakros".
    public static let website = URL(string: "https://sakros.de")!

    /// The license name, such as `GPL-3.0`.
    public var license: String
    /// The public repository, linked as "Source Code on GitHub".
    public var repository: URL
    /// Tip links. No Support button appears without them.
    public var support: [SupportLink]
    /// An optional line under the author, such as "Unofficial. Not affiliated with Discord Inc."
    public var disclaimer: String?
    /// Fields for the Copy Diagnostics button.
    public var diagnosticsFields: @MainActor @Sendable () -> [DiagnosticsField]
    public var version: AppVersion
    /// The third-party notices text. Defaults to `THIRD_PARTY_NOTICES.md` from the app's Resources.
    public var notices: String?

    public init(license: String, repository: URL, support: [SupportLink] = [], disclaimer: String? = nil,
                diagnosticsFields: @escaping @MainActor @Sendable () -> [DiagnosticsField] = { [] },
                version: AppVersion = .current, notices: String? = AboutInfo.bundledNotices()) {
        self.license = license
        self.repository = repository
        self.support = support
        self.disclaimer = disclaimer
        self.diagnosticsFields = diagnosticsFields
        self.version = version
        self.notices = notices
    }

    /// `THIRD_PARTY_NOTICES.md` from `bundle`'s Resources, or nil when the file is missing or empty.
    public static func bundledNotices(in bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// How the Support control appears: nothing, one button, or a menu.
    enum SupportStyle: Equatable {
        case none
        case button(SupportLink)
        case menu([SupportLink])
    }

    var supportStyle: SupportStyle {
        switch support.count {
        case 0: .none
        case 1: .button(support[0])
        default: .menu(support)
        }
    }
}

/// The About window's content: icon, name, version (build), "Made by Sakros", Support, Acknowledgements,
/// Copy Diagnostics, license and source link. Use ``AboutWindow`` to show it from an AppKit app.
public struct AboutView: View {
    private let info: AboutInfo
    private let icon: NSImage
    private let openURL: @MainActor (URL) -> Void
    private let pasteboard: NSPasteboard
    @State private var showsNotices: Bool

    public init(_ info: AboutInfo, icon: NSImage? = nil) {
        self.init(info, icon: icon, openURL: { NSWorkspace.shared.open($0) }, pasteboard: .general)
    }

    init(_ info: AboutInfo, icon: NSImage?, openURL: @escaping @MainActor (URL) -> Void, pasteboard: NSPasteboard,
         showsNotices: Bool = false) {
        _showsNotices = State(initialValue: showsNotices)
        self.info = info
        self.icon = icon ?? NSApplication.shared.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
        self.openURL = openURL
        self.pasteboard = pasteboard
    }

    public var body: some View {
        VStack(spacing: T.space3) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 96, height: 96)
                .accessibilityLabel(info.version.name)
            VStack(spacing: T.space1) {
                Text(info.version.name).font(.title2.bold())
                Text(L10n.version(info.version.display)).foregroundStyle(T.inkSecondary).textSelection(.enabled)
            }
            Button(L10n.madeBy.text) { openURL(AboutInfo.website) }.buttonStyle(.link).help(AboutInfo.website.absoluteString)
            if let disclaimer = info.disclaimer {
                Text(disclaimer).font(.caption).foregroundStyle(T.inkSecondary).multilineTextAlignment(.center)
            }
            HStack(spacing: T.space2) {
                switch info.supportStyle {
                case .none: EmptyView()
                case .button(let link):
                    Button(L10n.support.text, systemImage: "heart") { openURL(link.url) }.help(link.title)
                case .menu(let links):
                    Menu(L10n.support.text, systemImage: "heart") {
                        SupportLinkButtons(links: links, openURL: openURL)
                    }.fixedSize()
                }
                if info.notices != nil {
                    Button(L10n.acknowledgements.text) { showsNotices = true }
                }
                CopyDiagnosticsButton(version: info.version, fields: info.diagnosticsFields, pasteboard: pasteboard)
            }
            HStack(spacing: T.space2) {
                Text(L10n.license(info.license))
                Text("·").accessibilityHidden(true)
                Button(L10n.sourceCode.text) { openURL(info.repository) }.buttonStyle(.link).help(info.repository.absoluteString)
            }.font(.caption).foregroundStyle(T.inkSecondary)
        }
        .padding(T.space6).frame(width: 400)
        .background(T.surfaceWindow)
        .sheet(isPresented: $showsNotices) {
            if let notices = info.notices { NoticesSheet(notices: notices) { showsNotices = false } }
        }
    }
}

/// One button per support link: the entries of the Support menu.
struct SupportLinkButtons: View {
    let links: [SupportLink]
    let openURL: @MainActor (URL) -> Void

    var body: some View {
        ForEach(links, id: \.self) { link in Button(link.title) { openURL(link.url) } }
    }
}

/// The bundled third-party notices in a scrollable sheet.
struct NoticesSheet: View {
    let notices: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: T.space3) {
            ScrollView {
                Text(notices).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(T.space2)
            }.background(T.surfaceCard, in: RoundedRectangle(cornerRadius: T.radiusSm))
                .accessibilityIdentifier("EasyKit.About.notices")
                .accessibilityLabel(L10n.acknowledgements.text)
            Button(L10n.done.text, action: close).keyboardShortcut(.defaultAction)
        }
        .padding(T.space4).frame(width: 480, height: 360)
    }
}

/// Shows the About window, reusing one window per app.
@MainActor public enum AboutWindow {
    private static var window: NSWindow?

    /// Shows (or brings forward) the About window. Call it from an "About <App>" menu item or button.
    public static func show(_ info: AboutInfo, icon: NSImage? = nil) {
        let window = makeWindow(info, icon: icon)
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// An "About <App>" item for an `NSMenu`. `info` is built when the item is chosen.
    public static func menuItem(_ info: @escaping @MainActor () -> AboutInfo) -> NSMenuItem {
        ActionMenuItem(title: L10n.about(AppVersion.current.name)) { show(info()) }
    }

    static func makeWindow(_ info: AboutInfo, icon: NSImage?) -> NSWindow {
        let content = NSHostingController(rootView: AboutView(info, icon: icon))
        if let window {
            window.contentViewController = content
            window.title = L10n.about(info.version.name)
            return window
        }
        let window = NSWindow(contentViewController: content)
        window.title = L10n.about(info.version.name)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        return window
    }
}
