import AppKit
import SwiftUI

@MainActor public final class FloatingPanelController: NSObject, NSWindowDelegate {
    public var onClose: (() -> Void)?, onSettings: (() -> Void)?
    private let makeContent: () -> AnyView, teardown = Teardown()
    private var panel: FloatingPanelWindow?, hosting: PanelHostingView?; private weak var anchor: NSStatusBarButton?

    public init<Content: View>(@ViewBuilder content: @escaping () -> Content) { makeContent = { AnyView(content()) } }
    public var isShown: Bool { panel?.isVisible ?? false }
    var activeMonitorCount: Int { teardown.eventMonitors.count + teardown.observers.count }
    public func toggle(relativeTo button: NSStatusBarButton) { isShown ? close() : show(relativeTo: button) }

    public func show(relativeTo button: NSStatusBarButton) {
        if panel != nil { close() }
        anchor = button
        let panel = FloatingPanelWindow(); panel.delegate = self
        panel.onCommand = { [weak self] isSettings, handled in
            if isSettings { if !handled { self?.onSettings?() }; self?.close() } else if !handled { NSApp.terminate(nil) }
        }
        let shape = RoundedRectangle(cornerRadius: EasyTokens.radiusPanel, style: .continuous)
        let root: AnyView = if #available(macOS 26, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            AnyView(makeContent().background(EasyTokens.glassFill).clipShape(shape))
        } else {
            AnyView(makeContent().clipShape(shape).overlay {
                ZStack {
                    shape.strokeBorder(EasyTokens.glassStroke, lineWidth: 0.5)
                    shape.strokeBorder(LinearGradient(stops: [.init(color: EasyTokens.glassHighlight, location: 0), .init(color: .clear, location: 0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }.allowsHitTesting(false)
            })
        }
        let hosting = PanelHostingView(rootView: root)
        hosting.clipRounded(EasyTokens.radiusPanel, background: .clear)
        hosting.onIdealSizeChange = { [weak self] in self?.layout() }
        self.panel = panel; self.hosting = hosting; teardown.panel = panel; teardown.anchor = button
        installBackdrop(); layout(); panel.makeKeyAndOrderFront(nil); button.highlight(true)
        Task { @MainActor [weak self, weak button] in if self?.anchor === button { button?.highlight(true) } }
        startMonitoring()
    }

    public func close() {
        guard let panel else { return }
        self.panel = nil; teardown.clearMonitors(); teardown.panel = nil; teardown.anchor = nil
        panel.onCommand = nil; panel.delegate = nil; panel.orderOut(nil)
        hosting?.onIdealSizeChange = nil; hosting?.removeFromSuperview(); hosting = nil
        panel.contentView = nil; anchor?.highlight(false); anchor = nil; onClose?()
    }

    public nonisolated static func frame(for size: CGSize, below anchor: CGRect, in visibleFrame: CGRect,
                                         gap: CGFloat = 6, margin: CGFloat = 8) -> CGRect {
        let w = max(0, min(size.width, visibleFrame.width - 2 * margin)), top = (min(anchor.minY, visibleFrame.maxY) - gap).rounded()
        let h = max(0, min(size.height.rounded(.up), (top - visibleFrame.minY - margin).rounded(.down)))
        let x = min(max(anchor.midX - w / 2, visibleFrame.minX + margin), visibleFrame.maxX - margin - w)
        return CGRect(x: x.rounded(), y: top - h, width: w.rounded(), height: h)
    }

    private func layout() {
        guard let panel, let hosting, let anchor, let win = anchor.window, let screen = win.screen ?? NSScreen.main else { return }
        let frame = Self.frame(for: hosting.intrinsicContentSize, below: win.convertToScreen(anchor.convert(anchor.bounds, to: nil)), in: screen.visibleFrame)
        guard frame != panel.frame else { return }; panel.setFrame(frame, display: true); panel.invalidateShadow()
    }

    private func installBackdrop() {
        guard let panel, let hosting else { return }
        hosting.removeFromSuperview(); hosting.autoresizingMask = [.width, .height]
        let r = EasyTokens.radiusPanel, backdrop: NSView
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            backdrop = SolidBackdrop(radius: r); backdrop.addSubview(hosting)
        } else if #available(macOS 26, *) {
            let g = NSGlassEffectView(); g.style = .regular; g.cornerRadius = r; g.tintColor = NSColor(EasyTokens.glassTint)
            g.clipRounded(r); g.contentView = hosting; backdrop = g
        } else {
            let fx = NSVisualEffectView(), e = r * 2 + 1
            fx.material = .popover; fx.blendingMode = .behindWindow; fx.state = .active
            let mask = NSImage(size: NSSize(width: e, height: e), flipped: false) { NSColor.black.setFill(); NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
            mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r); mask.resizingMode = .stretch
            fx.maskImage = mask; fx.addSubview(hosting); backdrop = fx
        }
        backdrop.frame = NSRect(origin: .zero, size: panel.frame.size); hosting.frame = backdrop.bounds; panel.contentView = backdrop
    }

    private func startMonitoring() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        teardown.eventMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in MainActor.assumeIsolated { self?.close() } },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] ev in
                let w = ev.window
                MainActor.assumeIsolated { guard let self, self.panel != nil, !self.belongsToPanel(w), w !== self.anchor?.window else { return }; self.close() }
                return ev
            },
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
                guard ev.keyCode == 53 else { return ev }; let w = ev.window
                return MainActor.assumeIsolated { guard let self, let p = self.panel, w === p, p.attachedSheet == nil else { return false }; self.close(); return true } ? nil : ev
            },
        ].compactMap { $0 }
        let ws = NSWorkspace.shared.notificationCenter
        let obs: [(NotificationCenter, Notification.Name, @MainActor @Sendable (FloatingPanelController) -> Void)] = [
            (ws, NSWorkspace.activeSpaceDidChangeNotification, { $0.close() }),
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification, { $0.close() }),
            (ws, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, { $0.installBackdrop() }),
        ]
        teardown.observers = obs.map { c, name, act in (c, c.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { act(self) } } }) }
    }

    private func belongsToPanel(_ window: NSWindow?) -> Bool {
        var cur = window; while let w = cur { if w === panel { return true }; cur = w.parent ?? w.sheetParent }; return false
    }
    public func windowDidResignKey(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let p = self.panel, !p.isKeyWindow, p.attachedSheet == nil, !self.belongsToPanel(NSApp.keyWindow) else { return }
            self.close()
        }
    }

    private final class Teardown: @unchecked Sendable {
        var eventMonitors: [Any] = [], observers: [(NotificationCenter, NSObjectProtocol)] = []
        weak var panel: FloatingPanelWindow?, anchor: NSStatusBarButton?
        func clearMonitors() {
            let monitors = eventMonitors, tokens = observers; eventMonitors = []; observers = []
            tokens.forEach { $0.0.removeObserver($0.1) }
            guard !monitors.isEmpty else { return }; nonisolated(unsafe) let list = monitors; Self.onMain { list.forEach(NSEvent.removeMonitor) }
        }
        deinit {
            clearMonitors(); let p = panel, a = anchor; guard p != nil || a != nil else { return }
            Self.onMain { p?.onCommand = nil; p?.delegate = nil; p?.orderOut(nil); p?.contentView = nil; a?.highlight(false) }
        }
        private static func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
            if Thread.isMainThread { MainActor.assumeIsolated(work) } else { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
        }
    }
}

