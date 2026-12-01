import Foundation

public enum MetricUnit: String, Sendable {
    case percent = "%", celsius = "°C", watts = "W", gigabytes = "GB", decibels = "dB"

    fileprivate var decimals: Int {
        switch self {
        case .percent, .celsius: 0
        case .watts, .decibels: 1
        case .gigabytes: 2
        }
    }
}

public enum MetricFormat {
    /// The app's UI language (the bundle localization in use) with the user's region and clock/calendar
    /// preferences. An English-only app on a German Mac formats `48,2 GB` with regional separators but
    /// writes durations and dates in English (`4d 16h`, `Tue 15:40`). Computed on every call, so it
    /// follows region changes.
    public static var appLocale: Locale {
        appLocale(language: Bundle.main.preferredLocalizations.first ?? "en", regionOf: .autoupdatingCurrent)
    }

    /// Compose `language` (a localization identifier such as `en` or `de`) with the region, hour cycle,
    /// first weekday and measurement system of `base`.
    public static func appLocale(language: String, regionOf base: Locale) -> Locale {
        var components = Locale.Components(identifier: language)
        components.region = base.region
        components.hourCycle = base.hourCycle
        components.firstDayOfWeek = base.firstDayOfWeek
        components.measurementSystem = base.measurementSystem
        return Locale(components: components)
    }

    /// Percent is expressed in percentage points, e.g. 14 for 14 %.
    public static func value(_ number: Double, _ unit: MetricUnit, locale: Locale = appLocale) -> String {
        format(number, decimals: unit.decimals, locale: locale) + " " + unit.rawValue
    }

    /// A whole percent with no space before the sign (`17%`), for ring gauges and other tight spots.
    /// Percentage points, like `value(_:_:locale:)`.
    public static func compactPercent(_ number: Double, locale: Locale = appLocale) -> String {
        format(number, decimals: 0, locale: locale) + "%"
    }

    /// A narrow duration with at most `units` units, truncated so it never overstates: `4d 16h`, `5m 12s`, `42s`.
    /// Negative and non-finite input reads as zero.
    public static func duration(_ seconds: TimeInterval, units: Int = 2, locale: Locale = appLocale) -> String {
        let seconds = seconds.isFinite ? max(0, seconds) : 0
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow,
                   maximumUnitCount: max(1, units), fractionalPart: .hide(rounded: .down))
            .locale(locale))
    }

    public static func byteRate(_ bytesPerSecond: Double, locale: Locale = appLocale) -> String {
        var magnitude = bytesPerSecond
        let units = ["B/s", "kB/s", "MB/s", "GB/s", "TB/s", "PB/s", "EB/s"]
        var index = 0
        while abs(magnitude) >= 1000 && index < units.count - 1 {
            magnitude /= 1000
            index += 1
        }
        return format(magnitude, decimals: index <= 1 ? 0 : 1, locale: locale) + " " + units[index]
    }

    private static func format(_ value: Double, decimals: Int, locale: Locale) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(decimals)))
    }
}
