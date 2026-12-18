#!/bin/bash
# Private manual bootstrap only. No signing, credential injection, Releases, main writes or deployment.
set -euo pipefail
export LC_ALL=C
umask 077

[[ "${GITHUB_ACTIONS:-}" == true &&
   "${GITHUB_EVENT_NAME:-}" == workflow_dispatch &&
   "${GITHUB_REPOSITORY:-}" == li2nengnai/SL &&
   "${GITHUB_REF:-}" == refs/heads/release/sl-private-content-bootstrap-20261218 &&
   "${GITHUB_ACTOR:-}" == li2nengnai &&
   "${GITHUB_TRIGGERING_ACTOR:-}" == li2nengnai &&
   "${GITHUB_RUN_ATTEMPT:-}" == 1 ]] || { echo "Not the approved private release job"; exit 1; }
python3 -B - "$GITHUB_EVENT_PATH" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    repo = json.load(f)["repository"]
if repo.get("full_name") != "li2nengnai/SL" or repo.get("private") is not True:
    raise SystemExit("Private repository guard failed")
PY
[[ "${SL_APPROVED_CHECKOUT:-}" =~ ^[0-9a-f]{40}$ &&
   "$SL_APPROVED_CHECKOUT" == "${GITHUB_SHA:-}" &&
   "${SL_APPROVED_BUILD:-}" =~ ^[1-9][0-9]{0,9}$ &&
   "${SL_APPROVED_FIRST_PACK_SHA:-}" =~ ^[0-9a-f]{64}$ ]] || {
  echo "Invalid checkout, build or first-pack approval"; exit 1;
}
[[ "$RUNNER_TEMP" == /* && -d "$RUNNER_TEMP" ]] || exit 1
output="$RUNNER_TEMP/sl-private-approved-artifact"
[[ ! -e "$output" && ! -L "$output" ]] || { echo "Output already exists"; exit 1; }
scratch="$(mktemp -d "$RUNNER_TEMP/sl-release.XXXXXXXX")"
openssl3="$(brew --prefix openssl@3)/bin/openssl"
[[ -x "$openssl3" ]] || { echo "OpenSSL 3 missing; do not fall back to unchecked cryptography"; exit 1; }
openssl_version="$("$openssl3" version)"
[[ "$openssl_version" == 'OpenSSL 3.'* ]] || { echo "Wrong OpenSSL version"; exit 1; }
opts=(--checkout "$SL_APPROVED_CHECKOUT" --build "$SL_APPROVED_BUILD"
      --config Release/SLContent.plist --package ExperienceUpdates/latest.slx
      --package-sha "$SL_APPROVED_FIRST_PACK_SHA" --openssl "$openssl3")
python3 -B tools/sl_private_ipa.py precheck "${opts[@]}"

command -v xcodegen >/dev/null || brew install xcodegen
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
printf '%s\n' '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
xcodegen generate
# Prevent linker-created ad-hoc signatures on fresh output. Never remove an existing signature.
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$scratch/Xcode" \
  'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION="$SL_APPROVED_BUILD" build

app="$scratch/Xcode/Build/Products/Release-iphoneos/SL.app"
test -d "$app"
test -x "$app/SL"
xcrun lipo "$app/SL" -verify_arch arm64
if /usr/bin/codesign -dv "$app" >"$scratch/codesign.txt" 2>&1; then
  echo "Fresh device app is signed; stop instead of stripping it"
  exit 1
fi
grep -Fq 'code object is not signed at all' "$scratch/codesign.txt" || {
  echo "Did not obtain the expected unsigned codesign result"; exit 1;
}

python3 -B tools/sl_private_ipa.py pack "${opts[@]}" --app "$app" --output "$output"
ipa="$output/SL-ios-unsigned.ipa"
read -r ipa_sha artifact_name < "$ipa.sha256"
[[ "$artifact_name" == SL-ios-unsigned.ipa && "$ipa_sha" =~ ^[0-9a-f]{64}$ ]] || exit 1
python3 -B tools/check_ipa.py "$ipa"
python3 -B tools/sl_private_ipa.py verify "${opts[@]}" --ipa "$ipa" --ipa-sha "$ipa_sha"
printf 'SL_PRIVATE_UNSIGNED_IPA_PASS checkout=%s build=%s package_sha256=%s ipa_sha256=%s\n' \
  "$SL_APPROVED_CHECKOUT" "$SL_APPROVED_BUILD" "$SL_APPROVED_FIRST_PACK_SHA" "$ipa_sha"
