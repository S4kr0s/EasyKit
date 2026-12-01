# Contributing

Issues and pull requests are welcome. EasyKit is the shared base of several apps, so changes should help more
than one of them and keep the API small.

- Build with `swift build` and run `swift test` on macOS 15 or later with Xcode 26 or later.
- After changing `tokens.json`, run `python3 Scripts/generate_tokens.py` and commit the generated files with it.
- New user-visible strings go into `L10n` in `Sources/EasyKit/Localization.swift` with English and German.
- Changes to the updater or the build scripts: run `Scripts/check-integration.sh` (and `Scripts/check-update.sh`
  with a signing identity) and say what they printed.
- Keep native macOS controls for standard interactions; the design rules are in `design/Mac Utility Line`.

By contributing you agree that your contribution is licensed under the Mozilla Public License 2.0.
