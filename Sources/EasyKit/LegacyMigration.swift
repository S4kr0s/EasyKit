import Foundation
import OSLog

/// Run on the main actor before opening databases or initializing preferences.
/// Login actions and permission presentation belong to the app (identity and entitlements matter).
@MainActor
public enum LegacyMigration {
    public struct Folder {
        public let old: URL
        public let new: URL
        public init(from old: URL, to new: URL) { self.old = old; self.new = new }
    }

    public struct LoginItem {
        let oldIsEnabled: () throws -> Bool
        let registerNew: () throws -> Void
        let unregisterOld: () throws -> Void

        /// Both actions must be idempotent. Registering first preserves login on failure.
        public init(oldIsEnabled: @escaping () throws -> Bool, registerNew: @escaping () throws -> Void,
                    unregisterOld: @escaping () throws -> Void) {
            self.oldIsEnabled = oldIsEnabled
            self.registerNew = registerNew
            self.unregisterOld = unregisterOld
        }
    }

    /// Returns false on subsequent launches. Conflicting folders are left intact for recovery.
    @discardableResult
    public static func run(oldDomain: String, newDomain: String, folders: [Folder] = [],
                           loginItem: LoginItem? = nil, checkPermissions: () throws -> Void = {},
                           marker: String = "EasyKit.migrated", observe: (String) -> Void = { _ in }) throws -> Bool {
        precondition(oldDomain != newDomain)
        let defaults = UserDefaults.standard
        let logger = Logger(subsystem: newDomain, category: "LegacyMigration")
        func record(_ step: String) {
            logger.notice("\(step, privacy: .public)")
            observe(step)
        }
        var destination = defaults.persistentDomain(forName: newDomain) ?? [:]
        guard destination[marker] == nil else { return false }
        var old = defaults.persistentDomain(forName: oldDomain) ?? [:]
        old.removeValue(forKey: marker)
        destination.merge(old) { existing, _ in existing }
        defaults.setPersistentDomain(destination, forName: newDomain)
        record("Merged legacy preferences")
        let fm = FileManager.default
        for folder in folders {
            if folder.old.standardizedFileURL != folder.new.standardizedFileURL && fm.fileExists(atPath: folder.old.path) {
                try fm.createDirectory(at: folder.new.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: folder.old, to: folder.new)
                record("Moved \(folder.old.lastPathComponent) to \(folder.new.path)")
            } else {
                record("No move needed for \(folder.old.lastPathComponent)")
            }
        }
        if let loginItem, try loginItem.oldIsEnabled() {
            try loginItem.registerNew()
            try loginItem.unregisterOld()
            record("Transferred enabled login item")
        } else {
            record("No enabled legacy login item")
        }
        try checkPermissions()
        record("Checked permissions")
        // Callbacks may have written preferences during migration.
        var current = defaults.persistentDomain(forName: newDomain) ?? [:]
        current[marker] = true
        defaults.setPersistentDomain(current, forName: newDomain)
        record("Completed legacy migration")
        return true
    }
}
