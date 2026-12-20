#!/bin/bash
# Embeds Sparkle.framework into a hand-built .app and signs it inside out with the hardened runtime.
#   embed-sparkle.sh <App.app> --sign <identity> [--timestamp] [--framework <Sparkle.framework>]
set -euo pipefail
die() { echo "embed-sparkle: $*" >&2; exit 1; }
app="" identity="" framework="" timestamp=()
while [ $# -gt 0 ]; do
    case "$1" in
        --sign) [ $# -ge 2 ] || die "--sign needs an identity"; identity="$2"; shift 2 ;;
        --framework) [ $# -ge 2 ] || die "--framework needs a path"; framework="$2"; shift 2 ;;
        --timestamp) timestamp=(--timestamp); shift ;;
        -h|--help) sed -n '2,3p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) die "unknown option $1" ;;
        *) [ -z "$app" ] || die "only one app bundle, got '$app' and '$1'"; app="$1"; shift ;;
    esac
done
[ -n "$app" ] || die "usage: embed-sparkle.sh <App.app> --sign <identity> [--timestamp] [--framework <path>]"
[ -n "$identity" ] || die "--sign <identity> is required (use - for ad hoc)"
[ -d "$app/Contents/MacOS" ] || die "'$app' is not an app bundle (no Contents/MacOS)"
if [ -z "$framework" ]; then framework="$(swift build -c release --show-bin-path 2>/dev/null || die "could not ask SwiftPM for release bin path; pass --framework")/Sparkle.framework"; fi
[ -d "$framework" ] || die "Sparkle.framework not found at '$framework'. Build with 'swift build -c release' or pass --framework <path>"
exec_name=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$app/Contents/Info.plist" 2>/dev/null) || die "'$app/Contents/Info.plist' has no CFBundleExecutable"
binary="$app/Contents/MacOS/$exec_name"; [ -f "$binary" ] || die "executable '$binary' is missing"
mkdir -p "$app/Contents/Frameworks"; rm -rf "$app/Contents/Frameworks/Sparkle.framework"; ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"
rpaths=$(otool -l "$binary" | grep -A2 LC_RPATH || true)
[[ "$rpaths" == *"path @executable_path/../Frameworks "* ]] || install_name_tool -add_rpath "@executable_path/../Frameworks" "$binary"
sign() { codesign --force --options runtime ${timestamp[@]+"${timestamp[@]}"} --sign "$identity" "$@"; }
sp="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
sign "$sp/XPCServices/Installer.xpc"; sign --preserve-metadata=entitlements "$sp/XPCServices/Downloader.xpc"
sign "$sp/Autoupdate"; sign "$sp/Updater.app"; sign "$app/Contents/Frameworks/Sparkle.framework"
echo "embed-sparkle: embedded and signed $(defaults read "$framework/Resources/Info.plist" CFBundleShortVersionString 2>/dev/null || echo Sparkle) in $app"
