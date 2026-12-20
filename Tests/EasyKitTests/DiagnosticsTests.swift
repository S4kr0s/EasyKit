import AppKit
import EasyTestSupport
import Foundation
import os
import Testing
@testable import EasyKit

@Suite @MainActor struct DiagnosticsTests {
    typealias Line = Diagnostics.LogLine
    let version = AppVersion(name: "Demo", version: "2.3.4", build: "99", bundleIdentifier: "de.sakros.Demo")
    let identity = Diagnostics.Identity(home: "/Users/morganlee", userName: "morganlee", fullName: "Morgan Lee",
                                        computerName: "Morgan’s MacBook Pro")
    let system = Diagnostics.SystemInfo(osVersion: "26.1 (25B78)", model: "Mac16,1", chip: "Apple M4",
                                        architecture: "arm64", translated: false, memoryGB: 16,
                                        languages: "de-DE, en-US", appLanguage: "de", region: "DE")

    func line(_ minutesAgo: Double, _ text: String, level: Line.Level = .notice, subsystem: String = "de.sakros.Demo",
              category: String = Diagnostics.category, now: Date) -> Line {
        Line(date: now.addingTimeInterval(-minutesAgo * 60), level: level, subsystem: subsystem, category: category,
             components: [.init(text: text, placeholder: "", value: .none)])
    }

