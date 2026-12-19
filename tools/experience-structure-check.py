"""Windows source-structure check only: not a Swift build or native UI test."""
from __future__ import annotations
import hashlib
from pathlib import Path
import re
import subprocess

import yaml

root = Path(__file__).resolve().parents[1]
def read(path: str) -> str:
    return (root/path).read_text(encoding="utf-8")
def git(*cmd: str) -> bytes:
    return subprocess.check_output(["git","--no-optional-locks",*cmd],cwd=root)

spec = yaml.safe_load(read("project.yml"))
assert spec["options"]["deploymentTarget"]["iOS"] == "17.0"
app, extension = (spec["targets"][k] for k in ["SL","SLFocusWidget"])
assert "Shared" in app["sources"] and "Shared" in extension["sources"]
assert app["settings"]["base"]["INFOPLIST_KEY_NSSupportsLiveActivities"] is True
assert {"target":"SLFocusWidget","embed":True} in app["dependencies"]
assert extension["type"] == "app-extension" and extension["platform"] == "iOS"
assert extension["info"]["properties"]["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
assert extension["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"] == "com.li2nengnai.sl.focus"
assert extension["info"]["properties"]["CFBundleVersion"] == "$(CURRENT_PROJECT_VERSION)"
assert extension["info"]["properties"]["CFBundleShortVersionString"] == "$(MARKETING_VERSION)"
assert "SLFocusWidget" in spec["schemes"]["SL"]["build"]["targets"]

title = read("App/Library.swift")
study = read("App/Study.swift")
blocks = study.split("@ViewBuilder private var studyContent: some View",1)[1].split("extension Color",1)[0]
tools = set(re.findall(r'\.study\("([^"]+)"',title))
assert len(tools) == 13 and tools == {"/", *re.findall(r'case "([^"]+)": [A-Z]',blocks)}
assert "default: StudyIndex()" in blocks
assert "SLComposedPage(key: SLPageKey.study(route)" in study
assert "SLComposedPage(key: SLPageKey.panel(mode)" in read("App/Panel.swift")
assert "SLComposedPage(key: SLPageKey.home(active.id)" in read("App/SL.swift")
details = {
 "App/Cards.swift": {"detail.card-editor"},
 "App/Exams.swift": {"detail.exam.","detail.answer.","detail.repeat."},
 "App/Practice.swift": {"detail.mistakes.group","detail.mistake."},
 "App/StudyTools.swift": {"detail.knowledge.","detail.knowledge-practice.","detail.article-editor","detail.school."},
 "App/Tools.swift": {"detail.tool-editor."},
}
for path, expect in details.items():
    assert set(re.findall(r'SLDetailLayout\(key: "([^"]+)"',read(path))) == expect

storage = read("App/SLPageLayout.swift")
assert '"PageLayouts-v1.json"' in storage and ".completeFileProtectionUntilFirstUserAuthentication" in storage
assert "StudyProgress.json" not in storage and "Spaces.json" not in storage
assert ".allowsHitTesting(!editing)" in storage and "updated.pages.removeValue(forKey: key)" in storage
assert ".disabled(editing)" in storage and "#selector(UIResponder.resignFirstResponder)" in storage
assert "SLDetailLayout<DetailContent:" in storage and "composing: Binding<Bool>" in storage
for p in ["App/Tools.swift", "App/Cards.swift", "App/StudyTools.swift"]:
    assert "composing: $composing" in read(p) and "guard !composing else { return }" in read(p)
assert "if !editGate.blocksWrites { text = $0 }" in read("App/StudyTools.swift")
tools_editor = read("App/Tools.swift")
assert 'if composing {' in tools_editor and 'guard !composing, valid else { return }' in tools_editor
experience_ui = read("Tests/SLExperienceUITests.swift")
assert 'app.buttons["save-tool"].firstMatch' in experience_ui
assert 'NSPredicate(format: "exists == false")' in experience_ui and 'object: businessSave' in experience_ui
assert 'businessSave.tap()' in experience_ui
bridge_view = read("App/SLBridgeUpdateView.swift")
toolbar = bridge_view.split('Do not place either action in the scrolling form',1)[1].split('.onDisappear',1)[0]
assert 'ToolbarItem(placement: .confirmationAction)' in toolbar
assert '"sl-bridge-validate-paste"' in toolbar and '"sl-bridge-confirm"' in toolbar
assert 'SLBridgePairImport.pasteBytes(pastedPair)' in toolbar and 'accept(candidate)' in toolbar
bridge_ui = read("Tests/SLBridgePairImportUITests.swift")
assert 'bar.buttons[id].firstMatch' in bridge_ui and 'action.isHittable' in bridge_ui
assert 'topAction(app, screen: "确认电脑", id: "sl-bridge-confirm").tap()' in bridge_ui
assert 'SLBridgePairImport.confirmed(proposal' in bridge_view and 'pair: validated, packet: lastBytes' in bridge_view
assert "SLUITests/SLUITests/testSpaceAndStudy" in read("tools/experience-apple-check.sh")

assert ".accessibilityAction" in storage and '"layout-undo"' in storage
assert "#if DEBUG && targetEnvironment(simulator)" in title
assert 'SL_EXPERIENCE_UI_FIXTURE' in title and "UUID(uuidString: input)" in title

device = read("App/SLFocusRuntime.swift")
assert "pushType: nil" in device and "ActivityAuthorizationInfo().areActivitiesEnabled" in device
assert "staleDate: end" in device and "private var timerDue: Date?" in device
assert device.count("progress = copy") == 1
assert "if !next.completed.contains(end)" in read("App/SLFocusPolicy.swift")
glass = read("App/SLGlass.swift")
assert "#available(iOS 26.0, *), !reduced" in glass and "#if compiler(>=6.2)" in glass
assert ".glassEffect" in glass and "accessibilityReduceTransparency" in glass and ".regularMaterial" in glass
widget = read("FocusWidget/FocusWidget.swift")
assert "ActivityConfiguration(for: SLFocusAttributes.self)" in widget
assert all(part in widget for part in ["DynamicIsland {", "compactLeading:", "compactTrailing:", "minimal:"])

protected=["App/Cloud.swift","App/Learning.swift","Media/Cloud.mp4","Media/Still.jpg","ExperienceUpdates/latest.slx"]
assert not git("diff","--name-only","--","Media","Engine","ExperienceUpdates","Release","App/Cloud.swift","App/Learning.swift",
               "App/SLBridgeContract.swift","App/SLBridgeHTTPS.swift","App/SLBridgePairImport.swift")
assert spec["settings"]["base"]["CURRENT_PROJECT_VERSION"] == "8"
assert "SLBridgeUpdateView()" in read("App/Panel.swift") and '"sl-bridge-settings"' in read("App/Panel.swift")
assert all(f".environmentObject({name})" in read("App/SL.swift") for name in ("experienceUpdates", "focusActivities", "layouts"))
assert "SLBridgePairImportUITests" in read("tools/experience-apple-check.sh")
for path in protected:
    raw=(root/path).read_bytes()
    blob = git("show", f"HEAD:{path}")
    if path.endswith(".swift"):
        raw = raw.replace(b"\r\n", b"\n")  # checkout-only CRLF on Windows
    assert raw == blob, path
    print("unchanged",hashlib.sha256(raw).hexdigest(),path)
print("PASS manifest target/embed, 13 study routes, 6 panel variants, Home spaces")
print(f"PASS {sum(map(len, details.values()))} detail/editor wiring identities, App-owned focus, guards, per-page-only persistence")
print("PASS protected media, learning engine/data and update files unchanged; no build/remote verification")
