import AppKit
import OSLog
import SwiftUI

/// One line an app adds to the diagnostics report, such as `Displays: 2` or `Interface: UR44C`.
/// Pass models, counts and states, never names the user chose (a renamed device, a network, a file).
public struct DiagnosticsField: Sendable, Hashable {
    public let label: String
    public let value: String

    public init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

/// "Copy diagnostics": a plain-text report for bug reports with the app version, macOS version, hardware
/// model, memory, languages, the app's own fields and its recent diagnostics log. It is copied, never sent.
///
/// The report is in English whatever the app's language, like the log lines in it: it is read by the maintainer
/// in a GitHub issue, not by the user. The button and menu item that copy it are localized.
///
/// Privacy: the log excerpt holds only entries the app wrote to ``logger`` (category `diagnostics`). Each one is
/// rebuilt from its format string the way `log show` prints it: string and object values stay `<private>`
/// unless the app logged them with `privacy: .public`, and so do numbers. Every line then
/// loses the home folder, the user's account and full name, the computer name, email addresses, volume
/// names, temporary paths, network addresses and every file path under the home folder or a volume (only a standard Library folder it is in, such as Caches, stays).
/// The report holds no host name, serial number or UUID.
public enum Diagnostics {
    /// The log category the excerpt reads.
    public static let category = "diagnostics"

    /// The logger for support-relevant events: `Diagnostics.logger.notice("Switched input to \(index)")`.
    /// Mark only counts, states, error codes and model identifiers `.public`.
    public static var logger: Logger { Logger(subsystem: subsystem(for: .current), category: category) }

    /// The report text. Reading the log store can take a moment, so this runs off the main actor.
    public static func report(version: AppVersion = .current, fields: [DiagnosticsField] = [],
                              logWindow: TimeInterval = 15 * 60, maxLogLines: Int = 200) async -> String {
        let subsystem = subsystem(for: version)
        let system = SystemInfo.current()
        let identity = Identity.current()
        let lines = await Task.detached(priority: .userInitiated) {
            let since = Date().addingTimeInterval(-logWindow)
            return filter(readLog(since: since), subsystem: subsystem, since: since, maxLines: maxLogLines)
        }.value
        return render(version: version, system: system, fields: fields, log: lines, logWindow: logWindow,
                      identity: identity)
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
            Task { @MainActor in
                let text = await copyToClipboard(version: version, fields: current, pasteboard: pasteboard)
                done?(text)
            }
        }
    }

    static func subsystem(for version: AppVersion) -> String {
        version.bundleIdentifier.isEmpty ? "EasyKit" : version.bundleIdentifier
    }

