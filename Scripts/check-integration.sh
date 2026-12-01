#!/bin/bash
# Checks the whole app integration end to end: builds Examples/MenuBarDemo with a throwaway key into a path
# with spaces, embeds and signs Sparkle, and checks what an Easy app's build.sh relies on.
#
#   Scripts/check-integration.sh [--identity "Developer ID Application: …"] [--notary-profile <name>]
#
# Without --identity everything is signed ad hoc and the Gatekeeper check is skipped.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
demo="$root/Examples/MenuBarDemo"
identity="" notary=""
while [ $# -gt 0 ]; do
    case "$1" in
        --identity) identity="$2"; shift 2 ;;
        --notary-profile) notary="$2"; shift 2 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done

tmp="$(mktemp -d "${TMPDIR:-/tmp}/easykit check.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
passed=0 failed=0
pass() { echo "PASS  $*"; passed=$((passed + 1)); }
fail() { echo "FAIL  $*"; failed=$((failed + 1)); }
check() { local name="$1"; shift; if "$@" >"$tmp/last.log" 2>&1; then pass "$name"; else fail "$name"; sed 's/^/      /' "$tmp/last.log" | tail -5; fi; }
refuses() { local name="$1" expect="$2"; shift 2
    if "$@" >"$tmp/last.log" 2>&1; then fail "$name (it succeeded)"
    elif grep -qF -- "$expect" "$tmp/last.log"; then pass "$name"
    else fail "$name (wrong message)"; tail -3 "$tmp/last.log" | sed 's/^/      /'; fi; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null; }
rpaths() { otool -l "$1" | grep -A2 LC_RPATH | grep -c "path @executable_path/../Frameworks "; }

# Throwaway EdDSA key, never stored anywhere but this temp folder.
openssl genpkey -algorithm ed25519 -out "$tmp/throwaway.pem" 2>/dev/null
key=$(openssl pkey -in "$tmp/throwaway.pem" -pubout -outform DER | tail -c 32 | base64)
feed="https://example.com/appcast.xml"

out="$tmp/Out Dir"
app="$out/MenuBarDemo.app"
check "demo builds into a path with spaces" env OUTPUT="$out" SPARKLE_PUBLIC_KEY="$key" SPARKLE_FEED_URL="$feed" \
    ${identity:+SIGN_IDENTITY="$identity"} "$demo/build.sh"
[ -d "$app" ] || { echo "no app built, stopping"; exit 1; }
bin="$app/Contents/MacOS/MenuBarDemo"
check "codesign --verify --deep --strict" codesign --verify --deep --strict "$app"
check "Sparkle.framework embedded" test -d "$app/Contents/Frameworks/Sparkle.framework"
check "executable links Sparkle" sh -c "otool -L '$bin' | grep -q '@rpath/Sparkle.framework'"
check "one Frameworks rpath" test "$(rpaths "$bin")" = 1
check "SUFeedURL set" test "$(plist "$app" SUFeedURL)" = "$feed"
# The shared controls follow the language macOS picks for the app from its CFBundleLocalizations.
menu_in() { "$bin" -AppleLanguages "($1)" -MenuBarDemoPrintMenu YES 2>/dev/null | tr '\n' '|'; }
check "menu is German in a German app" test "$(menu_in de)" = "Über MenuBarDemo|Diagnosedaten kopieren|"
check "menu is English in an English app" test "$(menu_in en)" = "About MenuBarDemo|Copy Diagnostics|"
check "menu falls back to English for French" test "$(menu_in fr)" = "About MenuBarDemo|Copy Diagnostics|"
check "SUPublicEDKey set" test "$(plist "$app" SUPublicEDKey)" = "$key"
check "LSMinimumSystemVersion 15.0" test "$(plist "$app" LSMinimumSystemVersion)" = "15.0"
check "CFBundleLocalizations has de" sh -c "/usr/libexec/PlistBuddy -c 'Print :CFBundleLocalizations' '$app/Contents/Info.plist' | grep -qx '    de'"
check "THIRD_PARTY_NOTICES.md bundled" test -s "$app/Contents/Resources/THIRD_PARTY_NOTICES.md"
check "no local networking exception" sh -c "! /usr/libexec/PlistBuddy -c 'Print :NSAppTransportSecurity' '$app/Contents/Info.plist' >/dev/null 2>&1"
ents() { codesign -d --entitlements - --xml "$1/Versions/B/XPCServices/Downloader.xpc" 2>/dev/null; }
shipped="$(cd "$demo" && swift build -c release --show-bin-path)/Sparkle.framework"
same_ents() { local ours theirs; ours="$(ents "$1")"; theirs="$(ents "$2")"
    [[ -n "$ours" && -n "$theirs" ]] || { echo "could not read the entitlements (embedded: ${#ours} bytes, shipped: ${#theirs} bytes)"; return 1; }
    [[ "$ours" == "$theirs" ]] || { echo "the embedded Downloader.xpc entitlements differ from Sparkle's"; return 1; }; }
