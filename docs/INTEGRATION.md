# Adding EasyKit 1.0 to an app

This is the copy-paste integration for an Easy app: a SwiftPM executable whose `build.sh` assembles and signs
the `.app` by hand. [Examples/MenuBarDemo](../Examples/MenuBarDemo) does all of it and is checked by
`Scripts/check-integration.sh` and `Scripts/check-update.sh`.

## 1. Package.swift

```swift
dependencies: [
    .package(url: "https://github.com/S4kr0s/EasyKit.git", exact: "1.0.0"),
],
targets: [
    .executableTarget(name: "EasyMove", dependencies: [
        .product(name: "EasyKit", package: "EasyKit"),
        .product(name: "EasyUpdater", package: "EasyKit"),   // only if the app updates through Sparkle
    ]),
]
```

The platform must be `.macOS(.v15)` or later. Swift 5 and Swift 6 language modes both work. In Swift 5 mode,
mark the app delegate `@MainActor` (`@MainActor final class AppDelegate: NSObject, NSApplicationDelegate`),
since `AppUpdater` and the window helpers live on the main actor.

While developing EasyKit and an app together, use a path dependency instead
(`.package(name: "EasyKit", path: "../EasyKit")`) and call `embed-sparkle.sh` from that path in `build.sh`.

## 2. Info.plist keys (written by build.sh)

