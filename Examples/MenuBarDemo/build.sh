#!/bin/bash
# Builds MenuBarDemo.app (copy-paste template for an Easy app's build.sh).
#   ./build.sh [--release]   # Env: SIGN_IDENTITY SPARKLE_PUBLIC_KEY SPARKLE_FEED_URL ALLOW_LOCAL_FEED OUTPUT VERSION_OVERRIDE BUILD_NUMBER
set -euo pipefail
cd "$(dirname "$0")"
APP=MenuBarDemo BUNDLE_ID=de.sakros.MenuBarDemo MIN_MACOS=15.0 release=0
die() { echo "build.sh: $*" >&2; exit 1; }
for arg in "$@"; do case "$arg" in --release) release=1 ;; *) die "unknown option $arg" ;; esac; done

version="${VERSION_OVERRIDE:-$(tr -d '[:space:]' < VERSION)}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must hold a version like 1.2.3, not '$version'"
build="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
[[ "$build" =~ ^[0-9]+$ ]] || die "the build number must be a whole number, not '$build'"
key="${SPARKLE_PUBLIC_KEY:-}"; [ -n "$key" ] || [ ! -f sparkle_public_key ] || key=$(tr -d '[:space:]' < sparkle_public_key)
feed="${SPARKLE_FEED_URL:-}"; identity="${SIGN_IDENTITY:-}"
if [ "$release" = 1 ]; then
    [ -n "$key" ] || die "--release needs the Sparkle public key: set SPARKLE_PUBLIC_KEY or commit it to sparkle_public_key"
    [[ "$key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "the Sparkle public key must be the 44-character base64 key generate_keys prints, not '$key'"
    [ -n "$identity" ] || die "--release needs SIGN_IDENTITY set to your \"Developer ID Application: …\" identity"
    [[ "$identity" == "Developer ID Application:"* ]] || die "--release signs with a Developer ID Application identity, not '$identity'"
    [ -n "$feed" ] || die "--release needs SPARKLE_FEED_URL, the https appcast URL"
    [[ "$feed" =~ ^https://[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?(/|$) ]] || die "--release needs an https SPARKLE_FEED_URL; EasyUpdater ignores any other feed, not '$feed'"
    [ "${ALLOW_LOCAL_FEED:-0}" = 0 ] || die "ALLOW_LOCAL_FEED is for local tests, not --release"
fi
identity="${identity:--}"
swift build -c release; bin=$(swift build -c release --show-bin-path); out="${OUTPUT:-build}"; final="$out/$APP.app"
mkdir -p "$out"; stage="$(mktemp -d "$out/.building-XXXXXX")"; trap 'rm -rf "$stage"' EXIT
app="$stage/$APP.app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/$APP" "$app/Contents/MacOS/$APP"; cp ../../THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
plist="$app/Contents/Info.plist"
printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>%s</string><key>CFBundleIdentifier</key><string>%s</string><key>CFBundleName</key><string>%s</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>%s</string><key>CFBundleVersion</key><string>%s</string><key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array><key>LSMinimumSystemVersion</key><string>%s</string><key>LSUIElement</key><true/><key>NSHumanReadableCopyright</key><string>Sakros</string></dict></plist>\n' "$APP" "$BUNDLE_ID" "$APP" "$version" "$build" "$MIN_MACOS" > "$plist"
[ -n "$feed" ] && [ -n "$key" ] && /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $feed" -c "Add :SUPublicEDKey string $key" "$plist"
[ "${ALLOW_LOCAL_FEED:-0}" = 1 ] && /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$plist"
ts=(); [ "$release" = 1 ] && ts=(--timestamp)
../../Scripts/embed-sparkle.sh "$app" --sign "$identity" ${ts[@]+"${ts[@]}"} --framework "$bin/Sparkle.framework"
# Hardened runtime only with a real identity: an ad hoc app under it refuses the ad hoc Sparkle.framework at launch
# (dyld: "different Team IDs", neither has one). Notarization, the reason for the hardened runtime, needs an identity anyway.
rt=(--options runtime); [ "$identity" = - ] && rt=()
codesign --force ${rt[@]+"${rt[@]}"} ${ts[@]+"${ts[@]}"} --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
rm -rf "$final"; mv "$app" "$final"; echo "Built $final ($version, build $build)"
