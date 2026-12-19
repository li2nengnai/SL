#!/usr/bin/env bash
# Only the approved owner's one-time private lightweight tag creation. No signing or releases.
set -euo pipefail
umask 077
export LC_ALL=C TZ=UTC
die() { printf '%s\n' "$*" >&2; exit 2; }
phase=preflight
complete=no
sim=''
begin_phase() { phase="$1"; printf 'SL_BUILD8_STAGE_START %s\n' "$phase"; }
pass_phase() { printf 'SL_BUILD8_STAGE_PASS %s\n' "$phase"; }
cleanup() {
  local original_status=$?
  trap - EXIT
  if [[ "$original_status" -eq 0 && "$complete" != yes ]]; then
    original_status=2
    printf '%s\n' 'Native packager exited before its final verified receipt.' >&2
  fi
  if [[ "$original_status" -ne 0 ]]; then
    printf 'SL_BUILD8_STAGE_FAIL %s exit=%s\n' "$phase" "$original_status" >&2
  fi
  if [[ "$sim" =~ ^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$ ]]; then
    xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$sim" >/dev/null 2>&1 || true
  fi
  exit "$original_status"
}
trap cleanup EXIT
begin_phase preflight
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || die 'Requires the standard Apple Silicon runner.'
audited_parent='cc369fbb8354adf98ea26aed91eee4e06a55eb9d'
expected_ref='refs/tags/sl-internal-build8-once-20261219-d43be6a1'
APPROVED_FIRST_PACK_SHA='253d88f4a52e2983fe8a96dfcdb4325bf622eb244ccaa89e2e2420f62d6e264e'
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_EVENT_NAME:-}" == push &&
   "${GITHUB_REPOSITORY:-}" == li2nengnai/SL && "${GITHUB_REPOSITORY_ID:-}" == 1501383691 &&
   "${GITHUB_REF:-}" == "$expected_ref" && "${GITHUB_REF_TYPE:-}" == tag &&
   "${GITHUB_ACTOR:-}" == li2nengnai && "${GITHUB_TRIGGERING_ACTOR:-}" == li2nengnai &&
   "${GITHUB_RUN_ATTEMPT:-}" == 1 ]] || die 'Unapproved private Build 8 tag.'
