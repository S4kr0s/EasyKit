import AppKit
import SwiftUI

/// A borderless, floating Liquid Glass panel under a menu-bar status item, shared by every Easy app.
///
/// The controller draws the material (tinted `NSGlassEffectView` on macOS 26, `NSVisualEffectView` on macOS 15,
/// opaque `surfacePanel` with Reduce Transparency), so host a `Panel` with `hostBacked: true`. It anchors under the
/// button on that button's screen, highlights the button while open and closes on an outside click, Escape, focus
/// loss or a Space change. Closing tears the SwiftUI content down, so live views stop sampling while hidden;
/// `show` builds a fresh view from `content`.
@MainActor
public final class FloatingPanelController: NSObject, NSWindowDelegate {
    /// Called after the panel closed, for whatever reason.
    public var onClose: (() -> Void)?
    /// Runs on ⌘, when the hosted content does not handle it itself (a `Panel` does). The panel closes either way.
    public var onSettings: (() -> Void)?

    private let makeContent: () -> AnyView
    private var panel: FloatingPanelWindow?
    private var hosting: PanelHostingView?
    private weak var anchor: NSStatusBarButton?
    private let teardown = Teardown()

    public init<Content: View>(@ViewBuilder content: @escaping () -> Content) { makeContent = { AnyView(content()) } }

    public var isShown: Bool { panel?.isVisible ?? false }
    var activeMonitorCount: Int { teardown.eventMonitors.count + teardown.observers.count }

    public func toggle(relativeTo button: NSStatusBarButton) { isShown ? close() : show(relativeTo: button) }

    public func show(relativeTo button: NSStatusBarButton) {
        if panel != nil { close() }
        anchor = button
        let panel = FloatingPanelWindow()
        panel.delegate = self
        panel.onCommand = { [weak self] in self?.handle(command: $0, handled: $1) }
        let shape = RoundedRectangle(cornerRadius: EasyTokens.radiusPanel, style: .continuous)
        let root: AnyView = if #available(macOS 26, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            // Subtle charcoal scrim lifts pure-black desktops to #202020 while keeping Liquid Glass refraction.
            AnyView(makeContent().background(EasyTokens.glassFill).clipShape(shape))
        } else {
            AnyView(makeContent().clipShape(shape).overlay { GlassRim() })
        }
        let hosting = PanelHostingView(rootView: root)
        hosting.clipRounded(EasyTokens.radiusPanel, background: .clear)
        hosting.onIdealSizeChange = { [weak self] in self?.layout() }
        self.panel = panel; self.hosting = hosting; teardown.panel = panel; teardown.anchor = button
        installBackdrop()
        layout()
        panel.makeKeyAndOrderFront(nil)
        // The click that opened the panel unhighlights the button on mouse-up; assert it once that has passed.
        button.highlight(true)
        Task { @MainActor [weak self, weak button] in if self?.anchor === button { button?.highlight(true) } }
        startMonitoring()
    }

    public func close() {
        guard let panel else { return }
        self.panel = nil
        teardown.clearMonitors()
        teardown.panel = nil; teardown.anchor = nil
        panel.onCommand = nil; panel.delegate = nil; panel.orderOut(nil)
        // Drop the SwiftUI tree so timers and samplers inside it stop while the panel is hidden.
        hosting?.onIdealSizeChange = nil; hosting?.removeFromSuperview(); hosting = nil
        panel.contentView = nil
        anchor?.highlight(false); anchor = nil
        onClose?()
    }

    /// The panel frame for content of `size` under `anchor` (both in screen coordinates), kept inside
    /// `visibleFrame` (the anchor screen's, below the menu bar) with `margin` to its edges.
    public nonisolated static func frame(for size: CGSize, below anchor: CGRect, in visibleFrame: CGRect,
                                         gap: CGFloat = 6, margin: CGFloat = 8) -> CGRect {
        let width = max(0, min(size.width, visibleFrame.width - 2 * margin))
        // Whole points, so the top edge never shifts as fractional ideal heights change.
        let top = (min(anchor.minY, visibleFrame.maxY) - gap).rounded()
        let height = max(0, min(size.height.rounded(.up), (top - visibleFrame.minY - margin).rounded(.down)))
        let x = min(max(anchor.midX - width / 2, visibleFrame.minX + margin), visibleFrame.maxX - margin - width)
        return CGRect(x: x.rounded(), y: top - height, width: width.rounded(), height: height)
    }

    private func layout() {
        guard let panel, let hosting, let anchor, let window = anchor.window,
              let screen = window.screen ?? NSScreen.main else { return }
        let anchorRect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let frame = Self.frame(for: hosting.intrinsicContentSize, below: anchorRect, in: screen.visibleFrame)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    private func installBackdrop() {
        guard let panel, let hosting else { return }
        hosting.removeFromSuperview()
        hosting.autoresizingMask = [.width, .height]
        let radius = EasyTokens.radiusPanel
        let backdrop: NSView
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            backdrop = SolidBackdrop(radius: radius)
            backdrop.addSubview(hosting)
        } else if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular; glass.cornerRadius = radius; glass.tintColor = NSColor(EasyTokens.glassTint)
            glass.clipRounded(radius); glass.contentView = hosting
            backdrop = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover; effect.blendingMode = .behindWindow; effect.state = .active
            effect.maskImage = .roundedMask(radius: radius); effect.addSubview(hosting)
            backdrop = effect
        }
        backdrop.frame = NSRect(origin: .zero, size: panel.frame.size)
        hosting.frame = backdrop.bounds
        panel.contentView = backdrop
    }

    private func startMonitoring() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { teardown.eventMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            let win = event.window
            MainActor.assumeIsolated {
                // The status button toggles on its own; closing here would let that click reopen the panel.
                guard let self, self.panel != nil, !self.belongsToPanel(win), win !== self.anchor?.window else { return }
                self.close()
            }
            return event
        }) { teardown.eventMonitors.append(l) }
        if let k = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let win = event.window
            let escaped = MainActor.assumeIsolated {
                guard let self, let panel = self.panel, win === panel, panel.attachedSheet == nil else { return false }
                self.close(); return true
            }
            return escaped ? nil : event
        }) { teardown.eventMonitors.append(k) }
        let ws = NSWorkspace.shared.notificationCenter
        let notifications: [(NotificationCenter, Notification.Name, @MainActor (FloatingPanelController) -> Void)] = [
            (ws, NSWorkspace.activeSpaceDidChangeNotification, { $0.close() }),
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification, { $0.close() }),
            (ws, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, { $0.installBackdrop() }),
        ]
        for (center, name, action) in notifications {
            teardown.observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }))
        }
    }

    private func belongsToPanel(_ window: NSWindow?) -> Bool {
        var current = window
        while let w = current { if w === panel { return true }; current = w.parent ?? w.sheetParent }
        return false
    }

    public func windowDidResignKey(_ notification: Notification) {
        // A sheet, alert or popover the panel itself opened takes key focus without dismissing it.
        Task { @MainActor [weak self] in
            guard let self, let panel = self.panel, !panel.isKeyWindow, panel.attachedSheet == nil,
                  !self.belongsToPanel(NSApp.keyWindow) else { return }
            self.close()
        }
    }

    private func handle(command: FloatingPanelWindow.Command, handled: Bool) {
        switch command {
        case .settings: if !handled { onSettings?() }; close()
        case .quit: if !handled { NSApp.terminate(nil) }
        }
    }

    /// Removes monitors, observers and any open window even if the controller is deallocated while shown.
    private final class Teardown: @unchecked Sendable {
        var eventMonitors: [Any] = []
        var observers: [(NotificationCenter, NSObjectProtocol)] = []
        weak var panel: FloatingPanelWindow?
        weak var anchor: NSStatusBarButton?

        func clearMonitors() {
            let monitors = eventMonitors, tokens = observers
            eventMonitors = []; observers = []
            for (center, token) in tokens { center.removeObserver(token) }
            guard !monitors.isEmpty else { return }
            nonisolated(unsafe) let list = monitors
            Self.runOnMain { for m in list { NSEvent.removeMonitor(m) } }
        }

        deinit {
            clearMonitors()
            let openPanel = panel, openAnchor = anchor
            guard openPanel != nil || openAnchor != nil else { return }
            Self.runOnMain {
                openPanel?.onCommand = nil; openPanel?.delegate = nil
                openPanel?.orderOut(nil); openPanel?.contentView = nil
                openAnchor?.highlight(false)
            }
        }

        private static func runOnMain(_ work: @escaping @MainActor @Sendable () -> Void) {
            if Thread.isMainThread { MainActor.assumeIsolated(work) }
            else { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
        }
    }
}

