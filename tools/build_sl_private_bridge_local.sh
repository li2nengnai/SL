#!/usr/bin/env bash
# Local only, and unsigned only. No deployment, no account, no install, no external Git remotes.
set -euo pipefail
umask 077
export LC_ALL=C
export GIT_ALLOW_PROTOCOL=file GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_LFS_SKIP_SMUDGE=1 PYTHONDONTWRITEBYTECODE=1
[[ -z "$(printenv GITHUB_ACTIONS || true)" && -z "$(printenv CI || true)" ]] || { echo 'Local Build 6 entry rejects CI'; exit 2; }
[[ $# == 6 || $# == 7 ]] || { echo 'Usage: MODE CHECKOUT Release/BridgeBootstrap.build6.slx PACK_SHA CONFIG_SHA OPENSSL3 [NEW_ABSOLUTE_OUTPUT_DIR]'; exit 2; }
mode="$1"; checkout="$2"; pack="$3"; packsha="$4"; configsha="$5"; ssl="$6"
[[ "$mode" == preflight && $# == 6 || "$mode" == unsigned && $# == 7 ]] || exit 2
[[ "$checkout" =~ ^[a-f0-9]{40}$ && "$pack" == Release/BridgeBootstrap.build6.slx && "$packsha" =~ ^[a-f0-9]{64}$ && "$configsha" =~ ^[a-f0-9]{64}$ && "$ssl" == /* && -x "$ssl" ]] || exit 2
repo="$(cd "$(dirname "$0")/.." && pwd -P)"; cd "$repo"
[[ "$(git symbolic-ref --short HEAD)" == release/sl-private-bridge-build6-* && -z "$(git remote)" ]] || { echo 'Use a local private Build 6 release branch without remotes'; exit 2; }
[[ "$("$ssl" version)" == 'OpenSSL 3.'* ]] || { echo 'OpenSSL 3 required'; exit 2; }
config=Release/SLContent.plist
python3 -B - "$config" "$configsha" <<'PY'
import hashlib, pathlib, sys
p=pathlib.Path(sys.argv[1])
if not p.is_file() or p.is_symlink() or p.stat().st_size > 8192 or hashlib.sha256(p.read_bytes()).hexdigest()!=sys.argv[2]:
    raise SystemExit('Unapproved content configuration')
PY
opts=(--checkout "$checkout" --build 6 --config "$config" --package "$pack" --package-sha "$packsha" --openssl "$ssl")
python3 -B tools/sl_private_ipa.py precheck "${opts[@]}"
if [[ "$mode" == preflight ]]; then echo 'SL_PRIVATE_BRIDGE_BUILD6_PREFLIGHT_PASS'; exit 0; fi
[[ "$(uname -s)" == Darwin ]] || { echo 'Real unsigned IPA build needs an authorized Mac'; exit 2; }
for tool in node xcodegen xcodebuild xcrun; do command -v "$tool" >/dev/null || { echo "Missing existing $tool"; exit 2; }; done
out="$7"; [[ "$out" == /* && "$out" != / && ! -e "$out" && ! -L "$out" ]] || exit 2
root_out="$(cd "$(dirname "$out")" && pwd -P)"
[[ "$root_out/$(basename "$out")" == "$out" ]] || { echo 'Output must be a new canonical path'; exit 2; }
case "$out/" in "$repo/"*) echo 'Output must be outside checkout'; exit 2;; esac
scratch="$(mktemp -d /tmp/sl-private-bridge-build6.XXXXXX)"
trap 'case "$scratch" in /tmp/sl-private-bridge-build6.*) [[ -d "$scratch" && ! -L "$scratch" ]] && rm -rf -- "$scratch" ;; esac' EXIT
git -c core.hooksPath=/dev/null clone --no-hardlinks --no-local --no-tags --no-checkout "$repo" "$scratch/tree"
git -c core.hooksPath=/dev/null -C "$scratch/tree" checkout --detach "$checkout"
git -C "$scratch/tree" remote remove origin
cd "$scratch/tree"
python3 -B tools/sl_private_ipa.py precheck "${opts[@]}"
(cd Engine && node prepare.mjs)
mkdir -p build/Assets.xcassets/AppIcon.appiconset
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
printf '%s\n' '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Media/Icon.png build/Assets.xcassets/AppIcon.appiconset/Icon.png
xcodegen generate
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$scratch/Xcode" 'OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign' CODE_SIGN_IDENTITY='' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION=6 build
app="$scratch/Xcode/Build/Products/Release-iphoneos/SL.app"
test -x "$app/SL"; xcrun lipo "$app/SL" -verify_arch arm64
if /usr/bin/codesign -dv "$app" >"$scratch/codesign.txt" 2>&1; then echo 'Unexpected signed app; refusing to strip'; exit 1; fi
grep -Fq 'code object is not signed at all' "$scratch/codesign.txt"
python3 -B tools/sl_private_ipa.py pack "${opts[@]}" --app "$app" --output "$out"
ipa="$out/SL-ios-unsigned.ipa"; read -r ipasha label < "$ipa.sha256"
[[ "$label" == SL-ios-unsigned.ipa && "$ipasha" =~ ^[a-f0-9]{64}$ ]] || exit 1
python3 -B tools/check_ipa.py "$ipa"
python3 -B tools/sl_private_ipa.py verify "${opts[@]}" --ipa "$ipa" --ipa-sha "$ipasha"
printf 'SL_PRIVATE_BRIDGE_UNSIGNED_BUILD6_PASS checkout=%s ipa_sha256=%s\n' "$checkout" "$ipasha"
