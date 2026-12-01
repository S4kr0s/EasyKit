#!/bin/bash
# Embeds Sparkle.framework into a hand-built .app and signs it inside out with the hardened runtime.
# Run it after the app's executable and Info.plist are in place and before signing the app itself.
#
#   embed-sparkle.sh <App.app> --sign <identity> [--timestamp] [--framework <Sparkle.framework>]
#
# Without --framework it takes Sparkle.framework from `swift build -c release --show-bin-path`, run in the
# current directory (the app's package). Pass --framework for builds that do not use SwiftPM.
# --sign "-" signs ad hoc, for local debug builds.
set -euo pipefail

die() { echo "embed-sparkle: $*" >&2; exit 1; }

app="" identity="" framework="" timestamp=()
while [ $# -gt 0 ]; do
    case "$1" in
        --sign) [ $# -ge 2 ] || die "--sign needs an identity"; identity="$2"; shift 2 ;;
        --framework) [ $# -ge 2 ] || die "--framework needs a path"; framework="$2"; shift 2 ;;
        --timestamp) timestamp=(--timestamp); shift ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option $1" ;;
        *) [ -z "$app" ] || die "only one app bundle, got '$app' and '$1'"; app="$1"; shift ;;
    esac
done
[ -n "$app" ] || die "usage: embed-sparkle.sh <App.app> --sign <identity> [--timestamp] [--framework <path>]"
[ -n "$identity" ] || die "--sign <identity> is required (use - for ad hoc)"
[ -d "$app/Contents/MacOS" ] || die "'$app' is not an app bundle (no Contents/MacOS)"

if [ -z "$framework" ]; then
    bin=$(swift build -c release --show-bin-path 2>/dev/null) || die "could not ask SwiftPM for the release bin path; run in the app's package or pass --framework"
    framework="$bin/Sparkle.framework"
fi
[ -d "$framework" ] || die "Sparkle.framework not found at '$framework'. Build the app with 'swift build -c release' first, or pass --framework <path>"

executable=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$app/Contents/Info.plist" 2>/dev/null) \
    || die "'$app/Contents/Info.plist' has no CFBundleExecutable"
binary="$app/Contents/MacOS/$executable"
[ -f "$binary" ] || die "executable '$binary' is missing"

mkdir -p "$app/Contents/Frameworks"
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
# ditto keeps the framework's symlinks, which codesign --strict requires.
ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"

# No pipes into grep -q: it can exit before the writer finishes, and pipefail then reports a failure.
rpath_commands=$(otool -l "$binary" | grep -A2 LC_RPATH || true)
if [[ "$rpath_commands" != *"path @executable_path/../Frameworks "* ]]; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$binary"
fi

sign() { codesign --force --options runtime ${timestamp[@]+"${timestamp[@]}"} --sign "$identity" "$@"; }
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
sign "$sparkle/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
sign "$sparkle/Autoupdate"
sign "$sparkle/Updater.app"
sign "$app/Contents/Frameworks/Sparkle.framework"
echo "embed-sparkle: embedded and signed $(defaults read "$framework/Resources/Info.plist" CFBundleShortVersionString 2>/dev/null || echo Sparkle) in $app"
