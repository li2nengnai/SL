#!/bin/bash
set -euo pipefail
mkdir -p build/checks
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and ".iOS-" in r["identifier"]][-1])')
DEVICE=$(xcrun simctl create "iPhone 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$RUNTIME")
xcrun simctl boot "$DEVICE" || xcrun simctl bootstatus "$DEVICE"
xcrun simctl list devices | grep "$DEVICE" | tee build/checks/device.txt
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Debug \
  -destination "id=$DEVICE" -derivedDataPath build/Simulator build
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" build/Simulator/Build/Products/Debug-iphonesimulator/SL.app
capture() {
  local sl_path=$1
  local name=$2
  local shot="build/checks/${name}.png"
  local attempt
  for attempt in 1 2 3; do
    if [[ "$attempt" -gt 1 ]]; then
      echo "$name content not ready (attempt $((attempt - 1))), relaunching"
      xcrun simctl terminate "$DEVICE" com.li2nengnai.sl || true
      sleep 1
    fi
    SIMCTL_CHILD_SL_CHECK_PATH=$sl_path xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
    sleep $((attempt == 1 ? 5 : 6))
    xcrun simctl io "$DEVICE" screenshot "$shot"
    if [[ -n "$sl_path" ]]; then
      if python3 tools/check_screens.py --ready "$shot" build/checks/home.png; then
        return 0
      fi
    else
      if python3 tools/check_screens.py --ready "$shot"; then
        return 0
      fi
    fi
  done
  echo "$name still not ready after 3 attempts"
}
capture "" home
sleep 1
xcrun simctl io "$DEVICE" screenshot "build/checks/cloud.png"
xcrun simctl ui "$DEVICE" appearance dark
sleep 2
xcrun simctl io "$DEVICE" screenshot "build/checks/night.png"
xcrun simctl ui "$DEVICE" appearance light
capture /practice practice
capture /flashcards cards
capture /mock-exam exam
capture /knowledge knowledge
capture_env() {
  local key=$1 val=$2 out=$3
  env "SIMCTL_CHILD_${key}=${val}" xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  sleep 4
  xcrun simctl io "$DEVICE" screenshot "build/checks/${out}.png"
}
xcrun simctl ui "$DEVICE" appearance light
capture_env SL_CHECK_SHEET options panel-options-light
capture_env SL_CHECK_SHEET library panel-library-light
capture_env SL_CHECK_WIDGET yes widget-light
capture_env SL_CHECK_WIDGET dispatch dispatch-light
capture_env SL_CHECK_REMOTE_DEMO review remote-review
capture_env SL_CHECK_REMOTE_DEMO receipts remote-receipts
capture_env SL_CHECK_REMOTE_DEMO reduced remote-reduced-light
capture_env SL_CHECK_REMOTE_DEMO workbench remote-workbench
capture_env SL_CHECK_REMOTE_DEMO orb remote-orb
xcrun simctl ui "$DEVICE" appearance dark
sleep 1
capture_env SL_CHECK_WIDGET yes widget-dark
capture_env SL_CHECK_WIDGET dispatch dispatch-dark
capture_env SL_CHECK_SHEET options panel-options-dark
capture_env SL_CHECK_SHEET library panel-library-dark
capture_env SL_CHECK_SHEET spaces panel-spaces-dark
xcrun simctl ui "$DEVICE" appearance light
python3 tools/check_screens.py --self-test
python3 tools/check_screens.py build/checks | tee build/checks/screens.txt
SIMCTL_CHILD_SL_VALIDATE=yes xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl
sleep 5
DATA=$(xcrun simctl get_app_container "$DEVICE" com.li2nengnai.sl data)
cp "$DATA/Library/Application Support/SL/checks.txt" build/checks/
cat build/checks/checks.txt
xcrun simctl terminate "$DEVICE" com.li2nengnai.sl
xcodebuild -project SL.xcodeproj -scheme SL -configuration Debug -destination "id=$DEVICE" -derivedDataPath build/Simulator -parallel-testing-enabled NO test | tee build/uitest.log | grep -E "error:|warning:|Test (case|Case)|failed|passed|tap |Tap " || { tail -n 110 build/uitest.log; xcrun simctl io "$DEVICE" screenshot build/checks/failure.png; exit 1; }
grep "Test Case" build/uitest.log >build/checks/ui.txt
