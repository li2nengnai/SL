"""Run the exact separate local Build 6 shell gate with fake public-only release inputs."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import unittest
from tempfile import TemporaryDirectory
from cryptography.hazmat.primitives.asymmetric import ed25519
from cryptography.hazmat.primitives import serialization
import plistlib
import sl_content_release as content

class LocalSLBuildSixGate(unittest.TestCase):
    def test_preflight_with_dedicated_tracked_package_and_no_ipa(self):
        tools=Path(__file__).resolve().parent
        key=ed25519.Ed25519PrivateKey.generate()
        der=key.public_key().public_bytes(serialization.Encoding.DER,serialization.PublicFormat.SubjectPublicKeyInfo)
        pack=Path("Release/BridgeBootstrap.build6.slx")
        cfg=Path("Release/SLContent.plist")
        old=Path("ExperienceUpdates/latest.slx")
        def signed(minimum):
            p=content.canonical_data(1,minimum,"spacious")
            return content.MAGIC+key.sign(content.MAGIC+p)+p
        with TemporaryDirectory(prefix="sl-build6-script-fake-") as stage:
            root=Path(stage)
            (root/"tools").mkdir()
            (root/"Release").mkdir()
            (root/"ExperienceUpdates").mkdir()
            for file in ("build_sl_private_bridge_local.sh","sl_private_ipa.py","sl_content_release.py"):
                shutil.copyfile(tools/file,root/"tools"/file)
            (root/pack).write_bytes(signed(6))
            (root/old).write_bytes(signed(5))
            (root/cfg).write_bytes(plistlib.dumps(content.public_config(der,1)))
            env=dict(os.environ,GIT_CONFIG_NOSYSTEM="1",GIT_CONFIG_GLOBAL="/dev/null",GIT_ALLOW_PROTOCOL="file")
            for k in ("GITHUB_ACTIONS","CI"):
                env.pop(k,None)
            def git(*args):
                return subprocess.run(["git","-c","core.hooksPath=/dev/null","-c","user.name=SL fixture","-c","user.email=fixture@example.invalid","-c","commit.gpgsign=false",*args],
                                      capture_output=True,text=True,check=True,cwd=root,env=env).stdout.strip()
            git("init","-q","-b","release/sl-private-bridge-build6-fixture")
            git("add","--",".")
            git("commit","-qm","only synthetic fixture")
            commit=git("rev-parse","HEAD")
            digest=lambda p:hashlib.sha256((root/p).read_bytes()).hexdigest()
            ssl=shutil.which("openssl")
            self.assertIsNotNone(ssl)
            command=["bash","tools/build_sl_private_bridge_local.sh","preflight",commit,pack.as_posix(),digest(pack),digest(cfg),ssl]
            def test_command(args, override=None):
                return subprocess.run(args,cwd=root,env=override or env,capture_output=True,text=True,timeout=20)
            good=test_command(command)
            self.assertEqual(good.returncode,0,good.stderr+good.stdout)
            self.assertIn("SL_PRIVATE_BRIDGE_BUILD6_PREFLIGHT_PASS",good.stdout)
            for i,bad in ((3,"0"*40),(4,old.as_posix()),(5,"0"*64),(6,"0"*64)):
                altered=list(command); altered[i]=bad
                self.assertNotEqual(test_command(altered).returncode,0)
            ci=dict(env,CI="true")
            self.assertNotEqual(test_command(command,ci).returncode,0)
            dirty=root/"local-drift.fixture"; dirty.write_text("dirty")
            self.assertNotEqual(test_command(command).returncode,0)
            dirty.unlink()
            self.assertEqual(git("status","--porcelain=v1"),"")
            self.assertEqual((root/old).read_bytes(),signed(5))
            self.assertFalse(list(root.rglob("*.ipa")))

if __name__=="__main__": unittest.main()
