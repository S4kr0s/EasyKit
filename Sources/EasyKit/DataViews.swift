import SwiftUI

typealias T = EasyTokens

extension Double {
    func clamped(_ limits: ClosedRange<Double>) -> Double {
        isNaN ? limits.lowerBound : min(max(self, limits.lowerBound), limits.upperBound)
    }
}

public struct RingGauge: View, Equatable {
    public enum Size: Equatable, Sendable { case small, large }
    let percent: Double
    let color: Color
    let size: Size
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(percent: Double, color: Color, size: Size = .small) {
        self.percent = percent.clamped(0...100); self.color = color; self.size = size
    }

    public nonisolated static func == (lhs: RingGauge, rhs: RingGauge) -> Bool {
        lhs.percent == rhs.percent && lhs.color == rhs.color && lhs.size == rhs.size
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
                .monospacedDigit().foregroundStyle(T.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(MetricFormat.value(percent, .percent, locale: locale))
    }
}

public struct Sparkline: View, Equatable {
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
        self.samples = samples; self.color = color; self.pair = pair; self.pairColor = pairColor
        self.range = range; self.height = height; self.filled = filled
    }

    public var body: some View {
        Canvas { context, size in
            let (low, high) = Self.bounds(samples, pair, range)
            Self.draw(samples, tint: color, fill: filled && pair.isEmpty, low: low, high: high, size: size, in: &context)
            Self.draw(pair, tint: pairColor, fill: false, low: low, high: high, size: size, in: &context)
        }.frame(height: height).accessibilityLabel(Self.accessibilityName)
    }

    private static func bounds(_ a: [Double], _ b: [Double], _ range: ClosedRange<Double>?) -> (Double, Double) {
        if let range { return (range.lowerBound, range.upperBound) }
        var low = Double.infinity, high = -Double.infinity
        for v in a where v.isFinite { if v < low { low = v }; if v > high { high = v } }
        for v in b where v.isFinite { if v < low { low = v }; if v > high { high = v } }
        return (low.isFinite ? low : 0, high.isFinite ? high : 1)
    }

    private static func draw(_ series: [Double], tint: Color, fill: Bool, low: Double, high: Double,
                             size: CGSize, in context: inout GraphicsContext) {
        guard series.count > 1 else { return }
        let span = high - low, xStep = size.width / Double(series.count - 1), ySpan = max(0, size.height - 2)
        var line = Path(), area = Path(), runStart = CGPoint.zero, lastX = 0.0, runCount = 0, hasFill = false
        func closeRun() {
            if fill && runCount > 1 {
                area.addLine(to: CGPoint(x: lastX, y: size.height))
                area.addLine(to: CGPoint(x: runStart.x, y: size.height))
                area.closeSubpath()
                hasFill = true
            }
            runCount = 0
        }
        // Non-finite samples split the line into separate runs without allocating intermediate arrays.
        for i in series.indices {
            let sample = series[i]
            guard sample.isFinite else { closeRun(); continue }
            let fraction = span > 0 ? ((sample - low) / span).clamped(0...1) : 0.5
            let pt = CGPoint(x: Double(i) * xStep, y: 1 + (1 - fraction) * ySpan)
            if runCount == 0 {
                line.move(to: pt); runStart = pt
            } else {
                line.addLine(to: pt)
                if fill { if runCount == 1 { area.move(to: runStart) }; area.addLine(to: pt) }
            }
            lastX = pt.x; runCount += 1
        }
        closeRun()
        if hasFill {
            context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
        context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    }
}

public struct Meter: View {
    public enum Style { case bar, segments }
    let db: Double
    let style: Style
    @State private var peak = -Double.infinity
    @State private var peakDate = Date.distantPast
    @Environment(\.locale) private var locale

    public init(decibels: Double, style: Style = .bar) { db = decibels.clamped(-60...0); self.style = style }

