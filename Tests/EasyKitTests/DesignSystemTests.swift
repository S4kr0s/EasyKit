import AppKit
import SwiftUI
import Testing
@testable import EasyKit

private func rgba(_ color: Color, _ appearance: NSAppearance.Name) throws -> [Int] {
    var channels: [Int] = []
    try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
        if let c = NSColor(color).usingColorSpace(.sRGB) {
            channels = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
        }
    }
    return try #require(channels.count == 4 ? channels : nil)
}

/// Every neutral is pure graphite (R = G = B) in both themes.
@Test func neutralsHaveNoColourCast() throws {
    let neutrals: [(String, Color)] = [
        ("surfaceWindow", EasyTokens.surfaceWindow), ("surfaceCard", EasyTokens.surfaceCard),
        ("surfaceCardHover", EasyTokens.surfaceCardHover), ("surfacePanel", EasyTokens.surfacePanel),
        ("glassFill", EasyTokens.glassFill), ("glassTint", EasyTokens.glassTint),
        ("surfaceTile", EasyTokens.surfaceTile), ("surfaceTileHover", EasyTokens.surfaceTileHover),
        ("controlShade", EasyTokens.controlShade), ("knobShade", EasyTokens.knobShade), ("ink", EasyTokens.ink),
        ("inkSecondary", EasyTokens.inkSecondary), ("inkDisabled", EasyTokens.inkDisabled),
        ("rubber", EasyTokens.rubber), ("rubberShade", EasyTokens.rubberShade), ("console", EasyTokens.console),
        ("metal", EasyTokens.metal), ("metalShade", EasyTokens.metalShade), ("onFill", EasyTokens.onFill),
    ]
    for (name, color) in neutrals {
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            let c = try rgba(color, appearance)
            #expect(c[0] == c[1] && c[1] == c[2], "\(name) in \(appearance.rawValue): \(c)")
        }
    }
}

@Test func tokensMatchTheSpec() throws {
    #expect(try rgba(EasyTokens.surfaceWindow, .darkAqua) == [0x15, 0x15, 0x15, 255])
    #expect(try rgba(EasyTokens.surfaceCard, .darkAqua) == [0x1e, 0x1e, 0x1e, 255])
    #expect(try rgba(EasyTokens.surfaceCard, .aqua) == [255, 255, 255, 255])
    #expect(try rgba(EasyTokens.series1, .darkAqua) == [0x4f, 0xa3, 0xe3, 255])
    #expect(try rgba(EasyTokens.warn, .darkAqua) == [0xe5, 0x9a, 0x38, 255])
    // Deprecated domain tokens carry their series value, so 0.1 apps calm down without code changes.
    #expect(try rgba(EasyTokens.domainCpu, .darkAqua) == rgba(EasyTokens.series1, .darkAqua))
    #expect(try rgba(EasyTokens.domainNetUp, .aqua) == rgba(EasyTokens.series5, .aqua))
    // FloatingPanelController hands NSColor(token) to AppKit, so the appearance must survive the round trip.
    #expect(try rgba(EasyTokens.glassTint, .darkAqua) != rgba(EasyTokens.glassTint, .aqua))
    #expect(EasyTokens.ringSm == 36 && EasyTokens.ringSmStroke == 3.2)
    #expect(EasyTokens.ringLg == 64 && EasyTokens.ringLgStroke == 6)
    #expect(EasyTokens.radiusLg == 24 && EasyTokens.radiusXl == 20)
    #expect(EasyTokens.radiusCard == 16 && EasyTokens.radiusPanel == 20)
}

@Test func anchorsPanelUnderStatusItemOnItsScreen() {
    let size = CGSize(width: 340, height: 400)
    // Main screen 1512 × 982 with a 37 pt menu bar.
    let main = CGRect(x: 0, y: 0, width: 1512, height: 945)
    let mid = FloatingPanelController.frame(for: size, below: CGRect(x: 1000, y: 945, width: 30, height: 37), in: main)
    #expect(mid == CGRect(x: 845, y: 539, width: 340, height: 400))
    // An item near the right edge keeps the panel on screen with an 8 pt margin.
    let right = FloatingPanelController.frame(for: size, below: CGRect(x: 1490, y: 945, width: 22, height: 37), in: main)
    #expect(right.maxX == main.maxX - 8)
    // A second display left of and above the main one (negative origin).
    let side = CGRect(x: -1920, y: 200, width: 1920, height: 1055)
    let left = FloatingPanelController.frame(for: size, below: CGRect(x: -1910, y: 1255, width: 24, height: 25), in: side)
    #expect(left.minX == side.minX + 8 && left.maxY == side.maxY - 6 && side.contains(left))
    // Taller than the screen: clamp the height so header and footer stay reachable.
    let short = CGRect(x: 0, y: 0, width: 1280, height: 300)
    let clamped = FloatingPanelController.frame(for: CGSize(width: 340, height: 900),
                                                below: CGRect(x: 600, y: 300, width: 30, height: 24), in: short)
    #expect(clamped.height == 300 - 6 - 8 && clamped.minY == 8)
    // Fractional ideal heights keep the top edge put and never clip content.
    for height in [400.2, 400.5, 400.8] {
        let frame = FloatingPanelController.frame(for: CGSize(width: 340, height: height),
                                                  below: CGRect(x: 1000, y: 945, width: 30, height: 37), in: main)
        #expect(frame.maxY == 939 && frame.height == 401)
    }
}

