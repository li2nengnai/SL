#!/bin/bash
# SL-W1B CI 附加截图：在现有 sim.sh 之后补拍 SL 工作室竖/横屏与空间设置滚动截图。
# 约定：不改 App/Tests 已提交源码；运行时临时注入一个只用于截图的 UI 测试文件，退出时恢复并重新生成工程。
# 输出：build/preview-capture/{light,dark}/（xcresulttool export attachments 的 manifest + PNG，由 build_real_preview.py 读取）
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"

OUT=build/preview-capture
TEST_FILE=Tests/SLPreviewCaptureTests.swift
BACKUP=""
mkdir -p "$OUT"

if [ -e "$TEST_FILE" ]; then
  BACKUP=$(mktemp)
  cp "$TEST_FILE" "$BACKUP"
fi
cleanup() {
  if [ -n "$BACKUP" ] && [ -f "$BACKUP" ]; then
    cp "$BACKUP" "$TEST_FILE"
    rm -f "$BACKUP"
  else
    rm -f "$TEST_FILE"
  fi
  command -v xcodegen >/dev/null 2>&1 && xcodegen generate >/dev/null 2>&1 || true
}
trap cleanup EXIT

# 1) 找到 sim.sh 留下的已启动模拟器（iPhone 15 Pro）
DEVICE=$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
data = json.load(sys.stdin).get("devices", {})
ids = [d["udid"] for runtime in data.values() for d in runtime if d.get("state") == "Booted"]
print(ids[0] if ids else "")
')
if [ -z "$DEVICE" ]; then
  RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
rs = [r["identifier"] for r in json.load(sys.stdin).get("runtimes", []) if r.get("isAvailable") and ".iOS-" in r["identifier"]]
print(rs[-1] if rs else "")
')
  DEVICE=$(xcrun simctl create "SL Preview iPhone 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$RUNTIME")
  xcrun simctl boot "$DEVICE" || true
fi
xcrun simctl bootstatus "$DEVICE" -b
echo "Preview capture device: $DEVICE"

if ! xcrun simctl get_app_container "$DEVICE" com.li2nengnai.sl >/dev/null 2>&1; then
  xcrun simctl install "$DEVICE" build/Simulator/Build/Products/Debug-iphonesimulator/SL.app
fi

# 2) 注入临时 UI 测试（只做截图附件，不改 App 逻辑）
cat > "$TEST_FILE" <<'SWIFT'
import XCTest

final class SLPreviewCaptureTests: XCTestCase {
    @MainActor
    private func save(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    @MainActor
    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor
    private func capture(_ theme: String) {
        XCUIDevice.shared.orientation = .portrait

        // 空间设置滚动短截：sheet 内三次上滑，导出后作为滚动回放帧
        let app = launch()
        let options = find(app, "options")
        XCTAssertTrue(options.waitForExistence(timeout: 20), "options entry missing")
        options.tap()
        Thread.sleep(forTimeInterval: 2.0)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34))
        for i in 1...3 {
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 1.0)
            save("preview-options-scroll\(i)-\(theme)-portrait")
        }
        app.terminate()

        // SL 工作室：竖屏 + 横屏
        let studioApp = launch()
        let entry = find(studioApp, "studio-entry")
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "studio-entry missing")
        entry.tap()
        let connect = find(studioApp, "studio-connect-remote")
        XCTAssertTrue(connect.waitForExistence(timeout: 12), "SL studio did not open")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2.0)
        save("preview-studio-\(theme)-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2.5)
        save("preview-studio-\(theme)-landscape")
        XCUIDevice.shared.orientation = .portrait
        studioApp.terminate()
    }

    @MainActor
    func testCaptureLight() { capture("light") }

    @MainActor
    func testCaptureDark() { capture("dark") }
}
SWIFT

command -v xcodegen >/dev/null 2>&1 || brew install xcodegen
xcodegen generate >/dev/null

# 3) 增量构建测试包（复用 sim.sh 的 DerivedData）
xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Debug \
  -destination "id=$DEVICE" -derivedDataPath build/Simulator \
  -parallel-testing-enabled NO build-for-testing

run_theme() {
  local theme=$1 method=$2
  local result="$OUT/$theme.xcresult"
  local exported="$OUT/$theme"
  rm -rf "$result" "$exported"
  xcrun simctl ui "$DEVICE" appearance "$theme"
  xcodebuild -quiet -project SL.xcodeproj -scheme SL -configuration Debug \
    -destination "id=$DEVICE" -derivedDataPath build/Simulator \
    -parallel-testing-enabled NO test-without-building \
    -only-testing:SLUITests/SLPreviewCaptureTests/$method \
    -resultBundlePath "$result"
  xcrun xcresulttool export attachments --path "$result" --output-path "$exported"
  echo "Exported $theme preview attachments to $exported"
}

run_theme light testCaptureLight
run_theme dark testCaptureDark
xcrun simctl ui "$DEVICE" appearance light
echo "Preview capture done."
