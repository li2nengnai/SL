"""Focused Build 8 archive checks with synthetic signed input and fake arm64 metadata only."""
from pathlib import Path
import os
import plistlib
import stat
import struct
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile, ZipInfo

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ed25519
import sl_bridge_build7_compat as legacy
import sl_bridge_build8_focus as focus
import sl_content_release as content
import sl_private_ipa as strict
from test_sl_private_ipa import macho


class FocusArchive(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory(prefix="sl-b8-fixtures-")
        self.addCleanup(tmp.cleanup)
        self.d = Path(tmp.name)
        key = ed25519.Ed25519PrivateKey.generate()
        pub = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
        request = content.canonical_data(1, 5, "spacious")
        self.packet = content.MAGIC + key.sign(content.MAGIC + request) + request
        self.config = self.d / "SLContent.plist"
        self.source = self.d / "old.slx"
        self.config.write_bytes(plistlib.dumps(content.public_config(pub, 1)))
        self.source.write_bytes(self.packet)
        self.pins = legacy.Pins(legacy.sha(self.packet), legacy.sha(self.config.read_bytes()), legacy.sha(pub))
        self.openssl = os.environ.get("SL_TEST_OPENSSL", "openssl")
        self.trust, _ = focus.checked_source(self.source, self.config, self.openssl, self.pins)
        self.app = self.d / "SL.app"
        self.extension = self.app / "PlugIns" / "SLFocusWidget.appex"
        self.extension.mkdir(parents=True)
        self.host_plist = {"CFBundleIdentifier":content.BUNDLE_ID, "CFBundleExecutable":"SL",
                           "CFBundleVersion":"8", "CFBundleSupportedPlatforms":["iPhoneOS"],
                           "CFBundleShortVersionString":"1.0.0", "NSSupportsLiveActivities":True}
        self.widget_plist = {"CFBundleIdentifier":content.BUNDLE_ID+".focus", "CFBundleExecutable":"SLFocusWidget",
                             "CFBundleVersion":"8", "CFBundleSupportedPlatforms":["iPhoneOS"],
                             "CFBundleShortVersionString":"1.0.0","MinimumOSVersion":"17.0","CFBundlePackageType":"XPC!",
                             "NSExtension":{"NSExtensionPointIdentifier":"com.apple.widgetkit-extension"}}
        self.set_plists()
        (self.app / "SL").write_bytes(macho())
        (self.extension / "SLFocusWidget").write_bytes(macho())

    def set_plists(self):
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.host_plist))
        (self.extension / "Info.plist").write_bytes(plistlib.dumps(self.widget_plist))

    def archive(self):
        out = self.d / "checked.ipa"
        focus.build_archive(self.app, out, self.trust)
        return out

    def test_exact_two_unsigned_executables_keep_original_feed_and_signing_config(self):
        a = self.archive()
        digest = focus.verified(a, self.trust, self.packet, self.openssl)
        self.assertEqual(focus.verified(a, self.trust, self.packet, self.openssl, digest), digest)
        self.assertEqual(self.source.read_bytes(), self.packet)
        self.assertEqual((self.app/"Info.plist").read_bytes(), plistlib.dumps(self.host_plist))
        with ZipFile(a) as z:
            executables = {x.filename for x in z.infolist() if x.external_attr >> 16 & 0o111}
            self.assertEqual(executables, focus.EXECUTABLES)
        with self.assertRaisesRegex(strict.AuditError, "nested executable"):
            strict.audit_archive(a, self.trust, 8)
        with self.assertRaisesRegex(strict.AuditError, "hash"):
            focus.verified(a, self.trust, self.packet, self.openssl, "0"*64)

    def test_no_new_or_modified_first_pack_or_configuration(self):
        self.source.write_bytes(self.packet[:-1]+b"x")
        with self.assertRaisesRegex(strict.AuditError, "SHA-256"):
            focus.checked_source(self.source, self.config, self.openssl, self.pins)
        self.source.write_bytes(self.packet)
        self.config.write_bytes(self.config.read_bytes()+b"\n")
        with self.assertRaisesRegex(strict.AuditError, "configuration"):
            focus.checked_source(self.source, self.config, self.openssl, self.pins)

    def test_transfer_checks_both_build_numbers_without_changing_build8_gate(self):
        host = content.merge_info(plistlib.dumps({**self.host_plist, "CFBundleVersion": "9"}), self.trust, 9)
        widget = plistlib.dumps({**self.widget_plist, "CFBundleVersion": "9"})
        focus.bundle_plists(host, widget, self.trust, 9)
        with self.assertRaises(strict.AuditError):
            focus.bundle_plists(host, widget, self.trust)
        with self.assertRaises(strict.AuditError):
            focus.bundle_plists(host, plistlib.dumps(self.widget_plist), self.trust, 9)
        self.host_plist["CFBundleVersion"] = self.widget_plist["CFBundleVersion"] = "9"
        self.set_plists()
        path = self.d / "next.ipa"
        focus.build_archive(self.app, path, self.trust, build=9)
        digest = focus.verified(path, self.trust, self.packet, self.openssl, build=9)
        self.assertEqual(digest, strict.hash_file(path))
        with self.assertRaises(strict.AuditError):
            focus.verified(path, self.trust, self.packet, self.openssl)

    def test_bad_app_build_and_live_flag(self):
        self.host_plist["CFBundleVersion"] = "7"
        self.set_plists()
        with self.assertRaisesRegex(content.ReleaseError, "build"):
            self.archive()
        self.host_plist["CFBundleVersion"] = "8"
        self.host_plist["NSSupportsLiveActivities"] = False
        self.set_plists()
        with self.assertRaisesRegex(strict.AuditError, "Live Activities"):
            self.archive()

    def test_widget_missing_or_wrong_identity_or_extension_kind(self):
        for prop, bad in {"CFBundleVersion":"7","CFBundleIdentifier":content.BUNDLE_ID+".extra",
                          "NSExtension":{"NSExtensionPointIdentifier":"com.apple.share-services"}}.items():
            with self.subTest(prop=prop):
                old = self.widget_plist[prop]
                self.widget_plist[prop] = bad
                self.set_plists()
                with self.assertRaisesRegex(strict.AuditError, "Widget identity"):
                    self.archive()
                self.widget_plist[prop] = old
        self.set_plists()
        (self.extension/"SLFocusWidget").unlink()
        with self.assertRaisesRegex(strict.AuditError, "required"):
            self.archive()

    def test_wrong_platform_signature_or_additional_executable(self):
        path = self.extension/"SLFocusWidget"
        for raw, error in ((macho(platform=7), "platform"), (macho(extra=struct.pack('<IIII', 0x1d, 16, 0, 0)), "signing")):
            with self.subTest(error=error):
                path.write_bytes(raw)
                with self.assertRaisesRegex(strict.AuditError,error):
                    self.archive()
        path.write_bytes(macho())
        (self.app/"other").write_bytes(macho())
        with self.assertRaisesRegex(strict.AuditError, "nested executable"):
            self.archive()

    def test_unapproved_plugin_and_forged_zip_rejected(self):
        extra = self.app/"PlugIns"/"NotApproved.appex"
        extra.mkdir()
        (extra/"Info.plist").write_bytes(b"not approved")
        with self.assertRaisesRegex(strict.AuditError, "PlugIns"):
            self.archive()
        (extra/"Info.plist").unlink()
        extra.rmdir()
        a = self.archive()
        forged = self.d/"forged.ipa"
        with ZipFile(a) as old, ZipFile(forged,"x") as new:
            for info in old.infolist():
                old_bytes = old.read(info)
                if info.filename == focus.WIDGET_EXEC:
                    info.external_attr = (stat.S_IFLNK | 0o777) << 16
                new.writestr(info,old_bytes)
        with self.assertRaisesRegex(strict.AuditError, "ZIP flags"):
            focus.audit(forged,self.trust)


if __name__ == "__main__":
    unittest.main()