| Key | Value | Why |
|---|---|---|
| `CFBundleShortVersionString` | `1.2.0` from the `VERSION` file | shown in About, Settings and diagnostics |
| `CFBundleVersion` | a number that grows with every release (the commit count) | Sparkle compares this one |
| `CFBundleLocalizations` | `en`, `de` | EasyKit and Sparkle show German only when the app declares it |
| `LSMinimumSystemVersion` | `15.0` (or the app's higher minimum) | EasyKit needs macOS 15 |
| `SUFeedURL` | the app's `https` appcast URL | release builds only |
| `SUPublicEDKey` | the EdDSA public key (base64) | release builds only |

Without `SUFeedURL` and `SUPublicEDKey`, `AppUpdater` never starts Sparkle: the menu item is disabled and
Settings says "Updates are not set up for this build." Debug builds therefore need neither.

## 3. App code

```swift
import EasyKit
import EasyUpdater

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let updater = AppUpdater()            // create once, keep for the app's lifetime

    private var about: AboutInfo {
        AboutInfo(license: "GPL-3.0",
                  repository: URL(string: "https://github.com/S4kr0s/EasyMove")!,
                  support: [],                    // e.g. [.githubSponsors("<handle>"), .kofi("<handle>")]
                  diagnosticsFields: { [DiagnosticsField("Displays", "\(NSScreen.screens.count)")] })
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.addItem(AboutWindow.menuItem { [unowned self] in about })     // "About EasyMove"
        menu.addItem(updater.makeMenuItem())                               // "Check for Updates…"
        menu.addItem(Diagnostics.menuItem())                               // "Copy Diagnostics"
        // …
    }
}
```

In a SwiftUI settings view:

```swift
Section { UpdateSettings(updater) }          // automatic-check checkbox, Check for Updates button, version
Section { CopyDiagnosticsButton(fields: { [DiagnosticsField("Mode", mode.rawValue)] }) }
```

An app with an EasyKit `Panel` shows About from a button with `AboutWindow.show(about)`.

### What each piece does

- `AppVersion.current`: name, version, build and bundle ID from the bundle. `display` is `1.2.0 (57)`.
- `AboutWindow` / `AboutView`: icon, name, version (build), "Made by Sakros" (sakros.de), a Support button or
  menu (only when `support` is not empty), Acknowledgements, which opens the bundled `THIRD_PARTY_NOTICES.md` in a
  scrollable sheet (only when the file exists), Copy Diagnostics, the license and the GitHub link.
- `Diagnostics`: `menuItem`, `CopyDiagnosticsButton` and `copyToClipboard` put a plain-text report on the
  clipboard: app version, macOS version and build, Mac model, chip, memory, languages, the app's own fields
  and the last 15 minutes of what the app logged to `Diagnostics.logger`. Nothing is sent anywhere.
- `AppUpdater`: Sparkle's standard updater. `makeMenuItem()`, `CheckForUpdatesButton`, `UpdateSettings`,
  `automaticallyChecksForUpdates`. System profiling is off and never sent. Scheduled update alerts come to
  the front even though Easy apps run in the menu bar.

### Logging for diagnostics

Only entries the app writes to `Diagnostics.logger` (category `diagnostics`) appear in the report. Log what
helps with a bug report, and mark only counts, states, error codes and model identifiers public:

```swift
Diagnostics.logger.notice("Moved window to display \(index, privacy: .public)")
Diagnostics.logger.error("Driver load failed: \(status, privacy: .public)")
```

The report hides every logged value, numbers included, unless the app logged it with `privacy: .public`. It also removes the home folder, the user's account and full name, the computer name, email addresses,
volume names, temporary paths and IP or MAC addresses from every line, including the app's own fields.

## 4. build.sh

Copy [Examples/MenuBarDemo/build.sh](../Examples/MenuBarDemo/build.sh) and change `APP`, `BUNDLE_ID` and the
paths. The parts that matter:

```bash
version=$(tr -d '[:space:]' < VERSION)
build=$(git rev-list --count HEAD)                       # grows with every commit
key="${SPARKLE_PUBLIC_KEY:-$(cat sparkle_public_key 2>/dev/null)}"
# --release: fail without the key, without an https SPARKLE_FEED_URL (or the app's hard-coded feed), and unless
# SIGN_IDENTITY is a "Developer ID Application: …" identity. Never pick the first identity in the keychain.

swift build -c release
bin=$(swift build -c release --show-bin-path)
# … create $app/Contents/{MacOS,Resources}, copy the binary and THIRD_PARTY_NOTICES.md, write Info.plist …

.build/checkouts/EasyKit/Scripts/embed-sparkle.sh "$app" --sign "$SIGN_IDENTITY" --timestamp \
    --framework "$bin/Sparkle.framework"
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"   # the app last
codesign --verify --deep --strict "$app"
```

`embed-sparkle.sh` copies `Sparkle.framework` into `Contents/Frameworks`, adds the
`@executable_path/../Frameworks` rpath once, and signs Sparkle's XPC services, Autoupdate, Updater.app and the
framework inside out with the hardened runtime. Sign the app after it, without `--deep`. Run it again on the
same bundle and nothing is duplicated. Without `--framework` it asks SwiftPM for the release bin path in the
current directory. A Makefile build (EasyVirtualAudio) passes `--framework` with the path to the
`Sparkle.framework` from its own SwiftPM build. Apps that link only `EasyKit` skip this step.

Then notarize and staple as before (`xcrun notarytool submit … --wait`, `xcrun stapler staple`).

### Releases and the appcast

1. Bump `VERSION`, build with `--release`, notarize, staple.
2. Zip with `ditto -c -k --keepParent App.app App-1.2.0.zip`.
3. Sign the zip: `sign_update App-1.2.0.zip` (from `.build/artifacts/sparkle/Sparkle/bin/`), which prints the
   `sparkle:edSignature` and `length` for the appcast item. `generate_appcast` can write the whole feed.
4. Publish the zip and the updated appcast at `SUFeedURL`.

The private EdDSA key stays in the keychain of the release Mac (or a secret store) and is never committed. The
public key goes into the `sparkle_public_key` file or `SPARKLE_PUBLIC_KEY`.

## 5. THIRD_PARTY_NOTICES.md

Bundle a `THIRD_PARTY_NOTICES.md` in `Contents/Resources`. Apps that link EasyUpdater copy the Sparkle section
from EasyKit's [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) into theirs. EasyKit itself is MPL-2.0;
linking it from an app under another license is fine as long as EasyKit's own files stay MPL-2.0.

## 6. Check it

```bash
Scripts/check-integration.sh --identity "Developer ID Application: …"   # build, embed, sign, plist, linkage
Scripts/check-update.sh --identity "Developer ID Application: …"        # 1.0.0 → 1.0.1 through a local appcast
```
