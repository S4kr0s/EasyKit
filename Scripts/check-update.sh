#!/bin/bash
# End-to-end update test on this Mac: builds MenuBarDemo 1.0.0 and 1.0.1 with a throwaway EdDSA key, serves
# a signed appcast on 127.0.0.1, and checks that
#   1. a scheduled check shows Sparkle's update alert in front (the demo is a menu-bar app),
#   2. with automatic checks off, Check for Updates finds 1.0.1 and shows the alert in front,
#   3. the Settings toggle writes Sparkle's own automatic-check preference, and
#   4. with automatic updates on, 1.0.0 downloads 1.0.1 and installs it when it quits.
#
#   Scripts/check-update.sh --identity "Developer ID Application: …"
#
# Both builds must share a signing identity, since Sparkle checks that the update is signed like the app.
# It uses the de.sakros.MenuBarDemo defaults and restores what was there before; nothing else on the Mac changes.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
demo="$root/Examples/MenuBarDemo"
[ "${1:-}" = "--identity" ] && [ -n "${2:-}" ] || { echo "usage: check-update.sh --identity <identity>" >&2; exit 2; }
identity="$2"
domain=de.sakros.MenuBarDemo
tools="$(cd "$root" && swift build --show-bin-path >/dev/null 2>&1; echo "$root/.build/artifacts/sparkle/Sparkle/bin")"
[ -x "$tools/sign_update" ] || { echo "sign_update not found; run swift build in $root first" >&2; exit 1; }

# One run at a time: a second run would save the first run's test preferences as the user's. The script runs
# itself again under lockf, a kernel lock that ends with the run, so a killed run leaves nothing stale behind.
# The lock and the saved preferences live in the account's own Caches folder (from the user record, not
# $HOME or $TMPDIR), so every run on this account shares them.
state="$(eval echo "~$(id -un)")/Library/Caches/EasyKit check-update"
mkdir -p "$state"
lockfile="$state/lock"
if [ "${EASYKIT_CHECK_UPDATE_LOCK:-}" != "$lockfile" ]; then
    EASYKIT_CHECK_UPDATE_LOCK="$lockfile" lockf -s -t 0 "$lockfile" "$BASH" "$0" "$@"
    status=$?
    [ "$status" -eq 75 ] && echo "check-update.sh is already running" >&2
    exit "$status"
fi
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/easykit update.XXXXXX")" && pwd -P)"
server_pid=""
# Keep any existing demo preferences and put them back afterwards. The copy lives outside the run's folder,
# so a run that was killed before it could restore them leaves it for the next run, which restores it first.
saved_prefs="$state/prefs.plist"   # empty: the demo had no preferences
restore_prefs() {
    defaults delete "$domain" >/dev/null 2>&1
    if [ -s "$saved_prefs" ]; then defaults import "$domain" "$saved_prefs"; fi
}
if [ -e "$saved_prefs" ]; then
    echo "restoring the $domain preferences that a killed run left changed" >&2
    restore_prefs
else
    if ! defaults read "$domain" >/dev/null 2>&1; then
        : > "$tmp/prefs.plist"   # the demo has no preferences yet
    elif ! defaults export "$domain" "$tmp/prefs.plist" 2>/dev/null || ! plutil -lint -s "$tmp/prefs.plist"; then
        echo "could not save the $domain preferences, so nothing was changed" >&2
        rm -rf "$tmp"
        exit 1
    fi
    if ! mv "$tmp/prefs.plist" "$saved_prefs"; then
        echo "could not keep the saved $domain preferences at $saved_prefs, so nothing was changed" >&2
        rm -rf "$tmp"
        exit 1
    fi
fi
cleanup() {
    pkill -f "$tmp/Installed Apps/MenuBarDemo.app/Contents" 2>/dev/null
    [ -n "$server_pid" ] && { kill "$server_pid" 2>/dev/null; wait "$server_pid" 2>/dev/null; }
    restore_prefs && rm -f "$saved_prefs"
    rm -rf "$tmp"
}
trap cleanup EXIT
passed=0 failed=0
pass() { echo "PASS  $*"; passed=$((passed + 1)); }
fail() { echo "FAIL  $*"; failed=$((failed + 1)); }
wait_for() { local seconds="$1"; shift; for _ in $(seq "$((seconds * 2))"); do "$@" && return 0; sleep 0.5; done; return 1; }

