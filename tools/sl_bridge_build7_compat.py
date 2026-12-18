"""One-time Build 7 IPA verification using the exact approved, already signed min5 first pack.
Build 7 does not overwrite or republish that legacy source.

This compatibility path does not change the old release validator or permit another
revision, trust key, source package, configuration or native output build.
"""
import argparse
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import BadZipFile
import sl_content_release as content
import sl_private_ipa as strict

BUILD=7
OLD_BOOTSTRAP_BUILD=5
SOURCE=Path("ExperienceUpdates/latest.slx")
CONFIG=Path("Release/SLContent.plist")
EXPECTED_RELEASE={"format":"sl-experience-update","schema":1,"revision":1,"minimumBuild":5,"density":"spacious"}

@dataclass(frozen=True)
class Pins:
    package: str
    config: str
    signer: str

PINNED=Pins(
    "253d88f4a52e2983fe8a96dfcdb4325bf622eb244ccaa89e2e2420f62d6e264e",
    "9011d4ce758828dfcdb46a1bb1a6d5742d0e238bbf4465bd41112df9a7ec5a9f",
    "12f233d778ec3ae0c8564eb500d16ca86a0194cc4f29d0a5661463466f4666e3",
)
MAX_OUTPUT=12*1024*1024
def sha(data):
    return hashlib.sha256(data).hexdigest()

def checked_fixed_source(package, config, openssl, pins):
    # Dependency injection is for offline synthetic unit tests only. No CLI path changes any pin.
    config_bytes=content.read_bytes(config,8192)
    if sha(config_bytes)!=pins.config:
        raise strict.AuditError("not the exact approved public configuration")
    trust=content.read_config(config)
    if sha(trust[1])!=pins.signer or trust[2]!=1:
        raise strict.AuditError("not the exact approved signer and revision floor")
    # No relaxation of the old validator: assert the historic packet still meets its original Build 5 minimum exactly.
    data,payload=strict.check_first_pack(package,pins.package,trust,OLD_BOOTSTRAP_BUILD,openssl)
    if payload!=EXPECTED_RELEASE:
        raise strict.AuditError("not the exact historic revision/schema/minimum/density")
    # Independently exercise the unchanged runtime compatibility predicate for the future native binary.
    if content.verify_envelope(data,trust,BUILD,openssl)!=EXPECTED_RELEASE:
        raise strict.AuditError("the exact historic packet is not runtime-compatible with Build 7")
    return trust,data

def verify_build_seven(path, trust, packet, openssl, approved=None):
    actual=strict.audit_archive(path,trust,BUILD)
    if actual!=strict.hash_file(path) or (approved is not None and actual!=strict.valid_digest(approved)):
        raise strict.AuditError("approved Build 7 IPA hash mismatch")
    # Separately verify public plist and runtime-compatible existing feed using the normal app-facing verifier.
    if content.verify_ipa(path,trust,packet,BUILD,openssl)!=EXPECTED_RELEASE:
        raise strict.AuditError("existing signed source does not verify against native Build 7")
    return actual

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=("precheck","pack","verify"))
    parser.add_argument("--checkout",required=True)
    parser.add_argument("--openssl",required=True)
    parser.add_argument("--app",type=Path)
    parser.add_argument("--output",type=Path)
    parser.add_argument("--ipa",type=Path)
    parser.add_argument("--ipa-sha")
    args=parser.parse_args()
    try:
        if args.action=="precheck":
            strict.guard_checkout(args.checkout,SOURCE,CONFIG)
        elif subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()!=strict.valid_checkout(args.checkout):
            raise strict.AuditError("wrong checkout")
        trust,data=checked_fixed_source(SOURCE,CONFIG,args.openssl,PINNED)
        receipt={"checkout":args.checkout,"native_build":BUILD,"bootstrap_minimum":OLD_BOOTSTRAP_BUILD,
                 "bootstrap_revision":1,"bootstrap_sha256":PINNED.package,"bootstrap_signer_sha256":PINNED.signer}
        if args.action=="pack":
            if args.app is None or args.output is None or args.output.exists() or args.output.is_symlink():
                raise strict.AuditError("new output directory and freshly built native app required")
            with TemporaryDirectory(prefix="sl-build7-fixed-compat-",dir=args.output.parent.resolve(strict=True)) as work:
                temp=Path(work)/strict.IPA
                strict.prepare_archive(args.app,temp,trust,BUILD)
                if temp.stat().st_size>MAX_OUTPUT-1024:
                    raise strict.AuditError("private Build 7 archive is over storage cap")
                digest=verify_build_seven(temp,trust,data,args.openssl)
                args.output.mkdir(exist_ok=False)
                target=args.output/strict.IPA
                with temp.open("rb") as src,target.open("xb") as dst:
                    shutil.copyfileobj(src,dst)
                if strict.hash_file(target)!=digest:
                    raise strict.AuditError("staging/output digest mismatch")
                content.write_new(args.output/(strict.IPA+".sha256"),f"{digest}  {strict.IPA}\n".encode("ascii"))
                receipt["ipa_sha256"]=digest
        elif args.action=="verify":
            if args.ipa is None or args.ipa_sha is None:
                raise strict.AuditError("both Build 7 IPA and approved hash required")
            receipt["ipa_sha256"]=verify_build_seven(args.ipa,trust,data,args.openssl,args.ipa_sha)
        print(json.dumps(receipt,sort_keys=True))
    except (strict.AuditError,content.ReleaseError,BadZipFile,OSError,subprocess.SubprocessError,ValueError) as exc:
        parser.exit(1,f"Build 7 fixed compatibility blocked: {exc}\n")
    return 0

if __name__=="__main__":
    raise SystemExit(main())
