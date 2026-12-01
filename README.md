![EasyKit banner](docs/images/banner.jpg)

# EasyKit

The shared SwiftUI package and **Mac Utility Line** design system behind the Easy macOS apps.

Building a handful of small menu-bar utilities quickly turns into copy-pasting the same floating panel, level meters, number formatting, About window, and update glue across every repo. EasyKit puts those pieces in one place so every app feels like part of the same family while staying close to native macOS controls.

![EasyKit component gallery in dark mode showing a menu-bar panel with status chip, ring gauges and mixer slider alongside Power and Audio dashboard cards](docs/images/1-gallery.jpg)
*The component gallery in dark mode: a menu-bar panel on the left, dashboard and audio cards on the right.*

## What's inside

EasyKit has two SwiftPM library products. `EasyKit` has no third-party dependencies; add `EasyUpdater` only when an app needs Sparkle updates.

### Surfaces and data views

- **`Panel` and `FloatingPanelController`**: borderless menu bar panel with Liquid Glass on macOS 26, `NSVisualEffectView` on macOS 15, and an opaque fallback when Reduce Transparency is on. Handles anchoring, outside clicks, Escape, Space changes, and ⌘, / ⌘Q.
- **`DashboardCard` and `Tile`**: opaque cards for main windows and translucent wells for glass panels, with optional navigation chevrons and trailing controls.
- **`StatusChip`**: a capsule status pill for neutral, live, warning and danger states.
- **`RingGauge` and `Sparkline`**: animated circular percentage gauges (small and large) and single- or dual-series line charts with optional area fill.
- **`Meter`**: horizontal bar or 12-segment vertical LED level meter with peak hold and −6 dB / −1 dB warning and clip thresholds.

### Audio and hardware controls

- **`MixerVolumeSlider`**: 0–200 % volume slider with a unity tick at 100 %, a warning tint above unity and a live signal meter in the groove.
- **`Fader`, `Knob` and `ToggleButton`**: vertical dB fader with readout, rotary knob (unipolar, or bipolar for pan; Option-drag for fine control), and lit toggle buttons with an optional confirmation for hazardous switches like +48V phantom power.

![Close-up of EasyKit audio components including a dB fader, segmented LED meter, pan knob, 48V toggle, ring gauge, and dual-series sparkline](docs/images/3-audio.jpg)
*Audio controls: dB fader, 12-segment peak-hold meter, bipolar pan knob, 48V toggle, large ring gauge and a two-series sparkline.*

### App chrome

- **`EasyTokens`**: the **Mac Utility Line** design as constants: graphite surfaces, monochrome chrome, data series colours (`series1`–`series5`), state colours (`live`, `warn`, `danger`), radii, spacing and typography. Apps never hard-code a colour or size.
- **`MetricFormat`**: locale-aware formatting for %, °C, W, GB, dB, short durations and byte rates.
- **`EasyLanguage`**: EasyKit's own labels come in English and German without a resource bundle; `EasyLanguage` picks the app's UI language, so an English-only app never shows German labels.
- **`AboutView`, `AboutInfo` and `SupportLink`**: the shared About window with optional Acknowledgements (`THIRD_PARTY_NOTICES.md`) and support links; `AboutWindow.menuItem` adds it to a menu.
- **`AppVersion` and `Diagnostics`**: bundle version helpers, and **Copy Diagnostics** (`CopyDiagnosticsButton`, `Diagnostics.menuItem`), which removes personal paths and identifiers before it copies a plain-text report to the clipboard.
- **`LegacyMigration`**: first-launch helper that moves preferences, folders and login items when an app changes its bundle ID.

### EasyUpdater

- **`AppUpdater`**: a thin wrapper around Sparkle 2 with system profiling turned off.
- **`CheckForUpdatesButton` and `UpdateSettings`**: the **Check for Updates…** button and the settings section for automatic checks.
- **`Scripts/embed-sparkle.sh`**: embeds and signs Sparkle.framework in an app bundle from a `build.sh`.

## Use it

### Requirements

- macOS 15 or later
- Swift 6 (Xcode 26 or later)

Add EasyKit to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/S4kr0s/EasyKit.git", from: "1.0.0"),
],
targets: [
    .executableTarget(
        name: "MyMenuBarApp",
        dependencies: [
            .product(name: "EasyKit", package: "EasyKit"),
            // Optional — omit if the app does not use Sparkle updates:
            .product(name: "EasyUpdater", package: "EasyKit"),
        ]
    ),
]
```

Here is a minimal menu-bar panel using `EasyKit`:

```swift
import SwiftUI
import EasyKit

struct StatusPanel: View {
    @State private var volume = 100.0

    var body: some View {
        Panel("EasyVolume",
              status: StatusChip("Live — sampling", state: .live),
              open: openMainWindow,
              settings: openSettings,
              quit: quitApp,
              hostBacked: true) {
            Tile("Processor") {
                RingGauge(percent: 17, color: EasyTokens.series1)
            } detail: {
                Text(MetricFormat.value(11.5, .watts))
            }
            MixerVolumeSlider("Output", volume: $volume, levelDB: -4)
        }
    }
}
```

For the full app wiring (Info.plist keys, About window, diagnostics, `AppUpdater`, and embedding and signing Sparkle in `build.sh`), see [docs/INTEGRATION.md](docs/INTEGRATION.md) and the runnable sample app in [Examples/MenuBarDemo](Examples/MenuBarDemo).

## Privacy

- **EasyKit** makes no network connections.
- **EasyUpdater** contacts only the host of the app's own update feed (`SUFeedURL`) and the update downloads that feed points to. It sends no system profile.
- **Copy Diagnostics** only puts text on the clipboard; nothing is sent anywhere.

## Used by

[EasyMove](https://github.com/S4kr0s/EasyMove), [EasyVolume](https://github.com/S4kr0s/EasyVolume), [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher), [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio), [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP) and [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine).

## Develop

```bash
swift build
swift test
```

All components appear together in the light and dark gallery previews in [Sources/EasyKit/Previews.swift](Sources/EasyKit/Previews.swift). Build and run [Examples/MenuBarDemo](Examples/MenuBarDemo) to try the menu bar panel, About window, diagnostics and Sparkle updates end to end. `Scripts/check-integration.sh` and `Scripts/check-update.sh` check the demo's packaging, signing and a local Sparkle update (pass `--identity "Developer ID Application: …"`).

![EasyKit component gallery in light mode](docs/images/2-gallery-light.jpg)
*The same gallery in light mode.*

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first; EasyKit is shared by several apps, so changes should help more than one of them. For security issues see [SECURITY.md](SECURITY.md).

## Credits & license

Made by **Sakros** ([sakros.de](https://sakros.de)).
`EasyUpdater` builds on [Sparkle 2](https://sparkle-project.org); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

<!-- Support: add GitHub Sponsors and Ko-fi links here once they exist. -->

Licensed under the [Mozilla Public License 2.0](LICENSE). You can use EasyKit in closed-source apps; changes to EasyKit's own files stay open under MPL-2.0.

---

Part of the **Easy apps** by Sakros: [EasyMove](https://github.com/S4kr0s/EasyMove) · [EasyVolume](https://github.com/S4kr0s/EasyVolume) · [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher) · [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio) · [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP) · [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine) · [EasyLauncher](https://github.com/S4kr0s/EasyLauncher) · [EasyKit](https://github.com/S4kr0s/EasyKit)
