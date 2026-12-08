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

# wait until the WebView content shows up in the accessibility tree
wait_for_text() {  # name, needle
  for i in $(seq 1 20); do
    dump "$1"
    if grep -q -- "$2" "artifacts/$1.xml" 2>/dev/null; then echo "found '$2' after $i dumps"; return 0; fi
    sleep 3
  done
  echo "TIMEOUT waiting for '$2'"; return 1
}

center_of() {  # dumpfile, substring -> center of the shortest matching visible node
  python3 - "$1" "$2" <<'PY'
import sys, re, xml.etree.ElementTree as ET
f, sub = sys.argv[1], sys.argv[2]
try: root = ET.parse(f).getroot()
except Exception: sys.exit(1)
cands = []
for n in root.iter('node'):
    t = (n.get('text') or '').strip()
    if sub in t and n.get('bounds'):
        x1,y1,x2,y2 = map(int, re.findall(r'-?\d+', n.get('bounds')))
        if x2 > x1 and y2 > y1:
            cands.append((len(t), (x1+x2)//2, (y1+y2)//2, t))
if cands:
    cands.sort()
    print(cands[0][1], cands[0][2])
PY
}

first_empty_input() {  # dumpfile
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
adb install -r "$APK"; echo "install exit=$?"
adb shell am start -n "$PKG/.MainActivity"
snap 00-first-frame
wait_for_text 01-launch 'اختصارات سريعة'
snap 01-launch

read TX TY <<< "$(center_of artifacts/01-launch.xml 'إضافة موبايل')"
echo "tile: ${TX:-none} ${TY:-none}"
if [ -n "$TX" ]; then tap "$TX" "$TY"; else echo "NO TILE"; fi
sleep 3
wait_for_text 02-form 'حفظ'
snap 02-form

for val in Nokia3310 64GB 1000 123456789; do
  line=""
  for attempt in 1 2 3 4 5 6; do
    line=$(first_empty_input artifacts/02-form.xml)
    [ -n "$line" ] && break
    adb shell input swipe 540 1700 540 1000 400; sleep 2; dump 02-form
  done
  [ -z "$line" ] && { echo "no empty input left for $val"; break; }
  set -- $line
  echo "typing $val at $1,$2"
  tap "$1" "$2"; type_text "$val"
  sleep 1; dump 02-form
done
snap 03-filled

# submit: enter from the focused field submits the form; fall back to the button
adb shell input keyevent 66
sleep 3
dump 04-submit
if grep -q 'حفظ' artifacts/04-submit.xml; then
  adb shell input swipe 540 1700 540 900 400; sleep 2; dump 04-submit
  read BX BY <<< "$(center_of artifacts/04-submit.xml 'حفظ')"
  echo "save button: ${BX:-none} ${BY:-none}"
  [ -n "$BX" ] && tap "$BX" "$BY"
fi
sleep 4
snap 04-saved; dump 04-saved

adb shell am force-stop "$PKG"; sleep 2
adb shell am start -n "$PKG/.MainActivity"
wait_for_text 05-restart 'اختصارات سريعة'
snap 05-restart
echo "--- does the record survive? ---"
if grep -q 'Nokia3310' artifacts/05-restart.xml; then echo "PERSISTENCE OK: record present after restart"; else echo "PERSISTENCE: not visible on the home screen"; fi

read VX VY <<< "$(center_of artifacts/05-restart.xml 'المخزون')"
if [ -n "$VX" ]; then tap "$VX" "$VY"; sleep 2; fi
snap 06-inventory; dump 06-inventory
if grep -q 'Nokia3310' artifacts/06-inventory.xml; then echo "PERSISTENCE OK in inventory"; fi

adb shell run-as "$PKG" ls -R "app_webview/Default/Local Storage" > artifacts/localstorage-files.txt 2>&1
adb logcat -d > artifacts/logcat.txt || true
