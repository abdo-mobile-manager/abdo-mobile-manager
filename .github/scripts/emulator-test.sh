#!/usr/bin/env bash
# Smoke test: install the debug APK, open it, add a phone to the inventory,
# then force-stop and relaunch to prove the record survives a restart.
set -x
mkdir -p artifacts
APK=app/build/outputs/apk/debug/app-debug.apk
PKG=com.abdo.mobilemanager

snap() { adb shell screencap -p "/sdcard/$1.png" && adb pull "/sdcard/$1.png" "artifacts/$1.png" >/dev/null; }
dump() { adb shell uiautomator dump "/sdcard/$1.xml" >/dev/null 2>&1; adb pull "/sdcard/$1.xml" "artifacts/$1.xml" >/dev/null 2>&1; }
tap() { adb shell input tap "$1" "$2"; sleep 1; }
type_text() { adb shell input text "$1"; sleep 1; }

center_exact() {
  python3 - "$1" "$2" <<'PY'
import sys, re, xml.etree.ElementTree as ET
f, want = sys.argv[1], sys.argv[2]
try: root = ET.parse(f).getroot()
except Exception: sys.exit(1)
for n in root.iter('node'):
    if (n.get('text') or '').strip() == want and n.get('bounds'):
        x1,y1,x2,y2 = map(int, re.findall(r'-?\d+', n.get('bounds')))
        if x2 > x1 and y2 > y1:
            print((x1+x2)//2, (y1+y2)//2); break
PY
}
first_empty_input() {
  python3 - "$1" <<'PY'
import sys, re, xml.etree.ElementTree as ET
try: root = ET.parse(sys.argv[1]).getroot()
except Exception: sys.exit(1)
for n in root.iter('node'):
    if n.get('class','').endswith('EditText') and not (n.get('text') or '').strip() and n.get('bounds'):
        x1,y1,x2,y2 = map(int, re.findall(r'-?\d+', n.get('bounds')))
        if x2 > x1 and y2 > y1:
            print((x1+x2)//2, (y1+y2)//2); break
PY
}

adb logcat -c || true
adb shell wm size > artifacts/screen.txt 2>&1
adb shell wm density >> artifacts/screen.txt 2>&1
adb shell wm density 300
adb install -r "$APK"; echo "install exit=$?"
adb shell am start -n "$PKG/.MainActivity"; sleep 10
snap 01-launch; dump 01-launch

read TX TY <<< "$(center_exact artifacts/01-launch.xml 'إضافة موبايل')"
echo "tile center: ${TX:-none} ${TY:-none}"
tap "${TX:?}" "${TY:?}"
sleep 3
snap 02-form; dump 02-form
echo "--- form fields ---"; grep -o 'text="[^"]*"' artifacts/02-form.xml | head -25

n=0
for val in Nokia3310 64GB 1000 123456789; do
  n=$((n+1))
  line=""
  for attempt in 1 2 3 4 5; do
    line=$(first_empty_input artifacts/02-form.xml)
    [ -n "$line" ] && break
    adb shell input swipe 540 1700 540 1000 400; sleep 2
    dump 02-form
  done
  if [ -z "$line" ]; then echo "no empty input for $val"; break; fi
  set -- $line
  tap "$1" "$2"; type_text "$val"
  sleep 1; dump 02-form
done
snap 03-filled; dump 03-filled

read BX BY <<< "$(center_exact artifacts/03-filled.xml 'حفظ')"
if [ -z "$BX" ]; then
  adb shell input swipe 540 1700 540 900 400; sleep 2; dump 03-filled
  read BX BY <<< "$(center_exact artifacts/03-filled.xml 'حفظ')"
fi
echo "save button: ${BX:-none} ${BY:-none}"
if [ -n "$BX" ]; then tap "$BX" "$BY"; else adb shell input keyevent 66; fi
sleep 4
snap 04-saved; dump 04-saved

adb shell am force-stop "$PKG"; sleep 2
adb shell am start -n "$PKG/.MainActivity"; sleep 10
snap 05-restart; dump 05-restart
read VX VY <<< "$(center_exact artifacts/05-restart.xml '▣ المخزون')"
tap "${VX:-750}" "${VY:-2050}"
sleep 2
snap 06-inventory; dump 06-inventory

adb shell run-as "$PKG" ls -R "app_webview/Default/Local Storage" > artifacts/localstorage-files.txt 2>&1
adb logcat -d > artifacts/logcat.txt || true
