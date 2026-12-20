import Foundation
import os

public enum MetricUnit: String, Sendable {
    case percent = "%", celsius = "°C", watts = "W", gigabytes = "GB", decibels = "dB"
    fileprivate var decimals: Int { self == .gigabytes ? 2 : (self == .watts || self == .decibels ? 1 : 0) }
    fileprivate var suffix: StaticString { switch self { case .percent: " %"; case .celsius: " °C"; case .watts: " W"; case .gigabytes: " GB"; case .decibels: " dB" } }
}

public enum MetricFormat {
    private static let preferredLanguage = Bundle.main.preferredLocalizations.first ?? "en"
    private static let byteRateSuffixes: [StaticString] = [" B/s", " kB/s", " MB/s", " GB/s", " TB/s", " PB/s", " EB/s"]
    public static var appLocale: Locale { LocaleCache.shared.appLocale() }
    static var localeBuildCount: Int { LocaleCache.shared.state.withLock(\.builds) }

    public static func appLocale(language: String, regionOf base: Locale) -> Locale {
        var c = Locale.Components(identifier: language)
        c.region = base.region; c.hourCycle = base.hourCycle; c.firstDayOfWeek = base.firstDayOfWeek; c.measurementSystem = base.measurementSystem
        return Locale(components: c)
    }
    public static func value(_ number: Double, _ unit: MetricUnit, locale: Locale = appLocale) -> String { format(number, decimals: unit.decimals, suffix: unit.suffix, locale: locale) }
    public static func compactPercent(_ number: Double, locale: Locale = appLocale) -> String { format(number, decimals: 0, suffix: "%", locale: locale) }
    public static func byteRate(_ bytesPerSecond: Double, locale: Locale = appLocale) -> String {
        var mag = bytesPerSecond, idx = 0
        while abs(mag) >= 1000 && idx < byteRateSuffixes.count - 1 { mag /= 1000; idx += 1 }
        return format(mag, decimals: idx <= 1 ? 0 : 1, suffix: byteRateSuffixes[idx], locale: locale)
    }

    public static func duration(_ seconds: TimeInterval, units: Int = 2, locale: Locale = appLocale) -> String {
        let clamped = seconds.isFinite ? max(0, seconds) : 0, maxUnits = max(1, units)
        if clamped < 86_400_000, let l = LocaleCache.shared.info(for: locale).duration {
            let t = Int(clamped); guard t > 0 else { return "0s" }
            let parts: [(Int, StaticString)] = [(t / 86_400, l.0), ((t % 86_400) / 3_600, l.1), ((t % 3_600) / 60, l.2), (t % 60, l.3)]
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 24) { buf in
                var n = 0, emitted = 0
                for (val, unit) in parts where val > 0 {
                    if emitted > 0 { buf[n] = 0x20; n += 1 }
                    writeUInt(val, into: buf, at: &n); writeStatic(unit, into: buf, at: &n)
                    emitted += 1; if emitted == maxUnits { break }
                }
                return String(decoding: UnsafeBufferPointer(start: buf.baseAddress, count: n), as: UTF8.self)
            }
        }
        return Duration.seconds(clamped).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: maxUnits, fractionalPart: .hide(rounded: .down)).locale(locale))
    }

    private static func format(_ value: Double, decimals: Int, suffix: StaticString, locale: Locale) -> String {
        let decByte = LocaleCache.shared.info(for: locale).decimalByte
        if decByte != 0, value.isFinite, abs(value) < 1000 {
            let scale: Double = decimals == 0 ? 1 : (decimals == 1 ? 10 : 100), scaled = value * scale, delta = abs(scaled - scaled.rounded(.down) - 0.5)
            if decimals == 0 || delta == 0 || delta >= 1e-9 {
                let rounded = scaled.rounded(.toNearestOrEven), mag = Int(abs(rounded)), intScale = Int(scale), intPart = mag / intScale
                if intPart < 1000 {
                    return String(unsafeUninitializedCapacity: 15) { buf in
                        var n = 0
                        if rounded.sign == .minus { buf[n] = 0x2D; n += 1 }
                        writeUInt(intPart, into: buf, at: &n)
                        if decimals > 0 {
                            let frac = mag % intScale; buf[n] = decByte; n += 1
                            if decimals == 2 { buf[n] = UInt8(48 + frac / 10); n += 1 }
                            buf[n] = UInt8(48 + frac % 10); n += 1
                        }
                        writeStatic(suffix, into: buf, at: &n); return n
                    }
                }
            }
        }
        return value.formatted(.number.locale(locale).precision(.fractionLength(decimals))) + "\(suffix)"
    }

    @inline(__always) private static func writeUInt(_ v: Int, into buf: UnsafeMutableBufferPointer<UInt8>, at n: inout Int) {
        if v >= 100 { buf[n] = UInt8(48 + v / 100); n += 1 }
        if v >= 10 { buf[n] = UInt8(48 + (v / 10) % 10); n += 1 }
        buf[n] = UInt8(48 + v % 10); n += 1
    }
    @inline(__always) private static func writeStatic(_ s: StaticString, into buf: UnsafeMutableBufferPointer<UInt8>, at n: inout Int) {
        for i in 0..<s.utf8CodeUnitCount { buf[n + i] = s.utf8Start[i] }; n += s.utf8CodeUnitCount
    }

    private final class LocaleCache: Sendable {
        typealias DurationUnits = (StaticString, StaticString, StaticString, StaticString)
        struct FastInfo: Sendable { let decimalByte: UInt8; let duration: DurationUnits? }
        struct State: Sendable { var appLocale: Locale?, appLocaleId = "", appLocaleInfo: FastInfo?, byId: [String: FastInfo] = [:], builds = 0 }
        static let shared = LocaleCache()
        let state = OSAllocatedUnfairLock(initialState: State())
        init() {
            NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
                self?.state.withLock { $0.appLocale = nil; $0.appLocaleId = ""; $0.appLocaleInfo = nil; $0.byId.removeAll(keepingCapacity: true) }
            }
        }
        func appLocale() -> Locale {
            if let cached = state.withLock({ $0.appLocale }) { return cached }
            let c = MetricFormat.appLocale(language: MetricFormat.preferredLanguage, regionOf: .autoupdatingCurrent), i = Self.makeInfo(for: c), id = c.identifier
            return state.withLock { s in if let h = s.appLocale { return h }; s.appLocale = c; s.appLocaleId = id; s.appLocaleInfo = i; s.byId[id] = i; s.builds += 1; return c }
        }
        func info(for locale: Locale) -> FastInfo {
            let id = locale.identifier
            if let hit = state.withLock({ ($0.appLocaleId == id ? $0.appLocaleInfo : nil) ?? $0.byId[id] }) { return hit }
            let computed = Self.makeInfo(for: locale)
            return state.withLock { s in if s.byId.count >= 64 { s.byId.removeAll(keepingCapacity: true) }; s.byId[id] = computed; return computed }
        }
        private static func makeInfo(for locale: Locale) -> FastInfo {
            let latin = locale.numberingSystem.identifier == "latn", sep = locale.decimalSeparator?.utf8
            let units: DurationUnits? = switch (latin, locale.language.languageCode?.identifier) { case (true, "en"): ("d", "h", "m", "s"); case (true, "de"): ("d", "h", "min", "s"); default: nil }
            return FastInfo(decimalByte: (latin && sep?.count == 1) ? (sep?.first ?? 0) : 0, duration: units)
        }
    }
}
