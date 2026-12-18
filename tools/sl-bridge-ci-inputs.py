"""Verify only exact native sources, policy and synthetic tests selected for the one-off build."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess

def git(*args):
    return subprocess.check_output(["git","--no-optional-locks",*args])

files=[
    ".github/workflows/iphone.yml","tools/sl-bridge-apple-ci.sh","tools/sl-bridge-ci-inputs.py",
    "tools/sl-bridge-apple-check.sh","tools/sl-bridge-apple-check.swift","tools/sl-bridge-service.mjs",
    "tools/sl-bridge-service.test.mjs","tools/sl-bridge-pair.mjs","tools/sl-bridge-preflight.mjs",
    "tools/sl-bridge-win-guard.mjs","tools/sl-bridge-private-run.mjs","tools/sl-bridge-test-ca.py",
    "tools/sl-bridge-test-openssl.sh"
]
native=[p.decode("utf-8") for p in git("ls-files","-z","App").split(b"\0") if p.endswith(b".swift")]
if not native or any(not re.fullmatch(r"App/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.swift",p) for p in native):
    raise SystemExit("Invalid Swift source paths")
parser=argparse.ArgumentParser()
parser.add_argument("--expected")
parser.add_argument("--from-index-display-only",action="store_true")
args=parser.parse_args()
if args.from_index_display_only == bool(args.expected):
    raise SystemExit("choose exact committed check or local index display")
if args.expected and not re.fullmatch(r"[0-9a-f]{64}",args.expected):
    raise SystemExit("Expected source digest invalid")
entries=[]
for name in sorted(files+native):
    p=Path(name)
    if not p.is_file() or p.is_symlink():
        raise SystemExit("Required input absent or symlink")
    ref=(":" if args.from_index_display_only else "HEAD:")+name
    blob=git("show",ref)
    if not args.from_index_display_only and p.read_bytes()!=blob:
        raise SystemExit("Worktree bytes differ from approved commit")
    entries.append(hashlib.sha256(blob).hexdigest()+" "+name+"\n")
digest=hashlib.sha256("".join(entries).encode()).hexdigest()
if args.expected and digest!=args.expected:
    raise SystemExit("Source digest mismatch")
print(f"SL_BRIDGE_CI_INPUTS count={len(entries)} sha256={digest}")
