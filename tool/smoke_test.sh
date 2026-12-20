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
sleep 20
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
adb shell am start -n "$PKG/.MainActivity"
sleep 30
dump home
for i in 1 2 3; do
  python3 tool/smoke_find.py "$OUT/home.xml" 'Search anime' >/dev/null && break
  echo "app not in front (attempt $i), relaunching"
  tap home '^Wait$' || true
  adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
  adb shell am start -n "$PKG/.MainActivity"; sleep 15; dump home
done
shot 01-home
tap home 'Search anime' && sleep 3 && adb shell input text "frieren" && sleep 8
shot 02-search; dump search
tap search '^01$' || tap search 'Frieren' 0
sleep 8; shot 03-details; dump details
tap details '(PLAY|RESUME) EP'
sleep 6; shot 04-player-opening
sleep 4; shot 05-player-failover
sleep 14; shot 06-player-playing
for i in 1 2 3; do
  dump pl$i
  if python3 tool/smoke_find.py "$OUT/pl$i.xml" 'Quality & sources' >/dev/null; then tap pl$i 'Quality & sources'; break; fi
  adb shell input tap 1200 760; sleep 1
done
sleep 3; shot 07-sources-sheet; dump sheet
back; sleep 2; shot 08-after-sheet
adb logcat -d > "$OUT/logcat.txt"
grep -E " E flutter|E/flutter|overflowed|EXCEPTION CAUGHT|Unhandled Exception" "$OUT/logcat.txt" | head -200 > "$OUT/errors.txt" || true
grep -E " I flutter|mpv" "$OUT/logcat.txt" | tail -120 > "$OUT/flutter_info.txt" || true
echo "flutter error lines: $(wc -l < "$OUT/errors.txt")"
exit 0
