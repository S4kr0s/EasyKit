import SwiftUI

typealias T = EasyTokens

extension Double {
    func clamped(_ limits: ClosedRange<Double>) -> Double {
        isNaN ? limits.lowerBound : min(max(self, limits.lowerBound), limits.upperBound)
    }
}

public struct RingGauge: View {
    public enum Size { case small, large }
    let percent: Double
    let color: Color
    let size: Size
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(percent: Double, color: Color, size: Size = .small) {
        self.percent = percent.clamped(0...100)
        self.color = color
        self.size = size
    }

    public var body: some View {
        let diameter = size == .small ? T.ringSm : T.ringLg
        let width = size == .small ? T.ringSmStroke : T.ringLgStroke
        ZStack {
            Circle().strokeBorder(T.track, lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: percent / 100)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: percent)
            // Compact percent (17%) in a small face keeps the value clear of the inner edge even at 100%.
            Text(MetricFormat.compactPercent(percent, locale: locale))
                .font(size == .small ? T.ringValueSm : T.ringValueLg)
                .monospacedDigit().foregroundStyle(T.ink)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(MetricFormat.value(percent, .percent, locale: locale))
    }
}

public struct Sparkline: View {
    let samples: [Double]
    let color: Color
    let pair: [Double]
    let pairColor: Color
    let range: ClosedRange<Double>?
    let height: CGFloat?
    let filled: Bool

    /// `height: nil` lets the caller size the sparkline. `filled` shades under a single series; a pair is never filled.
    public init(_ samples: [Double], color: Color, pairedWith pair: [Double] = [],
                pairColor: Color = EasyTokens.series5, range: ClosedRange<Double>? = nil,
                height: CGFloat? = EasyTokens.space8, filled: Bool = false) {
        self.samples = samples
        self.color = color
        self.pair = pair
        self.pairColor = pairColor
        self.range = range
        self.height = height
        self.filled = filled
    }

    public var body: some View {
        Canvas { context, size in
            let values = (samples + pair).filter(\.isFinite)
            let low = range?.lowerBound ?? values.min() ?? 0
            let high = range?.upperBound ?? values.max() ?? 1
            for (series, tint) in [(samples, color), (pair, pairColor)] where series.count > 1 {
                // Non-finite samples split the line into separate runs.
                var runs: [[CGPoint]] = [[]]
                for (i, sample) in series.enumerated() {
                    guard sample.isFinite else {
                        if !runs[runs.count - 1].isEmpty { runs.append([]) }
                        continue
                    }
                    let fraction = high > low ? ((sample - low) / (high - low)).clamped(0...1) : 0.5
                    runs[runs.count - 1].append(CGPoint(x: Double(i) / Double(series.count - 1) * size.width,
                                                        y: 1 + (1 - fraction) * max(0, size.height - 2)))
                }
                var line = Path()
                for run in runs where !run.isEmpty {
                    line.addLines(run)
                    if filled && pair.isEmpty && run.count > 1, let first = run.first, let last = run.last {
                        var area = Path()
                        area.addLines(run + [CGPoint(x: last.x, y: size.height), CGPoint(x: first.x, y: size.height)])
                        area.closeSubpath()
                        context.fill(area, with: .linearGradient(
                            Gradient(colors: [tint.opacity(0.22), tint.opacity(0)]),
                            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    }
                }
                context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }.frame(height: height).accessibilityLabel(Self.accessibilityName)
    }
}

public struct Meter: View {
    public enum Style { case bar, segments }
    let db: Double
    let style: Style
    @State private var peak = -Double.infinity
    @State private var peakDate = Date.distantPast
    @Environment(\.locale) private var locale

    public init(decibels: Double, style: Style = .bar) {
        db = decibels.clamped(-60...0)
        self.style = style
    }

    static func color(at db: Double) -> Color {
        db >= -1 ? T.danger : (db >= -6 ? T.warn : T.live)
    }

    public var body: some View {
        Group {
            if style == .segments {
                TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                    let held = max(db, peak - max(0, timeline.date.timeIntervalSince(peakDate) - 1.5) * 20)
                    VStack(spacing: 2) {
                        ForEach((0..<12).reversed(), id: \.self) { index in
                            let threshold = Self.segmentThreshold(index)
                            let lit = db >= threshold || (held >= threshold && held < Self.segmentThreshold(index + 1))
                            let color = Self.color(at: threshold)
                            RoundedRectangle(cornerRadius: 1).fill(lit ? color : T.ledOff)
                                .frame(width: 8, height: 5).shadow(color: lit ? color.opacity(0.5) : .clear, radius: 2)
                        }
                    }
                }.onChange(of: db, initial: true) { _, value in
                    let now = Date()
                    if value >= peak - max(0, now.timeIntervalSince(peakDate) - 1.5) * 20 {
                        peak = value
                        peakDate = now
                    }
                }
            } else {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.groove)
                        HStack(spacing: 0) {
                            ForEach([-60.0, -6, -1], id: \.self) { lower in
                                let upper: Double = lower == -60 ? -6 : (lower == -6 ? -1 : 0)
                                Self.color(at: lower).frame(width: proxy.size.width * (min(db, upper) - lower).clamped(0...60) / 60)
                            }
                        }.clipShape(Capsule())
                    }
                }.frame(height: 3)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(Self.accessibilityName)
            .accessibilityValue(MetricFormat.value(db, .decibels, locale: locale))
    }

    private static func segmentThreshold(_ index: Int) -> Double {
        // Give the last three LEDs to warning and clipping.
        switch index {
        case 0...8: -54 + Double(index) * 6
        case 9: -4
        case 10: -2
        case 11: -1
        default: .infinity
        }
    }
}

extension Sparkline {
    /// What VoiceOver calls the chart, in the app language.
    static var accessibilityName: String { L10n.history.text }
}

extension Meter {
    /// What VoiceOver calls the meter, in the app language.
    static var accessibilityName: String { L10n.signalLevel.text }
}