    // MARK: Report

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
        // Clamped, so an infinite, NaN or huge window cannot trap.
        let minutes = logWindow.isNaN ? 0 : Int(min(max(logWindow / 60, 0), 1_000_000).rounded())
        out.append("")
        out.append("Recent log (last \(minutes) min, \(log.count) \(log.count == 1 ? "entry" : "entries")):")
        if log.isEmpty { out.append("(none)") }
        out += log.map(\.formatted)
        return out.map { redact($0, identity: identity) }.joined(separator: "\n") + "\n"
    }

    // MARK: Log

    /// A log entry reduced to what the excerpt needs, so filtering and privacy can be tested without the store.
    struct LogLine: Sendable, Equatable {
        enum Level: String, Sendable { case debug, info, notice, error, fault }
        enum Value: Sendable, Equatable { case string(String), signed(Int64), unsigned(UInt64), double(Double), data, none }
        struct Component: Sendable, Equatable {
            var text: String
            var placeholder: String
            var value: Value
        }

        var date: Date
        var level: Level
        var subsystem: String
        var category: String
        var components: [Component]

        /// The message as `log show` prints it for someone without private data access.
        var message: String {
            components.map { $0.text + Self.render($0) }.joined()
        }

        var formatted: String {
            let time = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)
                .timeSeparator(.colon).dateTimeSeparator(.space))
            return "\(time) [\(level.rawValue)] \(message)"
        }

        private static func render(_ component: Component) -> String {
            let placeholder = component.placeholder
            guard !placeholder.isEmpty else { return "" }
            let flags = placeholder.range(of: #"\{[^}]*\}"#, options: .regularExpression).map { placeholder[$0].lowercased() } ?? ""
            let isPublic = flags.contains("public")
            let isPrivate = flags.contains("private") || flags.contains("sensitive")
            switch component.value {
            case .string(let text): return isPublic && !isPrivate ? text : "<private>"
            case .signed(let number): return isPublic && !isPrivate ? String(number) : "<private>"
            case .unsigned(let number): return isPublic && !isPrivate ? String(number) : "<private>"
            case .double(let number): return isPublic && !isPrivate ? String(number) : "<private>"
            case .data: return isPublic && !isPrivate ? "<data>" : "<private>"
            // An argument the store withheld (Swift `Logger` private strings arrive this way).
            case .none: return "<private>"
            }
        }
    }

    /// Keeps the app's newest diagnostics entries since `since` that print as at most `maxLines` lines
    /// (a message can span several), oldest first.
    static func filter(_ lines: [LogLine], subsystem: String, since: Date, maxLines: Int) -> [LogLine] {
        let kept = lines.filter { $0.subsystem == subsystem && $0.category == category && $0.date >= since }
            .sorted { $0.date < $1.date }
        var budget = max(0, maxLines)
        var newest: [LogLine] = []
        for line in kept.reversed() {
            // Character.isNewline covers LF, CR, CRLF (one Character) and the Unicode line separators.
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
        return entries.compactMap { entry -> LogLine? in
            guard let log = entry as? OSLogEntryLog else { return nil }
            return LogLine(date: log.date, level: level(log.level), subsystem: log.subsystem, category: log.category,
                           components: log.components.map(component))
        }
    }

    private static func level(_ level: OSLogEntryLog.Level) -> LogLine.Level {
        switch level {
        case .debug: .debug
        case .info: .info
        case .error: .error
        case .fault: .fault
        default: .notice
        }
    }

    private static func component(_ component: OSLogMessageComponent) -> LogLine.Component {
        let value: LogLine.Value = switch component.argumentCategory {
        case .string: component.argumentStringValue.map(LogLine.Value.string) ?? .none
        case .int64: .signed(component.argumentInt64Value)
        case .uInt64: .unsigned(component.argumentUInt64Value)
        case .double: .double(component.argumentDoubleValue)
        case .data: .data
        default: .none
        }
        return LogLine.Component(text: component.formatSubstring, placeholder: component.placeholder, value: value)
    }

    // MARK: Privacy

    /// What identifies this user and Mac, removed from every report line.
    struct Identity: Sendable {
        var home: String
        var userName: String
        var fullName: String
        var computerName: String

        static func current() -> Identity {
            Identity(home: NSHomeDirectory(), userName: NSUserName(), fullName: NSFullUserName(),
                     computerName: Host.current().localizedName ?? "")
        }

        /// The names to blank out, longest first, so "Morgan Lee" goes before "Morgan".
        var names: [String] {
            let tokens = fullName.split(whereSeparator: { !$0.isLetter }).map(String.init)
            // The account, full and computer names count at any length ("q", a Mac named "X"); a one-letter
            // initial of the full name would blank every "a" in the log, so name parts need two letters.
            let all = [userName, fullName, computerName].filter { !$0.isEmpty } + tokens.filter { $0.count >= 2 }
            return Array(Set(all)).sorted { $0.count > $1.count }
        }
    }

    /// The Library folders a redacted path may still name; they are the same on every Mac.
    private static let libraryFolders = ["Application Scripts", "Application Support", "Caches", "CloudStorage",
                                         "Containers", "Cookies", "Group Containers", "HTTPStorages", "LaunchAgents",
                                         "Logs", "Mobile Documents", "Preferences", "Saved Application State",
                                         "WebKit"].joined(separator: "|")

    private static let patterns: [(String, String)] = [
        (#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, "<email>"),
        (#"/Users/[^/\n]+"#, "/Users/<user>"),   // account names may contain spaces
        (#"/Volumes/[^/\n]+"#, "/Volumes/<volume>"),
        // Temporary files can be named after people too, so the rest of the line goes with the folder.
        // A "/" before it covers file URLs (file:///private/var/folders/…).
        (#"(?<![^\s"'(=:,/])(/private)?/(var/folders|var/tmp|tmp)/[^\n]*"#, "<temp>"),
        (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<ip>"),
        // Compressed IPv6 ("fe80::1", "::1"); not "std::string" or a time like 10:24:31.
        (#"(?<![\p{L}\p{N}:])(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6}::(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})?|::[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})(?![\p{L}\p{N}:])"#, "<address>"),
        (#"\b(?:[0-9A-F]{1,4}:){4,7}[0-9A-F]{1,4}\b"#, "<address>"),
        // A user's own files can name people ("~/Documents/Jane Smith.pdf", "~/Library/CloudStorage/…"): keep
        // only a standard Library folder a path is in (Caches, Preferences, …) and drop the rest of the path,
        // up to the end of the line. Any other folder name, even directly in Library, goes too.
        (#"(~|/Users/<user>|/Volumes/<volume>)/Library/("# + libraryFolders + #")/[^\n]*"#, "$1/Library/$2/<file>"),
        (#"(~|/Users/<user>|/Volumes/<volume>)/(?!Library/[^/\n]+/<file>)[^\n]*"#, "$1/<file>"),
    ]

    /// Removes the home folder, the user's names, the computer name, email addresses, volume names,
    /// temporary paths and network or hardware addresses from `text`.
    static func redact(_ text: String, identity: Identity) -> String {
        var text = text
        if identity.home.count > 1 {
            // Only the whole home folder: "/Users/ann" must not turn "/Users/annette" into "~ette".
            let home = NSRegularExpression.escapedPattern(for: identity.home) + #"(?![^/\s"'),;:])"#
            text = text.replacingOccurrences(of: home, with: "~", options: .regularExpression)
        }
        for (pattern, replacement) in patterns {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
        }
        for name in identity.names {
            let replacement = name == identity.computerName ? "<computer>" : "<user>"
            if name.count >= 4 {
                text = text.replacingOccurrences(of: name, with: replacement, options: .caseInsensitive)
            } else {
                // Short names such as "jo" only as a whole word, so "major" and "Joystick" stay readable.
                let word = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#
                text = text.replacingOccurrences(of: word, with: replacement, options: [.regularExpression, .caseInsensitive])
            }
        }
        return text
    }

    // MARK: System

    struct SystemInfo: Sendable {
        var osVersion: String
        var model: String
        var chip: String
        var architecture: String
        var translated: Bool
        var memoryGB: Int
        var languages: String
        var appLanguage: String
        var region: String

        static func current() -> SystemInfo {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let number = "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")
            let build = sysctlString("kern.osversion").map { " (\($0))" } ?? ""
            #if arch(arm64)
            let architecture = "arm64"
            #else
            let architecture = "x86_64"
            #endif
            return SystemInfo(
                osVersion: number + build,
                model: sysctlString("hw.model") ?? "unknown",
                chip: sysctlString("machdep.cpu.brand_string") ?? "unknown chip",
                architecture: architecture,
                translated: sysctlInt("sysctl.proc_translated") == 1,
                memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()),
                languages: Locale.preferredLanguages.prefix(3).joined(separator: ", "),
                appLanguage: EasyLanguage.current,
                region: Locale.current.region?.identifier ?? "-")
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
            var value: Int32 = 0
            var size = MemoryLayout<Int32>.size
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
        self.version = version
        self.fields = fields
        self.pasteboard = pasteboard
    }

    public var body: some View {
        Button(copied ? L10n.diagnosticsCopied.text : L10n.copyDiagnostics.text, systemImage: copied ? "checkmark" : "doc.on.clipboard") {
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
