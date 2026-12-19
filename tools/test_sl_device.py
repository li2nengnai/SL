"""No network, personal files, resident service or real signing identity required."""
import hashlib
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

import sl_device as device


class DeviceTests(unittest.TestCase):
    def test_only_pinned_online_phone_on_own_account(self):
        ios = dict(OS="iOS", ID="phone", UserID=1, Online=True, TailscaleIPs=["100.64.0.2"])
        state = dict(Self=dict(UserID=1, Online=True), BackendState="Running", Peer={"one": ios})
        pin = hashlib.sha256(b"phone").hexdigest()
        self.assertEqual(device.phone_address(state, pin), "100.64.0.2")
        for change in [dict(ID="other"), dict(Online=False), dict(UserID=2), dict(Expired=True)]:
            state["Peer"]["one"] = {**ios, **change}
            with self.assertRaises(device.Notice):
                device.phone_address(state, pin)
            if change == dict(Online=False):
                self.assertEqual(device.phone_address(state, pin, require_online=False), "100.64.0.2")
            else:
                with self.assertRaises(device.Notice):
                    device.phone_address(state, pin, require_online=False)

    def test_private_zip_and_standalone_file(self):
        with TemporaryDirectory() as temp:
            ipa = Path(temp) / device.strict.IPA
            data = b"fixture"
            digest = hashlib.sha256(data).hexdigest()
            ipa.write_bytes(data)
            receipt = Path(str(ipa) + ".sha256")
            receipt.write_text(digest + "  " + ipa.name, encoding="ascii")
            archive = Path(temp) / "private.zip"
            with ZipFile(archive, "w") as z:
                z.write(ipa, ipa.name)
                z.write(receipt, receipt.name)
            self.assertEqual(device.unpack(archive), (data, digest))
            self.assertEqual(device.unpack(ipa), (data, digest))
            ipa.write_bytes(data + b"changed")
            with self.assertRaises(device.Notice):
                device.unpack(ipa)
            with ZipFile(archive, "a") as z:
                z.writestr("extra.ipa", data)
            with self.assertRaises(device.Notice):
                device.unpack(archive)

    def test_latest_uses_build_number_not_file_order(self):
        with TemporaryDirectory() as temp:
            settings = dict(cache=temp, initial="fallback.ipa")
            self.assertEqual(device.latest(settings), Path("fallback.ipa"))
            for n in [10, 9]:
                (Path(temp) / f"SL-Build{n}-sample.ipa").touch()
            self.assertEqual(device.latest(settings).name, "SL-Build10-sample.ipa")


if __name__ == "__main__":
    unittest.main()
