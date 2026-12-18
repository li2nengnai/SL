import hashlib
import os
from pathlib import Path
import stat
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import zipfile

import sl_xcodegen_upstream as picker


class XcodeGenArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.zip = self.root / "tool.zip"
        self.out = self.root / "stage"

    def make(self, extra=(), omit=()):
        with zipfile.ZipFile(self.zip, "w", zipfile.ZIP_DEFLATED) as z:
            for name in sorted(picker.REQUIRED - set(omit)):
                z.writestr(name, b"nonempty fixture")
            z.writestr("xcodegen/install.sh", b"never run nor expand")
            for path, mode, data in extra:
                entry = zipfile.ZipInfo(path)
                entry.create_system = 3
                entry.external_attr = mode << 16
                z.writestr(entry, data)
        blob = self.zip.read_bytes()
        return {"PIN_SIZE": len(blob), "PIN_SHA": hashlib.sha256(blob).hexdigest()}

    def assert_refusal(self, message, pins):
        with patch.multiple(picker, **pins), self.assertRaisesRegex(ValueError, message):
            picker.stage(self.zip, self.out)
        self.assertFalse(self.out.exists())

    def test_valid_stage_preserves_presets_without_installing(self):
        pins = self.make()
        with patch.multiple(picker, **pins):
            binary = picker.stage(self.zip, self.out)
            self.assertEqual(binary.read_bytes(), b"nonempty fixture")
            self.assertTrue(binary.lstat().st_mode & stat.S_IXUSR)
            self.assertFalse((self.out / "xcodegen/install.sh").exists())
            for name in picker.REQUIRED:
                self.assertTrue((self.out / name).is_file(), name)
            with self.assertRaises(FileExistsError):
                picker.stage(self.zip, self.out)

    def test_same_length_modified_bytes(self):
        pins = self.make()
        mutated = bytearray(self.zip.read_bytes())
        mutated[5] ^= 1
        self.zip.write_bytes(mutated)
        self.assert_refusal("SHA256 mismatch", pins)

    def test_wrong_input_size(self):
        pins = self.make()
        pins["PIN_SIZE"] += 1
        self.assert_refusal("size/type mismatch", pins)

    def test_traversal_absolute_windows_and_case_alias(self):
        for path in ("xcodegen/../escape", "/escape", "xcodegen\\outside",
                     "xcodegen/C:alt", picker.PRESETS + "NUL.yml", picker.BIN.upper()):
            with self.subTest(path=path):
                self.assert_refusal("unsafe or ambiguous path", self.make(((path, stat.S_IFREG | 0o600, b"x"),)))

    def test_symlink_and_unexpected_directory(self):
        bad = picker.PRESETS + "redirect.yml"
        self.assert_refusal("link", self.make(((bad, stat.S_IFLNK | 0o777, b"/etc/passwd"),)))
        self.assert_refusal("unexpected directory", self.make((("xcodegen/other/", stat.S_IFDIR | 0o700, b""),)))

    def test_missing_ios_preset(self):
        self.assert_refusal("presets are missing",
                            self.make(omit=(picker.PRESETS + "Platforms/iOS.yml",)))

    def test_bounded_unpack(self):
        pins = self.make()
        with patch.object(picker, "MAX_UNPACKED", 30):
            self.assert_refusal("archive exceeds bounds", pins)

    @unittest.skipUnless(os.environ.get("SL_TEST_XCODEGEN_AUTHOR_ZIP"), "optional official-byte fixture")
    def test_real_author_zip(self):
        binary = picker.stage(Path(os.environ["SL_TEST_XCODEGEN_AUTHOR_ZIP"]), self.out)
        self.assertIn(binary.read_bytes()[:4], (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"))
        self.assertTrue((self.out / (picker.PRESETS + "Platforms/iOS.yml")).is_file())


if __name__ == "__main__":
    unittest.main()
