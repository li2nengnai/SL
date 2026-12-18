#!/usr/bin/env bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo 'This test requires an authorized Mac'; exit 2; }
for bin in swiftc node; do command -v "$bin" >/dev/null || { echo "Missing $bin"; exit 2; }; done
python="$(printenv SL_BRIDGE_PYTHON || printf 'python3')"
if [[ -z "$(printenv SL_BRIDGE_TEST_OPENSSL || true)" ]]; then
  "$python" -I -c 'import cryptography' >/dev/null
fi
here="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d /tmp/sl-bridge-apple.XXXXXX)"
trap 'rm -f "$tmp/sl-bridge-test"; rmdir "$tmp"' EXIT
swiftc -D DEBUG "$here/App/SLBridgeContract.swift" "$here/App/SLBridgeHTTPS.swift" \
  "$here/tools/sl-bridge-apple-check.swift" -o "$tmp/sl-bridge-test"
"$tmp/sl-bridge-test"
SL_BRIDGE_APPLE_HARNESS="$tmp/sl-bridge-test" SL_BRIDGE_PYTHON="$python" node --test "$here/tools/sl-bridge-service.test.mjs"