APPROVED_HEAD="${GITHUB_SHA:-}"
[[ "$APPROVED_HEAD" =~ ^[a-f0-9]{40}$ && "${RUNNER_TEMP:-}" == /* && -d "$RUNNER_TEMP" ]] ||
  die 'Approved input not exact.'
[[ "$(git rev-parse HEAD)" == "$APPROVED_HEAD" &&
   "$(git rev-parse --verify HEAD^)" == "$audited_parent" &&
   "$(git show -s --format=%P HEAD)" == "$audited_parent" &&
   -z "$(git --no-optional-locks status --porcelain=v1 --untracked-files=all)" ]] ||
  die 'Checkout or the audited Build 8 source parent differs.'
python3 -B - "$GITHUB_EVENT_PATH" "$expected_ref" "$APPROVED_HEAD" "$audited_parent" <<'PY'
import json,subprocess,sys
event_path,tag,commit,parent=sys.argv[1:]
with open(event_path,encoding='utf-8') as f:
    event=json.load(f)
repo=event.get('repository',{})
if repo.get('full_name')!='li2nengnai/SL' or repo.get('private') is not True or repo.get('id')!=1501383691:
    raise SystemExit('Private repository guard failed')
if (event.get('ref')!=tag or event.get('before')!='0'*40 or event.get('after')!=commit
        or event.get('created') is not True or event.get('deleted') is not False
        or event.get('forced') is not False):
    raise SystemExit('Only creation of this exact private lightweight tag is approved')
changed=subprocess.check_output(['git','diff','--no-renames','--name-status','-z',parent,commit]).split(b'\0')
if changed!=[b'M',b'.github/workflows/iphone.yml',b'M',b'tools/build_sl_private_native8_github.sh',b'']:
    raise SystemExit('The Apple candidate differs outside the trigger-only authorization')
PY

for tool in node git xcrun xcodebuild python3 plutil; do command -v "$tool" >/dev/null || die "Missing required tool: $tool"; done
[[ -x /usr/bin/codesign ]] || die 'Missing required tool: codesign.'
python3 -B -c 'from hashlib import file_digest; assert callable(file_digest)'
[[ "$(xcodebuild -version | head -n 1)" =~ ^Xcode\ 26\. ]] || die 'Xcode 26 required for native Liquid Glass.'
[[ "$(xcrun --sdk iphoneos --show-sdk-version)" =~ ^26\. ]] || die 'iPhoneOS SDK 26 required.'
[[ "$(xcrun --sdk iphonesimulator --show-sdk-version)" =~ ^26\. ]] || die 'Simulator SDK 26 required.'
node --input-type=module -e 'import {stripTypeScriptTypes} from "node:module"; if(typeof stripTypeScriptTypes!=="function")process.exit(2)'
openssl3=/opt/homebrew/opt/openssl@3/bin/openssl
[[ -x "$openssl3" && "$("$openssl3" version)" == 'OpenSSL 3.'* ]] || die 'Official runner OpenSSL 3 required; refusing dynamic install.'
opts=(--checkout "$APPROVED_HEAD" --openssl "$openssl3")
python3 -B tools/sl_bridge_build8_focus.py precheck "${opts[@]}"
scratch="$(mktemp -d "$RUNNER_TEMP/sl-private-build8.XXXXXXXX")"
output="$RUNNER_TEMP/sl-private-build8-approved-artifact"
[[ ! -e "$output" && ! -L "$output" ]] || die 'Output path already exists.'

approved_xcodegen(){ [[ "$1" =~ (^|[^0-9.])2\.49\.1($|[^0-9.]) ]]; }
xcodegen_bin="$(command -v xcodegen || true)"
v=''
if [[ "$xcodegen_bin" == /* && -x "$xcodegen_bin" ]]; then v="$("$xcodegen_bin" --version)" || v=''; fi
if ! approved_xcodegen "$v"; then
  zip="$scratch/xcodegen-2.49.1.zip"
  /usr/bin/curl --disable --fail --silent --show-error --location --max-redirs 3 \
    --connect-timeout 10 --max-time 100 --proto '=https' --proto-redir '=https' \
    --max-filesize 5801222 --output "$zip" \
    'https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip'
  python3 -B tools/sl_xcodegen_upstream.py "$zip" "$scratch/xcodegen-stage"
  xcodegen_bin="$scratch/xcodegen-stage/xcodegen/bin/xcodegen"
  xcrun lipo "$xcodegen_bin" -verify_arch arm64
  v="$("$xcodegen_bin" --version)"
fi
approved_xcodegen "$v" || die 'Expected approved XcodeGen 2.49.1.'
export PATH="$(dirname "$xcodegen_bin"):$PATH"
[[ "$(command -v xcodegen)" == "$xcodegen_bin" ]] || die 'Unexpected XcodeGen path.'
pass_phase

# Fresh simulated data; no previously installed phone app, pair, or real learning archive is accessed.
begin_phase apple-pairing
bash tools/sl-bridge-pair-import-check.sh
pass_phase
begin_phase simulator-provision
xcrun simctl list runtimes --json > "$scratch/runtimes.json"
xcrun simctl list devicetypes --json > "$scratch/devices.json"
python3 -B - "$scratch/runtimes.json" "$scratch/devices.json" > "$scratch/sim-candidates.txt" <<'PY'
import json,sys
with open(sys.argv[1]) as f: runtimes=json.load(f)["runtimes"]
with open(sys.argv[2]) as f: devices={x["identifier"] for x in json.load(f)["devicetypes"]}
for r in sorted(runtimes,key=lambda x:tuple(int(y) for y in x.get("version","0").split(".")),reverse=True):
    if not (r["isAvailable"] and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-26-")):
        continue
    compatible={x["identifier"] for x in r.get("supportedDeviceTypes",[]) if "identifier" in x}
    for name in ("iPhone-15-Pro","iPhone-16-Pro","iPhone-17-Pro","iPhone-16e"):
        device="com.apple.CoreSimulator.SimDeviceType."+name
        if device in devices and (not compatible or device in compatible):
            print(device,r["identifier"])
PY
[[ -s "$scratch/sim-candidates.txt" ]] || die 'No approved iPhone on an installed iOS 26 simulator.'
while read -r device runtime; do
  if sim="$(xcrun simctl create "SL Build 8 throwaway $GITHUB_RUN_ID" "$device" "$runtime" </dev/null)"; then
    printf 'SL_BUILD8_SIMULATOR_SELECTED device=%s runtime=%s\n' "$device" "$runtime"
    break
  fi
  sim=''
done < "$scratch/sim-candidates.txt"
[[ "$sim" =~ ^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$ ]] || die 'No approved iPhone on an installed iOS 26 simulator.'
xcrun simctl boot "$sim"
xcrun simctl bootstatus "$sim" -b
pass_phase

begin_phase simulator-build-ui
bash tools/experience-apple-check.sh "$sim"
pass_phase

# Simulator tests above are required before a fresh unsigned, arm64 device build is produced.
begin_phase device-release-build
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$scratch/Xcode" 'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' \
  CODE_SIGN_IDENTITY='' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION=8 build
app="$scratch/Xcode/Build/Products/Release-iphoneos/SL.app"
for bundle in "$app" "$app/PlugIns/SLFocusWidget.appex"; do
  if /usr/bin/codesign -dv "$bundle" > "$scratch/codesign.txt" 2>&1; then die 'Unexpected signature; refusing to strip.'; fi
  grep -Fq 'code object is not signed at all' "$scratch/codesign.txt" || die 'Could not prove bundle unsigned.'
done
xcrun lipo "$app/SL" -verify_arch arm64
xcrun lipo "$app/PlugIns/SLFocusWidget.appex/SLFocusWidget" -verify_arch arm64
pass_phase

begin_phase archive-verification
python3 -B tools/sl_bridge_build8_focus.py pack "${opts[@]}" --app "$app" --output "$output"
ipa="$output/SL-ios-unsigned.ipa"; read -r ipa_sha artifact_name < "$ipa.sha256"
[[ "$artifact_name" == SL-ios-unsigned.ipa && "$ipa_sha" =~ ^[a-f0-9]{64}$ ]] || die 'Unexpected archive receipt.'
python3 -B tools/check_ipa.py "$ipa"
python3 -B tools/sl_bridge_build8_focus.py verify "${opts[@]}" --ipa "$ipa" --ipa-sha "$ipa_sha"
python3 -B - "$output" <<'PY'
import pathlib,sys
root=pathlib.Path(sys.argv[1]); expected={'SL-ios-unsigned.ipa','SL-ios-unsigned.ipa.sha256'}
rows=list(root.iterdir())
if {f.name for f in rows}!=expected or not all(f.is_file() and not f.is_symlink() for f in rows):
    raise SystemExit('Unexpected artifact files')
if sum(f.stat().st_size for f in rows)>12*1024*1024:
    raise SystemExit('Private artifact exceeds 12 MiB')
PY
pass_phase
printf 'SL_PRIVATE_NATIVE_BUILD8_IPA_PASS head=%s build=8 widget=verified-unsigned ipa_sha256=%s\n' "$APPROVED_HEAD" "$ipa_sha"
complete=yes
