import AppKit
import SwiftUI

/// Draws a SwiftUI view offscreen the way a window would, so a test can tell whether two states render alike.
@MainActor enum Rendered {
    static func bitmap<V: View>(_ view: V, size: CGSize = CGSize(width: 420, height: 520)) -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// The share of pixels that differ between two renders of the same size.
    static func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return 1 }
        var changed = 0
        for y in stride(from: 0, to: a.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: a.pixelsWide, by: 2) where a.colorAt(x: x, y: y) != b.colorAt(x: x, y: y) {
                changed += 1
            }
        }
        return Double(changed) / Double((a.pixelsWide / 2) * (a.pixelsHigh / 2))
    }

    /// Whether anything but one flat colour was drawn.
    static func hasContent(_ rep: NSBitmapImageRep) -> Bool {
        let first = rep.colorAt(x: 0, y: 0)
        for y in stride(from: 0, to: rep.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 4) where rep.colorAt(x: x, y: y) != first { return true }
        }
        return false
    }
}

/// A private pasteboard per test, so tests never touch the user's clipboard.
@MainActor func testPasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("EasyKitTests.\(UUID().uuidString)"))
}

/// Chooses the menu item the way a click does: AppKit validates it, then sends its action to its target.
@MainActor func choose(_ item: NSMenuItem) {
    guard item.isEnabled, let action = item.action else { return }
    if let validator = item.target as? NSMenuItemValidation, !validator.validateMenuItem(item) { return }
    NSApplication.shared.sendAction(action, to: item.target, from: item)
}
