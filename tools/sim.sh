#!/bin/bash
set -euo pipefail
mkdir -p build/checks
xcrun swiftc App/SLRemotePreviewViewport.swift tools/sl-remote-preview-model-check.swift -o build/checks-viewport
build/checks-viewport
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and ".iOS-" in r["identifier"]][-1])')
DEVICE=$(xcrun simctl create "iPhone 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$RUNTIME")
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
xcrun simctl ui "$DEVICE" appearance dark
sleep 2
xcrun simctl io "$DEVICE" screenshot "build/checks/night.png"
SIMCTL_CHILD_SL_WIDGET_PROOF=1 xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
sleep 4
xcrun simctl io "$DEVICE" screenshot "build/checks/widget-dark.png"
xcrun simctl ui "$DEVICE" appearance light
sleep 2
xcrun simctl io "$DEVICE" screenshot "build/checks/widget-light.png"
if cmp -s build/checks/widget-dark.png build/checks/widget-light.png; then
  echo 'Widget appearance did not change' >&2
  exit 1
fi
capture /practice practice
capture /flashcards cards
capture /mock-exam exam
capture /knowledge knowledge
SIMCTL_CHILD_SL_VALIDATE=yes xcrun simctl launch --terminate-running-process "$DEVICE" com.li2nengnai.sl
sleep 5
DATA=$(xcrun simctl get_app_container "$DEVICE" com.li2nengnai.sl data)
cp "$DATA/Library/Application Support/SL/checks.txt" build/checks/
cat build/checks/checks.txt
xcrun simctl terminate "$DEVICE" com.li2nengnai.sl
xcodebuild -project SL.xcodeproj -scheme SL -configuration Debug -destination "id=$DEVICE" -derivedDataPath build/Simulator -parallel-testing-enabled NO test | tee build/uitest.log | grep -E "error:|warning:|Test (case|Case)|failed|passed|tap |Tap " || { tail -n 110 build/uitest.log; xcrun simctl io "$DEVICE" screenshot build/checks/failure.png; exit 1; }
grep "Test Case" build/uitest.log >build/checks/ui.txt
result=$(ls -td build/Simulator/Logs/Test/*.xcresult | head -1)
xcrun xcresulttool export attachments --path "$result" --output-path build/remote-attachments
python3 - <<'PY'
import json, shutil
from pathlib import Path
root = Path("build/remote-attachments")
for test in json.loads((root / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"]
        if name.startswith(("remote-portrait", "remote-landscape")):
            shutil.copyfile(root / item["exportedFileName"], Path("build/checks") / name)
PY
