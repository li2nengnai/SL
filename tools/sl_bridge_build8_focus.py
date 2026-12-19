"""Verify SL releases with the focus Widget. Build 8 remains the default."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo

import sl_bridge_build7_compat as legacy
import sl_content_release as content
import sl_private_ipa as strict

BUILD = 8
WIDGET = strict.APP + "/PlugIns/SLFocusWidget.appex"
WIDGET_EXEC = WIDGET + "/SLFocusWidget"
WIDGET_INFO = WIDGET + "/Info.plist"
WIDGET_PKG = WIDGET + "/PkgInfo"
PLUGINS = strict.APP + "/PlugIns"
EXECUTABLES = frozenset((strict.EXEC, WIDGET_EXEC))
MAX_PLIST = 1024 * 1024


def checked_source(package, config, openssl, pins=legacy.PINNED):
    # Preserve all historical invariants, then check compatibility independently for native Build 8.
    trust, packet = legacy.checked_fixed_source(package, config, openssl, pins)
    if content.verify_envelope(packet, trust, BUILD, openssl) != legacy.EXPECTED_RELEASE:
        raise strict.AuditError("the original signed feed is not Build 8 compatible")
    return trust, packet


def bundle_members(members):
    rows = list(members)
    strict.check_members(rows)
    by_name = dict(rows)
    if by_name.get(WIDGET_EXEC) is not False or by_name.get(WIDGET_INFO) is not False:
        raise strict.AuditError("one fixed focus Widget executable and plist are required")
    for name, directory in rows:
        logical = name.rstrip("/")
        if logical.casefold().startswith(PLUGINS.casefold() + "/") or logical.casefold() == PLUGINS.casefold():
            expected = (PLUGINS, WIDGET) if directory else (WIDGET_EXEC, WIDGET_INFO, WIDGET_PKG)
            if logical not in expected:
                raise strict.AuditError("unexpected content or extension in PlugIns")


def bundle_plists(main, widget, trust, build=BUILD):
    host, actual = content.base_info(main)
    if (actual != build or host.get("CFBundleShortVersionString") != "1.0.0"
            or host.get("NSSupportsLiveActivities") is not True
            or {k: v for k, v in host.items() if k.startswith("SLContent")} != trust[0]):
        raise strict.AuditError("wrong host build, Live Activities flag, or trust config")
    try:
        extension = plistlib.loads(widget)
    except (ValueError, TypeError, plistlib.InvalidFileException, OverflowError) as exc:
        raise strict.AuditError("invalid Widget plist") from exc
    if (not isinstance(extension, dict)
            or extension.get("CFBundleIdentifier") != content.BUNDLE_ID + ".focus"
            or extension.get("CFBundlePackageType") != "XPC!"
            or extension.get("CFBundleExecutable") != "SLFocusWidget"
            or extension.get("CFBundleVersion") != str(build)
            or extension.get("CFBundleShortVersionString") != "1.0.0"
            or extension.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]
            or extension.get("NSExtension") != {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}
            or not str(extension.get("MinimumOSVersion", "")).startswith("17.")
            or any(k.startswith("SLContent") for k in extension)):
        raise strict.AuditError("unexpected focus Widget identity, version, platform or trust material")


def binary(name, stream):
    if name in EXECUTABLES:
        strict.audit_macho(stream)
    elif stream.read(4) in strict.MAGICS:
        raise strict.AuditError("unexpected nested executable")


def audit(path, trust, build=BUILD):
    if not 22 <= path.stat().st_size < legacy.MAX_OUTPUT - 1024:
        raise strict.AuditError("unexpected private ZIP file length")
    with ZipFile(path) as archive:
        members = archive.infolist()
        if (archive.comment or not 4 <= len(members) <= strict.MAX_ARCHIVE_FILES
                or sum(i.file_size for i in members) > strict.MAX_ARCHIVE_BYTES):
            raise strict.AuditError("unexpected private ZIP size or metadata")
        bundle_members((i.filename, i.is_dir()) for i in members)
        for i in members:
            mode = i.external_attr >> 16
            expected = stat.S_IFDIR if i.is_dir() else stat.S_IFREG
            if (i.orig_filename != i.filename or i.flag_bits & ~0x800 or i.extra or i.comment
                    or i.compress_type not in (ZIP_DEFLATED, ZIP_STORED) or i.create_system != 3
                    or stat.S_IFMT(mode) != expected or mode & 0o7000
                    or (not i.is_dir() and bool(mode & 0o111) != (i.filename in EXECUTABLES))
                    or (i.filename in EXECUTABLES and mode & 0o111 != 0o111)):
                raise strict.AuditError("unexpected ZIP flags, mode, link or extended metadata")
        strict.audit_local_zip_records(path, archive, members)
        if archive.testzip() is not None:
            raise strict.AuditError("ZIP entry CRC failed")
        for i in members:
            if not i.is_dir():
                with archive.open(i) as stream:
                    binary(i.filename, stream)
        for name in (strict.PLIST, WIDGET_INFO):
            if not 1 <= archive.getinfo(name).file_size <= MAX_PLIST:
                raise strict.AuditError("unexpected Info.plist size")
        if WIDGET_PKG in archive.namelist() and archive.getinfo(WIDGET_PKG).file_size != 8:
            raise strict.AuditError("unexpected PkgInfo length")
        bundle_plists(archive.read(strict.PLIST), archive.read(WIDGET_INFO), trust, build)
    return strict.hash_file(path)


def build_archive(app, output, trust, *, build=BUILD):
    paths = strict.stage_files(app)
    bundle_members((name, False) for name, _ in paths)
    main = content.merge_info(content.read_bytes(app / "Info.plist", MAX_PLIST), trust, build)
    widget = content.read_bytes(app / "PlugIns/SLFocusWidget.appex/Info.plist", MAX_PLIST)
    bundle_plists(main, widget, trust, build)
    for name, path in paths:
        with path.open("rb") as stream:
            binary(name, stream)
    with ZipFile(output, "x", compression=ZIP_DEFLATED, compresslevel=6, allowZip64=False) as archive:
        for name, file in paths:
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.compress_type = ZIP_DEFLATED
            entry.external_attr = (stat.S_IFREG | (0o755 if name in EXECUTABLES else 0o644)) << 16
            with archive.open(entry, "w") as target:
                if name == strict.PLIST:
                    target.write(main)
                else:
                    with file.open("rb") as source:
                        shutil.copyfileobj(source, target, 1024 * 1024)


def verified(ipa, trust, packet, openssl, expected=None, *, build=BUILD):
    digest = audit(ipa, trust, build)
    if expected is not None and digest != strict.valid_digest(expected):
        raise strict.AuditError("approved IPA hash mismatch")
    if content.verify_ipa(ipa, trust, packet, build, openssl) != legacy.EXPECTED_RELEASE:
        raise strict.AuditError("original signed feed not verified against native app")
    return digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("precheck", "pack", "verify"))
    parser.add_argument("--checkout", required=True)
    parser.add_argument("--openssl", required=True)
    parser.add_argument("--app", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--ipa", type=Path)
    parser.add_argument("--ipa-sha")
    parser.add_argument("--build", type=int, default=BUILD)
    args = parser.parse_args()
    if not BUILD <= args.build < 2**32:
        parser.error("expected a build number from 8 to 4294967295")
    try:
        if args.action == "precheck":
            strict.guard_checkout(args.checkout, legacy.SOURCE, legacy.CONFIG)
        elif subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != strict.valid_checkout(args.checkout):
            raise strict.AuditError("wrong checkout")
        trust, packet = checked_source(legacy.SOURCE, legacy.CONFIG, args.openssl)
        status = {"checkout": args.checkout, "build": args.build, "widget": content.BUNDLE_ID + ".focus"}
        if args.action == "pack":
            if args.app is None or args.output is None or args.output.is_symlink() or args.output.exists():
                raise strict.AuditError("new output directory and fresh native app required")
            with TemporaryDirectory(prefix="sl-build8-", dir=args.output.parent.resolve(strict=True)) as work:
                stage = Path(work) / strict.IPA
                build_archive(args.app, stage, trust, build=args.build)
                digest = verified(stage, trust, packet, args.openssl, build=args.build)
                args.output.mkdir(exist_ok=False)
                dest = args.output / strict.IPA
                with stage.open("rb") as src, dest.open("xb") as dst:
                    shutil.copyfileobj(src, dst)
                if verified(dest, trust, packet, args.openssl, digest, build=args.build) != digest:
                    raise strict.AuditError("staging/output digest mismatch")
                content.write_new(args.output / (strict.IPA + ".sha256"),
                                  f"{digest}  {strict.IPA}\n".encode("ascii"))
                status["ipa_sha256"] = digest
        elif args.action == "verify":
            if args.ipa is None or args.ipa_sha is None:
                raise strict.AuditError("both IPA and exact hash are required")
            status["ipa_sha256"] = verified(args.ipa, trust, packet, args.openssl, args.ipa_sha, build=args.build)
        print(json.dumps(status, sort_keys=True))
    except (strict.AuditError, content.ReleaseError, subprocess.SubprocessError, BadZipFile, OSError, ValueError) as exc:
        parser.exit(1, f"Build {args.build} blocked: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