check "Downloader.xpc keeps Sparkle's entitlements" same_ents "$app/Contents/Frameworks/Sparkle.framework" "$shipped"

sign="${identity:--}"
check "embed-sparkle rerun (default framework path)" sh -c "cd '$demo' && '$root/Scripts/embed-sparkle.sh' '$app' --sign '$sign' && codesign --force --options runtime --sign '$sign' '$app'"
check "rerun keeps one rpath" test "$(rpaths "$bin")" = 1
check "still valid after rerun" codesign --verify --deep --strict "$app"
refuses "missing framework fails clearly" "Sparkle.framework not found" "$root/Scripts/embed-sparkle.sh" "$app" --sign - --framework "$tmp/nope/Sparkle.framework"
refuses "not an app bundle fails" "not an app bundle" "$root/Scripts/embed-sparkle.sh" "$tmp" --sign -
refuses "--sign is required" "--sign <identity> is required" "$root/Scripts/embed-sparkle.sh" "$app"

refuses "--release without a public key fails" "needs the Sparkle public key" env -u SPARKLE_PUBLIC_KEY OUTPUT="$tmp/r1" "$demo/build.sh" --release
refuses "--release refuses a malformed public key" "must be the 44-character base64 key" env SPARKLE_PUBLIC_KEY="not-a-key" OUTPUT="$tmp/r1b" "$demo/build.sh" --release
refuses "--release refuses a key of the wrong length" "must be the 44-character base64 key" env SPARKLE_PUBLIC_KEY="${key%=}A=" OUTPUT="$tmp/r1c" "$demo/build.sh" --release
refuses "--release without an identity fails" "needs SIGN_IDENTITY" env -u SIGN_IDENTITY SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r2" "$demo/build.sh" --release
refuses "--release refuses a non-Developer ID identity" "Developer ID Application identity" env SIGN_IDENTITY="Apple Development: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r3" "$demo/build.sh" --release
refuses "--release without a feed fails" "needs SPARKLE_FEED_URL" env -u SPARKLE_FEED_URL SIGN_IDENTITY="Developer ID Application: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r4" "$demo/build.sh" --release
refuses "--release refuses a plain http feed" "needs an https SPARKLE_FEED_URL" env SPARKLE_FEED_URL="http://example.com/appcast.xml" SIGN_IDENTITY="Developer ID Application: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r5" "$demo/build.sh" --release
refuses "--release refuses a feed without a host" "needs an https SPARKLE_FEED_URL" env SPARKLE_FEED_URL="https://" SIGN_IDENTITY="Developer ID Application: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r6" "$demo/build.sh" --release
refuses "--release refuses a feed with an empty host" "needs an https SPARKLE_FEED_URL" env SPARKLE_FEED_URL="https://:443/appcast.xml" SIGN_IDENTITY="Developer ID Application: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r7" "$demo/build.sh" --release
mkdir -p "$tmp/r8/MenuBarDemo.app"; touch "$tmp/r8/MenuBarDemo.app/previous-build"
refuses "--release refuses ALLOW_LOCAL_FEED" "ALLOW_LOCAL_FEED is for local tests" env ALLOW_LOCAL_FEED=1 SPARKLE_FEED_URL="$feed" SIGN_IDENTITY="Developer ID Application: Someone" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r8" "$demo/build.sh" --release
check "a refused --release keeps the previous build" test -f "$tmp/r8/MenuBarDemo.app/previous-build"
mkdir -p "$tmp/r9/MenuBarDemo.app"; touch "$tmp/r9/MenuBarDemo.app/previous-build"
refuses "--release fails with an identity this Mac lacks" "no identity found" env SPARKLE_FEED_URL="$feed" SIGN_IDENTITY="Developer ID Application: Nobody (0000000000)" SPARKLE_PUBLIC_KEY="$key" OUTPUT="$tmp/r9" "$demo/build.sh" --release
check "a failed signing keeps the previous build" test -f "$tmp/r9/MenuBarDemo.app/previous-build"
check "a failed build leaves no staging folder" sh -c "! ls -A '$tmp/r9' | grep -q building"
# A real --release build: Developer ID, secure timestamp, and the feed and key in Info.plist.
if [[ "$identity" == "Developer ID Application:"* ]]; then
    rel="$tmp/Release Out/MenuBarDemo.app"
    check "--release builds" env -u ALLOW_LOCAL_FEED OUTPUT="$tmp/Release Out" SPARKLE_PUBLIC_KEY="$key" SPARKLE_FEED_URL="$feed" \
        SIGN_IDENTITY="$identity" "$demo/build.sh" --release
    check "--release sets SUFeedURL" test "$(plist "$rel" SUFeedURL)" = "$feed"
    check "--release sets SUPublicEDKey" test "$(plist "$rel" SUPublicEDKey)" = "$key"
    check "--release signs with a secure timestamp" sh -c "codesign -dvv '$rel' 2>&1 | grep -q '^Timestamp='"
    check "--release passes codesign --verify --deep --strict" codesign --verify --deep --strict "$rel"
