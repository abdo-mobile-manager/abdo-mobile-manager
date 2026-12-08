#!/usr/bin/env bash
# Proves the update path: what the released v1.0.0 does when a build signed with
# the new stable key is installed over it, and that two builds signed with that
# stable key upgrade in place without losing data.
set -x
mkdir -p artifacts
PKG=com.abdo.mobilemanager
OLD=/tmp/v1.0.0.apk
V110=/tmp/app-v110.apk
V111=/tmp/app-v111.apk

snap() { adb shell screencap -p "/sdcard/$1.png" && adb pull "/sdcard/$1.png" "artifacts/$1.png" >/dev/null; }
dump() { adb shell uiautomator dump "/sdcard/$1.xml" >/dev/null 2>&1; adb pull "/sdcard/$1.xml" "artifacts/$1.xml" >/dev/null 2>&1; }
tap() { adb shell input tap "$1" "$2"; sleep 1; }
type_text() { adb shell input text "$1"; sleep 1; }
wait_for_text() {
  for i in $(seq 1 20); do
    dump "$1"
    if grep -q -- "$2" "artifacts/$1.xml" 2>/dev/null; then echo "found '$2' after $i dumps"; return 0; fi
    sleep 3
  done
  echo "TIMEOUT waiting for '$2'"; return 1
}
center_of() {
  python3 - "$1" "$2" <<'PY'
import sys, re, xml.etree.ElementTree as ET
f, sub = sys.argv[1], sys.argv[2]
try: root = ET.parse(f).getroot()
except Exception: sys.exit(1)
c = []
for n in root.iter('node'):
    t = (n.get('text') or '').strip()
    if sub in t and n.get('bounds'):
        x1,y1,x2,y2 = map(int, re.findall(r'-?\d+', n.get('bounds')))
        if x2 > x1 and y2 > y1: c.append((len(t), (x1+x2)//2, (y1+y2)//2))
if c: c.sort(); print(c[0][1], c[0][2])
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
add_device() {
  wait_for_text home 'اختصارات سريعة'
  read TX TY <<< "$(center_of artifacts/home.xml 'إضافة موبايل')"
  echo "tile: ${TX:-none} ${TY:-none}"
  [ -n "$TX" ] && tap "$TX" "$TY"
  sleep 3
  wait_for_text form 'حفظ'
  for val in "$1" 64GB 1000 123456789; do
    line=""
    for attempt in 1 2 3 4 5 6; do
      line=$(first_empty_input artifacts/form.xml)
      [ -n "$line" ] && break
      adb shell input swipe 540 1700 540 1000 400; sleep 2; dump form
    done
    [ -z "$line" ] && { echo "no empty input for $val"; break; }
    set -- $line
    tap "$1" "$2"; type_text "$val"
    sleep 1; dump form
  done
  adb shell input keyevent 66
  sleep 3
  dump after-submit
  if grep -q 'حفظ' artifacts/after-submit.xml; then
    read BX BY <<< "$(center_of artifacts/after-submit.xml 'حفظ')"
    [ -n "$BX" ] && tap "$BX" "$BY"
    sleep 4
  fi
}

adb logcat -c || true
echo "=== signer of the released v1.0.0 ==="
curl -sL -o "$OLD" "https://github.com/abdo-mobile-manager/abdo-mobile-manager/releases/download/v1.0.0/AbdoMobileManager-1.0.0.apk"
keytool -printcert -jarfile "$OLD" | grep -E "Owner|SHA256" | tee artifacts/signer-v1.0.0.txt
echo "=== signer of the new build ==="
keytool -printcert -jarfile "$V110" | grep -E "Owner|SHA256" | tee artifacts/signer-v1.1.0.txt
keytool -printcert -jarfile "$V111" | grep -E "Owner|SHA256" | tee artifacts/signer-v1.1.1.txt

echo "=== 1. install the released v1.0.0 and save a record ==="
adb install -r "$OLD"; echo "install v1.0.0 exit=$?"
adb shell am start -n "$PKG/.MainActivity"
add_device OldPhone
snap 01-old-with-record

echo "=== 2. install the new build over v1.0.0 ==="
adb install -r "$V110" > artifacts/install-new-over-old.txt 2>&1; echo "install-over-old exit=$?"
cat artifacts/install-new-over-old.txt
snap 02-after-blocked-update

echo "=== 3. same-key update: fresh install of 1.1.0, record, then 1.1.1 over it ==="
adb uninstall "$PKG"
adb install "$V110"; echo "install v1.1.0 exit=$?"
adb shell am start -n "$PKG/.MainActivity"
add_device NewPhone
snap 03-v110-with-record
adb install -r "$V111" > artifacts/install-111-over-110.txt 2>&1; echo "install 1.1.1 over 1.1.0 exit=$?"
cat artifacts/install-111-over-110.txt
adb shell am start -n "$PKG/.MainActivity"
wait_for_text 04-after-upgrade 'اختصارات سريعة'
snap 04-after-upgrade
if grep -q 'NewPhone' artifacts/04-after-upgrade.xml; then echo "UPGRADE OK: record survived the 1.1.0 -> 1.1.1 update"; else echo "UPGRADE: record not visible on home"; fi
read VX VY <<< "$(center_of artifacts/04-after-upgrade.xml 'المخزون')"
[ -n "$VX" ] && tap "$VX" "$VY" && sleep 2
snap 05-inventory-after-upgrade; dump 05-inventory-after-upgrade
if grep -q 'NewPhone' artifacts/05-inventory-after-upgrade.xml; then echo "UPGRADE OK in inventory"; fi
adb shell dumpsys package "$PKG" | grep -E "versionName|versionCode|firstInstallTime|lastUpdateTime" | tee artifacts/package-info.txt
adb logcat -d > artifacts/logcat.txt || true
