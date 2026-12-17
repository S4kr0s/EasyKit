#!/bin/bash
# End-to-end Sparkle update test: builds MenuBarDemo 1.0.0 & 1.0.1 with a throwaway EdDSA key, serves an appcast on 127.0.0.1.
#   Scripts/check-update.sh --identity "Developer ID Application: …"
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"; demo="$root/Examples/MenuBarDemo"; domain=de.sakros.MenuBarDemo
[ "${1:-}" = "--identity" ] && [ -n "${2:-}" ] || { echo "usage: check-update.sh --identity <identity>" >&2; exit 2; }
identity="$2"
tools="$(cd "$root" && swift build --show-bin-path >/dev/null 2>&1; echo "$root/.build/artifacts/sparkle/Sparkle/bin")"
[ -x "$tools/sign_update" ] || { echo "sign_update not found; run swift build in $root first" >&2; exit 1; }

state="$(eval echo "~$(id -un)")/Library/Caches/EasyKit check-update"; mkdir -p "$state"; lockfile="$state/lock"
if [ "${EASYKIT_CHECK_UPDATE_LOCK:-}" != "$lockfile" ]; then
    EASYKIT_CHECK_UPDATE_LOCK="$lockfile" lockf -s -t 0 "$lockfile" "$BASH" "$0" "$@"; st=$?
    [ "$st" -eq 75 ] && echo "check-update.sh is already running" >&2; exit "$st"
fi
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/easykit update.XXXXXX")" && pwd -P)"; server_pid=""; saved_prefs="$state/prefs.plist"
restore_prefs() { defaults delete "$domain" >/dev/null 2>&1; [ -s "$saved_prefs" ] && defaults import "$domain" "$saved_prefs" || true; }
if [ -e "$saved_prefs" ]; then echo "restoring $domain preferences from previous run" >&2; restore_prefs
else
    if ! defaults read "$domain" >/dev/null 2>&1; then : > "$tmp/prefs.plist"
    elif ! defaults export "$domain" "$tmp/prefs.plist" 2>/dev/null || ! plutil -lint -s "$tmp/prefs.plist"; then
        echo "could not save $domain preferences" >&2; rm -rf "$tmp"; exit 1
    fi
    mv "$tmp/prefs.plist" "$saved_prefs" || { echo "could not keep saved $domain preferences" >&2; rm -rf "$tmp"; exit 1; }
fi
cleanup() {
    pkill -f "$tmp/Installed Apps/MenuBarDemo.app/Contents" 2>/dev/null || true
    [ -n "$server_pid" ] && { kill "$server_pid" 2>/dev/null; wait "$server_pid" 2>/dev/null; }
    restore_prefs && rm -f "$saved_prefs"; rm -rf "$tmp"
}
trap cleanup EXIT
passed=0 failed=0
pass() { echo "PASS  $*"; passed=$((passed + 1)); }; fail() { echo "FAIL  $*"; failed=$((failed + 1)); }
assert() { local m="$1"; shift; if "$@"; then pass "$m"; else fail "$m"; fi; }
wait_for() { local n=$(($1 * 2)); shift; for _ in $(seq "$n"); do "$@" && return 0; sleep 0.5; done; return 1; }

openssl genpkey -algorithm ed25519 -out "$tmp/throwaway.pem" 2>/dev/null
openssl pkey -in "$tmp/throwaway.pem" -outform DER | tail -c 32 | base64 > "$tmp/private.b64"
key=$(openssl pkey -in "$tmp/throwaway.pem" -pubout -outform DER | tail -c 32 | base64)
port=$((20000 + RANDOM % 20000)); feed="http://127.0.0.1:$port/appcast.xml"
build() { env OUTPUT="$tmp/$1" VERSION_OVERRIDE="$2" BUILD_NUMBER="$3" SPARKLE_PUBLIC_KEY="$key" SPARKLE_FEED_URL="$feed" ALLOW_LOCAL_FEED=1 SIGN_IDENTITY="$identity" "$demo/build.sh" >"$tmp/build-$1.log" 2>&1; }
build old 1.0.0 100 || { echo "build 1.0.0 failed"; tail "$tmp/build-old.log"; exit 1; }
build new 1.0.1 101 || { echo "build 1.0.1 failed"; tail "$tmp/build-new.log"; exit 1; }

