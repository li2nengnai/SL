"""Offline defensive checks using small synthetic headers/ZIPs and one ephemeral fake key."""
import hashlib
import io
import os
from pathlib import Path
import plistlib
import stat
import struct
import subprocess
from tempfile import TemporaryDirectory
import unittest
import warnings
from zipfile import BadZipFile, ZIP_STORED, ZipFile, ZipInfo

import sl_content_release as content
import sl_private_ipa as ipa


def macho(platform=2, cpu=0x0100000C, extra=b"", minos=17 << 16):
    commands = struct.pack("<6I", 0x32, 24, platform, minos, 0, 0) + extra
    return struct.pack("<8I", 0xFEEDFACF, cpu, 0, 2, 1 + bool(extra), len(commands), 0, 0) + commands


class PrivateBuildAudit(unittest.TestCase):
    build = 5
    openssl = os.environ.get("SL_TEST_OPENSSL", "openssl")

    def setUp(self):
        scratch = TemporaryDirectory(prefix="sl-archive-fake-")
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        # Public-only placeholder for plist/Mach-O/container QA. An actual temporary
        # Ed25519 key is used separately below to exercise the first-packet gate.
        raw = hashlib.sha256(b"metadata-only mock").digest()
        c = content.public_config(content.SPKI + raw, 1)
        self.config = (c, content.SPKI + raw, 1)
        self.app = self.root / "SL.app"
        self.app.mkdir()
        self.build_info = {"CFBundleIdentifier": content.BUNDLE_ID, "CFBundleExecutable": "SL",
                           "CFBundleVersion": str(self.build), "CFBundleSupportedPlatforms": ["iPhoneOS"],
                           "UnsupportedByTest": "This is not a real app."}
        self.info_unmerged = plistlib.dumps(self.build_info)
        (self.app / "Info.plist").write_bytes(self.info_unmerged)
        (self.app / "SL").write_bytes(macho())
        (self.app / "Note.txt").write_bytes(b"temporary data\n")

    def assert_macho_bad(self, data):
        with self.assertRaises(ipa.AuditError):
            ipa.audit_macho(io.BytesIO(data))

    def zip_fixture(self, name, added=(), exec_bytes=None):
        path = self.root / name
        info = content.merge_info(self.info_unmerged, self.config, self.build)
        entries = [(ipa.EXEC, macho() if exec_bytes is None else exec_bytes, stat.S_IFREG|0o755),
                   (ipa.PLIST, info, stat.S_IFREG|0o644)]
        entries.extend(added)
        with ZipFile(path, "x", compression=ZIP_STORED, allowZip64=False) as archive:
            for key, value, mode in entries:
                member = ZipInfo(key)
                member.filename = key  # Keep raw malformed Windows separator in the test ZIP.
                member.create_system = 3
                member.external_attr = mode << 16
                with warnings.catch_warnings():
                    warnings.simplefilter("ignore", UserWarning)
                    archive.writestr(member, value)
        return path

    def test_thin_device_macho_only(self):
        ipa.audit_macho(io.BytesIO(macho()))
        self.assert_macho_bad(macho(platform=7))
        self.assert_macho_bad(macho(cpu=0x01000007))
        self.assert_macho_bad(macho(minos=16 << 16))
        self.assert_macho_bad(bytes.fromhex("cafebabe") + macho()[4:])
        self.assert_macho_bad(macho()[:-1])

    def test_never_strip_signed_code(self):
        self.assert_macho_bad(macho(extra=struct.pack("<4I", 0x1D, 16, 32, 0)))
        self.assert_macho_bad(macho(extra=struct.pack("<4I", 0x2B, 16, 32, 0)))
        self.assert_macho_bad(macho(extra=struct.pack("<6I", 0x2C, 24, 0, 0, 1, 0)))
        self.assert_macho_bad(macho(extra=struct.pack("<4I", 0x32, 0, 0, 0)))

    def test_fresh_pack_round_trips_only_five_settings_and_preserves_source(self):
        artifact = self.root / "not-installable-metadata-only.zip"
        ipa.prepare_archive(self.app, artifact, self.config, self.build)
        result = ipa.audit_archive(artifact, self.config, self.build)
        self.assertEqual(result, hashlib.sha256(artifact.read_bytes()).hexdigest())
        self.assertEqual((self.app / "Info.plist").read_bytes(), self.info_unmerged)
        with ZipFile(artifact) as bundle:
            self.assertEqual(plistlib.loads(bundle.read(ipa.PLIST)), {**self.build_info, **self.config[0]})
        with self.assertRaisesRegex(ipa.AuditError, "build"):
            ipa.audit_archive(artifact, self.config, self.build + 1)

    def test_wrong_ipa_platform_and_nested_executable(self):
        with self.assertRaisesRegex(ipa.AuditError, "device"):
            ipa.audit_archive(self.zip_fixture("sim.zip", exec_bytes=macho(platform=7)),
                              self.config, self.build)
        nested = [(f"{ipa.APP}/extra.dylib", macho(), stat.S_IFREG|0o644)]
        with self.assertRaisesRegex(ipa.AuditError, "nested"):
            ipa.audit_archive(self.zip_fixture("nested.zip", nested), self.config, self.build)

    def test_archive_rejects_duplicates_and_aliases(self):
        regular = stat.S_IFREG|0o644
        for i, paths in enumerate([
            [ipa.PLIST],
            [f"{ipa.APP}/Folder/a", f"{ipa.APP}/folder/b"],
            [f"{ipa.APP}/é", f"{ipa.APP}/e\u0301"],
            [f"{ipa.APP}/data", f"{ipa.APP}/data/child"],
            [f"{ipa.APP}/bad./file"],
            [f"{ipa.APP}/../x"],
            [f"{ipa.APP}/folder\\file"],
            [f"{ipa.APP}/foo~1.txt"],
            [f"{ipa.APP}/NUL.txt"],
        ]):
            with self.subTest(paths=paths), self.assertRaises(ipa.AuditError):
                artifact = self.zip_fixture(f"case-{i}.zip", [(p, b"test", regular) for p in paths])
                ipa.audit_archive(artifact, self.config, self.build)
        with self.assertRaisesRegex(ipa.AuditError, "logical"):
            ipa.check_members([(ipa.EXEC, False), (ipa.PLIST, False),
                               (f"{ipa.APP}/a", False), (f"{ipa.APP}/a/", True)])

    def test_archive_rejects_link_signing_and_private_material(self):
        for i, pmod in enumerate([
            (f"{ipa.APP}/link", stat.S_IFLNK|0o777),
            (f"{ipa.APP}/embedded.mobileprovision", stat.S_IFREG|0o644),
            (f"{ipa.APP}/_CodeSignature/CodeResources", stat.S_IFREG|0o644),
            (f"{ipa.APP}/private.pem", stat.S_IFREG|0o644),
            (f"{ipa.APP}/unexpected.slx", stat.S_IFREG|0o644),
        ]):
            path, mode = pmod
            with self.subTest(path=path), self.assertRaises(ipa.AuditError):
                artifact = self.zip_fixture(f"disallowed-{i}.zip", [(path, b"fake-only", mode)])
                ipa.audit_archive(artifact, self.config, self.build)
        (self.app / "_CodeSignature").mkdir()
        with self.assertRaisesRegex(ipa.AuditError, "must not be embedded"):
            ipa.prepare_archive(self.app, self.root / "must-not-exist.zip", self.config, self.build)

    def test_archive_crc_rejects_corruption_and_local_name_drift(self):
        data = b"unique synthetic payload for CRC"
        info = [(f"{ipa.APP}/fixed123.txt", data, stat.S_IFREG|0o644)]
        clean = self.zip_fixture("clean.zip", info)
        original = clean.read_bytes()
        self.assertEqual(original.count(data), 1)
        changed = self.root / "changed.zip"
        changed.write_bytes(original.replace(data, b"X" + data[1:]))
        with self.assertRaisesRegex(ipa.AuditError, "CRC"):
            ipa.audit_archive(changed, self.config, self.build)
        hidden = self.root / "different-local-name.zip"
        hidden.write_bytes(original.replace(b"fixed123.txt", b"other123.txt", 1))
        with self.assertRaisesRegex(ipa.AuditError, "local and central"):
            ipa.audit_archive(hidden, self.config, self.build)
        trailing = self.root / "trailing.zip"
        trailing.write_bytes(original + b"unexpected")
        with self.assertRaisesRegex(ipa.AuditError, "central directory"):
            ipa.audit_archive(trailing, self.config, self.build)
        extra = self.root / "extra.zip"
        # Even formally valid extended metadata is not expected from the controlled writer.
        with ZipFile(extra, "x") as bundle:
            with ZipFile(clean) as original_zip:
                for z in original_zip.infolist():
                    blob = original_zip.read(z)
                    if z.filename.endswith("fixed123.txt"):
                        z.extra = bytes.fromhex("55540000")
                    bundle.writestr(z, blob)
        with self.assertRaisesRegex(ipa.AuditError, "metadata"):
            ipa.audit_archive(extra, self.config, self.build)

    def test_first_package_checks_actual_original_sha_signature_and_exact_build(self):
        def ssl(*a):
            return subprocess.run([self.openssl, *map(str, a)], timeout=20,
                                  stdin=subprocess.DEVNULL, check=True, capture_output=True)
        key = self.root / "ephemeral-fake.pem"
        public = self.root / "fake-public.der"
        sign_file = self.root / "fake-data.bin"
        sig_file = self.root / "fake-data.sig"
        package = self.root / "code-not-a-package.fixture"
        ssl("genpkey", "-algorithm", "ED25519", "-aes-256-cbc",
            "-pass", "pass:LOCAL_TEST_ONLY", "-out", key)
        ssl("pkey", "-in", key, "-passin", "pass:LOCAL_TEST_ONLY", "-pubout",
            "-outform", "DER", "-out", public)
        der = public.read_bytes()
        cfg = (content.public_config(der, 1), der, 1)
        msg = content.MAGIC + content.canonical_data(1, self.build, "spacious")
        sign_file.write_bytes(msg)
        ssl("pkeyutl", "-sign", "-inkey", key, "-passin", "pass:LOCAL_TEST_ONLY", "-rawin",
            "-in", sign_file, "-out", sig_file)
        data = content.MAGIC + sig_file.read_bytes() + msg[len(content.MAGIC):]
        package.write_bytes(data)
        sha = hashlib.sha256(data).hexdigest()
        self.assertEqual(ipa.check_first_pack(package, sha, cfg, self.build, self.openssl)[0], data)
        with self.assertRaisesRegex(ipa.AuditError, "SHA-256"):
            ipa.check_first_pack(package, "0"*64, cfg, self.build, self.openssl)
        with self.assertRaisesRegex(ipa.AuditError, "build"):
            ipa.check_first_pack(package, sha, cfg, self.build + 1, self.openssl)
        data = data[:-1] + b"]"
        package.write_bytes(data)
        with self.assertRaisesRegex(content.ReleaseError, "signature"):
            ipa.check_first_pack(package, hashlib.sha256(data).hexdigest(), cfg, self.build, self.openssl)

    def test_actual_git_checkout_guard_accepts_only_approved_clean_revision(self):
        repo = self.root / "fixture-repo"
        repo.mkdir()
        previous = Path.cwd()
        os.chdir(repo)
        try:
            def git(*a):
                return subprocess.check_output(
                    ["git", "-c", "user.name=SL local fixture", "-c", "user.email=fixture@example.invalid",
                     "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", *a],
                    stderr=subprocess.DEVNULL, text=True).strip()
            git("init", "-q")
            pkg = Path("mock-signed.dat")
            cfg = Path("mock-config.plist")
            pkg.write_bytes(b"tracking-only synthetic fixture")
            cfg.write_bytes(b"tracking-only configuration")
            git("add", "--", str(pkg), str(cfg))
            git("commit", "-qm", "Synthetic local checkout test")
            head = git("rev-parse", "HEAD")
            self.assertEqual(ipa.guard_checkout(head, pkg, cfg), head)
            with self.assertRaisesRegex(ipa.AuditError, "approved"):
                ipa.guard_checkout("0"*40, pkg, cfg)
            cfg.write_bytes(b"after-checkout drift")
            with self.assertRaisesRegex(ipa.AuditError, "differs"):
                ipa.guard_checkout(head, pkg, cfg)
        finally:
            os.chdir(previous)

    def test_no_zip_output_if_fresh_macho_is_already_signed(self):
        data = macho(extra=struct.pack("<4I", 0x1D, 16, 0, 0))
        (self.app / "SL").write_bytes(data)
        target = self.root / "must-not-exist.zip"
        with self.assertRaisesRegex(ipa.AuditError, "signing"):
            ipa.prepare_archive(self.app, target, self.config, self.build)
        self.assertFalse(target.exists())
        self.assertEqual((self.app / "SL").read_bytes(), data)
