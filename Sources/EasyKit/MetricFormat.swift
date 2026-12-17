import Foundation
import os

public enum MetricUnit: String, Sendable {
    case percent = "%", celsius = "°C", watts = "W", gigabytes = "GB", decibels = "dB"

    fileprivate var decimals: Int { self == .gigabytes ? 2 : (self == .watts || self == .decibels ? 1 : 0) }
    fileprivate var suffix: StaticString {
        switch self {
        case .percent: " %"
        case .celsius: " °C"
        case .watts: " W"
        case .gigabytes: " GB"
        case .decibels: " dB"
        }
    }
}

public enum MetricFormat {
    private static let preferredLanguage = Bundle.main.preferredLocalizations.first ?? "en"
    private static let byteRateSuffixes: [StaticString] = [" B/s", " kB/s", " MB/s", " GB/s", " TB/s", " PB/s", " EB/s"]

    /// The app's UI language (the bundle localization in use) with the user's region and clock/calendar
    /// preferences. An English-only app on a German Mac formats `48,2 GB` with regional separators but
    /// writes durations and dates in English (`4d 16h`, `Tue 15:40`). Cached and invalidated on locale changes.
    public static var appLocale: Locale { LocaleCache.shared.appLocale() }

    /// Compose `language` (a localization identifier such as `en` or `de`) with the region, hour cycle,
    /// first weekday and measurement system of `base`.
    public static func appLocale(language: String, regionOf base: Locale) -> Locale {
        var c = Locale.Components(identifier: language)
        c.region = base.region
        c.hourCycle = base.hourCycle
        c.firstDayOfWeek = base.firstDayOfWeek
        c.measurementSystem = base.measurementSystem
        return Locale(components: c)
    }

    /// Percent is expressed in percentage points, e.g. 14 for 14 %.
    public static func value(_ number: Double, _ unit: MetricUnit, locale: Locale = appLocale) -> String {
        format(number, decimals: unit.decimals, suffix: unit.suffix, locale: locale)
    }

    /// A whole percent with no space before the sign (`17%`), for ring gauges and other tight spots.
    /// Percentage points, like `value(_:_:locale:)`.
    public static func compactPercent(_ number: Double, locale: Locale = appLocale) -> String {
        format(number, decimals: 0, suffix: "%", locale: locale)
    }