else
    echo "INFO  --release build skipped (pass a Developer ID Application --identity)"
fi

# An app that links only EasyKit must not pull in Sparkle.
mkdir -p "$tmp/KitOnly/Sources/KitOnly"
cat > "$tmp/KitOnly/Package.swift" <<SWIFT
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "KitOnly", platforms: [.macOS(.v15)],
    dependencies: [.package(name: "EasyKit", path: "$root")],
    targets: [.executableTarget(name: "KitOnly", dependencies: [.product(name: "EasyKit", package: "EasyKit")])])
SWIFT
printf 'import EasyKit\nprint(AppVersion.current.display)\n' > "$tmp/KitOnly/Sources/KitOnly/main.swift"
check "EasyKit-only app builds" sh -c "cd '$tmp/KitOnly' && swift build -c release"
kit="$(cd "$tmp/KitOnly" && swift build -c release --show-bin-path)/KitOnly"
check "EasyKit-only app does not link Sparkle" sh -c "otool -L '$kit' > '$tmp/otool.txt' && ! grep -qi sparkle '$tmp/otool.txt'"
check "EasyKit-only app has no Sparkle symbols" sh -c "nm -u '$kit' > '$tmp/nm.txt' && [ -s '$tmp/nm.txt' ] && ! grep -q SPU '$tmp/nm.txt'"

if [ -n "$identity" ]; then
    spctl --assess --type execute -vv "$app" >"$tmp/spctl.log" 2>&1
    echo "INFO  spctl: $(tr '\n' ' ' < "$tmp/spctl.log")"
    if [ -n "$notary" ]; then
        ditto -c -k --keepParent "$app" "$tmp/demo.zip"
        check "notarization" xcrun notarytool submit "$tmp/demo.zip" --keychain-profile "$notary" --wait
    else
        echo "INFO  notarization untested (no --notary-profile)"
    fi
else
    echo "INFO  Gatekeeper and notarization skipped (ad hoc signature; pass --identity)"
fi

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
