"""Offline tests. All signatures use an encrypted ephemeral fake key and no service."""
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
import warnings
from zipfile import ZipFile

import sl_content_release as release


class ReleasePreflight(unittest.TestCase):
    # This passphrase protects only a generated throwaway fixture. Never use it for an actual key.
    pass_arg = "pass:SL_SYNTHETIC_LOCAL_PROBE_ONLY"
    openssl = os.environ.get("SL_TEST_OPENSSL", "openssl")
    build = 5

    @classmethod
    def setUpClass(cls):
        work = TemporaryDirectory(prefix="sl-release-fake-probe-")
        cls.addClassCleanup(work.cleanup)
        cls.temp = Path(work.name)
        cls.test_key = cls.temp / "fixture-test-only.pem"
        cls.public = cls.temp / "fixture-test-public.der"
        cls.config_file = cls.temp / "fixture-public.plist"
        cls.prepared = cls.temp / "fixture-to-sign.bin"
        cls.sig_path = cls.temp / "fixture.signature"
        cls.crypto("genpkey", "-algorithm", "ED25519", "-aes-256-cbc",
                   "-pass", cls.pass_arg, "-out", cls.test_key)
        cls.crypto("pkey", "-in", cls.test_key, "-passin", cls.pass_arg,
                   "-pubout", "-outform", "DER", "-out", cls.public)
        cls.cfg_dict = release.public_config(cls.public.read_bytes(), floor=1)
        cls.config_file.write_bytes(plistlib.dumps(cls.cfg_dict))
        cls.config = release.read_config(cls.config_file)
        cls.msg = release.MAGIC + release.canonical_data(1, cls.build, "spacious")
        cls.prepared.write_bytes(cls.msg)
        cls.crypto("pkeyutl", "-sign", "-inkey", cls.test_key, "-passin", cls.pass_arg,
                   "-rawin", "-in", cls.prepared, "-out", cls.sig_path)
        cls.sig = cls.sig_path.read_bytes()
        cls.packet = release.assemble(cls.msg, cls.sig, cls.config, cls.build, cls.openssl, initial=True)
        cls.base = {"CFBundleIdentifier": release.BUNDLE_ID, "CFBundleExecutable": "SL",
                    "CFBundleSupportedPlatforms": ["iPhoneOS"], "CFBundleVersion": str(cls.build),
                    "NSLocalNetworkUsageDescription": "preserve existing network purpose",
                    "NSCustomFixture": ["preserve", "all unrelated", "base settings"]}

    @classmethod
    def crypto(cls, *args):
        return subprocess.run([cls.openssl, *map(str, args)], check=True, capture_output=True,
                              stdin=subprocess.DEVNULL, timeout=20)

    def invoke(self, *args):
        return subprocess.run([sys.executable, "-B", str(Path(release.__file__)), "--openssl",
                               self.openssl, *map(str, args)], capture_output=True, timeout=20)

    def archive(self, name, info, extra=(), duplicate=False):
        path = self.temp / name
        with ZipFile(path, "x") as bundle:
            bundle.writestr(release.PLIST_ENTRY, info)
            if duplicate:
                with warnings.catch_warnings():
                    warnings.simplefilter("ignore", UserWarning)
                    bundle.writestr(release.PLIST_ENTRY, info)
            bundle.writestr("Payload/SL.app/SL", b"Not an executable; mock structure only")
            for entry in extra:
                bundle.writestr(entry, b"unused")
        return path

    def test_cli_prepare_and_public_config_are_exact(self):
        material = self.temp / "prepared-by-cli.bin"
        result = self.invoke("prepare", "--revision", 1, "--minimum-build", self.build,
                             "--density", "spacious", "--out", material)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(material.read_bytes(), self.msg)
        config_out = self.temp / "prepared-config-by-cli.plist"
        result = self.invoke("configure", "--public-der", self.public, "--floor", 1, "--out", config_out)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(release.read_config(config_out), self.config)

    def test_offline_cli_first_pack_and_exact_receipt(self):
        out = self.temp / "sample.TEST.slx"
        completed = self.invoke("assemble", "--initial", "--prepared", self.prepared,
                                "--signature", self.sig_path, "--config", self.config_file,
                                "--build", self.build, "--out", out)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(out.read_bytes(), self.packet)
        self.assertIn(hashlib.sha256(self.packet).hexdigest().encode(), completed.stdout)
        verify = self.invoke("verify-package", "--config", self.config_file, "--package",
                             out, "--build", self.build)
        self.assertEqual(verify.returncode, 0, verify.stderr)
        self.assertIn(b"package verified 1 spacious", verify.stdout)

    def test_tamper_signature_message_truncation_and_extra_data(self):
        corrupt = bytearray(self.packet)
        corrupt[-2] ^= 1
        invalid = [corrupt, self.packet[:70], self.packet + b"\n",
                   self.packet[:6] + bytes(64) + self.packet[70:]]
        for sample in invalid:
            with self.subTest(sample=len(sample)), self.assertRaises(release.ReleaseError):
                release.verify_envelope(bytes(sample), self.config, self.build, self.openssl)

    def test_signed_payload_version_and_density_bounds(self):
        for rev, min_build, density in [(0, 5, "standard"), (1, 4, "spacious"),
                                         (1, True, "spacious"), (1, 5, "custom")]:
            with self.subTest(rev=rev, min_build=min_build, density=density), self.assertRaises(release.ReleaseError):
                release.canonical_data(rev, min_build, density)
        higher_floor = (self.config[0], self.config[1], 2)
        with self.assertRaisesRegex(release.ReleaseError, "incompatible"):
            release.verify_envelope(self.packet, higher_floor, self.build, self.openssl)
        with self.assertRaisesRegex(release.ReleaseError, "first release"):
            release.assemble(self.msg, self.sig, self.config, self.build + 1, self.openssl, initial=True)

    def test_correctly_signed_but_unknown_or_duplicate_fields_rejected(self):
        for index, suffix in enumerate([b',"foreign":1}', b',"density":"spacious"}']):
            path = self.temp / f"t-invalid-{index}.bin"
            sig = self.temp / f"t-invalid-{index}.sig"
            msg = self.msg[:-1] + suffix
            path.write_bytes(msg)
            self.crypto("pkeyutl", "-sign", "-inkey", self.test_key, "-passin", self.pass_arg,
                        "-rawin", "-in", path, "-out", sig)
            with self.assertRaisesRegex(release.ReleaseError, "payload"):
                release.assemble(msg, sig.read_bytes(), self.config, self.build, self.openssl)

    def test_refuse_rfc_fixture_zero_and_wrong_kind(self):
        for key in [release.SPKI + release.RFC_KEY, release.SPKI + bytes(32),
                    self.public.read_bytes()[:-1], b"\0" + self.public.read_bytes()[1:]]:
            with self.assertRaises(release.ReleaseError):
                release.public_config(key, 1)

    def test_invalid_or_duplicate_info_and_config_rejected(self):
        for index, changes in enumerate([{release.FLOOR: 1}, {release.PUB: "bad!"},
                                         {"SLContentGitHubRepositoryID": "42"}, {"passphrase": "NOT-A-SECRET"}]):
            path = self.temp / f"invalid-{index}.plist"
            path.write_bytes(plistlib.dumps({**self.cfg_dict, **changes}))
            with self.assertRaises(release.ReleaseError):
                release.read_config(path)
        duplicate = self.temp / "duplicate-config.plist"
        data = self.config_file.read_bytes().replace(
            b"</dict>", b"<key>SLContentMinimumRevision</key><string>1</string></dict>")
        duplicate.write_bytes(data)
        with self.assertRaisesRegex(release.ReleaseError, "duplicate"):
            release.read_config(duplicate)

    def test_unsigned_plist_copy_preserves_base_identity_and_data(self):
        content = plistlib.dumps(self.base)
        original = self.temp / "original-info.plist"
        original.write_bytes(content)
        staged = self.temp / "staged-info.plist"
        result = self.invoke("merge-unsigned-plist-copy", "--config", self.config_file,
                             "--info", original, "--build", str(self.build), "--out", staged)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(plistlib.loads(staged.read_bytes()), {**self.base, **self.cfg_dict})
        self.assertEqual(original.read_bytes(), content)
        with self.assertRaisesRegex(release.ReleaseError, "already"):
            release.merge_info(staged.read_bytes(), self.config, self.build)
        for wrong in [{**self.base, "CFBundleIdentifier": "com.something.else"},
                      {**self.base, "CFBundleSupportedPlatforms": ["iPhoneSimulator"]},
                      {**self.base, "CFBundleVersion": 5}]:
            with self.assertRaises(release.ReleaseError):
                release.merge_info(plistlib.dumps(wrong), self.config, self.build)

    def test_unsigned_zip_config_round_trip_and_invalid_drift(self):
        info = release.merge_info(plistlib.dumps(self.base), self.config, self.build)
        artifact = self.archive("test-archive.zip", info)
        self.assertEqual(release.verify_ipa(artifact, self.config, self.packet, self.build,
                                            self.openssl)["revision"], 1)
        package = self.temp / "test-for-zip.TEST.slx"
        package.write_bytes(self.packet)
        cli = self.invoke("verify-ipa-config", "--config", self.config_file,
                          "--package", package, "--build", self.build, "--ipa", artifact)
        self.assertEqual(cli.returncode, 0, cli.stderr)
        self.assertIn(b"package verified 1 spacious", cli.stdout)
        wrong = plistlib.loads(info)
        wrong[release.FLOOR] = "2"
        malformed = self.archive("test-mismatched.zip", plistlib.dumps(wrong))
        with self.assertRaisesRegex(release.ReleaseError, "differ"):
            release.verify_ipa(malformed, self.config, self.packet, self.build, self.openssl)
        with self.assertRaisesRegex(release.ReleaseError, "differ"):
            release.verify_ipa(artifact, self.config, self.packet, self.build+1, self.openssl)

    def test_pre_signing_archive_guard_and_missing_duplicate(self):
        info = release.merge_info(plistlib.dumps(self.base), self.config, self.build)
        for i, entry in enumerate(["Payload/SL.app/_CodeSignature/CodeResources",
                                    "Payload/SL.app/embedded.mobileprovision"]):
            artifact = self.archive(f"test-not-unsigned-{i}.zip", info, extra=[entry])
            with self.assertRaisesRegex(release.ReleaseError, "pre-signing"):
                release.verify_ipa(artifact, self.config, self.packet, self.build, self.openssl)
        dup = self.archive("test-duplicate.zip", info, duplicate=True)
        with self.assertRaisesRegex(release.ReleaseError, "duplicate"):
            release.verify_ipa(dup, self.config, self.packet, self.build, self.openssl)

    def test_verified_release_tool_never_overwrites_or_creates_bad_pack(self):
        existing = self.temp / "previous-pack.dat"
        existing.write_bytes(b"last version")
        t = self.invoke("prepare", "--revision", 1, "--minimum-build", self.build,
                        "--density", "spacious", "--out", existing)
        self.assertNotEqual(t.returncode, 0)
        self.assertEqual(existing.read_bytes(), b"last version")
        wrong_sig = self.temp / "incorrect.signature"
        wrong_sig.write_bytes(bytes(64))
        nonexistent = self.temp / "must-not-exist.dat"
        failed = self.invoke("assemble", "--initial", "--prepared", self.prepared,
                             "--signature", wrong_sig, "--config", self.config_file,
                             "--build", self.build, "--out", nonexistent)
        self.assertNotEqual(failed.returncode, 0)
        self.assertFalse(nonexistent.exists())

    def test_production_swift_uses_same_configuration_names(self):
        source = Path("App/ExperienceContentGitHub.swift").read_text(encoding="utf-8")
        for name in self.cfg_dict:
            self.assertIn(f'forInfoDictionaryKey: "{name}"', source)
        self.assertIn("ExperienceUpdates/latest.slx?ref=main", source)
        self.assertIn(self.cfg_dict[release.PUB], plistlib.dumps(self.cfg_dict).decode())
        plist_build = Path("project.yml").read_text(encoding="utf-8")
        self.assertNotIn("SLContentGitHubClientID:", plist_build)
        self.assertNotIn("SLContentSigningPublicKey:", plist_build)
