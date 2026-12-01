import Foundation
import Testing
import EasyKit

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
