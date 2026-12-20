import SwiftUI

typealias T = EasyTokens

extension Double { func clamped(_ r: ClosedRange<Double>) -> Double { isNaN ? r.lowerBound : min(max(self, r.lowerBound), r.upperBound) } }

public struct RingGauge: View, Equatable {
    public enum Size: Equatable, Sendable { case small, large }
    let percent: Double, color: Color, size: Size
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(percent: Double, color: Color, size: Size = .small) { self.percent = percent.clamped(0...100); self.color = color; self.size = size }
    public nonisolated static func == (l: RingGauge, r: RingGauge) -> Bool { l.percent == r.percent && l.color == r.color && l.size == r.size }
    public var body: some View {
        let d = size == .small ? T.ringSm : T.ringLg, w = size == .small ? T.ringSmStroke : T.ringLgStroke
        ZStack {
            Circle().strokeBorder(T.track, lineWidth: w)
            Circle().inset(by: w / 2).trim(from: 0, to: percent / 100)
                .stroke(color, style: StrokeStyle(lineWidth: w, lineCap: .round)).rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: percent)
            Text(MetricFormat.compactPercent(percent, locale: locale)).font(size == .small ? T.ringValueSm : T.ringValueLg).monospacedDigit().foregroundStyle(T.ink).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(width: d, height: d).accessibilityElement(children: .ignore).accessibilityValue(MetricFormat.value(percent, .percent, locale: locale))
    }
}

public struct Sparkline: View, Equatable {
    static var accessibilityName: String { L10n.history.text }
    let samples: [Double], color: Color, pair: [Double], pairColor: Color, range: ClosedRange<Double>?, height: CGFloat?, filled: Bool
    public init(_ samples: [Double], color: Color, pairedWith pair: [Double] = [], pairColor: Color = EasyTokens.series5,
                range: ClosedRange<Double>? = nil, height: CGFloat? = EasyTokens.space8, filled: Bool = false) {
        self.samples = samples; self.color = color; self.pair = pair; self.pairColor = pairColor; self.range = range; self.height = height; self.filled = filled
    }
    public var body: some View {
        Canvas { ctx, size in
            let (lo, hi) = Self.bounds(samples, pair, range)
            Self.draw(samples, tint: color, fill: filled && pair.isEmpty, low: lo, high: hi, size: size, in: &ctx)
            Self.draw(pair, tint: pairColor, fill: false, low: lo, high: hi, size: size, in: &ctx)
        }.frame(height: height).accessibilityLabel(Self.accessibilityName)
    }
    private static func bounds(_ a: [Double], _ b: [Double], _ range: ClosedRange<Double>?) -> (Double, Double) {
        if let range { return (range.lowerBound, range.upperBound) }
        var lo = Double.infinity, hi = -Double.infinity
        for s in [a, b] { for v in s where v.isFinite { lo = min(lo, v); hi = max(hi, v) } }
        return (lo.isFinite ? lo : 0, hi.isFinite ? hi : 1)
    }
    private static func draw(_ series: [Double], tint: Color, fill: Bool, low: Double, high: Double, size: CGSize, in ctx: inout GraphicsContext) {
        guard series.count > 1 else { return }
        let span = high - low, xStep = size.width / Double(series.count - 1), ySpan = max(0, size.height - 2)
        var line = Path(), area = Path(), runStart = CGPoint.zero, lastX = 0.0, runCount = 0, hasFill = false
        func closeRun() {
            if fill && runCount > 1 { area.addLine(to: CGPoint(x: lastX, y: size.height)); area.addLine(to: CGPoint(x: runStart.x, y: size.height)); area.closeSubpath(); hasFill = true }
            runCount = 0
        }
        for (i, sample) in series.enumerated() {
            guard sample.isFinite else { closeRun(); continue }
            let pt = CGPoint(x: Double(i) * xStep, y: 1 + (1 - (span > 0 ? ((sample - low) / span).clamped(0...1) : 0.5)) * ySpan)
            if runCount == 0 { line.move(to: pt); runStart = pt }
            else { line.addLine(to: pt); if fill { if runCount == 1 { area.move(to: runStart) }; area.addLine(to: pt) } }
            lastX = pt.x; runCount += 1
        }
        closeRun()
        if hasFill { ctx.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))) }
        ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    }
}

