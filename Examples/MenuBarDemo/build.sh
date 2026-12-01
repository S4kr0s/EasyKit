#!/bin/bash
# Builds MenuBarDemo.app. This is the copy-paste template for an Easy app's build.sh.
#
#   ./build.sh                      debug build, ad hoc signed, no updates (no feed or key)
#   ./build.sh --release            Developer ID build with Sparkle updates
#
# Settings (environment):
#   SIGN_IDENTITY       signing identity. Required for --release and must be a "Developer ID Application" one.
#   SPARKLE_PUBLIC_KEY  the EdDSA public key (base64). Else read from the committed file sparkle_public_key.
#   SPARKLE_FEED_URL    the appcast URL (https). Required for --release; a real app hard-codes its own here.
#   ALLOW_LOCAL_FEED=1  allow an http://127.0.0.1 feed (local update tests only).
#   OUTPUT              where the .app goes (default: build/).
#   VERSION_OVERRIDE    build this version instead of the VERSION file's (update tests).
#   BUILD_NUMBER        CFBundleVersion instead of the commit count (update tests).
set -euo pipefail
cd "$(dirname "$0")"

APP=MenuBarDemo
BUNDLE_ID=de.sakros.MenuBarDemo
MIN_MACOS=15.0
die() { echo "build.sh: $*" >&2; exit 1; }

release=0
for arg in "$@"; do
    case "$arg" in
        --release) release=1 ;;
        *) die "unknown option $arg" ;;
    esac
done

version="${VERSION_OVERRIDE:-$(tr -d '[:space:]' < VERSION)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must hold a version like 1.2.3, not '$version'"
# Sparkle compares CFBundleVersion, so it must grow with every release: the commit count does.
build="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
[[ "$build" =~ ^[0-9]+$ ]] || die "the build number must be a whole number, not '$build'"

key="${SPARKLE_PUBLIC_KEY:-}"
[ -n "$key" ] || [ ! -f sparkle_public_key ] || key=$(tr -d '[:space:]' < sparkle_public_key)
feed="${SPARKLE_FEED_URL:-}"
identity="${SIGN_IDENTITY:-}"
if [ "$release" = 1 ]; then
    [ -n "$key" ] || die "--release needs the Sparkle public key: set SPARKLE_PUBLIC_KEY or commit it to sparkle_public_key"
    # An EdDSA public key is 32 bytes: 43 base64 characters and one "=" (generate_keys prints it so).
    [[ "$key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "the Sparkle public key must be the 44-character base64 key generate_keys prints, not '$key'"
    [ -n "$identity" ] || die "--release needs SIGN_IDENTITY set to your \"Developer ID Application: …\" identity"
    [[ "$identity" == "Developer ID Application:"* ]] || die "--release signs with a Developer ID Application identity, not '$identity'"
    [ -n "$feed" ] || die "--release needs SPARKLE_FEED_URL, the https appcast URL"
    [[ "$feed" =~ ^https://[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?(/|$) ]] || die "--release needs an https SPARKLE_FEED_URL; EasyUpdater ignores any other feed, not '$feed'"
    [ "${ALLOW_LOCAL_FEED:-0}" = 0 ] || die "ALLOW_LOCAL_FEED is for local tests, not --release"
fi
identity="${identity:--}"

swift build -c release
bin=$(swift build -c release --show-bin-path)
out="${OUTPUT:-build}"
final="$out/$APP.app"
# Build and sign in a staging folder; the previous app is replaced only once the new one verifies.
mkdir -p "$out"
stage="$(mktemp -d "$out/.building-XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/$APP.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/$APP" "$app/Contents/MacOS/$APP"
# The About window's Acknowledgements read this file; list every bundled third-party component in it.
cp ../../THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleExecutable</key><string>$APP</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$APP</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Sakros</string>
</dict></plist>
PLIST
if [ -n "$feed" ] && [ -n "$key" ]; then
    /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $feed" -c "Add :SUPublicEDKey string $key" "$plist"
fi
if [ "${ALLOW_LOCAL_FEED:-0}" = 1 ]; then
    /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$plist"
fi

# Sparkle first (inside out), then the app. A remote dependency lives at .build/checkouts/EasyKit/Scripts.
timestamp=(); [ "$release" = 1 ] && timestamp=(--timestamp)
../../Scripts/embed-sparkle.sh "$app" --sign "$identity" ${timestamp[@]+"${timestamp[@]}"} --framework "$bin/Sparkle.framework"
codesign --force --options runtime ${timestamp[@]+"${timestamp[@]}"} --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
rm -rf "$final"
mv "$app" "$final"
echo "Built $final ($version, build $build)"
