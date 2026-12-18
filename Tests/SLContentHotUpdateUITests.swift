import XCTest

final class SLContentHotUpdateUITests: XCTestCase {
    @MainActor
    private func launch(_ mode: String?, id: UUID = UUID()) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if let mode {
            app.launchEnvironment["SL_CONTENT_TEST_MODE"] = mode
            app.launchEnvironment["SL_CONTENT_TEST_ID"] = id.uuidString
        }
        app.launch()
        let options = app.buttons["options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        let sheet = app.descendants(matching: .any)["experience-updates"].firstMatch
        for _ in 0..<4 where !sheet.isHittable { app.swipeUp() }
        XCTAssertTrue(sheet.isHittable)
        sheet.tap()
        XCTAssertTrue(app.navigationBars["体验更新"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func info(_ app: XCUIApplication, contains needle: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", needle)).firstMatch
    }

    @MainActor
    func testDefaultRouteNeverPretendsConfigured() {
        let app = launch(nil)
        XCTAssertTrue(app.descendants(matching: .any)["sl-content-not-configured"].firstMatch.exists)
        XCTAssertFalse(app.buttons["sl-content-update"].exists)
        XCTAssertFalse(app.buttons["sl-content-connect"].exists)
        XCTAssertTrue(app.buttons["experience-import"].exists)
    }

    @MainActor
    func testOneTapAppliesAndCorruptColdStartNamesLocalFallback() {
        let id = UUID()
        let app = launch("healthy", id: id)
        XCTAssertTrue(info(app, contains: "标准间距").exists)
        let apply = app.buttons["sl-content-update"].firstMatch
        XCTAssertTrue(apply.isHittable)
        apply.tap()
        XCTAssertTrue(info(app, contains: "已更新为宽松间距").waitForExistence(timeout: 8))
        XCTAssertTrue(info(app, contains: "线上第 7 版").exists)
        apply.tap()
        XCTAssertTrue(info(app, contains: "资料库间距已是最新版").waitForExistence(timeout: 8))

        app.terminate()
        let rebooted = launch("bad-local", id: id)
        XCTAssertTrue(info(rebooted, contains: "当前显示：本地标准间距").waitForExistence(timeout: 8))
        XCTAssertTrue(info(rebooted, contains: "原记录未改动").exists)
        XCTAssertTrue(rebooted.buttons["experience-import"].exists)
        XCTAssertFalse(rebooted.buttons["experience-import"].isEnabled)
        XCTAssertFalse(rebooted.buttons["sl-content-update"].isEnabled)
        XCTAssertFalse(rebooted.buttons["experience-rollback"].exists)
    }

    @MainActor
    func testCorruptLedgerWithNoLegacyUsesBuiltInFallback() {
        let app = launch("bad-builtin")
        XCTAssertTrue(info(app, contains: "当前显示：App 内置标准间距").waitForExistence(timeout: 8))
        XCTAssertTrue(info(app, contains: "原记录未改动").exists)
        XCTAssertTrue(app.buttons["experience-import"].exists)
        XCTAssertFalse(app.buttons["experience-import"].isEnabled)
        XCTAssertFalse(app.buttons["sl-content-update"].isEnabled)
        XCTAssertFalse(app.buttons["experience-rollback"].exists)
    }
}
