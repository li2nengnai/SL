#!/bin/bash
set -euo pipefail
mkdir -p build/checks
DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=[d for r,v in json.load(sys.stdin)["devices"].items() if "iOS-" in r for d in v if d["isAvailable"] and "iPhone" in d["name"]]
print(min(devices,key=lambda d: ["iPhone 15 Pro","iPhone 16 Pro","iPhone 16","iPhone 17"].index(d["name"]) if d["name"] in ["iPhone 15 Pro","iPhone 16 Pro","iPhone 16","iPhone 17"] else 5)["udid"])')
xcrun simctl boot "$DEVICE" || xcrun simctl bootstatus "$DEVICE"
xcrun simctl list devices | grep "$DEVICE" | tee build/checks/device.txt
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Debug \
  -destination "id=$DEVICE" -derivedDataPath build/Simulator build
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" build/Simulator/Build/Products/Debug-iphonesimulator/SL.app
capture() {
  SL_PATH=$1
  SIMCTL_CHILD_SL_CHECK_PATH=$SL_PATH xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  sleep 4
  xcrun simctl io "$DEVICE" screenshot "build/checks/$2.png"
}
capture "" home
sleep 1
xcrun simctl io "$DEVICE" screenshot "build/checks/cloud.png"
capture /practice practice
capture /flashcards cards
capture /mock-exam exam
capture /knowledge knowledge
SIMCTL_CHILD_SL_VALIDATE=yes xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl
sleep 5
DATA=$(xcrun simctl get_app_container "$DEVICE" com.li2nengnai.sl data)
cp "$DATA/Library/Application Support/SL/checks.txt" build/checks/
cat build/checks/checks.txt
