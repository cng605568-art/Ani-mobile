#!/usr/bin/env bash
set -u
PKG=com.cng605568.ani_mobile
OUT=smoke
mkdir -p "$OUT"
shot() { adb exec-out screencap -p > "$OUT/$1.png"; echo "shot $1"; }
dump() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  adb pull /sdcard/ui.xml "$OUT/$1.xml" >/dev/null 2>&1
  python3 - "$OUT/$1.xml" > "$OUT/$1.labels.txt" <<'PY' || true
import sys, xml.etree.ElementTree as ET
for n in ET.parse(sys.argv[1]).iter('node'):
    t = (n.get('text') or '').replace('\n', ' | '); d = (n.get('content-desc') or '').replace('\n', ' | ')
    if t or d: print(n.get('bounds'), repr(t), repr(d))
PY
}
tap() { local xy; xy=$(python3 tool/smoke_find.py "$OUT/$1.xml" "$2" "${3:-0}") || { echo "NOT FOUND: $2 in $1"; return 1; }; echo "tap $2 at $xy"; adb shell input tap $xy; }
dismiss_system() { dump sys_$1; tap sys_$1 '^Got it$' && sleep 2 || true; }
back() { adb shell input keyevent 4; sleep 2; }

# Pre-accept the immersive-mode notice so it cannot steal focus.
adb shell settings put secure immersive_mode_confirmations confirmed || true

adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb logcat -c
adb shell am start -n "$PKG/.MainActivity"
sleep 30
shot 01-home-grid; dump home
tap home 'TUI list' && sleep 3 && shot 02-home-tui
dump tui; tap tui '^0?3$' || tap tui '^EP [0-9-]+' 2
sleep 8; shot 03-details; dump details
tap details 'CACHE NEXT|CACHE OFFLINE' && sleep 5 && shot 04-details-caching
dump details2; tap details2 '(PLAY|RESUME) EP'
sleep 8; dismiss_system 1
sleep 15; shot 05-player
adb shell input tap 1200 760; sleep 1; shot 06-player-controls; dump player
tap player 'Quality & sources' && sleep 3 && shot 07-sources && back
sleep 25; shot 08-player-later
back; sleep 3; shot 09-details-after-watch
sleep 20; shot 10-details-cache-progress
back; sleep 3; shot 11-home-continue; dump home2
tap home2 'Search anime' && sleep 3 && adb shell input text "frieren" && sleep 6 && shot 12-search
back; back; sleep 2
dump home3
xy=$(python3 tool/smoke_find.py "$OUT/home3.xml" 'Cold launch') && { set -- $xy; adb shell input tap 980 $2; echo "toggle instant resume at 980 $2"; }
sleep 2; shot 13-instant-on
adb shell am force-stop "$PKG"; sleep 2
adb shell am start -n "$PKG/.MainActivity"
sleep 25; dismiss_system 2; shot 14-instant-resume-launch; dump resume
sleep 10; shot 15-instant-resume-playing
tap resume 'BROWSE' && sleep 4 && shot 16-browse-home
adb logcat -d > "$OUT/logcat.txt"
grep -E " E flutter|E/flutter|overflowed|EXCEPTION CAUGHT|Unhandled Exception" "$OUT/logcat.txt" | head -200 > "$OUT/errors.txt" || true
grep -E " I flutter" "$OUT/logcat.txt" | tail -80 > "$OUT/flutter_info.txt" || true
echo "flutter error lines: $(wc -l < "$OUT/errors.txt")"
exit 0
