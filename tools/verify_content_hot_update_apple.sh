#!/bin/bash
# Private CI only. Builds a DEBUG simulator and runs fake-source tests, not a device IPA.
set -euo pipefail
scratch="$(mktemp -d)"
device=""
cleanup() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

export SL_HOT_TEST_FIXTURE_DIR="$scratch"
node --test tools/test_content_hot_update.mjs
swiftc App/ExperienceUpdates.swift App/ExperienceContent.swift App/ExperienceContentGitHub.swift \
  App/ExperienceContentSession.swift tools/test_content_hot_update.swift -o "$scratch/content-probe"
"$scratch/content-probe" "$scratch" | tee "$scratch/content.log"
grep -Fxq "SL_PRIVATE_CONTENT_UPDATE_SWIFT_PROBE_PASS" "$scratch/content.log"

swiftc App/ExperienceUpdates.swift tools/test_experience_update.swift -o "$scratch/offline-probe"
"$scratch/offline-probe" Examples/experience-update.v1.json

command -v xcodegen || brew install xcodegen
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
printf '%s\n' '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
xcodegen generate
xcodebuild -list -project SL.xcodeproj | grep -Eq '^[[:space:]]+SL[[:space:]]*$'

runtime="$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print([x["identifier"] for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and ".iOS-" in x["identifier"]][-1])')"
new_device="$(xcrun simctl create "SL content fixture iPhone" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$runtime")"
[[ "$new_device" =~ ^[0-9A-Fa-f-]{36}$ ]] || { echo "Simulator creation did not return an ID"; exit 1; }
device="$new_device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
xcodebuild -project SL.xcodeproj -scheme SL -configuration Debug -destination "id=$device" \
  -derivedDataPath "$scratch/Simulator" -parallel-testing-enabled NO \
  -only-testing:SLUITests/SLContentHotUpdateUITests CURRENT_PROJECT_VERSION=4 \
  CODE_SIGNING_ALLOWED=NO test | tee "$scratch/ui-test.log"

for name in testDefaultRouteNeverPretendsConfigured testOneTapAppliesAndCorruptColdStartNamesLocalFallback testCorruptLedgerWithNoLegacyUsesBuiltInFallback; do
  grep -Eq "(SLContentHotUpdateUITests.*$name.*passed|Test case .*${name}.*passed)" "$scratch/ui-test.log"
done
if find build -name '*.ipa' -print -quit | grep -q .; then
  echo 'Test-only workflow produced an IPA' >&2
  exit 1
fi
echo SL_CONTENT_NATIVE_FAKE_SOURCE_UI_PASS