    static func color(at db: Double) -> Color { db >= -1 ? T.danger : (db >= -6 ? T.warn : T.live) }
    static func heldPeak(db: Double, peak: Double, peakDate: Date, at date: Date) -> Double {
        max(db, peak - max(0, date.timeIntervalSince(peakDate) - 1.5) * 20)
    }

    public var body: some View {
        Group {
            if style == .segments { segmentsView } else { barView }
        }.accessibilityElement(children: .ignore).accessibilityLabel(Self.accessibilityName)
            .accessibilityValue(MetricFormat.value(db, .decibels, locale: locale))
    }

    private var barView: some View {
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

    private var segmentsView: some View {
        Group {
            if peak > db {
                let start = peakDate.addingTimeInterval(1.5), end = start.addingTimeInterval((peak - db) / 20)
                TimelineView(PeakDecaySchedule(decayStart: start, decayEnd: end)) { timeline in
                    segmentCanvas(held: Self.heldPeak(db: db, peak: peak, peakDate: peakDate, at: timeline.date))
                }.task(id: peakDate) {
                    while !Task.isCancelled && peak > db {
                        let remaining = 1.5 + (peak - db) / 20 - Date().timeIntervalSince(peakDate)
                        if remaining <= 0 { peak = db; return }
                        try? await Task.sleep(for: .seconds(remaining + 0.05))
                    }
                }
            } else {
                segmentCanvas(held: db)
            }
        }.onChange(of: db, initial: true) { _, value in
            let now = Date()
            if value >= peak - max(0, now.timeIntervalSince(peakDate) - 1.5) * 20 { peak = value; peakDate = now }
        }
    }

    private func segmentCanvas(held: Double) -> some View {
        Canvas { context, _ in
            var off = Path(), live = Path(), warn = Path(), danger = Path()
            let corner = CGSize(width: 1, height: 1)
            for row in 0..<12 {
                let index = 11 - row, threshold = Self.segmentThreshold(index)
                let lit = db >= threshold || (held >= threshold && held < Self.segmentThreshold(index + 1))
                let rect = CGRect(x: 4, y: 4 + CGFloat(row) * 7, width: 8, height: 5)
                if !lit { off.addRoundedRect(in: rect, cornerSize: corner) }
                else if threshold >= -1 { danger.addRoundedRect(in: rect, cornerSize: corner) }
                else if threshold >= -6 { warn.addRoundedRect(in: rect, cornerSize: corner) }
                else { live.addRoundedRect(in: rect, cornerSize: corner) }
            }
            if !off.isEmpty { context.fill(off, with: .color(T.ledOff)) }
            for (path, color) in [(live, T.live), (warn, T.warn), (danger, T.danger)] where !path.isEmpty {
                context.drawLayer { layer in
                    layer.addFilter(.shadow(color: color.opacity(0.5), radius: 2))
                    layer.fill(path, with: .color(color))
                }
            }
        }
        // Oversized canvas lets the 2 pt LED glow bleed without changing the 8 × 82 layout box.
        .frame(width: 16, height: 90).frame(width: 8, height: 82)
    }

    private static func segmentThreshold(_ index: Int) -> Double {
        // Give the last three LEDs to warning and clipping.
        switch index { case 0...8: -54 + Double(index) * 6; case 9: -4; case 10: -2; case 11: -1; default: .infinity }
    }
}

/// Emits zero ticks during the 1.5 s peak hold and stops automatically once the peak has decayed to `db`.
struct PeakDecaySchedule: TimelineSchedule {
    let decayStart: Date
    let decayEnd: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        guard startDate < decayEnd else { return [startDate] }
        let step = mode == .lowFrequency ? 0.5 : 0.1
        var dates = [startDate], cursor = startDate < decayStart ? decayStart : startDate.addingTimeInterval(step)
        while cursor < decayEnd { dates.append(cursor); cursor = cursor.addingTimeInterval(step) }
        dates.append(decayEnd)
        return dates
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
