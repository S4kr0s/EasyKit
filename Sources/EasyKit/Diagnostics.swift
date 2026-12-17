import AppKit
import OSLog
import SwiftUI

/// One line an app adds to the diagnostics report, such as `Displays: 2` or `Interface: UR44C`.
/// Pass models, counts and states, never names the user chose (a renamed device, a network, a file).
public struct DiagnosticsField: Sendable, Hashable {
    public let label: String
    public let value: String

    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

/// "Copy diagnostics": a plain-text report for bug reports with the app version, macOS version, hardware
/// model, memory, languages, the app's own fields and its recent diagnostics log. It is copied, never sent.
///
/// The report is in English whatever the app's language, like the log lines in it. Every line loses the home
/// folder, user/computer names, email addresses, volume names, temporary paths, network addresses and file paths
/// under the home folder or a volume (only standard Library folders stay).
public enum Diagnostics {
    /// The log category the excerpt reads.
    public static let category = "diagnostics"

    /// The logger for support-relevant events: `Diagnostics.logger.notice("Switched input to \(index)")`.
    /// Mark only counts, states, error codes and model identifiers `.public`.
    public static var logger: Logger { Logger(subsystem: subsystem(for: .current), category: category) }

    /// The report text. Reading the log store can take a moment, so this runs off the main actor.
    public static func report(version: AppVersion = .current, fields: [DiagnosticsField] = [],
                              logWindow: TimeInterval = 15 * 60, maxLogLines: Int = 200) async -> String {
        let subsystem = subsystem(for: version), system = SystemInfo.current(), identity = Identity.current()
        let lines = await Task.detached(priority: .userInitiated) {
            let since = Date().addingTimeInterval(-logWindow)
            return filter(readLog(since: since), subsystem: subsystem, since: since, maxLines: maxLogLines)
        }.value
        return render(version: version, system: system, fields: fields, log: lines, logWindow: logWindow, identity: identity)
    }

    /// Builds the report and puts it on the pasteboard. Returns the copied text.
    @discardableResult @MainActor
    public static func copyToClipboard(version: AppVersion = .current, fields: [DiagnosticsField] = [],
                                       pasteboard: NSPasteboard = .general) async -> String {
        let text = await report(version: version, fields: fields)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return text
    }

    /// A "Copy Diagnostics" item for an `NSMenu`. `fields` is read each time the item is chosen.
    @MainActor
    public static func menuItem(version: AppVersion = .current,
                                fields: @escaping @MainActor () -> [DiagnosticsField] = { [] }) -> NSMenuItem {
        menuItem(version: version, fields: fields, pasteboard: .general)
    }

    @MainActor
    static func menuItem(version: AppVersion, fields: @escaping @MainActor () -> [DiagnosticsField],
                         pasteboard: NSPasteboard, done: (@MainActor (String) -> Void)? = nil) -> NSMenuItem {
        ActionMenuItem(title: L10n.copyDiagnostics.text) {
            let current = fields()
            Task { @MainActor in done?(await copyToClipboard(version: version, fields: current, pasteboard: pasteboard)) }
        }
    }

    static func subsystem(for version: AppVersion) -> String {
        version.bundleIdentifier.isEmpty ? "EasyKit" : version.bundleIdentifier
    }

    static func render(version: AppVersion, system: SystemInfo, fields: [DiagnosticsField], log: [LogLine],
                       logWindow: TimeInterval, identity: Identity) -> String {
        var out = [
            version.nameAndVersion,
            "Bundle: \(version.bundleIdentifier.isEmpty ? "-" : version.bundleIdentifier)",
            "macOS: \(system.osVersion)",
            "Model: \(system.model) (\(system.chip), \(system.architecture)\(system.translated ? ", Rosetta" : ""))",
            "Memory: \(system.memoryGB) GB",
            "Languages: \(system.languages), app \(system.appLanguage), region \(system.region)",
        ]
        out += fields.map { "\($0.label): \($0.value)" }
        let minutes = logWindow.isNaN ? 0 : Int(min(max(logWindow / 60, 0), 1_000_000).rounded())
        out.append("")
        out.append("Recent log (last \(minutes) min, \(log.count) \(log.count == 1 ? "entry" : "entries")):")
        if log.isEmpty { out.append("(none)") }
        out += log.map(\.formatted)
        return redact(out.joined(separator: "\n") + "\n", identity: identity)
    }

