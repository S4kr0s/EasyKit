# Contributing

Issues and pull requests are welcome. EasyKit is the shared base of several apps, so changes should help more
than one of them and keep the API small.

- Build with `swift build` and run `swift test` on macOS 15 or later with Xcode 26 or later.
- `Sources/EasyKit/Tokens.swift` is generated from the design source, which is not in this repository. Propose
  token changes in an issue instead of editing the file by hand.
- New user-visible strings go into `L10n` in `Sources/EasyKit/Localization.swift` with English and German.
- Changes to the updater or the build scripts: run `Scripts/check-integration.sh` (and `Scripts/check-update.sh`
  with a signing identity) and say what they printed.
- Keep native macOS controls for standard interactions, and use `EasyTokens` instead of hard-coded colours and sizes.

By contributing you agree that your contribution is licensed under the Mozilla Public License 2.0.
