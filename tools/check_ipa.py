"""Verify a downloaded private SL build before sideloading."""
import hashlib
import json
import plistlib
from pathlib import Path
import struct
import sys
from zipfile import ZipFile

ipa = Path(sys.argv[1])
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
assert digest == Path(str(ipa)+".sha256").read_text().split()[0]
base = "Payload/SL.app/"
with ZipFile(ipa) as bundle:
    names = set(bundle.namelist())
    def data(name):
        return bundle.read(base + name)

    assert bundle.testzip() is None
    info = plistlib.loads(data("Info.plist"))
    assert info["CFBundleIdentifier"] == "com.li2nengnai.sl"
    assert info["CFBundleDisplayName"] == "SL"
    assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert info["CFBundleExecutable"] == "SL"
    assert info["UIDeviceFamily"] == [1]
    orientations = info.get("UISupportedInterfaceOrientations~iphone", info.get("UISupportedInterfaceOrientations", []))
    assert {"UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"} <= set(orientations), orientations
    assert info["MinimumOSVersion"].startswith("17.")
    assert info.get("NSAppTransportSecurity") == {
        "NSExceptionDomains": {
            "100.64.0.0/10": {"NSExceptionAllowsInsecureHTTPLoads": True},
        },
    }, "IPA must allow app-pinned TLS only for the Tailscale address range"
    assert struct.unpack("<II",data("SL")[:8]) == (0xfeedfacf,0x100000c)
    binary = data("SL")
    for marker in (b"SL_CHECK_PATH", b"SL_CHECK_SHEET", b"SL_CHECK_WIDGET", b"SL_CHECK_REMOTE_DEMO", b"SL_VALIDATE"):
        assert marker not in binary, f"Release IPA must not contain simulator hook {marker!r}"
    assert not any("/dist/" in name or name.endswith((".tsx",".html","index.css")) for name in names)
    assert base+"embedded.mobileprovision" not in names
    assert base+"_CodeSignature/CodeResources" not in names
    assert data("Cloud.mp4") == Path("Media/Cloud.mp4").read_bytes()
    assert data("Still.jpg") == Path("Media/Still.jpg").read_bytes()
    assert data("Assets.car") and data("Math/katex.min.js")
    assert b"evaluateAnswer" in data("Grading.js")
    db = json.loads(data("Study.json"))
    counts = [len(db[key]) for key in ["subjects","questions","flashcards","notes"]]
    assert counts == [4,350,216,87]
    print("Native iPhoneOS arm64, unsigned",info["CFBundleShortVersionString"],info["CFBundleVersion"],counts)
print("Verified",ipa,ipa.stat().st_size,"bytes",digest)
