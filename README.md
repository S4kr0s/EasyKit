![EasyKit banner](docs/images/banner.jpg)

# EasyKit

The shared SwiftUI package and **Mac Utility Line** design system behind the Easy macOS apps.

Building a handful of small menu-bar utilities quickly turns into copy-pasting the same floating panel, level meters, number formatting, About window, and update glue across every repo. EasyKit puts those pieces in one place so every app feels like part of the same family while staying close to native macOS controls.

![EasyKit component gallery in dark mode showing a menu-bar panel with status chip, ring gauges and mixer slider alongside Power and Audio dashboard cards](docs/images/1-gallery.jpg)
*The component gallery in dark mode: a menu-bar panel on the left, dashboard and audio cards on the right.*

## Components

EasyKit splits into two SwiftPM library products. Link `EasyKit` on its own with zero third-party dependencies, and add `EasyUpdater` only when an app needs Sparkle updates.

### Surfaces & data views

- **`Panel` & `FloatingPanelController`** — Borderless menu-bar panel with Liquid Glass on macOS 26, `NSVisualEffectView` on macOS 15, and an opaque fallback when Reduce Transparency is on. Handles anchoring, outside clicks, Escape, Space changes, and `⌘,` / `⌘Q`.
- **`DashboardCard` & `Tile`** — Opaque cards for main windows (`surfaceCard`) and translucent wells for glass panels (`surfaceTile`), with optional navigation chevrons and trailing controls.
- **`StatusChip`** — Compact capsule status pill for neutral, live, warning, and danger states.
- **`RingGauge` & `Sparkline`** — Animated circular percentage gauges (small and large) and single- or dual-series line charts with optional area fill.
- **`Meter`** — Horizontal bar or 12-segment vertical LED level meter with peak hold and `-6 dB` / `-1 dB` warning and clip thresholds.

### Audio & hardware controls

- **`MixerVolumeSlider`** — 0–200 % volume slider with a unity tick at 100 %, warning tint above unity, and a live signal meter inside the groove.
- **`Fader`, `Knob` & `ToggleButton`** — Vertical dB fader with metallic cap and readout, rotary knob (unipolar or bipolar pan, Option-drag for fine control), and lit hardware toggle buttons with optional confirmation dialogs for hazardous switches like 48V phantom power.

![Close-up of EasyKit audio components including a dB fader, segmented LED meter, pan knob, 48V toggle, ring gauge, and dual-series sparkline](docs/images/3-audio.jpg)
*Audio controls: dB fader, 12-segment peak-hold meter, bipolar pan knob, 48V toggle, large ring gauge, and paired sparkline.*

### Shared app chrome & updater (1.0.0)

- **`MetricFormat` & `L10n`** — Locale-aware formatting for `%`, `°C`, `W`, `GB`, `dB`, narrow durations, and byte rates, plus built-in English and German strings without needing a resource bundle.
- **`AboutWindow`, `AppVersion` & `Diagnostics`** — Shared About window with optional Acknowledgements (`THIRD_PARTY_NOTICES.md`) and support links, bundle version helpers, and a "Copy Diagnostics" helper that redacts personal paths and identifiers before copying a plain-text report to the clipboard.
- **`LegacyMigration`** — First-launch helper for moving preferences, folders, and login items when an app changes bundle ID.
- **`EasyUpdater`** — Thin wrapper around Sparkle 2 (`AppUpdater`, `UpdateSettings`, `CheckForUpdatesButton`) with system profiling turned off. EasyKit itself makes no network requests; `EasyUpdater` contacts only the app's own update feed, and diagnostics are copied locally and never sent.

## Installation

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

For full app wiring — Info.plist keys, `AboutWindow`, `Diagnostics`, `AppUpdater`, and embedding/signing Sparkle in a `build.sh` script — see [docs/INTEGRATION.md](docs/INTEGRATION.md) and the runnable sample in [Examples/MenuBarDemo](Examples/MenuBarDemo).

## Design tokens

EasyKit implements the **Mac Utility Line** design system, documented in [design/Mac Utility Line/README.md](design/Mac%20Utility%20Line/README.md). Neutral graphite surfaces, monochrome chrome, data series colours (`series1`–`series5`), state colours (`live`, `warn`, `danger`), radii, spacing, and typography all come from a single source file: [design/Mac Utility Line/tokens.json](design/Mac%20Utility%20Line/tokens.json).

Running the token generator updates both the SwiftUI constants and the CSS reference:

```bash
python3 Scripts/generate_tokens.py
```

This writes `Sources/EasyKit/Tokens.swift` (`EasyTokens`) and `design/Mac Utility Line/tokens.css`. The full token reference lives in [design/Mac Utility Line/api/tokens.md](design/Mac%20Utility%20Line/api/tokens.md).

## Previews

The components appear together in the Light and Dark gallery previews in [Sources/EasyKit/Previews.swift](Sources/EasyKit/Previews.swift), and there are per-component guidelines, API notes, and standalone HTML previews under `design/Mac Utility Line/components/` and `design/Mac Utility Line/api/`. You can also build and run [Examples/MenuBarDemo](Examples/MenuBarDemo) to test the menu-bar panel, About window, diagnostics, and Sparkle integration end to end.

![EasyKit component gallery in light mode](docs/images/2-gallery-light.jpg)
*The same component gallery in light mode.*

## Requirements

- macOS 15 or later
- Swift 6 / Xcode 26 or later

## Building from source

```bash
swift build
swift test
```

Other scripts in `Scripts/`:

- `python3 Scripts/generate_tokens.py` — regenerate `Tokens.swift` and `tokens.css` after editing `tokens.json`.
- `python3 Scripts/reference_rings.py` — refresh ring gauge reference PNGs (requires Chrome and Pillow).
- `Scripts/check-integration.sh` and `Scripts/check-update.sh` — verify `Examples/MenuBarDemo` packaging, signing, and local Sparkle update flow (pass `--identity "Developer ID Application: …"`).

## Used by

EasyKit powers the UI, formatting, and updater across the Easy macOS apps: [EasyMove](https://github.com/S4kr0s/EasyMove), [EasyVolume](https://github.com/S4kr0s/EasyVolume), [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher), [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio), [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP), [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine), and [EasyLauncher](https://github.com/S4kr0s/EasyLauncher).

## Credits, support & license

Made by Sakros — [sakros.de](https://sakros.de).

`EasyUpdater` builds on [Sparkle 2](https://sparkle-project.org); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party licenses.

<!-- Support: add GitHub Sponsors and Ko-fi links here once they exist. -->

Licensed under the [Mozilla Public License 2.0](LICENSE). You can use EasyKit in closed-source apps; changes to EasyKit's own files stay open under MPL-2.0.

---

Part of the **Easy apps** by Sakros: [EasyMove](https://github.com/S4kr0s/EasyMove) · [EasyVolume](https://github.com/S4kr0s/EasyVolume) · [EasyDisplaySwitcher](https://github.com/S4kr0s/EasyDisplaySwitcher) · [EasyVirtualAudio](https://github.com/S4kr0s/EasyVirtualAudio) · [EasyMacDSP](https://github.com/S4kr0s/EasyMacDSP) · [EasyUnquarantine](https://github.com/S4kr0s/EasyUnquarantine) · [EasyLauncher](https://github.com/S4kr0s/EasyLauncher) · [EasyKit](https://github.com/S4kr0s/EasyKit)