mkdir -p "$tmp/www"; ditto -c -k --keepParent "$tmp/new/MenuBarDemo.app" "$tmp/www/MenuBarDemo-1.0.1.zip"
sig=$("$tools/sign_update" --ed-key-file "$tmp/private.b64" "$tmp/www/MenuBarDemo-1.0.1.zip")
printf '<?xml version="1.0" encoding="utf-8"?><rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>MenuBarDemo</title><item><title>1.0.1</title><sparkle:version>101</sparkle:version><sparkle:shortVersionString>1.0.1</sparkle:shortVersionString><sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion><pubDate>%s</pubDate><enclosure url="http://127.0.0.1:%s/MenuBarDemo-1.0.1.zip" %s type="application/octet-stream"/></item></channel></rss>\n' "$(date -u "+%a, %d %b %Y %H:%M:%S +0000")" "$port" "$sig" > "$tmp/www/appcast.xml"
assert "archive signature verifies" "$tools/sign_update" --verify --ed-key-file "$tmp/private.b64" "$tmp/www/MenuBarDemo-1.0.1.zip" "$(sed -E 's/.*edSignature="([^"]+)".*/\1/' <<<"$sig")" >/dev/null 2>&1
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/www" >"$tmp/server.log" 2>&1 &
server_pid=$!; assert "appcast served on 127.0.0.1" wait_for 10 curl -sf "$feed" -o /dev/null

installed="$tmp/Installed Apps/MenuBarDemo.app"
install_old() { rm -rf "$installed"; mkdir -p "$(dirname "$installed")"; ditto "$tmp/old/MenuBarDemo.app" "$installed"; }
version_on_disk() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$installed/Contents/Info.plist" 2>/dev/null; }
app_pid() { pgrep -f "$installed/Contents/MacOS/MenuBarDemo" | head -1; }
stop_app() { kill "$(app_pid)" 2>/dev/null; wait_for 10 sh -c "[ -z \"\$(pgrep -f '$installed/Contents/MacOS/MenuBarDemo')\" ]"; }
overdue() { defaults delete "$domain" >/dev/null 2>&1; defaults write "$domain" SUHasLaunchedBefore -bool YES; defaults write "$domain" SUEnableAutomaticChecks -bool YES; defaults write "$domain" SUAutomaticallyUpdate -bool "$1"; defaults write "$domain" SULastCheckTime -date "2020-01-01 00:00:00 +0000"; }
cat > "$tmp/front.swift" <<'SWIFT'
import CoreGraphics
let sys: Set<String> = ["Window Server","Dock","SystemUIServer","Control Center","Notification Center","universalAccessAuthWarn","UserNotificationCenter","SecurityAgent","loginwindow","WindowManager"]
print(((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).first { ($0[kCGWindowLayer as String] as? Int) == 0 && !sys.contains($0[kCGWindowOwnerName as String] as? String ?? "") }).map { "\($0[kCGWindowOwnerName as String] as? String ?? "?") \($0[kCGWindowOwnerPID as String] as? Int ?? 0)" } ?? "none")
SWIFT
swiftc -O -o "$tmp/front" "$tmp/front.swift" 2>/dev/null
front_is_demo() { pid="$(app_pid)"; [ -n "$pid" ] && [ "$("$tmp/front")" = "MenuBarDemo $pid" ]; }

check_alert() {
    local label="$1"; shift; open -n "$installed" --args "$@"
    assert "$label fetched the appcast" wait_for 30 grep -q "GET /appcast.xml" "$tmp/server.log"
    wait_for 20 front_is_demo && pass "$label alert came to the front" || fail "$label alert came to the front (front: $("$tmp/front"))"
    stop_app; assert "nothing installed without consent ($label)" test "$(version_on_disk)" = "1.0.0"
}
install_old; overdue NO; check_alert "scheduled check" -AppleLanguages "(${LANGUAGE_UNDER_TEST:-en})"
install_old; overdue NO; defaults write "$domain" SUEnableAutomaticChecks -bool NO
defaults write "$domain" SULastCheckTime -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"; : > "$tmp/server.log"
check_alert "Check for Updates" -MenuBarDemoCheckNow YES

for value in NO YES; do
    install_old; overdue NO; defaults write "$domain" SULastCheckTime -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
    want=$([ "$value" = YES ] && echo 1 || echo 0)
    defaults write "$domain" SUEnableAutomaticChecks -bool "$([ "$value" = YES ] && echo NO || echo YES)"
    open -n "$installed" --args -MenuBarDemoAutomaticChecks "$value"
    assert "turning automatic checks $value is saved by Sparkle" wait_for 20 sh -c "[ \"\$(defaults read '$domain' SUEnableAutomaticChecks 2>/dev/null)\" = $want ]"
    stop_app
done

install_old; overdue YES; : > "$tmp/server.log"; open -n "$installed"
assert "downloaded 1.0.1" wait_for 40 grep -q "GET /MenuBarDemo-1.0.1.zip" "$tmp/server.log"
sleep 5; kill -TERM "$(app_pid)" 2>/dev/null
wait_for 60 sh -c "[ \"\$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' '$installed/Contents/Info.plist' 2>/dev/null)\" = 1.0.1 ]" \
    && pass "installed 1.0.1 on quit" || fail "installed 1.0.1 on quit (still $(version_on_disk))"
assert "updated app is validly signed" codesign --verify --deep --strict "$installed" 2>/dev/null
echo "$passed passed, $failed failed"; [ "$failed" = 0 ]