@MainActor private func render(_ view: some View, scheme: ColorScheme = .dark) throws -> (CGImage, [UInt8]) {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
    let image = try #require(renderer.cgImage)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                         bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    return (image, Array(UnsafeBufferPointer(start: data, count: image.width * image.height * 4)))
}

@Test @MainActor func sparklineFillsOnlyASingleSeries() throws {
    let rising = [0.0, 1, 2, .nan, 3, 4, 5]
    func alphaBelowLine(_ view: some View) throws -> Int {
        let (image, pixels) = try render(view.frame(width: 120))
        #expect(image.height == 44)
        // Bottom-left area, well under the rising line.
        return Int(pixels[4 * ((image.height - 3) * image.width + 20) + 3])
    }
    #expect(try alphaBelowLine(Sparkline(rising, color: EasyTokens.series1, height: 44, filled: true)) > 0)
    #expect(try alphaBelowLine(Sparkline(rising, color: EasyTokens.series1, height: 44)) == 0)
    #expect(try alphaBelowLine(Sparkline(rising, color: EasyTokens.series1, pairedWith: rising.reversed(),
                                         height: 44, filled: true)) == 0)
    // height: nil leaves sizing to the caller.
    #expect(try render(Sparkline(rising, color: EasyTokens.series1, height: nil).frame(width: 120, height: 44)).0.height == 44)
}

@Test @MainActor func cardsAndPanelsRender() throws {
    let card = DashboardCard("Power", systemImage: "bolt", action: {}) {
        Text("28.0 W").font(EasyTokens.metricHero)
    } trailing: {
        Text("24h")
    }.frame(width: 300)
    let (cardImage, cardPixels) = try render(card)
    #expect(cardImage.width == 300)
    // The card body is opaque surfaceCard (#1e1e1e) in dark mode.
    let centre = 4 * ((cardImage.height - 6) * cardImage.width + 150)
    #expect(Array(cardPixels[centre..<(centre + 4)]) == [0x1e, 0x1e, 0x1e, 255])
    _ = try render(DashboardCard("Memory", systemImage: "memorychip") { Text("48.2 GB") }.frame(width: 300))
    // A host-backed panel draws no material of its own: its corners stay transparent.
    let panel = Panel("EasyVolume", settings: {}, quit: {}, hostBacked: true) { Text("Row") }
    let (panelImage, panelPixels) = try render(panel)
    #expect(panelImage.width == Int(EasyTokens.panelWidth))
    #expect(panelPixels[4 * (panelImage.width * panelImage.height / 2) + 3] == 0)
}

/// Every section shows (not only the first top-level view), the body hugs its content, and a host that
/// proposes less, or a maxBodyHeight, makes the sections scroll while header and footer keep their size.
@Test @MainActor func panelBodyHugsContentWithinTheHostBudget() throws {
    func panel(rows: Int, cap: CGFloat? = nil) -> some View {
        Panel("EasyVolume", settings: {}, quit: {}, hostBacked: true, maxBodyHeight: cap) {
            ForEach(0..<rows, id: \.self) { _ in Color.gray.frame(height: 40) }
        }
    }
    func height(_ view: some View, proposed: CGFloat? = nil) throws -> Int {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: nil, height: proposed)
        return try #require(renderer.cgImage).height
    }
    let two = try height(panel(rows: 2))
    let six = try height(panel(rows: 6))
    #expect(six - two == 4 * (40 + Int(EasyTokens.space2)))
    #expect(try height(panel(rows: 6, cap: 100)) == two - (2 * 40 + Int(EasyTokens.space2)) + 100)
    #expect(try height(panel(rows: 6), proposed: 250) == 250)
}