    @Test func rendersTheReport() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let text = Diagnostics.render(version: version, system: system, fields: [DiagnosticsField("Displays", "2")],
                                      log: [line(1, "Switched input", now: now)], logWindow: 900, identity: identity)
        let lines = text.components(separatedBy: "\n")
        #expect(lines[0] == "Demo 2.3.4 (99)")
        #expect(lines.contains("Bundle: de.sakros.Demo"))
        #expect(lines.contains("macOS: 26.1 (25B78)"))
        #expect(lines.contains("Model: Mac16,1 (Apple M4, arm64)"))
        #expect(lines.contains("Memory: 16 GB"))
        #expect(lines.contains("Languages: de-DE, en-US, app de, region DE"))
        #expect(lines.contains("Displays: 2"))
        #expect(lines.contains("Recent log (last 15 min, 1 entry):"))
        #expect(lines.contains { $0.hasSuffix("[notice] Switched input") })
        let empty = Diagnostics.render(version: version, system: system, fields: [], log: [], logWindow: 900, identity: identity)
        #expect(empty.contains("Recent log (last 15 min, 0 entries):\n(none)"))
        // An odd window must not trap when it is turned into whole minutes.
        for (window, shown) in [(Double.infinity, "1000000"), (.nan, "0"), (-60, "0"), (1e300, "1000000")] {
            let odd = Diagnostics.render(version: version, system: system, fields: [], log: [], logWindow: window, identity: identity)
            #expect(odd.contains("Recent log (last \(shown) min, 0 entries):"), "window \(window)")
        }
    }

    @Test func filtersTheLogToTheAppsDiagnostics() {
        let now = Date()
        let lines = [
            line(20, "too old", now: now),
            line(5, "other app", subsystem: "com.example.Other", now: now),
            line(4, "other category", category: "network", now: now),
            line(3, "kept error", level: .error, now: now),
            line(2, "kept fault", level: .fault, now: now),
            line(1, "kept notice", now: now),
        ]
        let kept = Diagnostics.filter(lines.shuffled(), subsystem: "de.sakros.Demo", since: now.addingTimeInterval(-900), maxLines: 10)
        #expect(kept.map(\.message) == ["kept error", "kept fault", "kept notice"])
        let capped = Diagnostics.filter(lines, subsystem: "de.sakros.Demo", since: now.addingTimeInterval(-900), maxLines: 2)
        #expect(capped.map(\.message) == ["kept fault", "kept notice"])
    }

    /// The cap counts printed lines, so multi-line messages can't stretch the excerpt past it.
    @Test func capCountsPrintedLines() {
        let now = Date()
        let lines = (1...5).map { (n: Int) in line(Double(n), "entry \(n)\nsecond line", now: now) }
        let kept = Diagnostics.filter(lines, subsystem: "de.sakros.Demo", since: now.addingTimeInterval(-900), maxLines: 5)
        #expect(kept.map(\.message) == ["entry 2\nsecond line", "entry 1\nsecond line"])
        let printed = kept.map(\.formatted).joined(separator: "\n").split(separator: "\n").count
        #expect(printed == 4)
        // CRLF is one Character in Swift; it still prints as two lines, and so does a lone CR.
        for separator in ["\r\n", "\r", "\u{2028}"] {
            let other = (1...5).map { (n: Int) in line(Double(n), "entry \(n)\(separator)second line", now: now) }
            let capped = Diagnostics.filter(other, subsystem: "de.sakros.Demo", since: now.addingTimeInterval(-900), maxLines: 5)
            #expect(capped.count == 2, "separator \(separator.unicodeScalars.map { $0.value })")
        }
    }

    @Test func rebuildsMessagesWithLogPrivacy() {
        let message = Line(date: .now, level: .info, subsystem: "s", category: "c", components: [
            .init(text: "user ", placeholder: "%s", value: .string("morgan")),
            .init(text: " mode ", placeholder: "%{public}s", value: .string("dark")),
            .init(text: " count ", placeholder: "%ld", value: .signed(3)),
            .init(text: " shown ", placeholder: "%{public}lu", value: .unsigned(5)),
            .init(text: " ratio ", placeholder: "%{public}f", value: .double(0.5)),
            .init(text: " secret ", placeholder: "%{private}ld", value: .signed(42)),
            .init(text: " blob ", placeholder: "%{public}@", value: .data),
            .init(text: " end", placeholder: "", value: .none),
        ]).message
        #expect(message == "user <private> mode dark count <private> shown 5 ratio 0.5 secret <private> blob <data> end")
    }

    /// The real log store hands this process its private values; the excerpt must still hide them.
    @Test func realLoggerKeepsPrivateValuesPrivate() async throws {
        let marker = UUID().uuidString.prefix(8)
        let secret = "secret-\(UUID().uuidString)"
        let start = Date().addingTimeInterval(-1)
        Diagnostics.logger.notice("probe \(marker, privacy: .public) value \(secret) count \(7) shown \(9, privacy: .public)")
        var found: [Line] = []
        for _ in 0..<20 where found.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
            found = Diagnostics.filter(Diagnostics.readLog(since: start), subsystem: Diagnostics.subsystem(for: .current),
                                       since: start, maxLines: 500).filter { $0.message.contains(marker) }
        }
        let message = try #require(found.first).message
        #expect(message == "probe \(marker) value <private> count <private> shown 9")
        let report = await Diagnostics.report(version: .current)
        #expect(report.contains("probe \(marker)"))
        #expect(!report.contains(secret))
    }

    @Test func scrubsPersonalDetails() {
        let raw = """
        Opened /Users/morganlee/Library/Caches/x and /Users/alex/Desktop/My File.txt and /Users/Sam Smith/Desktop/r.txt
        home /Users/Jo Park
        shared /Users/alex/Desktop/Plans.txt
        on Morgan’s MacBook Pro by Morgan Lee (morganlee) mail morgan.lee@example.com
        temp /private/var/folders/ab/cd123/T/file
        disk /Volumes/Morgan Backup/Photos
        file /Users/morganlee/Documents/Jane Smith.pdf
        cloud /Users/morganlee/Library/CloudStorage/Work/Contracts/Kim Ito.pdf
        own /Users/morganlee/Library/Robin Hale/report.txt
        scratch /private/tmp/Avery Quinn.pdf and "/tmp/Taylor Reed/x"
        url file:///private/var/folders/ab/cd/T/Jane%20Smith.pdf
        url file:///tmp/Casey%20Moss.txt
        vartmp /var/tmp/Lena Voss.log
        pvartmp /private/var/tmp/Ola Berg/x
        ip 192.168.1.20 mac 3c:22:fb:12:34:56 ipv6 fe80:0:0:0:1c2b:3a4d:5e6f:7788
        short fe80::1 and ::1 and 2001:db8::8a2e:370:7334 at 10:24:31 in std::string
        """
        let clean = Diagnostics.redact(raw, identity: identity)
        for leak in ["morganlee", "Morgan", "Lee", "alex", "Sam", "Smith", "Jo", "Park", "Jane", "Kim", "Ito", "Robin", "Hale", "report", "Avery", "Quinn", "Taylor", "Reed", "Casey", "Moss", "Lena", "Voss", "Ola", "Berg", "Contracts", "Photos", "Desktop", "example.com", "Backup", "192.168", "3c:22", "fe80", "::1", "2001", "7334", "folders"] {
            #expect(!clean.contains(leak), "\(leak) leaked: \(clean)")
        }
        #expect(clean.contains("~/Library/Caches/<file>") && clean.contains("cloud ~/Library/CloudStorage/<file>"))
        #expect(clean.contains("shared /Users/<user>/<file>") && clean.contains("file ~/<file>") && clean.contains("own ~/<file>"))
        #expect(clean.contains("on <computer>") && clean.contains("scratch <temp>"))
        #expect(clean.contains("url file://<temp>\nurl file://<temp>"), "file URLs of temporary files")
        #expect(clean.contains("vartmp <temp>\npvartmp <temp>"), "/var/tmp survives a reboot but is still temporary")
        #expect(clean.contains("short <address> and <address> and <address> at 10:24:31 in std::string"))
        #expect(clean.contains("<email>") && clean.contains("/Volumes/<volume>") && clean.contains("<temp>") && clean.contains("<ip>"))
    }

    @Test func scrubsShortAccountNames() {
        let jo = Diagnostics.Identity(home: "/Users/jo", userName: "jo", fullName: "Jo Wu", computerName: "Studio")
        let clean = Diagnostics.redact("Signed in as jo (Jo Wu) on Studio, a major joystick fix", identity: jo)
        #expect(clean == "Signed in as <user> (<user>) on <computer>, a major joystick fix")
        let q = Diagnostics.Identity(home: "/Users/q", userName: "q", fullName: "Q A", computerName: "Studio")
        #expect(Diagnostics.redact("Signed in as q, a quick fix", identity: q) == "Signed in as <user>, a quick fix")
        let x = Diagnostics.Identity(home: "/Users/sam", userName: "sam", fullName: "Sam Ito", computerName: "X")
        #expect(Diagnostics.redact("Running on X with Xcode, 1 X", identity: x) == "Running on <computer> with Xcode, 1 <computer>")
    }

    @Test func homeIsReplacedOnlyAsAWholeFolder() {
        let ann = Diagnostics.Identity(home: "/Users/ann", userName: "ann", fullName: "Ann Wu", computerName: "Studio")
        let clean = Diagnostics.redact("mine /Users/ann/Documents/a.txt\nother /Users/annette/Documents/file.txt\nhome /Users/ann",
                                       identity: ann)
        #expect(clean == "mine ~/<file>\nother /Users/<user>/<file>\nhome ~")
    }

    @Test func reportStaysEnglishForTheMaintainer() {
        let english = Diagnostics.render(version: version, system: system, fields: [], log: [], logWindow: 900, identity: identity)
        let german = EasyLanguage.$override.withValue("de") {
            Diagnostics.render(version: version, system: system, fields: [], log: [], logWindow: 900, identity: identity)
        }
        #expect(german == english)
        #expect(german.contains("Recent log (last 15 min, 0 entries):"))
    }

    @Test func reportForThisMacLeaksNothing() async {
        let report = await Diagnostics.report(version: version, fields: [DiagnosticsField("Home", NSHomeDirectory())])
        let me = Diagnostics.Identity.current()
        for leak in [me.home, me.userName, me.fullName, me.computerName].filter({ $0.count >= 3 }) {
            #expect(!report.contains(leak), "report contains \(leak)")
        }
        #expect(report.contains("Home: ~"))
        #expect(report.hasPrefix("Demo 2.3.4 (99)\n"))
    }

    @Test func copyButtonCopiesTheReport() async throws {
        let board = testPasteboard()
        defer { board.releaseGlobally() }
        let window = ClickWindow(CopyDiagnosticsButton(version: version, fields: { [DiagnosticsField("Mode", "C")] },
                                                       pasteboard: board))
        defer { window.close() }
        let copied = { board.string(forType: .string)?.contains("Mode: C") == true }
        let center = CGPoint(x: window.host.bounds.midX, y: window.host.bounds.midY)
        for _ in 0..<3 where !copied() {
            window.click(center)
            // The button copies in a task: give the main actor to it.
            for _ in 0..<50 where !copied() { try await Task.sleep(for: .milliseconds(100)) }
        }
        #expect(copied(), "clicking Copy Diagnostics puts the report on the pasteboard")
        #expect(board.string(forType: .string)?.hasPrefix("Demo 2.3.4 (99)\n") == true)
    }

    @Test func copiesToThePasteboard() async throws {
        let board = testPasteboard()
        defer { board.releaseGlobally() }
        let text = await Diagnostics.copyToClipboard(version: version, fields: [DiagnosticsField("Mode", "A")], pasteboard: board)
        #expect(board.string(forType: .string) == text)
        #expect(text.contains("Mode: A"))

        let menuBoard = testPasteboard()
        defer { menuBoard.releaseGlobally() }
        var calls = 0
        let copied: String = await withCheckedContinuation { done in
            let item = Diagnostics.menuItem(version: version, fields: { calls += 1; return [DiagnosticsField("Mode", "B")] },
                                            pasteboard: menuBoard, done: { done.resume(returning: $0) })
            choose(item)
        }
        #expect(calls == 1)
        #expect(menuBoard.string(forType: .string) == copied)
        #expect(copied.contains("Mode: B"))
    }
}
