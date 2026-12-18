"""Synthetic same-public-key upgrade proof; never reads a production key or feed."""
import hashlib
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from cryptography.hazmat.primitives.asymmetric import ed25519
from cryptography.hazmat.primitives import serialization
import sl_content_release as content
import sl_private_ipa as ipa

class IsolatedBuildSixBootstrap(unittest.TestCase):
    def test_same_signer_keeps_old_feed_and_uses_separate_bootstrap(self):
        key=ed25519.Ed25519PrivateKey.generate()
        der=key.public_key().public_bytes(serialization.Encoding.DER,serialization.PublicFormat.SubjectPublicKeyInfo)
        config=(content.public_config(der,1),der,1)
        ssl=os.environ.get("SL_TEST_OPENSSL","openssl")
        def pack(build):
            body=content.canonical_data(1,build,"spacious")
            return content.MAGIC+key.sign(content.MAGIC+body)+body
        with TemporaryDirectory(prefix="sl-build-six-fake-") as temp:
            root=Path(temp)
            minimum_five=pack(5)
            old=root/"unchanged-latest.slx"
            old.write_bytes(minimum_five)
            separate=root/"bridge-bootstrap-build6.slx"
            minimum_six=pack(6)
            separate.write_bytes(minimum_six)
            sha=lambda data:hashlib.sha256(data).hexdigest()
            self.assertEqual(content.verify_envelope(minimum_five,config,5,ssl)["minimumBuild"],5)
            self.assertEqual(content.verify_envelope(minimum_five,config,6,ssl)["minimumBuild"],5)
            self.assertEqual(ipa.check_first_pack(old,sha(minimum_five),config,5,ssl)[0],minimum_five)
            with self.assertRaisesRegex(ipa.AuditError,"build"):
                ipa.check_first_pack(old,sha(minimum_five),config,6,ssl)
            self.assertEqual(ipa.check_first_pack(separate,sha(minimum_six),config,6,ssl)[0],minimum_six)
            with self.assertRaises(content.ReleaseError):
                content.verify_envelope(minimum_six,config,5,ssl)
            self.assertEqual(old.read_bytes(),minimum_five)

if __name__=="__main__": unittest.main()