openssl genpkey -algorithm ed25519 -out "$tmp/throwaway.pem" 2>/dev/null
openssl pkey -in "$tmp/throwaway.pem" -outform DER | tail -c 32 | base64 > "$tmp/private.b64"
key=$(openssl pkey -in "$tmp/throwaway.pem" -pubout -outform DER | tail -c 32 | base64)
port=$((20000 + RANDOM % 20000))
feed="http://127.0.0.1:$port/appcast.xml"

build() { env OUTPUT="$tmp/$1" VERSION_OVERRIDE="$2" BUILD_NUMBER="$3" SPARKLE_PUBLIC_KEY="$key" SPARKLE_FEED_URL="$feed" \
    ALLOW_LOCAL_FEED=1 SIGN_IDENTITY="$identity" "$demo/build.sh" >"$tmp/build-$1.log" 2>&1; }
build old 1.0.0 100 || { echo "build 1.0.0 failed"; tail "$tmp/build-old.log"; exit 1; }
build new 1.0.1 101 || { echo "build 1.0.1 failed"; tail "$tmp/build-new.log"; exit 1; }

mkdir -p "$tmp/www"
ditto -c -k --keepParent "$tmp/new/MenuBarDemo.app" "$tmp/www/MenuBarDemo-1.0.1.zip"
signature=$("$tools/sign_update" --ed-key-file "$tmp/private.b64" "$tmp/www/MenuBarDemo-1.0.1.zip")
cat > "$tmp/www/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MenuBarDemo</title>
    <item>
      <title>1.0.1</title>
      <sparkle:version>101</sparkle:version>
      <sparkle:shortVersionString>1.0.1</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <pubDate>$(date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <enclosure url="http://127.0.0.1:$port/MenuBarDemo-1.0.1.zip" $signature type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
"$tools/sign_update" --verify --ed-key-file "$tmp/private.b64" "$tmp/www/MenuBarDemo-1.0.1.zip" \
    "$(sed -E 's/.*edSignature="([^"]+)".*/\1/' <<<"$signature")" >/dev/null 2>&1 && pass "archive signature verifies" || fail "archive signature verifies"

python3 -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/www" >"$tmp/server.log" 2>&1 &
server_pid=$!
wait_for 10 curl -sf "$feed" -o /dev/null && pass "appcast served on 127.0.0.1" || fail "appcast served on 127.0.0.1"

installed="$tmp/Installed Apps/MenuBarDemo.app"
install_old() { rm -rf "$installed"; mkdir -p "$(dirname "$installed")"; ditto "$tmp/old/MenuBarDemo.app" "$installed"; }
version_on_disk() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$installed/Contents/Info.plist" 2>/dev/null; }
overdue() {
    defaults delete "$domain" >/dev/null 2>&1
    defaults write "$domain" SUHasLaunchedBefore -bool YES
    defaults write "$domain" SUEnableAutomaticChecks -bool YES
    defaults write "$domain" SUAutomaticallyUpdate -bool "$1"
    defaults write "$domain" SULastCheckTime -date "2020-01-01 00:00:00 +0000"
}
# Whether the demo launched by this run has a window on screen in front of every other app's windows. The demo
# opens no window of its own at launch, so its frontmost window is Sparkle's alert; another MenuBarDemo copy
# does not count. System prompts (such as a pending permission dialog) may still float above it, so their
# owners are skipped.
cat > "$tmp/front.swift" <<'SWIFT'
import CoreGraphics
let system: Set<String> = ["Window Server", "Dock", "SystemUIServer", "Control Center", "Notification Center",
                           "universalAccessAuthWarn", "UserNotificationCenter", "SecurityAgent", "loginwindow", "WindowManager"]
let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
    .filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
    .filter { !system.contains($0[kCGWindowOwnerName as String] as? String ?? "") }
    .map { "\($0[kCGWindowOwnerName as String] as? String ?? "?") \($0[kCGWindowOwnerPID as String] as? Int ?? 0)" }
print(windows.first ?? "none")
SWIFT
swiftc -O -o "$tmp/front" "$tmp/front.swift" 2>/dev/null
front_is_demo() { pid="$(app_pid)"; [ -n "$pid" ] && [ "$("$tmp/front")" = "MenuBarDemo $pid" ]; }
app_pid() { pgrep -f "$installed/Contents/MacOS/MenuBarDemo" | head -1; }

# 1. A scheduled check finds 1.0.1 and brings its alert to the front.
install_old; overdue NO
open -n "$installed" --args -AppleLanguages "(${LANGUAGE_UNDER_TEST:-en})"
wait_for 30 grep -q "GET /appcast.xml" "$tmp/server.log" && pass "scheduled check fetched the appcast" || fail "scheduled check fetched the appcast"
if wait_for 20 front_is_demo; then pass "update alert came to the front"; else fail "update alert came to the front (front: $("$tmp/front"))"; fi
kill "$(app_pid)" 2>/dev/null; wait_for 10 sh -c "[ -z \"\$(pgrep -f '$installed/Contents/MacOS/MenuBarDemo')\" ]"
[ "$(version_on_disk)" = "1.0.0" ] && pass "nothing installed without consent" || fail "nothing installed without consent"

# 2. With automatic checks off and the last check just now, only Check for Updates can reach the feed.
install_old; overdue NO
defaults write "$domain" SUEnableAutomaticChecks -bool NO
defaults write "$domain" SULastCheckTime -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
: > "$tmp/server.log"
open -n "$installed" --args -MenuBarDemoCheckNow YES
wait_for 30 grep -q "GET /appcast.xml" "$tmp/server.log" && pass "Check for Updates fetched the appcast" || fail "Check for Updates fetched the appcast"
if wait_for 20 front_is_demo; then pass "Check for Updates alert came to the front"; else fail "Check for Updates alert came to the front (front: $("$tmp/front"))"; fi
kill "$(app_pid)" 2>/dev/null; wait_for 10 sh -c "[ -z \"\$(pgrep -f '$installed/Contents/MacOS/MenuBarDemo')\" ]"
[ "$(version_on_disk)" = "1.0.0" ] && pass "nothing installed without consent after Check for Updates" || fail "nothing installed without consent after Check for Updates"

# 3. The toggle goes through Sparkle, which stores it as SUEnableAutomaticChecks. The last check is now,
#    so nothing is fetched.
auto_checks() { defaults read "$domain" SUEnableAutomaticChecks 2>/dev/null; }
for value in NO YES; do
    install_old; overdue NO
    defaults write "$domain" SULastCheckTime -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
    want=$([ "$value" = YES ] && echo 1 || echo 0)
    defaults write "$domain" SUEnableAutomaticChecks -bool "$([ "$value" = YES ] && echo NO || echo YES)"
    open -n "$installed" --args -MenuBarDemoAutomaticChecks "$value"
    if wait_for 20 sh -c "[ \"\$(defaults read '$domain' SUEnableAutomaticChecks 2>/dev/null)\" = $want ]"; then
        pass "turning automatic checks $value is saved by Sparkle"
    else
        fail "turning automatic checks $value is saved by Sparkle (SUEnableAutomaticChecks: $(auto_checks))"
    fi
    kill "$(app_pid)" 2>/dev/null; wait_for 10 sh -c "[ -z \"\$(pgrep -f '$installed/Contents/MacOS/MenuBarDemo')\" ]"
done

# 4. Automatic updates download 1.0.1 and install it on quit.
install_old; overdue YES; : > "$tmp/server.log"
open -n "$installed"
wait_for 40 grep -q "GET /MenuBarDemo-1.0.1.zip" "$tmp/server.log" && pass "downloaded 1.0.1" || fail "downloaded 1.0.1"
sleep 5
kill -TERM "$(app_pid)" 2>/dev/null
if wait_for 60 sh -c "[ \"\$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' '$installed/Contents/Info.plist' 2>/dev/null)\" = 1.0.1 ]"; then
    pass "installed 1.0.1 on quit"
else
    fail "installed 1.0.1 on quit (still $(version_on_disk))"
fi
codesign --verify --deep --strict "$installed" 2>/dev/null && pass "updated app is validly signed" || fail "updated app is validly signed"

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