public struct Meter: View {
    public enum Style { case bar, segments }
    static var accessibilityName: String { L10n.signalLevel.text }
    let db: Double, style: Style
    @State private var peak = -Double.infinity
    @State private var peakDate = Date.distantPast
    @Environment(\.locale) private var locale
    public init(decibels: Double, style: Style = .bar) { db = decibels.clamped(-60...0); self.style = style }
    static func color(at db: Double) -> Color { db >= -1 ? T.danger : (db >= -6 ? T.warn : T.live) }
    static func heldPeak(db: Double, peak: Double, peakDate: Date, at date: Date) -> Double { max(db, peak - max(0, date.timeIntervalSince(peakDate) - 1.5) * 20) }

    public var body: some View {
        Group { if style == .segments { segmentsView } else { barView } }
            .accessibilityElement(children: .ignore).accessibilityLabel(Self.accessibilityName)
            .accessibilityValue(MetricFormat.value(db, .decibels, locale: locale))
    }
    private var barView: some View {
        GeometryReader { p in
            ZStack(alignment: .leading) {
                Capsule().fill(T.groove)
                HStack(spacing: 0) {
                    ForEach([-60.0, -6, -1], id: \.self) { lo in
                        Self.color(at: lo).frame(width: p.size.width * (min(db, lo == -60 ? -6 : (lo == -6 ? -1 : 0)) - lo).clamped(0...60) / 60)
                    }
                }.clipShape(Capsule())
            }
        }.frame(height: 3)
    }
    private var segmentsView: some View {
        Group {
            if peak > db {
                let start = peakDate.addingTimeInterval(1.5), end = start.addingTimeInterval((peak - db) / 20)
                TimelineView(PeakDecaySchedule(decayStart: start, decayEnd: end)) { segmentCanvas(held: Self.heldPeak(db: db, peak: peak, peakDate: peakDate, at: $0.date)) }
                    .task(id: peakDate) {
                        while !Task.isCancelled && peak > db {
                            let rem = 1.5 + (peak - db) / 20 - Date().timeIntervalSince(peakDate)
                            if rem <= 0 { peak = db; return }; try? await Task.sleep(for: .seconds(rem + 0.05))
                        }
                    }
            } else { segmentCanvas(held: db) }
        }.onChange(of: db, initial: true) { _, val in let now = Date(); if val >= peak - max(0, now.timeIntervalSince(peakDate) - 1.5) * 20 { peak = val; peakDate = now } }
    }
    private func segmentCanvas(held: Double) -> some View {
        Canvas { ctx, _ in
            var off = Path(), live = Path(), warn = Path(), danger = Path()
            let corner = CGSize(width: 1, height: 1)
            for row in 0..<12 {
                let idx = 11 - row, th = Self.threshold(idx), lit = db >= th || (held >= th && held < Self.threshold(idx + 1))
                let rect = CGRect(x: 4, y: 4 + CGFloat(row) * 7, width: 8, height: 5)
                if !lit { off.addRoundedRect(in: rect, cornerSize: corner) }
                else if th >= -1 { danger.addRoundedRect(in: rect, cornerSize: corner) }
                else if th >= -6 { warn.addRoundedRect(in: rect, cornerSize: corner) }
                else { live.addRoundedRect(in: rect, cornerSize: corner) }
            }
            if !off.isEmpty { ctx.fill(off, with: .color(T.ledOff)) }
            for (path, color) in [(live, T.live), (warn, T.warn), (danger, T.danger)] where !path.isEmpty {
                ctx.drawLayer { l in l.addFilter(.shadow(color: color.opacity(0.5), radius: 2)); l.fill(path, with: .color(color)) }
            }
        }.frame(width: 16, height: 90).frame(width: 8, height: 82)
    }
    private static func threshold(_ i: Int) -> Double { switch i { case 0...8: -54 + Double(i) * 6; case 9: -4; case 10: -2; case 11: -1; default: .infinity } }
}

struct PeakDecaySchedule: TimelineSchedule {
    let decayStart: Date, decayEnd: Date
    func entries(from start: Date, mode: TimelineScheduleMode) -> [Date] {
        guard start < decayEnd else { return [start] }
        let step = mode == .lowFrequency ? 0.5 : 0.1
        var dates = [start], cur = start < decayStart ? decayStart : start.addingTimeInterval(step)
        while cur < decayEnd { dates.append(cur); cur = cur.addingTimeInterval(step) }
        return dates + [decayEnd]
    }
}