private final class FloatingPanelWindow: NSPanel {
    enum Command { case settings, quit }
    var onCommand: ((Command, Bool) -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: EasyTokens.panelWidth, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        level = .statusBar; isOpaque = false; backgroundColor = .clear; hasShadow = true
        isFloatingPanel = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        isMovable = false; animationBehavior = .utilityWindow
    }

    // Borderless windows refuse key status by default; without it Escape, ⌘, and ⌘Q never arrive.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let handled = super.performKeyEquivalent(with: event)
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
        else { return handled }
        switch event.charactersIgnoringModifiers {
        case ",": onCommand?(.settings, handled)
        case "q": onCommand?(.quit, handled)
        default: return handled
        }
        return true
    }
}

/// Reports when the SwiftUI content's ideal size changes, so the window can follow it with its top edge fixed.
private final class PanelHostingView: NSHostingView<AnyView> {
    var onIdealSizeChange: (() -> Void)?
    private var lastIdealSize = CGSize.zero

    required init(rootView: AnyView) { super.init(rootView: rootView); sizingOptions = [.intrinsicContentSize] }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        let ideal = intrinsicContentSize
        guard ideal != lastIdealSize else { return }
        lastIdealSize = ideal
        Task { @MainActor [weak self] in self?.onIdealSizeChange?() }
    }
}

/// Opaque `surfacePanel` for Reduce Transparency, re-resolved when the appearance changes.
private final class SolidBackdrop: NSView {
    init(radius: CGFloat) { super.init(frame: .zero); clipRounded(radius) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor(EasyTokens.surfacePanel).cgColor }
}

private extension NSView {
    func clipRounded(_ radius: CGFloat, background: NSColor? = nil) {
        wantsLayer = true
        if let background { layer?.backgroundColor = background.cgColor }
        layer?.cornerRadius = radius; layer?.cornerCurve = .continuous; layer?.masksToBounds = true
    }
}

/// The 1 px specular top rim and 0.5 px hairline that sit on every glass surface.
private struct GlassRim: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: EasyTokens.radiusPanel, style: .continuous)
        ZStack {
            shape.strokeBorder(EasyTokens.glassStroke, lineWidth: 0.5)
            shape.strokeBorder(LinearGradient(stops: [.init(color: EasyTokens.glassHighlight, location: 0),
                                                      .init(color: .clear, location: 0.08)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }.allowsHitTesting(false)
    }
}

private extension NSImage {
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill(); NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill(); return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
