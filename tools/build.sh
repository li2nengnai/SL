#!/bin/bash
set -euo pipefail
build_number=${SL_BUILD_NUMBER:-$((8 + ${GITHUB_RUN_NUMBER:-1}))}
[[ "$build_number" =~ ^[1-9][0-9]*$ && "$build_number" -gt 8 ]] || { echo 'Use a new build number above 8.' >&2; exit 1; }
openssl3=${SL_TEST_OPENSSL:-"$(brew --prefix openssl@3)/bin/openssl"}
opts=(--checkout "$(git rev-parse HEAD)" --openssl "$openssl3" --build "$build_number")
python3 -B tools/sl_bridge_build8_focus.py precheck "${opts[@]}"
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
echo '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
xcodegen generate
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/Device \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CURRENT_PROJECT_VERSION="$build_number" build
output="build/SL-Build$build_number"
python3 -B tools/sl_bridge_build8_focus.py pack "${opts[@]}" \
  --app build/Device/Build/Products/Release-iphoneos/SL.app --output "$output"
python3 -B tools/check_ipa.py "$output/SL-ios-unsigned.ipa"
cp "$output/SL-ios-unsigned.ipa" "$output/SL-ios-unsigned.ipa.sha256" build/