private final class FloatingPanelWindow: NSPanel {
    var onCommand: ((Bool, Bool) -> Void)?
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: EasyTokens.panelWidth, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]; level = .statusBar; isOpaque = false; backgroundColor = .clear
        hasShadow = true; isFloatingPanel = true; hidesOnDeactivate = false; isReleasedWhenClosed = false; isMovable = false; animationBehavior = .utilityWindow
    }
    override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with ev: NSEvent) -> Bool {
        let handled = super.performKeyEquivalent(with: ev)
        guard ev.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return handled }
        switch ev.charactersIgnoringModifiers { case ",": onCommand?(true, handled); case "q": onCommand?(false, handled); default: return handled }
        return true
    }
}

private final class PanelHostingView: NSHostingView<AnyView> {
    var onIdealSizeChange: (() -> Void)?; private var lastIdealSize = CGSize.zero
    required init(rootView: AnyView) { super.init(rootView: rootView); sizingOptions = [.intrinsicContentSize] }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout(); let ideal = intrinsicContentSize; guard ideal != lastIdealSize else { return }
        lastIdealSize = ideal; Task { @MainActor [weak self] in self?.onIdealSizeChange?() }
    }
}

private final class SolidBackdrop: NSView {
    init(radius: CGFloat) { super.init(frame: .zero); clipRounded(radius) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor(EasyTokens.surfacePanel).cgColor }
}

private extension NSView {
    func clipRounded(_ radius: CGFloat, background: NSColor? = nil) {
        wantsLayer = true; if let background { layer?.backgroundColor = background.cgColor }
        layer?.cornerRadius = radius; layer?.cornerCurve = .continuous; layer?.masksToBounds = true
    }
}
