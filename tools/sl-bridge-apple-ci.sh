#!/usr/bin/env bash
# Only the frozen, payment-gated, first CI dispatch may invoke this entry.
set -euo pipefail
export LC_ALL=C TZ=UTC
umask 077
[[ "$(uname -s)" == Darwin && $# == 2 && "$1" =~ ^[a-f0-9]{40}$ && "$2" =~ ^[a-f0-9]{64}$ ]] || exit 2
[[ "$(git rev-parse HEAD)" == "$1" && -z "$(git --no-optional-locks status --porcelain=v1 --untracked-files=all)" ]] || exit 2
python3 -B tools/sl-bridge-ci-inputs.py --expected "$2"
for n in xcrun node python3 git; do command -v "$n" >/dev/null || { echo "Missing runner tool $n"; exit 2; }; done
node -e 'if (Number(process.versions.node.split(".")[0]) < 20) process.exit(1)'
ssl=''
for p in "$(command -v openssl || true)" /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl \
  /opt/homebrew/opt/openssl@1.1/bin/openssl /usr/local/opt/openssl@1.1/bin/openssl; do
  if version="$(bash tools/sl-bridge-test-openssl.sh --probe "$p")"; then
    ssl="$p"
    printf 'SL_SYNTHETIC_FIXTURE_CERT_TOOL %s\n' "$version"
    break
  fi
done
[[ -n "$ssl" ]] || { echo 'No supported preinstalled synthetic-certificate CLI; no install fallback'; exit 2; }
[[ ! -e Release/SLContent.plist && ! -e ExperienceUpdates/latest.slx ]] || { echo 'Unexpected production pack/config in test surface'; exit 2; }
scratch="$(mktemp -d /tmp/sl-ci-ios-object.XXXXXXXX)"
trap 'rm -f "$scratch/SL-arm64.o"; rmdir "$scratch"' EXIT
source_files=()
while IFS= read -r f; do [[ -f "$f" && ! -L "$f" ]] || exit 2; source_files+=("$f"); done < <(find App -type f -name '*.swift' -print | LC_ALL=C sort)
[[ "${#source_files[@]}" -ge 12 ]] || exit 2
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
sdk_version="$(xcrun --sdk iphoneos --show-sdk-version)"
[[ -d "$sdk" && "$sdk_version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || exit 2
printf 'SL_APPLE_RUNNER_TOOLCHAIN iPhoneOS=%s node=%s\n' "$sdk_version" "$(node --version)"
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios17.0 -swift-version 5 -parse-as-library -whole-module-optimization \
  -module-name SL -emit-object "${source_files[@]}" -o "$scratch/SL-arm64.o"
xcrun lipo "$scratch/SL-arm64.o" -verify_arch arm64
test -s "$scratch/SL-arm64.o"
printf 'SL_BRIDGE_IOS_DEVICE_OBJECT_PASS build=6 sources=%s\n' "${#source_files[@]}"
SL_BRIDGE_TEST_OPENSSL="$ssl" bash tools/sl-bridge-apple-check.sh
printf 'SL_BRIDGE_APPLE_SYNTHETIC_COMPLETE head=%s source_digest=%s\n' "$1" "$2"
