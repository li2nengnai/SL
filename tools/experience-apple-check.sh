#!/bin/bash
# Run only on a user-authorized local Mac with an isolated debug iOS Simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { printf '%s\n' "Requires macOS/Xcode for native iOS verification." >&2; exit 69; }
if [[ $# != 1 ]] || ! [[ "$1" =~ ^[A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12}$ ]]; then
  printf '%s\n' "Use: bash tools/experience-apple-check.sh <authorized test simulator UUID>" >&2
  exit 64
fi
sim="$1"
test -x "$(xcrun --find swiftc)"
command -v xcodegen >/dev/null
xcrun simctl list devices booted --json | python3 -B -c '
import json,sys
target=sys.argv[1]
devices=json.load(sys.stdin)["devices"]
if sum(d["udid"]==target and d.get("state")=="Booted" for states in devices.values() for d in states)!=1:
    raise SystemExit("Explicit isolated test simulator is not booted")
' "$sim"
mkdir -p build/Assets.xcassets/AppIcon.appiconset
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
printf '%s\n' '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
(cd Engine && node prepare.mjs)

model="$(mktemp -d "$PWD/build/experience-check.XXXXXXXX")"
xcrun swiftc App/SLPageLayoutModel.swift App/SLFocusPolicy.swift tools/experience-model-check.swift -o "$model/model-check"
"$model/model-check"
xcrun swiftc App/SLPrivateRemoteViewingPolicy.swift App/SLRemotePreviewViewport.swift tools/sl-private-remote-viewing-policy-check.swift -o "$model/private-view-policy"
"$model/private-view-policy"
xcrun swiftc App/SLRemotePreviewViewport.swift tools/sl-remote-preview-model-check.swift -o "$model/remote-viewport"
"$model/remote-viewport"
xcrun swiftc App/SLPrivateRemoteViewingPolicy.swift tools/sl-private-remote-apple-handshake.swift -o "$model/private-view-apple-handshake"
"$model/private-view-apple-handshake"
xcodegen generate
derived="$model/Derived"
xcodebuild -project SL.xcodeproj -scheme SL -configuration Debug \
  -destination "id=$sim" -derivedDataPath "$derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build | tee "$model/build.log"

app="$derived/Build/Products/Debug-iphonesimulator/SL.app"
plugin="$app/PlugIns/SLFocusWidget.appex"
test -s "$plugin/SLFocusWidget"
test "$(plutil -extract CFBundleIdentifier raw "$plugin/Info.plist")" = com.li2nengnai.sl.focus
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$plugin/Info.plist")" = com.apple.widgetkit-extension
test "$(plutil -extract NSSupportsLiveActivities raw "$app/Info.plist")" = true
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = 8
test "$(plutil -extract CFBundleVersion raw "$plugin/Info.plist")" = 8
test "$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")" = 1.0.0
test "$(plutil -extract CFBundleShortVersionString raw "$plugin/Info.plist")" = 1.0.0
printf '%s\n' "SLFocusWidget embedded; simulator bundle verified"

xcodebuild -project SL.xcodeproj -scheme SL -configuration Debug \
  -destination "id=$sim" -derivedDataPath "$derived" -parallel-testing-enabled NO \
  -only-testing:SLUITests/SLExperienceUITests -only-testing:SLUITests/SLUITests/testSpaceAndStudy \
  -only-testing:SLUITests/SLBridgePairImportUITests \
  -resultBundlePath "$model/Experience.xcresult" test | tee "$model/test.log"
# Match the complete Xcode 26 XCTest receipt, not a substring such as
# a different test class or a plain-text "not passed" message.
require_xctest_pass() {
  local suite="$1" name="$2" line count
  line="^Test Case '-\[SLUITests\.${suite} ${name}\]' passed \([0-9]+(\.[0-9]+)? seconds\)\.$"
  count="$(LC_ALL=C grep -Ec -- "$line" "$model/test.log" || true)"
  if [[ "$count" != '1' ]]; then
    printf 'Expected one exact passed XCTest receipt: SLUITests.%s %s\n' "$suite" "$name" >&2
    return 1
  fi
}
for t in testAllStudyPagesHaveLiveLayoutEntry testLibraryDragSizeUndoRelaunchAndPageIsolation testBusinessSaveAndTextFocusAreBlockedOnlyWhileComposing testFocusPersistsInAppAndCanStopEvenWithoutLiveActivityAppearance testUnifiedRemoteEntryPreviewsBeforeAnyExplicitConnection testUnifiedRemoteLargeCanvasExpandsAndRestoresViewport testRemoteTileCanBePlacedAndMovedInChosenSpace testRemovedRemoteTileStaysRemovedAfterRelaunch testPrivateRemoteInvalidPairDoesNotSaveOrEnableConnection testPrivateRemoteLiveLayoutExpandsRestoresAndDisconnects; do
  require_xctest_pass SLExperienceUITests "$t"
done
require_xctest_pass SLExperienceUITests testSpaceSettingsSearchReturnAndRelaunch
require_xctest_pass SLExperienceUITests testNoteUndoDiscardAndReturn
require_xctest_pass SLUITests testSpaceAndStudy
for t in testManualPasteShowsErrorsWithoutSavingOrOpeningNetwork testCanonicalManualInputStillRequiresIndependentCode; do
  require_xctest_pass SLBridgePairImportUITests "$t"
done
printf '%s\n' "SL_BUILD8_EXPERIENCE_APPLE_PASS (fresh simulator, no real pair/account)"
printf 'Local native test records: %s\n' "$model"
