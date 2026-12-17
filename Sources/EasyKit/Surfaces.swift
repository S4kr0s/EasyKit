import SwiftUI

public struct StatusChip: View {
    public enum State { case neutral, live, warning, danger }
    let title: String
    let state: State
    public init(_ title: String, state: State = .neutral) { self.title = title; self.state = state }
    private var tint: Color {
        switch state { case .neutral: T.inkSecondary; case .live: T.live; case .warning: T.warn; case .danger: T.danger }
    }

    public var body: some View {
        HStack(spacing: 6) {
            if state != .neutral { Circle().fill(tint).frame(width: 6, height: 6).shadow(color: tint, radius: 2) }
            Text(title)
        }.font(T.label).monospacedDigit().foregroundStyle(tint)
            .padding(.horizontal, 10).frame(height: 22).background(T.surfaceTile, in: Capsule())
            .overlay(Capsule().strokeBorder(T.hairlineStrong, lineWidth: 0.5))
    }
}

private struct CardSurface<Content: View>: View {
    var radius: CGFloat, inset: CGFloat, fill: Color, hoverFill: Color, action: (() -> Void)?
    @ViewBuilder var content: Content
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let label = content.frame(maxWidth: .infinity, alignment: .leading).padding(inset)
            .background(hovered && action != nil ? hoverFill : fill, in: shape)
            .overlay(shape.strokeBorder(T.hairline, lineWidth: 0.5)).contentShape(shape)
        if let action { Button(action: action) { label }.buttonStyle(.plain).onHover { hovered = $0 } } else { label }
    }
}

/// A recessed well inside a glass Panel (`surfaceTile`). Cards on the window use `DashboardCard`.
public struct Tile<Leading: View, Detail: View>: View {
    let title: String, action: (() -> Void)?, leading: Leading, detail: Detail

    public init(_ title: String, action: (() -> Void)? = nil, @ViewBuilder leading: () -> Leading,
                @ViewBuilder detail: () -> Detail) {
        self.title = title; self.action = action; self.leading = leading(); self.detail = detail()
    }
    public var body: some View {
        CardSurface(radius: T.radiusMd, inset: T.space3, fill: T.surfaceTile, hoverFill: T.surfaceTileHover, action: action) {
            HStack(spacing: T.space2) {
                leading
                VStack(alignment: .leading, spacing: T.space1) {
                    Text(title).font(T.headline).foregroundStyle(T.ink)
                    detail.font(T.label).monospacedDigit().foregroundStyle(T.inkSecondary)
                }
            }
        }
    }
}

/// A card on `surfaceWindow` (`surfaceCard`). The head is monochrome: the title is `ink`, and `color` tints
/// only the glyph (neutral by default). `trailing` sits in the head outside the card's button.
public struct DashboardCard<Content: View, Trailing: View>: View {
    let title: String, symbol: String, color: Color, action: (() -> Void)?, content: Content, trailing: Trailing
    @State private var hovered = false

    public init(_ title: String, systemImage: String, color: Color = EasyTokens.inkSecondary,
                action: (() -> Void)? = nil, @ViewBuilder content: () -> Content,
                @ViewBuilder trailing: () -> Trailing) {
        self.title = title; symbol = systemImage; self.color = color
        self.action = action; self.content = content(); self.trailing = trailing()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: T.radiusCard), navigates = action != nil
        VStack(alignment: .leading, spacing: T.space2) {
            HStack(spacing: T.space2) {
                Label { Text(title).foregroundStyle(T.ink) } icon: { Image(systemName: symbol).foregroundStyle(color) }
                    .font(T.headline).allowsHitTesting(!navigates)
                Spacer(minLength: T.space2)
                trailing.font(T.label)
                if navigates { Image(systemName: "chevron.right").foregroundStyle(T.inkSecondary).allowsHitTesting(false) }
            }
            content.monospacedDigit().allowsHitTesting(!navigates)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(T.space4)
        .background {
            // The navigation button sits behind the content so `trailing` stays interactive without nested buttons.
            ZStack {
                shape.fill(hovered && navigates ? T.surfaceCardHover : T.surfaceCard)
                if let action {
                    Button(action: action) { Color.clear.contentShape(shape) }.buttonStyle(.plain).accessibilityLabel(title)
                }
            }
        }
        .overlay(shape.strokeBorder(T.hairline, lineWidth: 0.5).allowsHitTesting(false))
        .onHover { hovered = $0 }
    }
}

public extension DashboardCard where Trailing == EmptyView {
    init(_ title: String, systemImage: String, color: Color = EasyTokens.inkSecondary,
         action: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, systemImage: systemImage, color: color, action: action, content: content) { EmptyView() }
    }
}

/// The menu-bar panel. Host it in `FloatingPanelController` with `hostBacked: true` (the controller draws the
/// glass), or in an `NSPopover`. The host owns dismissal, focus and the status item's option-click.
public struct Panel<Header: View, Content: View>: View {
    let name: String, status: StatusChip?, open: (() -> Void)?, settings: () -> Void, quit: () -> Void
    let hostBacked: Bool, maxBodyHeight: CGFloat?, header: Header, content: Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// - Parameters:
    ///   - hostBacked: The host already draws the panel material (glass, corners, shadow); draw none here.
    ///   - maxBodyHeight: Caps the sections, which then scroll. With `nil` the sections hug their content.
    public init(_ name: String, status: StatusChip? = nil, open: (() -> Void)? = nil,
                settings: @escaping () -> Void, quit: @escaping () -> Void,
                hostBacked: Bool = false, maxBodyHeight: CGFloat? = nil,
                @ViewBuilder header: () -> Header = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.name = name; self.status = status; self.open = open; self.settings = settings; self.quit = quit
        self.hostBacked = hostBacked; self.maxBodyHeight = maxBodyHeight; self.header = header(); self.content = content()
    }

    public var body: some View {
        let surface = VStack(alignment: .leading, spacing: T.space2) {
            HStack {
                Text(name).font(T.panelTitle)
                Spacer()
                header.font(T.label).foregroundStyle(T.inkSecondary)
            }
            status
            HuggingHeight(limit: maxBodyHeight) {
                ScrollView {
                    VStack(alignment: .leading, spacing: T.space2) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.scrollBounceBehavior(.basedOnSize)
            }
            Rectangle().fill(T.hairline).frame(height: 1)
            HStack {
                if let open { Button(L10n.open(name), action: open) }
                Spacer()
                Button(L10n.settings.text, systemImage: "gearshape", action: settings)
                    .labelStyle(.iconOnly).help(L10n.settingsHelp.text).keyboardShortcut(",")
                Button(L10n.quit.text, systemImage: "power", action: quit)
                    .labelStyle(.iconOnly).help(L10n.quitHelp.text).keyboardShortcut("q")
            }
        }.font(T.body).monospacedDigit().foregroundStyle(T.ink).padding(T.space3).frame(width: T.panelWidth)
        let shape = RoundedRectangle(cornerRadius: T.radiusPanel)
        if hostBacked { surface }
        else if reduceTransparency { surface.background(T.surfacePanel, in: shape) }
        else if #available(macOS 26, *) { surface.glassEffect(.regular.tint(T.glassTint), in: shape) }
        else { surface.background(.regularMaterial, in: shape) }
    }
}

/// Sizes its single child to the child's ideal height, capped by `limit` and by the proposal, never taller.
private struct HuggingHeight: Layout {
    var limit: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width,
                      height: max(0, min(ideal.height, limit ?? .infinity, proposal.height ?? .infinity)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
