import AppKit
import SwiftUI

/// Hosts a view in an offscreen key window and clicks it with real mouse events, so a test
/// exercises what a person's click does (SwiftUI controls are not reachable through AppKit).
@MainActor package final class ClickWindow {
    package let window: NSWindow
    package let host: NSView

    package init<V: View>(_ view: V) {
        NSApplication.shared.setActivationPolicy(.accessory)
        host = NSHostingView(rootView: view)
        window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 420, height: 200), styleMask: [.titled],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.makeKeyAndOrderFront(nil)
        settle()
    }

    /// Clicks `point` in the window, or in `target` (a sheet, say).
    package func click(_ point: CGPoint, in target: NSWindow? = nil) {
        let target = target ?? window
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: target.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: 1) {
                target.sendEvent(event)
            }
        }
        settle()
    }

    /// Clicks each point in turn (rows from the bottom up) until `done` holds and returns that point.
    package func click(xs: some Sequence<Int>, ys: some Sequence<Int>, in target: NSWindow? = nil,
                       until done: () -> Bool) -> CGPoint? {
        for y in ys { for x in xs {
            let point = CGPoint(x: x, y: y)
            click(point, in: target)
            if done() { return point }
        } }
        return nil
    }

    /// Resizes the window to the view's current size, as an auto-sizing window would.
    package func fit() {
        window.setContentSize(host.fittingSize)
        settle()
    }

    /// The view as it is drawn now.
    package func snapshot() -> Data {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return Data() }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.tiffRepresentation ?? Data()
    }

    package func close() { window.close() }

    /// Runs the loop until `done` holds or `seconds` pass (sheets open and close with an animation).
    package func wait(seconds: Double = 3, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { settle() }
    }

    /// Lets SwiftUI handle pending events and updates.
    package func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
    }
}

/// Chooses the menu item the way a click does: AppKit validates it, then sends its action to its target.
@MainActor package func choose(_ item: NSMenuItem) {
    guard item.isEnabled, let action = item.action else { return }
    if let validator = item.target as? NSMenuItemValidation, !validator.validateMenuItem(item) { return }
    NSApplication.shared.sendAction(action, to: item.target, from: item)
}
