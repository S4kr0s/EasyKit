import AppKit
import OSLog
import SwiftUI

public struct DiagnosticsField: Sendable, Hashable {
    public let label: String, value: String
    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

public enum Diagnostics {
    public static let category = "diagnostics"
    public static var logger: Logger { Logger(subsystem: subsystem(for: .current), category: category) }

    public static func report(version: AppVersion = .current, fields: [DiagnosticsField] = [],
                              logWindow: TimeInterval = 15 * 60, maxLogLines: Int = 200) async -> String {
        let sub = subsystem(for: version), sys = SystemInfo.current(), id = Identity.current()
        let lines = await Task.detached(priority: .userInitiated) {
            let since = Date().addingTimeInterval(-logWindow)
            return filter(readLog(since: since), subsystem: sub, since: since, maxLines: maxLogLines)
        }.value
        return render(version: version, system: sys, fields: fields, log: lines, logWindow: logWindow, identity: id)
    }

    @discardableResult @MainActor
    public static func copyToClipboard(version: AppVersion = .current, fields: [DiagnosticsField] = [], pasteboard: NSPasteboard = .general) async -> String {
        let text = await report(version: version, fields: fields); pasteboard.clearContents(); pasteboard.setString(text, forType: .string); return text
    }

    @MainActor public static func menuItem(version: AppVersion = .current, fields: @escaping @MainActor () -> [DiagnosticsField] = { [] }) -> NSMenuItem {
        menuItem(version: version, fields: fields, pasteboard: .general)
    }
    @MainActor static func menuItem(version: AppVersion, fields: @escaping @MainActor () -> [DiagnosticsField],
                                    pasteboard: NSPasteboard, done: (@MainActor (String) -> Void)? = nil) -> NSMenuItem {
        ActionMenuItem(title: L10n.copyDiagnostics.text) {
            let cur = fields(); Task { @MainActor in done?(await copyToClipboard(version: version, fields: cur, pasteboard: pasteboard)) }
        }
    }
    static func subsystem(for version: AppVersion) -> String { version.bundleIdentifier.isEmpty ? "EasyKit" : version.bundleIdentifier }

    static func render(version: AppVersion, system: SystemInfo, fields: [DiagnosticsField], log: [LogLine], logWindow: TimeInterval, identity: Identity) -> String {
        let mins = logWindow.isNaN ? 0 : Int(min(max(logWindow / 60, 0), 1_000_000).rounded())
        let out = [
            version.nameAndVersion, "Bundle: \(version.bundleIdentifier.isEmpty ? "-" : version.bundleIdentifier)", "macOS: \(system.osVersion)",
            "Model: \(system.model) (\(system.chip), \(system.architecture)\(system.translated ? ", Rosetta" : ""))",
            "Memory: \(system.memoryGB) GB", "Languages: \(system.languages), app \(system.appLanguage), region \(system.region)",
        ] + fields.map { "\($0.label): \($0.value)" }
            + ["", "Recent log (last \(mins) min, \(log.count) \(log.count == 1 ? "entry" : "entries")):"] + (log.isEmpty ? ["(none)"] : log.map(\.formatted))
        return redact(out.joined(separator: "\n") + "\n", identity: identity)
    }

    struct LogLine: Sendable, Equatable {
        enum Level: String, Sendable { case debug, info, notice, error, fault }
        enum Value: Sendable, Equatable { case string(String), signed(Int64), unsigned(UInt64), double(Double), data, none }
        struct Component: Sendable, Equatable { var text: String, placeholder: String, value: Value }
        var date: Date, level: Level, subsystem: String, category: String, components: [Component]
        var message: String { components.map { $0.text + Self.render($0) }.joined() }
        var formatted: String { "\(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).dateTimeSeparator(.space))) [\(level.rawValue)] \(message)" }
        private static func render(_ c: Component) -> String {
            guard !c.placeholder.isEmpty else { return "" }
            let lo = (c.placeholder.firstIndex(of: "{").flatMap { o in c.placeholder[o...].firstIndex(of: "}").map { c.placeholder[o...$0] } } ?? "").lowercased()
            guard lo.contains("public"), !lo.contains("private"), !lo.contains("sensitive") else { return "<private>" }
            return switch c.value { case .string(let v): v; case .signed(let v): String(v); case .unsigned(let v): String(v); case .double(let v): String(v); case .data: "<data>"; case .none: "<private>" }
        }
    }

    static func filter(_ lines: [LogLine], subsystem: String, since: Date, maxLines: Int) -> [LogLine] {
        let kept = lines.filter { $0.subsystem == subsystem && $0.category == category && $0.date >= since }.sorted { $0.date < $1.date }
        var budget = max(0, maxLines), newest: [LogLine] = []
        for line in kept.reversed() {
            let n = line.formatted.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
            guard n <= budget else { break }; budget -= n; newest.append(line)
        }
        return newest.reversed()
    }

    static func readLog(since: Date) -> [LogLine] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(at: store.position(date: since)) else { return [] }
        return entries.compactMap { entry in
            guard let log = entry as? OSLogEntryLog else { return nil }
            let lvl: LogLine.Level = switch log.level { case .debug: .debug; case .info: .info; case .error: .error; case .fault: .fault; default: .notice }
            return LogLine(date: log.date, level: lvl, subsystem: log.subsystem, category: log.category, components: log.components.map { c in
                let v: LogLine.Value = switch c.argumentCategory {
                case .string: c.argumentStringValue.map(LogLine.Value.string) ?? .none; case .int64: .signed(c.argumentInt64Value)
                case .uInt64: .unsigned(c.argumentUInt64Value); case .double: .double(c.argumentDoubleValue); case .data: .data; default: .none
                }
                return LogLine.Component(text: c.formatSubstring, placeholder: c.placeholder, value: v)
            })
        }
    }

