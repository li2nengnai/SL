"""Isolated Build 7 exact legacy-source bridge tests; no user's signing key."""
import os
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from cryptography.hazmat.primitives.asymmetric import ed25519
from cryptography.hazmat.primitives import serialization
import sl_content_release as content
import sl_private_ipa as strict
import sl_bridge_build7_compat as compat
from test_sl_private_ipa import macho

class ExactCompatibility(unittest.TestCase):
    def test_narrow_legacy_first_packet_and_actual_build7_archive_invariants(self):
        key=ed25519.Ed25519PrivateKey.generate()
        pub=key.public_key().public_bytes(serialization.Encoding.DER,serialization.PublicFormat.SubjectPublicKeyInfo)
        ssl=os.environ.get("SL_TEST_OPENSSL","openssl")
        def pack(build=5,density="spacious",revision=1):
            b=content.canonical_data(revision,build,density)
            return content.MAGIC+key.sign(content.MAGIC+b)+b
        with TemporaryDirectory(prefix="sl-build7-compat-test-") as tmp:
            d=Path(tmp);cfg=d/"SLContent.plist";source=d/"approved-source.slx"
            cfg.write_bytes(plistlib.dumps(content.public_config(pub,1)))
            original=pack()
            source.write_bytes(original)
            pins=compat.Pins(compat.sha(original),compat.sha(cfg.read_bytes()),compat.sha(pub))
            trust,data=compat.checked_fixed_source(source,cfg,ssl,pins)
            self.assertEqual(data,original)
            with self.assertRaisesRegex(strict.AuditError,"build"):
                strict.check_first_pack(source,pins.package,trust,7,ssl)
            # Source changes that are otherwise signed and runtime-compatible still fail the transitively fixed policy.
            for bad in (pack(build=6),pack(density="standard"),pack(revision=2)):
                source.write_bytes(bad)
                with self.assertRaisesRegex(strict.AuditError,"SHA-256"):
                    compat.checked_fixed_source(source,cfg,ssl,pins)
            source.write_bytes(original)
            staged=d/"SL.app";staged.mkdir()
            info=staged/"Info.plist"
            def native(build):
                return plistlib.dumps({"CFBundleIdentifier":content.BUNDLE_ID,"CFBundleExecutable":"SL",
                                       "CFBundleVersion":str(build),"CFBundleSupportedPlatforms":["iPhoneOS"]})
            (staged/"SL").write_bytes(macho())
            info.write_bytes(native(5))
            with self.assertRaisesRegex(content.ReleaseError,"build"):
                strict.prepare_archive(staged,d/"must-not-exist.ipa",trust,7)
            info.write_bytes(native(6))
            with self.assertRaisesRegex(content.ReleaseError,"build"):
                strict.prepare_archive(staged,d/"also-must-not-exist.ipa",trust,7)
            info.write_bytes(native(7))
            archive=d/"metadata-testing-only.ipa"
            self.assertEqual(content.verify_envelope(original,trust,6,ssl),compat.EXPECTED_RELEASE)
            self.assertEqual(content.verify_envelope(original,trust,7,ssl),compat.EXPECTED_RELEASE)
            strict.prepare_archive(staged,archive,trust,7)
            digest=compat.verify_build_seven(archive,trust,data,ssl)
            self.assertEqual(compat.verify_build_seven(archive,trust,data,ssl,digest),digest)
            with self.assertRaisesRegex(strict.AuditError,"hash"):
                compat.verify_build_seven(archive,trust,data,ssl,"0"*64)
            with self.assertRaisesRegex(strict.AuditError,"build"):
                strict.audit_archive(archive,trust,5)
            self.assertEqual(info.read_bytes(),native(7))
            self.assertEqual(source.read_bytes(),original)
if __name__=="__main__":unittest.main()