    /// A log entry reduced to what the excerpt needs, so filtering and privacy can be tested without the store.
    struct LogLine: Sendable, Equatable {
        enum Level: String, Sendable { case debug, info, notice, error, fault }
        enum Value: Sendable, Equatable { case string(String), signed(Int64), unsigned(UInt64), double(Double), data, none }
        struct Component: Sendable, Equatable { var text: String; var placeholder: String; var value: Value }

        var date: Date, level: Level, subsystem: String, category: String, components: [Component]

        /// The message as `log show` prints it for someone without private data access.
        var message: String { components.map { $0.text + Self.render($0) }.joined() }

        var formatted: String {
            let time = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)
                .timeSeparator(.colon).dateTimeSeparator(.space))
            return "\(time) [\(level.rawValue)] \(message)"
        }

        private static func render(_ component: Component) -> String {
            let p = component.placeholder
            guard !p.isEmpty else { return "" }
            let lower = (p.firstIndex(of: "{").flatMap { o in p[o...].firstIndex(of: "}").map { p[o...$0] } } ?? "").lowercased()
            guard lower.contains("public") && !lower.contains("private") && !lower.contains("sensitive") else { return "<private>" }
            switch component.value {
            case .string(let v): return v
            case .signed(let v): return String(v)
            case .unsigned(let v): return String(v)
            case .double(let v): return String(v)
            case .data: return "<data>"
            case .none: return "<private>"
            }
        }
    }

    /// Keeps the app's newest diagnostics entries since `since` that print as at most `maxLines` lines, oldest first.
    static func filter(_ lines: [LogLine], subsystem: String, since: Date, maxLines: Int) -> [LogLine] {
        let kept = lines.filter { $0.subsystem == subsystem && $0.category == category && $0.date >= since }
            .sorted { $0.date < $1.date }
        var budget = max(0, maxLines), newest: [LogLine] = []
        for line in kept.reversed() {
            let printed = line.formatted.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
            guard printed <= budget else { break }
            budget -= printed
            newest.append(line)
        }
        return newest.reversed()
    }

    /// This process's log entries since `since`. Empty when the store cannot be read.
    static func readLog(since: Date) -> [LogLine] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(at: store.position(date: since)) else { return [] }
        return entries.compactMap { entry in
            guard let log = entry as? OSLogEntryLog else { return nil }
            let lvl: LogLine.Level = switch log.level {
            case .debug: .debug; case .info: .info; case .error: .error; case .fault: .fault; default: .notice
            }
            return LogLine(date: log.date, level: lvl, subsystem: log.subsystem, category: log.category,
                           components: log.components.map { c in
                               let v: LogLine.Value = switch c.argumentCategory {
                               case .string: c.argumentStringValue.map(LogLine.Value.string) ?? .none
                               case .int64: .signed(c.argumentInt64Value)
                               case .uInt64: .unsigned(c.argumentUInt64Value)
                               case .double: .double(c.argumentDoubleValue)
                               case .data: .data
                               default: .none
                               }
                               return LogLine.Component(text: c.formatSubstring, placeholder: c.placeholder, value: v)
                           })
        }
    }

    /// What identifies this user and Mac, removed from every report line.
    struct Identity: Sendable {
        var home: String, userName: String, fullName: String, computerName: String

        static func current() -> Identity {
            Identity(home: NSHomeDirectory(), userName: NSUserName(), fullName: NSFullUserName(),
                     computerName: Host.current().localizedName ?? "")
        }

        /// The names to blank out, longest first, so "Morgan Lee" goes before "Morgan".
        var names: [String] {
            let tokens = fullName.split(whereSeparator: { !$0.isLetter }).map(String.init)
            let all = [userName, fullName, computerName].filter { !$0.isEmpty } + tokens.filter { $0.count >= 2 }
            return Array(Set(all)).sorted { $0.count > $1.count }
        }
    }

    private static let libraryFolders = [
        "Application Scripts", "Application Support", "Caches", "CloudStorage", "Containers", "Cookies",
        "Group Containers", "HTTPStorages", "LaunchAgents", "Logs", "Mobile Documents", "Preferences",
        "Saved Application State", "WebKit",
    ].joined(separator: "|")

    private static let compiledPatterns: [(NSRegularExpression, String)] = [
        (#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, "<email>"),
        (#"/Users/[^/\n]+"#, "/Users/<user>"),
        (#"/Volumes/[^/\n]+"#, "/Volumes/<volume>"),
        (#"(?<![^\s"'(=:,/])(/private)?/(var/folders|var/tmp|tmp)/[^\n]*"#, "<temp>"),
        (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<ip>"),
        (#"(?<![\p{L}\p{N}:])(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6}::(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})?|::[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})(?![\p{L}\p{N}:])"#, "<address>"),
        (#"\b(?:[0-9A-F]{1,4}:){4,7}[0-9A-F]{1,4}\b"#, "<address>"),
        (#"(~|/Users/<user>|/Volumes/<volume>)/Library/("# + libraryFolders + #")/[^\n]*"#, "$1/Library/$2/<file>"),
        (#"(~|/Users/<user>|/Volumes/<volume>)/(?!Library/[^/\n]+/<file>)[^\n]*"#, "$1/<file>"),
    ].compactMap { p, r in (try? NSRegularExpression(pattern: p, options: .caseInsensitive)).map { ($0, r) } }

    /// Removes the home folder, user/computer names, emails, volume names, temp paths and network/MAC addresses.
    static func redact(_ text: String, identity: Identity) -> String {
        let mutable = NSMutableString(string: text)
        if identity.home.count > 1, mutable.range(of: identity.home).location != NSNotFound,
           let regex = try? NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: identity.home) + #"(?![^/\s"'),;:])"#) {
            regex.replaceMatches(in: mutable, range: NSRange(location: 0, length: mutable.length), withTemplate: "~")
        }
        for (regex, replacement) in compiledPatterns {
            regex.replaceMatches(in: mutable, range: NSRange(location: 0, length: mutable.length), withTemplate: replacement)
        }
        for name in identity.names {
            let replacement = name == identity.computerName ? "<computer>" : "<user>"
            guard mutable.range(of: name, options: .caseInsensitive).location != NSNotFound else { continue }
            let range = NSRange(location: 0, length: mutable.length)
            if name.count >= 4 {
                mutable.replaceOccurrences(of: name, with: replacement, options: .caseInsensitive, range: range)
            } else if let regex = try? NSRegularExpression(
                pattern: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#,
                options: .caseInsensitive
            ) {
                regex.replaceMatches(in: mutable, range: range, withTemplate: replacement)
            }
        }
        return mutable as String
    }

    struct SystemInfo: Sendable {
        var osVersion: String, model: String, chip: String, architecture: String, translated: Bool
        var memoryGB: Int, languages: String, appLanguage: String, region: String

        static func current() -> SystemInfo {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let number = "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")
            let build = sysctlString("kern.osversion").map { " (\($0))" } ?? ""
            #if arch(arm64)
            let arch = "arm64"
            #else
            let arch = "x86_64"
            #endif
            return SystemInfo(
                osVersion: number + build, model: sysctlString("hw.model") ?? "unknown",
                chip: sysctlString("machdep.cpu.brand_string") ?? "unknown chip", architecture: arch,
                translated: sysctlInt("sysctl.proc_translated") == 1,
                memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()),
                languages: Locale.preferredLanguages.prefix(3).joined(separator: ", "),
                appLanguage: EasyLanguage.current, region: Locale.current.region?.identifier ?? "-")
        }

        private static func sysctlString(_ name: String) -> String? {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
            let value = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return value.isEmpty ? nil : value
        }

        private static func sysctlInt(_ name: String) -> Int32? {
            var value: Int32 = 0, size = MemoryLayout<Int32>.size
            return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
        }
    }
}

/// A "Copy Diagnostics" button for Settings or About. It shows "Copied" for a moment afterwards.
public struct CopyDiagnosticsButton: View {
    private let version: AppVersion
    private let fields: @MainActor () -> [DiagnosticsField]
    private let pasteboard: NSPasteboard
    @State private var copied = false

    public init(version: AppVersion = .current, fields: @escaping @MainActor () -> [DiagnosticsField] = { [] }) {
        self.init(version: version, fields: fields, pasteboard: .general)
    }

    init(version: AppVersion, fields: @escaping @MainActor () -> [DiagnosticsField], pasteboard: NSPasteboard) {
        self.version = version; self.fields = fields; self.pasteboard = pasteboard
    }

    public var body: some View {
        Button(copied ? L10n.diagnosticsCopied.text : L10n.copyDiagnostics.text,
               systemImage: copied ? "checkmark" : "doc.on.clipboard") {
            let current = fields()
            Task { @MainActor in
                await Diagnostics.copyToClipboard(version: version, fields: current, pasteboard: pasteboard)
                copied = true
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        }.help(L10n.copyDiagnosticsHelp.text)
    }
}
