#!/usr/bin/env bash
# Smoke test: install the debug APK on the emulator, open it, save a record,
# restart the app and check the record survived.
set -x
mkdir -p artifacts
APK=app/build/outputs/apk/debug/app-debug.apk
PKG=com.abdo.mobilemanager

snap() { adb shell screencap -p "/sdcard/$1.png" && adb pull "/sdcard/$1.png" "artifacts/$1.png"; }
tap() { adb shell input tap "$1" "$2"; sleep 1; }

adb logcat -c || true
adb install -r "$APK"
adb shell am start -n "$PKG/.MainActivity"
sleep 8
snap 01-launch
adb shell dumpsys window | grep -E "mCurrentFocus|mFocusedApp" > artifacts/focus.txt

# open "add phone" form from the first quick-action tile
tap 203 976
sleep 2
snap 02-form

# fill model, storage, price
tap 540 1500
adb shell input text "Nokia3310"
sleep 1
tap 540 1620
adb shell input text "64GB"
sleep 1
tap 540 1740
adb shell input text "1000"
sleep 1
snap 03-filled

# save (button at the bottom of the sheet)
tap 900 2100
sleep 2
snap 04-saved

# restart and check the record is still there
adb shell am force-stop "$PKG"
sleep 2
adb shell am start -n "$PKG/.MainActivity"
sleep 8
snap 05-restart

adb logcat -d > artifacts/logcat.txt || true
adb shell run-as "$PKG" ls -R app_webview 2>/dev/null | head -40 > artifacts/webview-storage.txt || true
