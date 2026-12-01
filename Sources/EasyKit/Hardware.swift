import SwiftUI

/// AppKit supplies scroll-wheel and modifier events for the three custom continuous controls.
private struct ControlInput: NSViewRepresentable {
    var reset: () -> Void
    var start: (CGPoint, CGSize) -> Void
    var drag: (CGPoint, CGPoint, CGSize, Bool) -> Void
    var nudge: (Double) -> Void

    final class Surface: NSView {
        var input: ControlInput?
        private var lastPoint: CGPoint?
        override var acceptsFirstResponder: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            if event.clickCount == 2 { input?.reset(); return }
            let point = convert(event.locationInWindow, from: nil)
            lastPoint = point
            if !event.modifierFlags.contains(.option) { input?.start(point, bounds.size) }
        }
        private var dragged = false
        override func mouseDragged(with event: NSEvent) {
            guard let lastPoint else { return }
            let point = convert(event.locationInWindow, from: nil)
            input?.drag(point, lastPoint, bounds.size, event.modifierFlags.contains(.option))
            self.lastPoint = point
            dragged = true
        }
        override func mouseUp(with event: NSEvent) {
            if lastPoint != nil && !dragged && event.modifierFlags.contains(.option) { input?.reset() }
            lastPoint = nil
            dragged = false
        }
        override func scrollWheel(with event: NSEvent) {
            if event.scrollingDeltaY != 0 { input?.nudge(event.scrollingDeltaY.sign == .minus ? -1 : 1) }
        }
        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 123, 125: input?.nudge(-1)
            case 124, 126: input?.nudge(1)
            default: super.keyDown(with: event)
            }
        }
    }
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) { view.input = self }
}

public struct MixerVolumeSlider: View {
    let name: String
    @Binding var volume: Double
    let db: Double
    let defaultValue: Double
    @Environment(\.locale) private var locale

    /// Volume in percentage points (0–200). Level is the measured signal in dBFS.
    public init(_ name: String, volume: Binding<Double>, levelDB: Double, defaultValue: Double = 100) {
        self.name = name
        _volume = volume
        db = levelDB
        self.defaultValue = defaultValue
    }
    private func set(_ value: Double) { volume = value.clamped(0...200) }
    private func position(_ point: CGPoint, _ size: CGSize) {
        set(200 * (point.x - T.knobWidth / 2) / max(1, size.width - T.knobWidth))
    }
    public var body: some View {
        VStack(spacing: T.space2) {
            HStack {
                Text(name).font(T.body)
                Spacer()
                Text(MetricFormat.value(volume, .percent, locale: locale))
                    .font(T.metric).monospacedDigit().foregroundStyle(volume > 100 ? T.warn : T.inkSecondary)
            }
            GeometryReader { proxy in
                let travel = max(0, proxy.size.width - T.knobWidth)
                ZStack {
                    Capsule().fill(T.track).frame(width: travel, height: T.space2)
                    Meter(decibels: db).frame(width: travel).scaleEffect(x: 1, y: 2)
                    Rectangle().fill(T.hairlineStrong).frame(width: 1, height: T.space4)
                    Capsule().fill(LinearGradient(colors: [T.knob, T.knobShade], startPoint: .top, endPoint: .bottom))
                        .frame(width: T.knobWidth, height: 18).shadow(radius: 2, y: 1)
                        .offset(x: (volume.clamped(0...200) / 200 - 0.5) * travel)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(height: T.controlHeight)
                .overlay(ControlInput(reset: { set(defaultValue) }, start: position,
                                      drag: { point, _, size, _ in position(point, size) },
                                      nudge: { set(volume + $0) }))
        }.accessibilityRepresentation { Slider(value: $volume, in: 0...200, step: 1) { Text(name) } }
    }
}

public struct Knob: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let bipolar: Bool
    let color: Color
    let step: Double
    let display: (Double) -> String

    public init(_ name: String, value: Binding<Double>, in range: ClosedRange<Double>, defaultValue: Double,
                bipolar: Bool = false, color: Color = EasyTokens.accentText, step: Double = 1,
                display: @escaping (Double) -> String) {
        precondition(range.upperBound > range.lowerBound && step > 0)
        self.name = name
        _value = value
        self.range = range
        self.defaultValue = defaultValue
        self.bipolar = bipolar
        self.color = color
        self.step = step
        self.display = display
    }
    private func set(_ newValue: Double) { value = newValue.clamped(range) }
    public var body: some View {
        let span = range.upperBound - range.lowerBound
        let fraction = (value.clamped(range) - range.lowerBound) / span
        let origin = bipolar ? 0.375 : 0
        VStack(spacing: T.space1) {
            ZStack {
                Circle().inset(by: 2).trim(from: 0, to: 0.75).stroke(T.groove, lineWidth: 4)
                    .rotationEffect(.degrees(135))
                Circle().inset(by: 2).trim(from: min(origin, fraction * 0.75), to: max(origin, fraction * 0.75))
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(135))
                Circle().fill(LinearGradient(colors: [T.rubber, T.rubberShade], startPoint: .top, endPoint: .bottom))
                    .frame(width: T.controlHeight, height: T.controlHeight).shadow(radius: 2, y: 1)
                Capsule().fill(T.knob).frame(width: 2, height: 7).offset(y: -6)
                    .rotationEffect(.degrees(-135 + 270 * fraction))
            }.frame(width: T.rotarySize, height: T.rotarySize)
                .overlay(ControlInput(reset: { set(defaultValue) }, start: { _, _ in },
                                      drag: { point, last, _, fine in
                                          set(value + (point.y - last.y) * span / (fine ? 1000 : 100))
                                      }, nudge: { set(value + $0 * step) }))
            Text(name).font(T.label)
            Text(display(value)).font(T.hint).monospacedDigit().foregroundStyle(T.inkSecondary)
        }.accessibilityRepresentation { Slider(value: $value, in: range, step: step) { Text(name) } }
    }
}

