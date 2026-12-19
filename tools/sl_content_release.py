"""Local-only SL release preparation; never opens a private key or a network connection."""
import argparse
import base64
import binascii
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
from tempfile import TemporaryDirectory
from xml.parsers.expat import ExpatError
from zipfile import BadZipFile, ZipFile

MAGIC = bytes.fromhex("534c58550100")
SPKI = bytes.fromhex("302a300506032b6570032100")
RFC_KEY = bytes.fromhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
BUNDLE_ID = "com.li2nengnai.sl"
PLIST_ENTRY = "Payload/SL.app/Info.plist"
FIXED = {
    "SLContentGitHubClientID": "Iv23lidM6KhjmjyIVWve",
    "SLContentGitHubRepositoryID": "1501383691",
    "SLContentGitHubOwnerID": "278030577",
}
FLOOR = "SLContentMinimumRevision"
PUB = "SLContentSigningPublicKey"


class ReleaseError(ValueError):
    pass


class UniquePlist(dict):
    def __setitem__(self, name, value):
        if name in self:
            raise ReleaseError("duplicate plist key")
        super().__setitem__(name, value)


def load_plist(data):
    try:
        return plistlib.loads(data, dict_type=UniquePlist)
    except ReleaseError:
        raise
    except (plistlib.InvalidFileException, ExpatError, TypeError, OverflowError, ValueError) as exc:
        raise ReleaseError("malformed plist") from exc


def read_bytes(path, limit):
    with Path(path).open("rb") as f:
        data = f.read(limit + 1)
    if len(data) > limit:
        raise ReleaseError("input exceeds its size limit")
    return data


def write_new(path, data):
    # Never edits the original Info.plist, package or data after a failed check.
    with Path(path).open("xb") as f:
        f.write(data)


def integer(value, upper, label, lower=1):
    if type(value) is not int or not lower <= value <= upper:
        raise ReleaseError(f"invalid {label}")
    return value


def decimal(value, upper, label, lower=1):
    if not isinstance(value, str) or not re.fullmatch(r"[1-9][0-9]{0,9}", value):
        raise ReleaseError(f"{label} must be a decimal string")
    return integer(int(value), upper, label, lower)


def checked_public(spki):
    if len(spki) != len(SPKI) + 32 or not spki.startswith(SPKI):
        raise ReleaseError("expected an Ed25519 public-key DER, never a secret")
    raw = spki[len(SPKI):]
    if raw in (RFC_KEY, bytes(32)):
        raise ReleaseError("production cannot use the public test or zero key")
    return raw


def public_config(spki, floor):
    return {
        **FIXED,
        FLOOR: str(integer(floor, 999_999, "release floor")),
        PUB: base64.b64encode(checked_public(spki)).decode("ascii"),
    }


def read_config(path):
    cfg = load_plist(read_bytes(path, 8192))
    if not isinstance(cfg, dict) or set(cfg) != {*FIXED, FLOOR, PUB}:
        raise ReleaseError("configuration must contain exactly five fields")
    if any(cfg[k] != v for k, v in FIXED.items()):
        raise ReleaseError("configuration is not the approved SL GitHub app/repository/owner")
    floor = decimal(cfg[FLOOR], 999_999, "release floor")
    try:
        raw = base64.b64decode(cfg[PUB], validate=True)
        key = SPKI + raw
        if public_config(key, floor) != cfg:
            raise ReleaseError("noncanonical public configuration")
    except (ValueError, TypeError, binascii.Error):
        raise ReleaseError("invalid public configuration") from None
    return cfg, key, floor


def canonical_data(revision, minimum_build, density):
    integer(revision, 999_999, "release revision")
    integer(minimum_build, 2**32 - 1, "package minimum build", lower=5)
    if density not in ("standard", "spacious"):
        raise ReleaseError("unsupported density")
    return json.dumps({
        "format": "sl-experience-update", "schema": 1, "revision": revision,
        "minimumBuild": minimum_build, "density": density,
    }, separators=(",", ":"), ensure_ascii=True).encode("ascii")


def verify_envelope(data, config, build, openssl):
    _, key, floor = config
    integer(build, 2**32 - 1, "app build", lower=5)
    if not 71 <= len(data) <= 4166 or data[:6] != MAGIC:
        raise ReleaseError("invalid signature envelope")
    payload = data[70:]
    with TemporaryDirectory(prefix="sl-local-verify-") as d:
        directory = Path(d)
        key_path = directory / "public.der"
        msg_path = directory / "payload.bin"
        sig_path = directory / "signature.bin"
        key_path.write_bytes(key)
        msg_path.write_bytes(MAGIC + payload)
        sig_path.write_bytes(data[6:70])
        result = subprocess.run([
            openssl, "pkeyutl", "-verify", "-pubin", "-inkey", str(key_path),
            "-keyform", "DER", "-rawin", "-in", str(msg_path), "-sigfile", str(sig_path),
        ], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
           check=False, timeout=20)
    if result.returncode:
        raise ReleaseError("package signature did not verify")
    try:
        value = json.loads(payload.decode("ascii"))
        canonical = canonical_data(value["revision"], value["minimumBuild"], value["density"])
    except (UnicodeError, ValueError, TypeError, KeyError):
        raise ReleaseError("invalid release payload") from None
    if payload != canonical:
        raise ReleaseError("noncanonical or extra payload fields")
    if not floor <= value["revision"] or not value["minimumBuild"] <= build:
        raise ReleaseError("revision or app build is incompatible")
    return value