    /// A narrow duration with at most `units` units, truncated so it never overstates: `4d 16h`, `5m 12s`, `42s`.
    /// Negative and non-finite input reads as zero.
    public static func duration(_ seconds: TimeInterval, units: Int = 2, locale: Locale = appLocale) -> String {
        let clamped = seconds.isFinite ? max(0, seconds) : 0
        let maxUnits = max(1, units)
        if clamped < 86_400_000, let labels = LocaleCache.shared.info(for: locale).duration {
            let total = Int(clamped)
            guard total > 0 else { return "0s" }
            let parts: [(Int, StaticString)] = [
                (total / 86_400, labels.0), ((total % 86_400) / 3_600, labels.1),
                ((total % 3_600) / 60, labels.2), (total % 60, labels.3),
            ]
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 24) { buf in
                var n = 0, emitted = 0
                for (value, unit) in parts where value > 0 {
                    if emitted > 0 { buf[n] = 0x20; n += 1 }
                    writeUInt(value, into: buf, at: &n)
                    writeStatic(unit, into: buf, at: &n)
                    emitted += 1
                    if emitted == maxUnits { break }
                }
                return String(decoding: UnsafeBufferPointer(start: buf.baseAddress, count: n), as: UTF8.self)
            }
        }
        return Duration.seconds(clamped).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow,
                   maximumUnitCount: maxUnits, fractionalPart: .hide(rounded: .down)).locale(locale))
    }

    public static func byteRate(_ bytesPerSecond: Double, locale: Locale = appLocale) -> String {
        var magnitude = bytesPerSecond, index = 0
        while abs(magnitude) >= 1000 && index < byteRateSuffixes.count - 1 { magnitude /= 1000; index += 1 }
        return format(magnitude, decimals: index <= 1 ? 0 : 1, suffix: byteRateSuffixes[index], locale: locale)
    }

    private static func format(_ value: Double, decimals: Int, suffix: StaticString, locale: Locale) -> String {
        let decimalByte = LocaleCache.shared.info(for: locale).decimalByte
        if decimalByte != 0, value.isFinite, abs(value) < 1000 {
            let scale: Double = decimals == 0 ? 1 : (decimals == 1 ? 10 : 100)
            let scaled = value * scale
            let delta = abs(scaled - scaled.rounded(.down) - 0.5)
            // Defer binary64 decimal-halfway artifacts to Foundation so banker's rounding matches bit-for-bit.
            if decimals == 0 || delta == 0 || delta >= 1e-9 {
                let rounded = scaled.rounded(.toNearestOrEven)
                let mag = Int(abs(rounded)), intScale = Int(scale), intPart = mag / intScale
                if intPart < 1000 {
                    // Max output is 12 UTF-8 bytes, fitting in Swift's 15-byte inline small String (0 heap allocs).
                    return String(unsafeUninitializedCapacity: 15) { buf in
                        var n = 0
                        if rounded.sign == .minus { buf[n] = 0x2D; n += 1 }
                        writeUInt(intPart, into: buf, at: &n)
                        if decimals > 0 {
                            let frac = mag % intScale
                            buf[n] = decimalByte; n += 1
                            if decimals == 2 { buf[n] = UInt8(48 + frac / 10); n += 1 }
                            buf[n] = UInt8(48 + frac % 10); n += 1
                        }
                        writeStatic(suffix, into: buf, at: &n)
                        return n
                    }
                }
            }
        }
        return value.formatted(.number.locale(locale).precision(.fractionLength(decimals))) + "\(suffix)"
    }

    @inline(__always)
    private static func writeUInt(_ v: Int, into buf: UnsafeMutableBufferPointer<UInt8>, at n: inout Int) {
        if v >= 100 { buf[n] = UInt8(48 + v / 100); n += 1 }
        if v >= 10 { buf[n] = UInt8(48 + (v / 10) % 10); n += 1 }
        buf[n] = UInt8(48 + v % 10); n += 1
    }

    @inline(__always)
    private static func writeStatic(_ s: StaticString, into buf: UnsafeMutableBufferPointer<UInt8>, at n: inout Int) {
        for i in 0..<s.utf8CodeUnitCount { buf[n + i] = s.utf8Start[i] }
        n += s.utf8CodeUnitCount
    }

    private final class LocaleCache: Sendable {
        typealias DurationUnits = (StaticString, StaticString, StaticString, StaticString)
        struct FastInfo: Sendable { let decimalByte: UInt8; let duration: DurationUnits? }
        struct State: Sendable {
            var appLocale: Locale?, appLocaleId = "", appLocaleInfo: FastInfo?
            var byId: [String: FastInfo] = [:], builds = 0
        }
        static let shared = LocaleCache()
        let state = OSAllocatedUnfairLock(initialState: State())

        init() {
            NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) {
                [weak self] _ in self?.invalidate()
            }
        }

        func invalidate() {
            state.withLock { $0.appLocale = nil; $0.appLocaleId = ""; $0.appLocaleInfo = nil; $0.byId.removeAll(keepingCapacity: true) }
        }

        func appLocale() -> Locale {
            if let cached = state.withLock({ $0.appLocale }) { return cached }
            let computed = MetricFormat.appLocale(language: MetricFormat.preferredLanguage, regionOf: .autoupdatingCurrent)
            let info = Self.makeInfo(for: computed), id = computed.identifier
            return state.withLock { s in
                if let cached = s.appLocale { return cached }
                s.appLocale = computed; s.appLocaleId = id; s.appLocaleInfo = info; s.byId[id] = info; s.builds += 1
                return computed
            }
        }

        func info(for locale: Locale) -> FastInfo {
            let id = locale.identifier
            if let hit = state.withLock({ ($0.appLocaleId == id ? $0.appLocaleInfo : nil) ?? $0.byId[id] }) { return hit }
            let computed = Self.makeInfo(for: locale)
            return state.withLock { s in
                if s.byId.count >= 64 { s.byId.removeAll(keepingCapacity: true) }
                s.byId[id] = computed
                return computed
            }
        }

        private static func makeInfo(for locale: Locale) -> FastInfo {
            let isLatin = locale.numberingSystem.identifier == "latn"
            let sep = locale.decimalSeparator?.utf8
            let byte: UInt8 = (isLatin && sep?.count == 1) ? (sep?.first ?? 0) : 0
            let units: DurationUnits? = switch (isLatin, locale.language.languageCode?.identifier) {
            case (true, "en"): ("d", "h", "m", "s")
            case (true, "de"): ("d", "h", "min", "s")
            default: nil
            }
            return FastInfo(decimalByte: byte, duration: units)
        }
    }

    static var localeBuildCount: Int { LocaleCache.shared.state.withLock(\.builds) }
}
