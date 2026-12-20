import Foundation
import Testing
import EasyKit

@Test @MainActor func migratesOnceAndRecoversFromPartialMove() throws {
    let id = UUID().uuidString
    let old = "test.legacy.\(id)"
    let new = "test.new.\(id)"
    let defaults = UserDefaults.standard
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent(id)
    defer {
        defaults.removePersistentDomain(forName: old)
        defaults.removePersistentDomain(forName: new)
        try? fm.removeItem(at: base)
    }
    defaults.setPersistentDomain(["existing": 1, "copied": 3, "EasyKit.migrated": true], forName: old)
    defaults.setPersistentDomain(["existing": 2], forName: new)
    let moves = ["Support", "Caches"].map {
        LegacyMigration.Folder(from: base.appendingPathComponent("old/" + $0),
                               to: base.appendingPathComponent("new/" + $0))
    }
    for move in moves {
        try fm.createDirectory(at: move.old, withIntermediateDirectories: true)
        try Data("history".utf8).write(to: move.old.appendingPathComponent("db"))
    }
    try fm.createDirectory(at: moves[1].new, withIntermediateDirectories: true)
    var events: [String] = []
    var enabled = true
    let login = LegacyMigration.LoginItem(oldIsEnabled: { enabled }, registerNew: { events.append("register") },
                                           unregisterOld: { enabled = false; events.append("unregister") })
    func launch() throws -> Bool {
        try LegacyMigration.run(oldDomain: old, newDomain: new, folders: moves, loginItem: login,
                                checkPermissions: { events.append("permissions") }, observe: { events.append($0) })
    }
    #expect(throws: (any Error).self) { try launch() }
    #expect(defaults.persistentDomain(forName: new)?["EasyKit.migrated"] == nil)
    #expect(fm.fileExists(atPath: moves[1].old.path))
    try fm.removeItem(at: moves[1].new)
    #expect(try launch())
    #expect(defaults.persistentDomain(forName: new)?["existing"] as? Int == 2)
    #expect(defaults.persistentDomain(forName: new)?["copied"] as? Int == 3)
    #expect(events.contains("register") && events.contains("unregister"))
    #expect(events.contains("permissions"))
    for move in moves {
        #expect(!fm.fileExists(atPath: move.old.path))
        #expect(try Data(contentsOf: move.new.appendingPathComponent("db")) == Data("history".utf8))
    }
    let afterFirst = events
    #expect(try !launch())
    #expect(events == afterFirst)
}

@Test @MainActor func sameDomainIsSafeNoOp() throws {
    let domain = "test.same.\(UUID().uuidString)"
    defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
    var steps: [String] = []
    let ran = try LegacyMigration.run(oldDomain: domain, newDomain: domain, observe: { steps.append($0) })
    #expect(!ran)
    #expect(steps.isEmpty)
    #expect(UserDefaults.standard.persistentDomain(forName: domain) == nil)
}
