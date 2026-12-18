#!/usr/bin/env bash
# This wrapper builds once on the expressly approved private branch; no signing or publishing.
set -euo pipefail
umask 077
export LC_ALL=C TZ=UTC HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1
export HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1 HOMEBREW_NO_INSTALL_UPGRADE=1 HOMEBREW_NO_ASK=1
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Expected the standard Apple ARM runner'; exit 2; }
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_EVENT_NAME:-}" == workflow_dispatch &&
   "${GITHUB_REPOSITORY:-}" == li2nengnai/SL && "${GITHUB_REPOSITORY_ID:-}" == 1501383691 &&
   "${GITHUB_REF:-}" == refs/heads/release/sl-private-pair7-20261218-8d03b25e &&
   "${GITHUB_ACTOR:-}" == li2nengnai && "${GITHUB_TRIGGERING_ACTOR:-}" == li2nengnai &&
   "${GITHUB_RUN_ATTEMPT:-}" == 1 ]] || { echo 'Not the approved private Build 7 request'; exit 2; }
[[ "${APPROVED_HEAD:-}" =~ ^[a-f0-9]{40}$ && "${APPROVED_FIRST_PACK_SHA:-}" =~ ^[a-f0-9]{64}$ &&
   "$APPROVED_FIRST_PACK_SHA" == 253d88f4a52e2983fe8a96dfcdb4325bf622eb244ccaa89e2e2420f62d6e264e &&
   "$APPROVED_HEAD" == "${GITHUB_SHA:-}" && "${RUNNER_TEMP:-}" == /* && -d "$RUNNER_TEMP" ]] || exit 2
[[ "$(git rev-parse HEAD)" == "$APPROVED_HEAD" &&
   -z "$(git --no-optional-locks status --porcelain=v1 --untracked-files=all)" ]] || { echo 'Wrong or modified approved checkout'; exit 2; }
python3 -B - "$GITHUB_EVENT_PATH" <<'PY'
import json,sys
with open(sys.argv[1],encoding='utf-8') as f:
    repo=json.load(f)['repository']
if repo.get('full_name')!='li2nengnai/SL' or repo.get('private') is not True or repo.get('id')!=1501383691:
    raise SystemExit('Private repository guard failed')
PY
[[ "$(git rev-parse HEAD:App)" == bf04cbaa83caecf18e9694a73948bcfc10cf74a8 ]] || { echo 'Reviewed Build 7 Swift source tree changed'; exit 2; }
python3 -B - <<'PY'
import hashlib,pathlib
approved={'project.yml':'f4d0b21e1d52084ac32c57507fe3275cda6e5be360bb5853e170d05085925527',
          'Release/SLContent.plist':'9011d4ce758828dfcdb46a1bb1a6d5742d0e238bbf4465bd41112df9a7ec5a9f',
          'ExperienceUpdates/latest.slx':'253d88f4a52e2983fe8a96dfcdb4325bf622eb244ccaa89e2e2420f62d6e264e',
          'tools/sl-bridge-pair-import-check.sh':'136b5e7d6891eb9eaa227b09353866b40c7afb7a1779f921df8d870f54a1cb41',
          'tools/sl-bridge-pair-import-check.swift':'048d5a80da11be21f2902d835900af89127492326e876a879a444d8e4bd8c66c'}
for f,want in approved.items():
    p=pathlib.Path(f)
    if not p.is_file() or p.is_symlink() or hashlib.sha256(p.read_bytes()).hexdigest()!=want:
        raise SystemExit('Frozen Build 7 configuration, pair harness or old feed changed')
PY
for tool in brew node xcrun xcodebuild; do command -v "$tool" >/dev/null || { echo "Required runner tool missing: $tool"; exit 2; }; done
if [[ -d /Applications/Xcode_16.4.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
fi
xcode_version="$(xcodebuild -version)"
[[ "$xcode_version" == 'Xcode 16.4'$'\n'* ]] || { echo 'Apple-tested Xcode 16.4 not present'; exit 2; }
node --input-type=module -e 'import * as m from "node:module"; if (typeof m.stripTypeScriptTypes!=="function") process.exit(2)'
[[ "$(xcrun --sdk iphoneos --show-sdk-version)" == 18.5 ]] || { echo 'Apple-tested iPhoneOS SDK not present'; exit 2; }
# Run actual macOS Foundation, Security and local persistence checks before the device build.
bash tools/sl-bridge-pair-import-check.sh
scratch="$(mktemp -d "$RUNNER_TEMP/sl-private-build7.XXXXXXXX")"
# Only exact upstream prebuilt binaries for the verified Sequoia ARM64 runner.
# There is no source build, no dependency install, and no older production OpenSSL fallback.
verified_bottle() {
  local formula="$1" version="$2" pinned="$3" cache name bottle
  brew info --json=v2 "$formula" | python3 -B -c '
import json,sys
formula,version,want=sys.argv[1:]
rows=json.load(sys.stdin)["formulae"]
if len(rows)!=1: raise SystemExit("unexpected formula metadata")
x=rows[0]; m=x["bottle"]["stable"]["files"]["arm64_sequoia"]
expected=["ca-certificates"] if formula=="openssl@3" else []
if x.get("full_name")!=formula or x.get("tap")!="homebrew/core" or x["versions"]["stable"]!=version or m["sha256"]!=want or x["dependencies"]!=expected:
    raise SystemExit("official formula version/bottle/dependency drift")
' "$formula" "$version" "$pinned"
  if [[ "$formula" == openssl@3 ]]; then brew list --versions ca-certificates | grep -q '^ca-certificates '; fi
  brew fetch --bottle-tag=arm64_sequoia --formula "$formula"
  cache="$(brew --cache --bottle-tag=arm64_sequoia --formula "$formula")"
  [[ "$cache" == /* && -f "$cache" && ! -L "$cache" ]] || exit 2
  name="$formula--$version.arm64_sequoia.bottle.tar.gz"
  [[ "$(basename "$cache")" == *"$name" ]] || { echo 'Homebrew did not resolve the locked bottle'; exit 2; }
  bottle="$scratch/$name"
  cp "$cache" "$bottle"
  python3 -B - "$bottle" "$pinned" <<'PY'
import hashlib,pathlib,sys
p=pathlib.Path(sys.argv[1]); h=hashlib.sha256()
with p.open("rb") as f:
    for b in iter(lambda:f.read(1048576),b""): h.update(b)
if h.hexdigest()!=sys.argv[2]: raise SystemExit("official bottle SHA256 mismatch")
PY
  brew install --force-bottle --ignore-dependencies "$bottle"
}
openssl3="$(brew --prefix openssl@3)/bin/openssl"
if [[ ! -x "$openssl3" ]]; then
  verified_bottle openssl@3 3.5.10 eb56ed4fdd3af6052b641db5185817375af1549d17ec94cdf081c95e680bfe68
  openssl3="$(brew --prefix openssl@3)/bin/openssl"
  [[ "$("$openssl3" version)" == 'OpenSSL 3.5.10 '* ]] || exit 2
fi
[[ "$openssl3" == /* && -x "$openssl3" && "$("$openssl3" version)" == 'OpenSSL 3.'* ]] || { echo 'Production release requires named OpenSSL 3'; exit 2; }
output="$RUNNER_TEMP/sl-private-build7-approved-artifact"
[[ ! -e "$output" && ! -L "$output" ]] || exit 2
opts=(--checkout "$APPROVED_HEAD" --openssl "$openssl3")
python3 -B tools/sl_bridge_build7_compat.py precheck "${opts[@]}"
approved_xcodegen_version() { [[ "$1" =~ (^|[^0-9.])2\.49\.1($|[^0-9.]) ]]; }
xcodegen_bin="$(command -v xcodegen || true)"
genver=''
if [[ "$xcodegen_bin" == /* && -x "$xcodegen_bin" ]]; then
  genver="$("$xcodegen_bin" --version)" || genver=''
fi
if ! approved_xcodegen_version "$genver"; then
  # Publisher asset 862487951. Ignore user curl settings and never install a formula.
  zip="$scratch/xcodegen-2.49.1.zip"
  /usr/bin/curl --disable --fail --silent --show-error --location --max-redirs 3 \
    --connect-timeout 10 --max-time 100 --proto '=https' --proto-redir '=https' \
    --max-filesize 5801222 --output "$zip" \
    'https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip'
  python3 -B tools/sl_xcodegen_upstream.py "$zip" "$scratch/xcodegen-stage"
  xcodegen_bin="$scratch/xcodegen-stage/xcodegen/bin/xcodegen"
  xcrun lipo "$xcodegen_bin" -verify_arch arm64
  genver="$("$xcodegen_bin" --version)"
fi
approved_xcodegen_version "$genver" || { echo 'XcodeGen changed from approved version'; exit 2; }
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
printf '%s\n' '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
"$xcodegen_bin" generate
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$scratch/Xcode" \
  'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' CODE_SIGN_IDENTITY='' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION=7 build
app="$scratch/Xcode/Build/Products/Release-iphoneos/SL.app"
test -x "$app/SL"; xcrun lipo "$app/SL" -verify_arch arm64
if /usr/bin/codesign -dv "$app" > "$scratch/codesign.txt" 2>&1; then echo 'App unexpectedly signed; refusing to strip'; exit 2; fi
grep -Fq 'code object is not signed at all' "$scratch/codesign.txt"
python3 -B tools/sl_bridge_build7_compat.py pack "${opts[@]}" --app "$app" --output "$output"
ipa="$output/SL-ios-unsigned.ipa"; read -r ipa_sha artifact_name < "$ipa.sha256"
[[ "$artifact_name" == SL-ios-unsigned.ipa && "$ipa_sha" =~ ^[a-f0-9]{64}$ ]] || exit 2
python3 -B tools/check_ipa.py "$ipa"
python3 -B tools/sl_bridge_build7_compat.py verify "${opts[@]}" --ipa "$ipa" --ipa-sha "$ipa_sha"
python3 -B - "$output" <<'PY'
import pathlib,sys
root=pathlib.Path(sys.argv[1]); expected={'SL-ios-unsigned.ipa','SL-ios-unsigned.ipa.sha256'}
rows=list(root.iterdir())
if {f.name for f in rows}!=expected or not all(f.is_file() and not f.is_symlink() for f in rows):
    raise SystemExit('Unexpected artifact files')
if sum(f.stat().st_size for f in rows)>12*1024*1024:
    raise SystemExit('Private artifact size exceeds 12 MiB allowance')
PY
printf 'SL_PRIVATE_BRIDGE_BUILD7_IPA_PASS head=%s build=7 pack_sha256=%s ipa_sha256=%s\n' "$APPROVED_HEAD" "$APPROVED_FIRST_PACK_SHA" "$ipa_sha"
