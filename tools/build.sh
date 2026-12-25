#!/bin/bash
set -euo pipefail
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
echo '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
python3 studio_handoff/import_to_xcassets.py build/Assets.xcassets
xcodegen generate
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/Device \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
mkdir -p build/Payload
ditto build/Device/Build/Products/Release-iphoneos/SL.app build/Payload/SL.app
cd build
test -s Payload/SL.app/Study.json
test -s Payload/SL.app/Grading.js
test -s Payload/SL.app/Math/katex.min.js
test ! -d Payload/SL.app/dist
test -s Payload/SL.app/Cloud.mp4
test -s Payload/SL.app/Still.jpg
test -s Payload/SL.app/Assets.car
test "$(plutil -extract CFBundleIdentifier raw Payload/SL.app/Info.plist)" = "com.li2nengnai.sl"
xcrun lipo Payload/SL.app/SL -verify_arch arm64
file Payload/SL.app/SL
ditto -c -k --keepParent Payload SL-ios-unsigned.ipa
shasum -a 256 SL-ios-unsigned.ipa | tee SL-ios-unsigned.ipa.sha256
