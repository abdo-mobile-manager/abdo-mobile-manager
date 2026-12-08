#!/usr/bin/env bash
# Smoke test: install the debug APK on the emulator, open it, add a phone to
# inventory, then force-stop and relaunch to prove the record survives.
set -x
mkdir -p artifacts
APK=app/build/outputs/apk/debug/app-debug.apk
PKG=com.abdo.mobilemanager

snap() { adb shell screencap -p "/sdcard/$1.png" && adb pull "/sdcard/$1.png" "artifacts/$1.png"; }
dump() { adb shell uiautomator dump "/sdcard/$1.xml" >/dev/null 2>&1; adb pull "/sdcard/$1.xml" "artifacts/$1.xml" >/dev/null 2>&1; }
tap() { adb shell input tap "$1" "$2"; sleep 1; }
type_text() { adb shell input text "$1"; sleep 1; }

adb logcat -c || true
adb install -r "$APK"; echo "install exit=$?"
adb shell am start -n "$PKG/.MainActivity"; sleep 8
snap 01-launch
dump 01-launch

# quick action tile: "إضافة موبايل" (first tile, rightmost in RTL)
tap 860 1224
sleep 2
snap 02-form
dump 02-form

# form fields, top to bottom: model, storage, buy price, IMEI
tap 540 555;  type_text "Nokia3310"
snap 03a-model
tap 540 808;  type_text "64GB"
tap 540 1061; type_text "1000"
tap 540 1314; type_text "123456789"
snap 03-filled

# submit with the keyboard enter key (the form is a <form>, so enter submits)
adb shell input keyevent 66
sleep 3
snap 04-saved
dump 04-saved

# restart: the record must still be there
adb shell am force-stop "$PKG"
sleep 2
adb shell am start -n "$PKG/.MainActivity"
sleep 8
snap 05-restart
dump 05-restart

# raw localStorage evidence
adb shell run-as "$PKG" ls -R "app_webview/Default/Local Storage" > artifacts/localstorage-files.txt 2>&1
adb shell run-as "$PKG" cat "app_webview/Default/Local Storage/leveldb/000003.log" > artifacts/leveldb.log 2>/dev/null
adb logcat -d > artifacts/logcat.txt || true
