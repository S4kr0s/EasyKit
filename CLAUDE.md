# EasyKit

Shared SwiftUI package for macOS 15 and later with two products: `EasyKit` (design system, About, AppVersion, Diagnostics, German strings) and `EasyUpdater` (Sparkle 2). The rules and component references live in `design/Mac Utility Line`. Keep native controls for standard macOS interactions. App integration: `docs/INTEGRATION.md`.

User-visible strings go through `L10n` (English and German, no resource bundle: hand-built apps have none). EasyKit never sends data; diagnostics stay on the clipboard and must keep personal details out (see `Diagnostics.redact`). Never commit a Sparkle private key.

After changing the updater, `Scripts/embed-sparkle.sh` or `Examples/MenuBarDemo`, run `Scripts/check-integration.sh` and, with a Developer ID identity, `Scripts/check-update.sh`.

Run `python3 Scripts/generate_tokens.py` after changing tokens.json; it rewrites `Sources/EasyKit/Tokens.swift` and `design/Mac Utility Line/tokens.css`. Commit both with their input. After changing ring tokens or `RingGauge/preview.html`, run `python3 Scripts/reference_rings.py` (needs Chrome and Pillow) to refresh the reference PNGs. Build with `swift build` and run `swift test` on macOS with Xcode 26 or later.

To release, regenerate tokens, verify a clean diff, run the build and tests, then push main. Tag the verified commit with an annotated semantic version (for example `git tag -a v0.1.0 -m 'EasyKit 0.1.0'`) and push the tag to origin. Consumers use the GitHub URL with an exact version. Add the release to CHANGELOG.md.

<!-- tix:agents:begin -->
tix holds this repo's tickets. Use it only when Philipp mentions tix or a ticket, or in a tix run (`TIX_RUN` or `TIX_BATCH` set, or a folder under `~/Projects/.tix-wt`); otherwise work on a branch with a PR to main. In a tix run, run `tix claim <id>`; it prints your steps. Coordinators: `tix procedure coordinator --project EKIT`.
<!-- tix:agents:end -->