    struct Identity: Sendable {
        var home: String, userName: String, fullName: String, computerName: String
        static func current() -> Identity { Identity(home: NSHomeDirectory(), userName: NSUserName(), fullName: NSFullUserName(), computerName: Host.current().localizedName ?? "") }
        var names: [String] {
            let tokens = fullName.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 2 }
            return Array(Set([userName, fullName, computerName].filter { !$0.isEmpty } + tokens)).sorted { $0.count > $1.count }
        }
    }

    private static let libFolders = "Application Scripts|Application Support|Caches|CloudStorage|Containers|Cookies|Group Containers|HTTPStorages|LaunchAgents|Logs|Mobile Documents|Preferences|Saved Application State|WebKit"
    private static let compiledPatterns: [(NSRegularExpression, String)] = [
        (#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, "<email>"), (#"/Users/[^/\n]+"#, "/Users/<user>"), (#"/Volumes/[^/\n]+"#, "/Volumes/<volume>"),
        (#"(?<![^\s"'(=:,/])(/private)?/(var/folders|var/tmp|tmp)/[^\n]*"#, "<temp>"), (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<ip>"),
        (#"(?<![\p{L}\p{N}:])(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6}::(?:[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})?|::[0-9A-F]{1,4}(?::[0-9A-F]{1,4}){0,6})(?![\p{L}\p{N}:])"#, "<address>"),
        (#"\b(?:[0-9A-F]{1,4}:){4,7}[0-9A-F]{1,4}\b"#, "<address>"),
        (#"(~|/Users/<user>|/Volumes/<volume>)/Library/("# + libFolders + #")/[^\n]*"#, "$1/Library/$2/<file>"),
        (#"(~|/Users/<user>|/Volumes/<volume>)/(?!Library/[^/\n]+/<file>)[^\n]*"#, "$1/<file>"),
    ].compactMap { p, r in (try? NSRegularExpression(pattern: p, options: .caseInsensitive)).map { ($0, r) } }

    static func redact(_ text: String, identity: Identity) -> String {
        let m = NSMutableString(string: text)
        if identity.home.count > 1, m.range(of: identity.home).location != NSNotFound,
           let rx = try? NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: identity.home) + #"(?![^/\s"'),;:])"#) {
            rx.replaceMatches(in: m, range: NSRange(location: 0, length: m.length), withTemplate: "~")
        }
        for (rx, rep) in compiledPatterns { rx.replaceMatches(in: m, range: NSRange(location: 0, length: m.length), withTemplate: rep) }
        for name in identity.names {
            let rep = name == identity.computerName ? "<computer>" : "<user>"
            guard m.range(of: name, options: .caseInsensitive).location != NSNotFound else { continue }
            let range = NSRange(location: 0, length: m.length)
            if name.count >= 4 { m.replaceOccurrences(of: name, with: rep, options: .caseInsensitive, range: range) }
            else if let rx = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#, options: .caseInsensitive) {
                rx.replaceMatches(in: m, range: range, withTemplate: rep)
            }
        }
        return m as String
    }

    struct SystemInfo: Sendable {
        var osVersion: String, model: String, chip: String, architecture: String, translated: Bool, memoryGB: Int, languages: String, appLanguage: String, region: String
        static func current() -> SystemInfo {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let num = "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")
            #if arch(arm64)
            let arch = "arm64"
            #else
            let arch = "x86_64"
            #endif
            return SystemInfo(
                osVersion: num + (sysctlString("kern.osversion").map { " (\($0))" } ?? ""), model: sysctlString("hw.model") ?? "unknown",
                chip: sysctlString("machdep.cpu.brand_string") ?? "unknown chip", architecture: arch, translated: sysctlInt("sysctl.proc_translated") == 1,
                memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()),
                languages: Locale.preferredLanguages.prefix(3).joined(separator: ", "), appLanguage: EasyLanguage.current, region: Locale.current.region?.identifier ?? "-")
        }
        private static func sysctlString(_ name: String) -> String? {
            var sz = 0; guard sysctlbyname(name, nil, &sz, nil, 0) == 0, sz > 0 else { return nil }
            var buf = [CChar](repeating: 0, count: sz); guard sysctlbyname(name, &buf, &sz, nil, 0) == 0 else { return nil }
            let v = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self); return v.isEmpty ? nil : v
        }
        private static func sysctlInt(_ name: String) -> Int32? { var v: Int32 = 0, sz = MemoryLayout<Int32>.size; return sysctlbyname(name, &v, &sz, nil, 0) == 0 ? v : nil }
    }
}

public struct CopyDiagnosticsButton: View {
    private let version: AppVersion, fields: @MainActor () -> [DiagnosticsField], pasteboard: NSPasteboard
    @State private var copied = false
    public init(version: AppVersion = .current, fields: @escaping @MainActor () -> [DiagnosticsField] = { [] }) { self.init(version: version, fields: fields, pasteboard: .general) }
    init(version: AppVersion, fields: @escaping @MainActor () -> [DiagnosticsField], pasteboard: NSPasteboard) { self.version = version; self.fields = fields; self.pasteboard = pasteboard }
    public var body: some View {
        Button(copied ? L10n.diagnosticsCopied.text : L10n.copyDiagnostics.text, systemImage: copied ? "checkmark" : "doc.on.clipboard") {
            let cur = fields()
            Task { @MainActor in await Diagnostics.copyToClipboard(version: version, fields: cur, pasteboard: pasteboard); copied = true; try? await Task.sleep(for: .seconds(2)); copied = false }
        }.help(L10n.copyDiagnosticsHelp.text)
    }
}
