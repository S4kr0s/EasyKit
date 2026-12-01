# EasyKit

The shared Swift package behind Sakros' small macOS menu-bar apps (EasyMove, EasyVolume, EasyDisplaySwitcher,
EasyVirtualAudio, EasyMacDSP, EasyUnquarantine). It needs macOS 15 or later.

Two products:

- **EasyKit**: the Mac Utility Line design system (tokens, panels, tiles, gauges, meters, faders), metric
  formatting, first-launch migration, and the app chrome every Easy app shares: an About window, a version
  helper and a "Copy Diagnostics" report. English and German.
- **EasyUpdater**: Sparkle 2 updates with a "Check for Updates…" menu item and an automatic-update setting.
  Apps that don't link it don't pull in Sparkle.

```swift
.package(url: "https://github.com/S4kr0s/EasyKit.git", exact: "1.0.0")
```

How to add it to an app, including how `build.sh` embeds and signs Sparkle: [docs/INTEGRATION.md](docs/INTEGRATION.md).
A runnable example is in [Examples/MenuBarDemo](Examples/MenuBarDemo).

Privacy: EasyKit sends nothing. EasyUpdater contacts only the app's own update feed, with Sparkle's system
profiling switched off. Diagnostics are copied to the clipboard for the user to paste, never sent.

Licensed under the [Mozilla Public License 2.0](LICENSE). Third-party components: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
