# Changelog

EasyKit follows [semantic versioning](https://semver.org). Apps pin an exact version.

## 1.0.1

- Lower CPU and memory overhead across shared components: 0 Hz idle `Meter`, cached `MetricFormat` fast paths, deferred Sparkle `SPUUpdater.start()`, and lazy loading of `THIRD_PARTY_NOTICES.md`.
- Hardened runtime safety (eliminated force-unwraps/runtime traps) and streamlined internal implementation with full public API and visual token parity.

## 1.0.0

- New `EasyUpdater` product: Sparkle 2.10 with `AppUpdater` (a "Check for Updates…" menu item, the
  automatic-check setting, `CheckForUpdatesButton`, `UpdateSettings`). It reads `SUFeedURL` and
  `SUPublicEDKey` from the Info.plist, stays off without them, never sends a system profile and brings
  scheduled update alerts to the front of menu-bar apps. Apps that don't link it don't pull in Sparkle.
- `AboutView` and `AboutWindow`: icon, name, version (build), "Made by Sakros", optional Support links,
  Acknowledgements from the bundled `THIRD_PARTY_NOTICES.md`, license and GitHub link.
- `AppVersion`: the bundle's name, version and build, used by About, the updater and diagnostics.
- `Diagnostics`: "Copy Diagnostics" as a menu item, a button or a function. A plain-text report with the
  macOS version, Mac model, app version and the app's recent `Diagnostics.logger` entries, with private
  log values and personal details removed.
- German for every shared component (Panel, ToggleButton, gauges, About, diagnostics, updates), following
  the app's declared localizations.
- `Scripts/embed-sparkle.sh` to embed and sign Sparkle in a hand-built app, `Examples/MenuBarDemo`, and the
  `check-integration.sh` and `check-update.sh` end-to-end checks.
- Licensed under MPL-2.0, with README, integration guide, contributing and security notes.

## 0.2.2

- Charcoal scrim on dark glass; fixed a square corner artifact.

## 0.2.1

- Lifted the dark glass tint and tile separation on pure black backgrounds.

## 0.2.0

- Neutral dark palette, `FloatingPanelController`, `AppLocale` and refined components.

## 0.1.0

- Mac Utility Line components, generated tokens, metric formatting and first-launch migration.