public struct Fader: View {
    let name: String
    @Binding var db: Double
    let range: ClosedRange<Double>
    @Environment(\.locale) private var locale
    public init(_ name: String, decibels: Binding<Double>, in range: ClosedRange<Double> = -60...12) {
        precondition(range.lowerBound < 0 && range.upperBound > 0)
        self.name = name
        _db = decibels
        self.range = range
    }
    private let height: CGFloat = 196
    private let capHeight: CGFloat = 44
    private func position(_ point: CGPoint, _ size: CGSize) {
        let t = ((point.y - capHeight / 2) / (size.height - capHeight)).clamped(0...1)
        db = t < 0.75 ? range.lowerBound * (1 - t / 0.75) : range.upperBound * (t - 0.75) / 0.25
    }
    public var body: some View {
        let value = db.clamped(range)
        let t = value <= 0 ? 0.75 * (1 - value / range.lowerBound) : 0.75 + 0.25 * value / range.upperBound
        VStack(spacing: T.space1) {
            ZStack {
                VStack {
                    ForEach(0..<13) { index in
                        Rectangle().fill(T.hairlineStrong).frame(height: 1)
                        if index < 12 { Spacer(minLength: 0) }
                    }
                }.padding(.vertical, 4)
                Capsule().fill(T.groove).frame(width: 4)
                RoundedRectangle(cornerRadius: 5)
                    .fill(LinearGradient(stops: [.init(color: T.metal, location: 0),
                                                 .init(color: T.metalShade, location: 0.46),
                                                 .init(color: T.metal, location: 0.49),
                                                 .init(color: T.metal, location: 0.51),
                                                 .init(color: T.metalShade, location: 0.54),
                                                 .init(color: T.metal, location: 1)], startPoint: .top, endPoint: .bottom))
                    .frame(width: T.faderCap, height: capHeight).shadow(radius: 2, y: 2)
                    .offset(y: (0.5 - t) * (height - capHeight))
            }.frame(width: 34, height: height)
                .overlay(ControlInput(reset: { db = 0 }, start: position, drag: { p, _, s, _ in position(p, s) },
                                      nudge: { db = (db + $0 * 0.5).clamped(range) }))
            Text(MetricFormat.value(db, .decibels, locale: locale)).font(T.label)
                .monospacedDigit().foregroundStyle(T.live).padding(3).background(T.readout)
        }.accessibilityRepresentation { Slider(value: $db, in: range, step: 0.5) { Text(name) } }
    }
}

public struct ToggleButton: View {
    let name: String
    @Binding var isOn: Bool
    let confirmation: String?
    @State private var confirming = false
    public init(_ name: String, isOn: Binding<Bool>, hazardConfirmation: String? = nil) {
        self.name = name
        _isOn = isOn
        confirmation = hazardConfirmation
    }
    public var body: some View {
        let lit = confirmation == nil ? T.engagedFill : T.hazardFill
        Button {
            if !isOn && confirmation != nil { confirming = true } else { isOn.toggle() }
        } label: {
            Text(name).font(T.sectionLabel).foregroundStyle(isOn ? T.onFill : T.inkSecondary)
                .padding(.horizontal, T.space2).frame(minWidth: 44, minHeight: T.controlHeight)
                .background(LinearGradient(colors: isOn ? [lit, lit.opacity(0.85)] : [T.rubber, T.rubberShade],
                                           startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: T.radiusSm))
                .shadow(color: isOn ? lit.opacity(0.6) : T.groove, radius: isOn ? 3 : 1)
        }.buttonStyle(.plain).accessibilityValue(Self.stateName(isOn))
            .confirmationDialog(confirmation ?? "", isPresented: $confirming) {
                Button(Self.confirmTitle, role: .destructive) { isOn = true }
                Button(Self.cancelTitle, role: .cancel) {}
            }
    }
}

extension ToggleButton {
    /// What VoiceOver says for the state, in the app language.
    static func stateName(_ isOn: Bool) -> String { isOn ? L10n.on.text : L10n.off.text }
    static var confirmTitle: String { L10n.turnOn.text }
    static var cancelTitle: String { L10n.cancel.text }
}
