#!/usr/bin/env bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo 'Use a permitted Mac to validate the Foundation import'; exit 2; }
command -v swiftc >/dev/null || { echo 'Missing Swift compiler'; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d /tmp/sl-pair-import.XXXXXX)"
trap 'rm -f "$tmp/case"; rmdir "$tmp"' EXIT
swiftc "$here/App/SLBridgeContract.swift" "$here/App/SLBridgePairImport.swift" "$here/tools/sl-bridge-pair-import-check.swift" -o "$tmp/case"
"$tmp/case"
