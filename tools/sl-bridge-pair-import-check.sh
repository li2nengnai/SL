#!/usr/bin/env bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo 'Use a permitted Mac to validate the Foundation import'; exit 2; }
command -v xcrun >/dev/null || { echo 'Missing Apple SDK toolchain'; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d /tmp/sl-pair-import.XXXXXX)"
trap 'rm -f "$tmp/case"; rmdir "$tmp"' EXIT
xcrun --sdk macosx swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  "$here/App/SLBridgeContract.swift" "$here/App/SLBridgeHTTPS.swift" "$here/App/SLBridgePairImport.swift" \
  "$here/tools/sl-bridge-pair-import-check.swift" -o "$tmp/case"
"$tmp/case"
