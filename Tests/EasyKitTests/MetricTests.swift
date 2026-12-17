import Foundation
import Testing
@testable import EasyKit

@Test(arguments: ["de", "en"])
func formatsEveryUnit(language: String) {
    let locale = Locale(identifier: language)
    let decimal = language == "de" ? "," : "."
    #expect(MetricFormat.value(14.3, .percent, locale: locale) == "14 %")
    #expect(MetricFormat.value(62.8, .celsius, locale: locale) == "63 °C")
    #expect(MetricFormat.value(28, .watts, locale: locale) == "28\(decimal)0 W")
    #expect(MetricFormat.value(46.292, .gigabytes, locale: locale) == "46\(decimal)29 GB")
    #expect(MetricFormat.value(-15, .decibels, locale: locale) == "-15\(decimal)0 dB")
    #expect(MetricFormat.byteRate(13000, locale: locale) == "13 kB/s")
    #expect(MetricFormat.byteRate(1250000, locale: locale) == "1\(decimal)2 MB/s")
}

/// An English UI on a German Mac: German separators and 24-hour clock, English units and words.
private let englishOnGerman = MetricFormat.appLocale(language: "en", regionOf: Locale(identifier: "de_DE"))

@Test func composesUILanguageWithRegion() {
    #expect(englishOnGerman.language.languageCode == .english)
    #expect(englishOnGerman.region == .germany)
    #expect(englishOnGerman.hourCycle == .zeroToTwentyThree)
    #expect(englishOnGerman.decimalSeparator == ",")
    #expect(MetricFormat.value(11.5, .watts, locale: englishOnGerman) == "11,5 W")
    #expect(MetricFormat.value(48.2, .gigabytes, locale: englishOnGerman) == "48,20 GB")
    #expect(MetricFormat.byteRate(1_250_000, locale: englishOnGerman) == "1,2 MB/s")
    let english = MetricFormat.appLocale(language: "en", regionOf: Locale(identifier: "en_US"))
    #expect(english.decimalSeparator == ".")
    #expect(english.hourCycle == .oneToTwelve)
    let bundleLanguage = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").language.languageCode
    #expect(MetricFormat.appLocale.language.languageCode == bundleLanguage)
}

@Test func formatsNarrowDurations() {
    #expect(MetricFormat.duration(405_000, locale: englishOnGerman) == "4d 16h")
    #expect(MetricFormat.duration(312, locale: englishOnGerman) == "5m 12s")
    #expect(MetricFormat.duration(42, locale: englishOnGerman) == "42s")
    #expect(MetricFormat.duration(3600, locale: englishOnGerman) == "1h")
    #expect(MetricFormat.duration(405_000, units: 1, locale: englishOnGerman) == "4d")
    // Truncated, never rounded up: just under a day is not "1d".
    #expect(MetricFormat.duration(86_399.9, locale: englishOnGerman) == "23h 59m")
    #expect(MetricFormat.duration(-5, locale: englishOnGerman) == "0s")
    #expect(MetricFormat.duration(.nan, locale: englishOnGerman) == "0s")
    #expect(MetricFormat.duration(.infinity, locale: englishOnGerman) == "0s")
}

@Test func formatsCompactPercent() {
    #expect(MetricFormat.compactPercent(17.2, locale: englishOnGerman) == "17%")
    #expect(MetricFormat.compactPercent(97, locale: englishOnGerman) == "97%")
    #expect(MetricFormat.compactPercent(99.6, locale: englishOnGerman) == "100%")
    #expect(MetricFormat.compactPercent(17, locale: Locale(identifier: "de_DE")) == "17%")
}

@Test func cachesAppLocaleAndInvalidatesOnLocaleChange() {
    _ = MetricFormat.appLocale
    let baseline = MetricFormat.localeBuildCount
    for _ in 0..<100 { _ = MetricFormat.appLocale }
    #expect(MetricFormat.localeBuildCount == baseline, "repeated reads hit the cached Locale")

    NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
    _ = MetricFormat.appLocale
    let afterReset = MetricFormat.localeBuildCount
    #expect(afterReset == baseline + 1, "currentLocaleDidChangeNotification invalidates the cache")

    for _ in 0..<100 { _ = MetricFormat.appLocale }
    #expect(MetricFormat.localeBuildCount == afterReset)
}

@Test func fastPathMatchesFoundationAcrossEdgeCases() {
    let locales = [Locale(identifier: "en_US"), Locale(identifier: "de_DE"), englishOnGerman,
                   Locale(identifier: "fr_FR"), Locale(identifier: "ar_SA")]
    let samples: [Double] = [0, -0.0, -0.001, -0.04, -0.06, 0.05, 0.15, 1.25, 1.35, 4.985, -4.985,
                             999.94, 999.95, 1000.0, 12_345.67, .nan, .infinity, -.infinity]
    for locale in locales {
        for v in samples {
            for (unit, decimals) in [(MetricUnit.percent, 0), (.celsius, 0), (.watts, 1), (.decibels, 1), (.gigabytes, 2)] {
                let expected = v.formatted(.number.locale(locale).precision(.fractionLength(decimals))) + " " + unit.rawValue
                #expect(MetricFormat.value(v, unit, locale: locale) == expected, "\(locale.identifier) \(v) \(unit)")
            }
            let compactExpected = v.formatted(.number.locale(locale).precision(.fractionLength(0))) + "%"
            #expect(MetricFormat.compactPercent(v, locale: locale) == compactExpected, "\(locale.identifier) \(v)")
        }
        for s in [0.0, 0.5, 42, 60, 61, 3600, 3605, 3665, 86_400, 86_405, 86_465, 90_005, 405_000, 86_400_000] {
            for u in [1, 2, 3, 4] {
                let expected = Duration.seconds(s).formatted(
                    .units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow,
                           maximumUnitCount: u, fractionalPart: .hide(rounded: .down)).locale(locale))
                #expect(MetricFormat.duration(s, units: u, locale: locale) == expected, "\(locale.identifier) \(s)s u=\(u)")
            }
        }
    }
}