def assemble(message, signature, config, build, openssl, initial=False):
    if message[:6] != MAGIC or len(signature) != 64:
        raise ReleaseError("wrong signing payload or signature length")
    package = MAGIC + signature + message[6:]
    value = verify_envelope(package, config, build, openssl)
    if initial and (value["revision"] != config[2] or value["minimumBuild"] != build):
        raise ReleaseError("first release must match pinned floor and first app build")
    return package


def base_info(raw):
    info = load_plist(raw)
    if not isinstance(info, dict) or info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise ReleaseError("not an SL bundle")
    if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"] or info.get("CFBundleExecutable") != "SL":
        raise ReleaseError("not an SL device build")
    return info, decimal(info.get("CFBundleVersion"), 2**32 - 1, "CFBundleVersion", lower=5)


def merge_info(raw, config, build):
    info, actual_build = base_info(raw)
    if actual_build != build:
        raise ReleaseError("wrong package build number")
    if any(name.startswith("SLContent") for name in info):
        raise ReleaseError("input Info.plist already has online trust settings")
    return plistlib.dumps({**info, **config[0]}, fmt=plistlib.FMT_BINARY)


def verify_ipa(path, config, package, build, openssl):
    with ZipFile(path) as archive:
        app = "Payload/SL.app/"
        names = archive.namelist()
        if names.count(PLIST_ENTRY) != 1 or names.count(app + "SL") != 1:
            raise ReleaseError("missing or duplicate SL archive member")
        if any(name.startswith("Payload/") and
               ("/_CodeSignature/" in name or name.endswith("/embedded.mobileprovision"))
               for name in names):
            raise ReleaseError("not a pre-signing archive")
        entry = archive.getinfo(PLIST_ENTRY)
        if entry.file_size > 1024 * 1024:
            raise ReleaseError("Info.plist unexpectedly large")
        info, actual_build = base_info(archive.read(entry))
        actual = {k: v for k, v in info.items() if k.startswith("SLContent")}
        if actual != config[0] or actual_build != build:
            raise ReleaseError("IPA trust settings or build differ")
    return verify_envelope(package, config, actual_build, openssl)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--openssl", default="openssl")
    sub = parser.add_subparsers(dest="action", required=True)
    prepare = sub.add_parser("prepare")
    prepare.add_argument("--revision", type=int, required=True)
    prepare.add_argument("--minimum-build", type=int, required=True)
    prepare.add_argument("--density", choices=("standard", "spacious"), required=True)
    configure = sub.add_parser("configure")
    configure.add_argument("--public-der", type=Path, required=True)
    configure.add_argument("--floor", type=int, required=True)
    finish = sub.add_parser("assemble")
    finish.add_argument("--prepared", type=Path, required=True)
    finish.add_argument("--signature", type=Path, required=True)
    finish.add_argument("--initial", action="store_true")
    stamp = sub.add_parser("merge-unsigned-plist-copy")
    stamp.add_argument("--info", type=Path, required=True)
    verify_pack = sub.add_parser("verify-package")
    verify_ipa_cmd = sub.add_parser("verify-ipa-config")
    verify_ipa_cmd.add_argument("--ipa", type=Path, required=True)
    for cmd in (prepare, configure, finish, stamp):
        cmd.add_argument("--out", type=Path, required=True)
    for cmd in (finish, stamp, verify_pack, verify_ipa_cmd):
        cmd.add_argument("--config", type=Path, required=True)
        cmd.add_argument("--build", type=int, required=True)
    for cmd in (verify_pack, verify_ipa_cmd):
        cmd.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    try:
        if args.action == "prepare":
            write_new(args.out, MAGIC + canonical_data(args.revision, args.minimum_build, args.density))
        elif args.action == "configure":
            cfg = public_config(read_bytes(args.public_der, 44), args.floor)
            write_new(args.out, plistlib.dumps(cfg))
        else:
            cfg = read_config(args.config)
            if args.action == "assemble":
                packet = assemble(read_bytes(args.prepared, 4102), read_bytes(args.signature, 64),
                                  cfg, args.build, args.openssl, initial=args.initial)
                write_new(args.out, packet)
                print("package sha256", hashlib.sha256(packet).hexdigest())
            elif args.action == "merge-unsigned-plist-copy":
                write_new(args.out, merge_info(read_bytes(args.info, 1024 * 1024), cfg, args.build))
            else:
                packet = read_bytes(args.package, 4166)
                if args.action == "verify-package":
                    value = verify_envelope(packet, cfg, args.build, args.openssl)
                else:
                    value = verify_ipa(args.ipa, cfg, packet, args.build, args.openssl)
                print("package verified", value["revision"], value["density"],
                      hashlib.sha256(packet).hexdigest())
    except (ReleaseError, OSError, BadZipFile, plistlib.InvalidFileException,
            subprocess.TimeoutExpired) as exc:
        parser.exit(1, f"blocked: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