@Test @MainActor func ringGaugeAndSparklineAreEquatableAndHandleEdgeCases() throws {
    #expect(RingGauge(percent: 50, color: EasyTokens.series1) == RingGauge(percent: 50, color: EasyTokens.series1))
    #expect(RingGauge(percent: 50, color: EasyTokens.series1) != RingGauge(percent: 60, color: EasyTokens.series1))
    #expect(RingGauge(percent: 50, color: EasyTokens.series1, size: .small) != RingGauge(percent: 50, color: EasyTokens.series1, size: .large))
    #expect(Sparkline([1, 2, 3], color: EasyTokens.series1) == Sparkline([1, 2, 3], color: EasyTokens.series1))
    #expect(Sparkline([1, 2, 3], color: EasyTokens.series1, filled: true) != Sparkline([1, 2, 3], color: EasyTokens.series1))
    // Single-point runs, all-NaN, empty and flat lines render cleanly without intermediate arrays.
    for samples in [[], [1.0], [.nan, .nan], [5.0, 5, 5], [0.0, .nan, 1, 2, .nan, 3]] {
        let (img, _) = try render(Sparkline(samples, color: EasyTokens.series1, height: 32, filled: true).frame(width: 100))
        #expect(img.width == 100 && img.height == 32)
    }
}

@Test @MainActor func meterSegmentsCanvasAndBoundedPeakDecaySchedule() throws {
    let t0 = Date(timeIntervalSinceReferenceDate: 10_000)
    let start = t0.addingTimeInterval(1.5)
    let end = start.addingTimeInterval(1.0) // 20 dB drop at 20 dB/s = 1.0 s decay
    let schedule = PeakDecaySchedule(decayStart: start, decayEnd: end)
    let dates = schedule.entries(from: t0, mode: .normal)
    // Zero ticks during the 1.5 s hold: jumps straight from t0 to decayStart, then ends at decayEnd.
    #expect(dates.first == t0)
    #expect(dates.count >= 2 && dates[1] == start)
    #expect(dates.last == end)
    #expect(dates.count <= 14)
    #expect(schedule.entries(from: end.addingTimeInterval(1), mode: .normal) == [end.addingTimeInterval(1)])

    #expect(Meter.heldPeak(db: -30, peak: -10, peakDate: t0, at: t0.addingTimeInterval(1.4)) == -10)
    #expect(Meter.heldPeak(db: -30, peak: -10, peakDate: t0, at: t0.addingTimeInterval(2.0)) == -20)
    #expect(Meter.heldPeak(db: -30, peak: -10, peakDate: t0, at: t0.addingTimeInterval(3.0)) == -30)

    let (img, pixels) = try render(Meter(decibels: -3, style: .segments))
    #expect(img.width == 8 && img.height == 82)
    #expect(pixels.contains { $0 > 0 })
}

@Test @MainActor func knobAndFaderClampInvalidRangesWithoutTrapping() throws {
    var knobVal = 5.0
    let knobBinding = Binding(get: { knobVal }, set: { knobVal = $0 })
    for (range, step) in [(0.0...0.0, 0.0), (5.0...5.0, -2.0), (-.infinity...10.0, .nan)] {
        let knob = Knob("Pan", value: knobBinding, in: range, defaultValue: 0, step: step) { "\($0)" }
        #expect(knob.range.upperBound > knob.range.lowerBound)
        #expect(knob.step > 0)
        _ = try render(knob)
    }

    var dbVal = 0.0
    let faderBinding = Binding(get: { dbVal }, set: { dbVal = $0 })
    for range in [0.0...12.0, -60.0...0.0, 1.0...5.0, -.infinity...Double.infinity] {
        let fader = Fader("Gain", decibels: faderBinding, in: range)
        #expect(fader.range.lowerBound < 0 && fader.range.upperBound > 0)
        _ = try render(fader)
    }
}

@Test @MainActor func floatingPanelCleansUpOnDeinit() async throws {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    defer { NSStatusBar.system.removeStatusItem(statusItem) }
    guard let button = statusItem.button else { return }

    weak var weakController: FloatingPanelController?
    autoreleasepool {
        let controller = FloatingPanelController { Text("Panel") }
        weakController = controller
        controller.show(relativeTo: button)
        #expect(controller.activeMonitorCount > 0)
        controller.close()
        #expect(controller.activeMonitorCount == 0)
        // Also open again and drop without calling close() to exercise Teardown.deinit.
        controller.show(relativeTo: button)
        #expect(controller.activeMonitorCount > 0)
    }
    for _ in 0..<20 where weakController != nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(weakController == nil, "FloatingPanelController deallocates cleanly with no retain cycles")
}
