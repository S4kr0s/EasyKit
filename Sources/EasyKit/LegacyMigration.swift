import Foundation
import OSLog

@MainActor public enum LegacyMigration {
    public struct Folder {
        public let old: URL, new: URL
        public init(from old: URL, to new: URL) { self.old = old; self.new = new }
    }
    public struct LoginItem {
        let oldIsEnabled: () throws -> Bool, registerNew: () throws -> Void, unregisterOld: () throws -> Void
        public init(oldIsEnabled: @escaping () throws -> Bool, registerNew: @escaping () throws -> Void, unregisterOld: @escaping () throws -> Void) {
            self.oldIsEnabled = oldIsEnabled; self.registerNew = registerNew; self.unregisterOld = unregisterOld
        }
    }

    @discardableResult
    public static func run(oldDomain: String, newDomain: String, folders: [Folder] = [], loginItem: LoginItem? = nil,
                           checkPermissions: () throws -> Void = {}, marker: String = "EasyKit.migrated", observe: (String) -> Void = { _ in }) throws -> Bool {
        guard oldDomain != newDomain else { return false }
        let defs = UserDefaults.standard, log = Logger(subsystem: newDomain, category: "LegacyMigration")
        func record(_ s: String) { log.notice("\(s, privacy: .public)"); observe(s) }
        var dst = defs.persistentDomain(forName: newDomain) ?? [:]
        guard dst[marker] == nil else { return false }
        var old = defs.persistentDomain(forName: oldDomain) ?? [:]; old.removeValue(forKey: marker)
        dst.merge(old) { cur, _ in cur }; defs.setPersistentDomain(dst, forName: newDomain); record("Merged legacy preferences")
        let fm = FileManager.default
        for f in folders {
            if f.old.standardizedFileURL != f.new.standardizedFileURL && fm.fileExists(atPath: f.old.path) {
                try fm.createDirectory(at: f.new.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: f.old, to: f.new); record("Moved \(f.old.lastPathComponent) to \(f.new.path)")
            } else { record("No move needed for \(f.old.lastPathComponent)") }
        }
        if let loginItem, try loginItem.oldIsEnabled() {
            try loginItem.registerNew(); try loginItem.unregisterOld(); record("Transferred enabled login item")
        } else { record("No enabled legacy login item") }
        try checkPermissions(); record("Checked permissions")
        var cur = defs.persistentDomain(forName: newDomain) ?? [:]; cur[marker] = true
        defs.setPersistentDomain(cur, forName: newDomain); record("Completed legacy migration"); return true
    }
}
