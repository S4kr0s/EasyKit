import AppKit
import SwiftUI
import Testing
import EasyKit

/// Compare every ring's bounding box separately so an omitted small ring fails the test.
/// Allow subpixel rasterization and text shaping differences between Chromium and SwiftUI.
@Test @MainActor func ringReferenceSnapshots() throws {
    for theme in ["light", "dark"] {
        let scheme: ColorScheme = theme == "light" ? .light : .dark
        let view = HStack(spacing: EasyTokens.space4) {
            RingGauge(percent: 14, color: EasyTokens.series1)
            RingGauge(percent: 65, color: EasyTokens.series2)
            RingGauge(percent: 73, color: EasyTokens.series3)
            RingGauge(percent: 91, color: EasyTokens.series4)
            RingGauge(percent: 72, color: EasyTokens.series3, size: .large)
            RingGauge(percent: 14, color: EasyTokens.series1, size: .large)
        }.padding(EasyTokens.space4).background(EasyTokens.surfacePanel)
            .environment(\.colorScheme, scheme).environment(\.locale, Locale(identifier: "en"))
        let actual = try #require(ImageRenderer(content: view).cgImage)
        let url = try #require(Bundle.module.url(forResource: "rings-" + theme, withExtension: "png",
                                                  subdirectory: "References"))
        let reference = try #require(NSBitmapImageRep(data: Data(contentsOf: url))?.cgImage)
        #expect(actual.width == reference.width && actual.height == reference.height)
        let a = try pixels(actual)
        let b = try pixels(reference)
        let inset = Int(EasyTokens.space4)
        let small = Int(EasyTokens.ringSm)
        let large = Int(EasyTokens.ringLg)
        #expect(reference.height == large + 2 * inset)
        var x = inset
        for diameter in [small, small, small, small, large, large] {
            let top = (reference.height - diameter) / 2
            var difference = 0
            for y in top..<(top + diameter) {
                for column in x..<(x + diameter) {
                    let offset = 4 * (y * actual.width + column)
                    for c in 0..<3 { difference += abs(Int(a[offset + c]) - Int(b[offset + c])) }
                }
            }
            let mean = Double(difference) / Double(diameter * diameter * 3)
            #expect(mean < 11, "\(theme) ring at \(x), mean channel error \(mean)")
            x += diameter + inset
        }
    }
}

private func pixels(_ image: CGImage) throws -> [UInt8] {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                                         bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    return Array(UnsafeBufferPointer(start: data, count: image.width * image.height * 4))
}
