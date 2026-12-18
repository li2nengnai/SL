#!/usr/bin/env python3
"""Stage the exact upstream XcodeGen macOS bundle; never install or execute it."""
import argparse
import hashlib
import io
import os
from pathlib import Path, PurePosixPath
import re
import stat
import zipfile

PIN_SIZE = 5_801_222
PIN_SHA = "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b"
MAX_ITEMS = 96
MAX_UNPACKED = 48 * 1024 * 1024
BIN = "xcodegen/bin/xcodegen"
PRESETS = "xcodegen/share/xcodegen/SettingPresets/"
REQUIRED = {BIN, PRESETS + "base.yml", PRESETS + "Platforms/iOS.yml",
            PRESETS + "Product_Platform/application_iOS.yml"}
ALLOWED_DIRS = {"xcodegen", "xcodegen/bin", "xcodegen/share",
                "xcodegen/share/xcodegen", PRESETS.rstrip("/")}
NEVER_EXTRACT = {"xcodegen/LICENSE", "xcodegen/install.sh"}
COMPONENT = re.compile(r"[A-Za-z0-9_.-]+")
DOS_RESERVED = {"CON", "PRN", "AUX", "NUL"} | {f"{x}{n}" for x in ("COM", "LPT") for n in range(1, 10)}


def verify_digest(blob: bytes) -> None:
    if len(blob) != PIN_SIZE or hashlib.sha256(blob).hexdigest() != PIN_SHA:
        raise ValueError("upstream XcodeGen asset SHA256 mismatch")


def verified_catalog(archive: zipfile.ZipFile) -> dict[str, zipfile.ZipInfo]:
    infos = archive.infolist()
    if not 1 <= len(infos) <= MAX_ITEMS or sum(x.file_size for x in infos) > MAX_UNPACKED:
        raise ValueError("upstream XcodeGen archive exceeds bounds")
    names, files = set(), {}
    for entry in infos:
        raw = entry.filename
        clean = raw[:-1] if entry.is_dir() else raw
        parts = clean.split("/")
        if entry.orig_filename != raw or not all(
            COMPONENT.fullmatch(p) and p not in (".", "..") and not p.endswith(".")
            and p.partition(".")[0].upper() not in DOS_RESERVED for p in parts
        ) or clean.casefold() in names:
            raise ValueError("upstream XcodeGen unsafe or ambiguous path")
        names.add(clean.casefold())
        kind = stat.S_IFMT(entry.external_attr >> 16)
        if entry.flag_bits & 1 or kind not in ((0, stat.S_IFDIR) if entry.is_dir() else (0, stat.S_IFREG)):
            raise ValueError("upstream XcodeGen contains a link, special file or encrypted entry")
        if entry.is_dir():
            if not (clean in ALLOWED_DIRS or clean.startswith(PRESETS)) or entry.file_size:
                raise ValueError("upstream XcodeGen unexpected directory")
        elif clean == BIN or (clean.startswith(PRESETS) and clean.endswith(".yml")):
            files[clean] = entry
        elif clean not in NEVER_EXTRACT:
            raise ValueError("upstream XcodeGen unexpected file")
    if not REQUIRED.issubset(files) or not all(files[n].file_size for n in REQUIRED):
        raise ValueError("upstream XcodeGen executable or iOS presets are missing")
    if archive.testzip() is not None:
        raise ValueError("upstream XcodeGen ZIP CRC mismatch")
    return files


def stage(package: Path, out: Path) -> Path:
    meta = package.lstat()
    if not stat.S_ISREG(meta.st_mode) or meta.st_size != PIN_SIZE:
        raise ValueError("upstream XcodeGen asset size/type mismatch")
    with package.open("rb") as stream:
        blob = stream.read(PIN_SIZE + 1)
    verify_digest(blob)
    with zipfile.ZipFile(io.BytesIO(blob)) as archive:
        files = verified_catalog(archive)
        out.mkdir(mode=0o700)
        for name, entry in files.items():
            destination = out.joinpath(*PurePosixPath(name).parts)
            destination.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with destination.open("xb") as stream:
                stream.write(archive.read(entry))
            if name == BIN:
                os.chmod(destination, 0o700)
    return out / BIN


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        stage(args.archive, args.output)
    except (OSError, ValueError, RuntimeError, NotImplementedError, zipfile.BadZipFile) as error:
        parser.exit(2, f"XcodeGen staging refused: {error}\n")
    print(f"SL_XCODEGEN_UPSTREAM_ARCHIVE_PASS sha256={PIN_SHA}")


if __name__ == "__main__":
    main()
