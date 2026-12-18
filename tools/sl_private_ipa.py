"""Audit and archive a freshly built unsigned SL iPhone application on the private build branch."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import subprocess
from tempfile import TemporaryDirectory
import unicodedata
from zipfile import BadZipFile, ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo

import sl_content_release as content


APP = "Payload/SL.app"
EXEC = f"{APP}/SL"
PLIST = f"{APP}/Info.plist"
IPA = "SL-ios-unsigned.ipa"
MAX_ARCHIVE_FILES = 4096
MAX_ARCHIVE_BYTES = 512 * 1024 * 1024
LC_CODE_SIGNATURE = 0x1D
LC_DYLIB_CODE_SIGN_DRS = 0x2B
LC_BUILD_VERSION = 0x32
MAGICS = {bytes.fromhex(v) for v in (
    "cffaedfe", "feedfacf", "cefaedfe", "feedface", "cafebabe", "bebafeca", "cafebabf", "bfbafeca",
)}
RESERVED = re.compile(r"(?i)^(?:con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])(?:\.|$)")


class AuditError(ValueError):
    pass


def valid_digest(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{64}", value):
        raise AuditError("expected a lowercase SHA-256 digest")
    return value


def valid_checkout(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{40}", value):
        raise AuditError("expected a full Git commit hash")
    return value


def guard_checkout(expected, package, cfg):
    actual = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if valid_checkout(expected) != actual:
        raise AuditError("checked-out commit is not approved")
    for path in (package, cfg):
        rel = path.resolve(strict=True).relative_to(Path.cwd())
        if path.is_symlink() or path.absolute() != path.resolve() or not stat.S_ISREG(path.lstat().st_mode):
            raise AuditError("release input is not a regular tracked file")
        source = subprocess.check_output(["git", "show", f"HEAD:{rel.as_posix()}"])
        if source != content.read_bytes(path, 8192):
            raise AuditError("release input differs from checkout")
    if subprocess.check_output(["git", "status", "--porcelain=v1", "--untracked-files=all"], text=True):
        raise AuditError("release checkout is not clean")
    return actual


def check_first_pack(path, expected_sha, config, build, openssl):
    package = content.read_bytes(path, 4166)
    if hashlib.sha256(package).hexdigest() != valid_digest(expected_sha):
        raise AuditError("signed first package differs from approved SHA-256")
    request = content.verify_envelope(package, config, build, openssl)
    if request["revision"] != config[2] or request["minimumBuild"] != build:
        raise AuditError("first revision or build does not match bootstrap IPA")
    return package, request


def audit_macho(stream):
    def exact(size):
        data = stream.read(size)
        if len(data) != size:
            raise AuditError("short Mach-O")
        return data

    magic, cpu, subtype, filetype, count, length, _, _ = struct.unpack("<8I", exact(32))
    if magic != 0xFEEDFACF or cpu != 0x0100000C or subtype & 0x00FFFFFF not in (0, 1) or filetype != 2:
        raise AuditError("expected a single 64-bit arm64 device executable")
    if not 1 <= count <= 4096 or not count * 8 <= length <= 262144:
        raise AuditError("invalid Mach-O load command region")
    data = exact(length)
    offset = 0
    platforms = []
    for _ in range(count):
        if offset + 8 > length:
            raise AuditError("truncated load command")
        cmd, size = struct.unpack_from("<II", data, offset)
        if size < 8 or size % 8 or offset + size > length:
            raise AuditError("malformed load command")
        if cmd in (LC_CODE_SIGNATURE, LC_DYLIB_CODE_SIGN_DRS):
            raise AuditError("Mach-O has signing load commands")
        if cmd == LC_BUILD_VERSION:
            if size < 24:
                raise AuditError("truncated device platform command")
            _, _, platform, min_os, _, ntools = struct.unpack_from("<6I", data, offset)
            if size != 24 + 8 * ntools or min_os >> 16 != 17:
                raise AuditError("unexpected target or deployment version")
            platforms.append(platform)
        if cmd in (0x21, 0x2C) and (size < 20 or struct.unpack_from("<I", data, offset + 16)[0]):
            raise AuditError("unexpected encrypted Mach-O payload")
        offset += size
    if offset != length or platforms != [2]:  # Mach-O: 2 = iOS, 7 = iOS simulator.
        raise AuditError("not exactly one iOS-device platform")


def clean_member(name):
    bare = name[:-1] if name.endswith("/") else name
    if len(name) > 1024 or unicodedata.normalize("NFC", bare) != bare:
        raise AuditError("noncanonical archive name")
    segments = bare.split("/")
    if any(not s or s in (".", "..") or s.endswith((" ", ".")) or RESERVED.match(s)
           or re.search(r"~[0-9]+(?:\.|$)", s) or any(c in '\\:<>"|?*' or unicodedata.category(c).startswith("C") for c in s)
           for s in segments):
        raise AuditError("aliased or malformed archive path")
    if bare in ("Payload", APP):
        if not name.endswith("/"):
            raise AuditError("expected archive root directory")
    elif not bare.startswith(f"{APP}/"):
        raise AuditError("archive has content outside SL.app")
    private_names = {"_codesignature", "embedded.mobileprovision", ".env", ".git", ".ds_store"}
    if any(s.casefold() in private_names or s.casefold().endswith(
            (".pem", ".pfx", ".p12", ".key", ".mobileprovision", ".slx")) for s in segments):
        raise AuditError("signing, update or private material must not be embedded")
    return tuple(segments)


def check_members(entries):
    seen = set()
    parts = {}
    files = set()
    logical_names = set()
    for name, is_directory in entries:
        if name in seen:
            raise AuditError("duplicate archive member")
        seen.add(name)
        clean = clean_member(name)
        if clean in logical_names:
            raise AuditError("duplicate logical archive member")
        logical_names.add(clean)
        for i in range(1, len(clean) + 1):
            tail = clean[:i]
            alias = tuple(unicodedata.normalize("NFC", s.casefold()) for s in tail)
            if parts.setdefault(alias, tail) != tail:
                raise AuditError("case/Unicode alias in archive paths")
        if not is_directory:
            files.add(clean)
    if any(v[:i] in files for v in parts.values() for i in range(1, len(v))):
        raise AuditError("archive file shadows a directory")
    if EXEC not in seen or PLIST not in seen:
        raise AuditError("missing SL executable or Info.plist")


def hash_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def audit_local_zip_records(path, archive, members):
    # The controlled writer emits an ordinary single-disk ZIP without extras, data
    # descriptors, hidden local entries or self-extraction/trailing bytes.
    cursor = 0
    with path.open("rb") as stream:
        for i in members:
            if i.header_offset != cursor:
                raise AuditError("unexpected missing, overlapping or hidden local ZIP entry")
            stream.seek(cursor)
            h = stream.read(30)
            if len(h) != 30:
                raise AuditError("short ZIP local record")
            sig, _, flags, method, _, _, crc, compressed, plain, name_size, extra_size = struct.unpack(
                "<4s5H3I2H", h)
            name = i.filename.encode("utf-8" if i.flag_bits & 0x800 else "cp437")
            if (sig != b"PK\x03\x04" or flags != i.flag_bits or method != i.compress_type
                    or (crc, compressed, plain) != (i.CRC, i.compress_size, i.file_size)
                    or extra_size or name_size != len(name) or stream.read(name_size) != name):
                raise AuditError("ZIP local and central records differ")
            cursor = stream.tell() + compressed
        stream.seek(-22, os.SEEK_END)
        end_offset = stream.tell()
        final = stream.read(22)
        sig, disk, central_disk, count, total, central_size, central_start, comment = struct.unpack(
            "<4s4H2IH", final)
        if (sig != b"PK\x05\x06" or disk or central_disk or comment
                or count != len(members) or total != count
                or central_start != cursor or central_start != archive.start_dir
                or central_start + central_size != end_offset):
            raise AuditError("noncanonical ZIP central directory or trailing data")


def audit_archive(path, config, build):
    if not 22 <= path.stat().st_size <= MAX_ARCHIVE_BYTES:
        raise AuditError("unexpected ZIP file length")
    with ZipFile(path) as archive:
        if archive.comment:
            raise AuditError("unexpected ZIP metadata")
        members = archive.infolist()
        if not 2 <= len(members) <= MAX_ARCHIVE_FILES or sum(i.file_size for i in members) > MAX_ARCHIVE_BYTES:
            raise AuditError("unexpected ZIP size")
        check_members((i.filename, i.is_dir()) for i in members)
        for i in members:
            mode = i.external_attr >> 16
            expected_type = stat.S_IFDIR if i.is_dir() else stat.S_IFREG
            if (i.orig_filename != i.filename or i.flag_bits & ~0x800 or i.extra or i.comment
                    or i.compress_type not in (ZIP_DEFLATED, ZIP_STORED) or i.create_system != 3
                    or stat.S_IFMT(mode) != expected_type or mode & 0o7000
                    or (not i.is_dir() and i.filename == EXEC and mode & 0o111 != 0o111)):
                raise AuditError("unexpected ZIP flags, file mode, link or extended metadata")
        audit_local_zip_records(path, archive, members)
        if archive.testzip() is not None:
            raise AuditError("ZIP entry CRC failed")
        for i in members:
            if i.is_dir():
                continue
            with archive.open(i) as stream:
                if i.filename == EXEC:
                    audit_macho(stream)
                elif stream.read(4) in MAGICS:
                    raise AuditError("unexpected nested executable in SL archive")
        i = archive.getinfo(PLIST)
        if i.file_size > 1024 * 1024:
            raise AuditError("unexpected Info.plist size")
        info, actual = content.base_info(archive.read(i))
        if actual != build or {k:v for k, v in info.items() if k.startswith("SLContent")} != config[0]:
            raise AuditError("archived build or five trust settings differ")
    return hash_file(path)


def stage_files(app):
    if app.is_symlink() or not app.is_dir() or app.name != "SL.app":
        raise AuditError("not a fresh SL.app staging input")
    paths = []
    def walk_error(exc):
        raise AuditError("unreadable staging tree") from exc
    for base, folders, files in os.walk(app, followlinks=False, onerror=walk_error):
        for name in sorted(folders + files):
            item = Path(base) / name
            mode = item.lstat()
            logical = f"{APP}/{item.relative_to(app).as_posix()}"
            if stat.S_ISDIR(mode.st_mode) and not item.is_symlink() and not getattr(item, "is_junction", lambda: False)():
                clean_member(logical + "/")
                continue
            if not stat.S_ISREG(mode.st_mode) or mode.st_nlink != 1:
                raise AuditError("nonregular file or link inside SL.app")
            clean_member(logical)
            paths.append((logical, item))
    paths.sort()
    check_members((name, False) for name, _ in paths)
    if len(paths) > MAX_ARCHIVE_FILES or sum(p.stat().st_size for _, p in paths) > MAX_ARCHIVE_BYTES:
        raise AuditError("unexpected staging size")
    return paths


def prepare_archive(built_app, output, config, build):
    # Work on a new copy. Never edits the built app, signs an app, or strips a signature.
    paths = stage_files(built_app)
    for name, file in paths:
        with file.open("rb") as stream:
            if name == EXEC:
                audit_macho(stream)
            elif stream.read(4) in MAGICS:
                raise AuditError("unexpected nested executable in SL staging")
    info = built_app / "Info.plist"
    new_info = content.merge_info(content.read_bytes(info, 1024 * 1024), config, build)
    with ZipFile(output, "x", compression=ZIP_DEFLATED, compresslevel=6, allowZip64=False) as archive:
        for name, file in paths:
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.compress_type = ZIP_DEFLATED
            entry.external_attr = (stat.S_IFREG | (0o755 if name == EXEC else 0o644)) << 16
            with archive.open(entry, "w") as target:
                if name == PLIST:
                    target.write(new_info)
                else:
                    with file.open("rb") as source:
                        shutil.copyfileobj(source, target, 1024 * 1024)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("precheck", "pack", "verify"))
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--package", type=Path, required=True)
    parser.add_argument("--package-sha", required=True)
    parser.add_argument("--build", type=int, required=True)
    parser.add_argument("--checkout", required=True)
    parser.add_argument("--openssl", default="openssl")
    parser.add_argument("--app", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--ipa", type=Path)
    parser.add_argument("--ipa-sha")
    a = parser.parse_args()
    try:
        if a.action == "precheck":
            guard_checkout(a.checkout, a.package, a.config)
        else:
            if valid_checkout(a.checkout) != subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip():
                raise AuditError("wrong checkout")
        cfg = content.read_config(a.config)
        _, release = check_first_pack(a.package, a.package_sha, cfg, a.build, a.openssl)
        receipt = {"checkout": a.checkout, "build": a.build, "package_sha256": a.package_sha,
                   "revision": release["revision"]}
        if a.action == "pack":
            if a.app is None or a.output is None or a.output.exists():
                raise AuditError("new output directory and freshly built app required")
            with TemporaryDirectory(prefix="sl-pack-", dir=a.output.parent.resolve(strict=True)) as t:
                tmp = Path(t) / IPA
                prepare_archive(a.app, tmp, cfg, a.build)
                digest = audit_archive(tmp, cfg, a.build)
                a.output.mkdir(exist_ok=False)
                with tmp.open("rb") as source, (a.output / IPA).open("xb") as target:
                    shutil.copyfileobj(source, target)
                if hash_file(a.output / IPA) != digest:
                    raise AuditError("staging/output digest mismatch")
                content.write_new(a.output / (IPA + ".sha256"), f"{digest}  {IPA}\n".encode("ascii"))
                receipt["ipa_sha256"] = digest
        elif a.action == "verify":
            if a.ipa is None or a.ipa_sha is None:
                raise AuditError("need both IPA and its approved hash")
            approved = valid_digest(a.ipa_sha)
            if hash_file(a.ipa) != approved or audit_archive(a.ipa, cfg, a.build) != approved:
                raise AuditError("IPA SHA-256 mismatch")
            receipt["ipa_sha256"] = approved
        print(json.dumps(receipt, sort_keys=True))
    except (AuditError, content.ReleaseError, BadZipFile, OSError, subprocess.SubprocessError, ValueError) as exc:
        parser.exit(1, f"release blocked: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
