import XCTest

final class SLExperienceUITests: XCTestCase {
    @MainActor
    private func open(_ path: String? = nil, fixture: UUID) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SL_EXPERIENCE_UI_FIXTURE"] = fixture.uuidString
        if let path { app.launchEnvironment["SL_CHECK_PATH"] = path }
        app.launch()
        return app
    }

    @MainActor
    @discardableResult
    private func visible(_ app: XCUIApplication, _ id: String,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), "Missing \(id)", file: file, line: line)
        return element
    }

    @MainActor
    func testRemoteDesktopLibraryEntryLabelsExternalBrowserWithoutOpening() {
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        let entry = app.buttons["tool-remote-desktop"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        XCTAssertTrue(entry.label.contains("远程电脑"))
        XCTAssertTrue(entry.label.contains("在系统浏览器打开")
                      || entry.staticTexts["在系统浏览器打开"].exists)
        XCTAssertTrue(entry.isHittable)
        // Do not touch a real saved pairing or open a browser during this test.
    }

    @MainActor
    func testRemotePreviewStaysInSLAndResetsItsOfflineCanvas() {
        continueAfterFailure = false
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        let offline = visible(app, "tool-remote-desktop-preview")
        let external = visible(app, "tool-remote-desktop")
        XCTAssertNotEqual(offline.identifier, external.identifier)
        offline.tap()
        XCTAssertTrue(app.navigationBars["电脑画面预览"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["离线示例"].exists)
        XCTAssertTrue(app.staticTexts["这不是你的电脑。预览不会连接设备，也不会发送操作。"].exists)

        let canvas = visible(app, "sl-remote-preview-canvas")
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-plus"].tap()
        XCTAssertTrue(app.buttons["sl-remote-preview-minus"].isEnabled)
        XCTAssertEqual(canvas.value as? String, "130%")
        app.buttons["sl-remote-preview-fit"].tap()
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-close"].tap()
        XCTAssertFalse(app.navigationBars["电脑画面预览"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testAllStudyPagesHaveLiveLayoutEntry() {
        let fixture = UUID()
        let paths = ["/", "/practice", "/flashcards", "/mock-exam", "/history",
                     "/wrong-book", "/knowledge", "/plan", "/policy", "/it-lab",
                     "/ai-tools", "/import-export", "/settings"]
        for path in paths {
            let app = open(path, fixture: fixture)
            visible(app, "page-layout-start").tap()
            visible(app, "layout-select-main")
            visible(app, "layout-select-context")
            visible(app, "layout-select-actions")
            visible(app, "page-layout-cancel").tap()
            XCTAssertFalse(app.descendants(matching: .any)["layout-select-main"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testLibraryDragSizeUndoRelaunchAndPageIsolation() {
        let fixture = UUID()
        var app = open(fixture: fixture)
        visible(app, "options").tap()
        visible(app, "home-layout-start").tap()
        visible(app, "page-layout-cancel").tap()
        visible(app, "library").tap()
        visible(app, "page-layout-start").tap()
        let action = visible(app, "layout-select-actions")
        let center = action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.12, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -80)))
        XCTAssertLessThan(visible(app, "layout-select-actions").frame.minY,
                          visible(app, "layout-select-main").frame.minY)
        visible(app, "layout-size").tap()
        app.buttons["适中"].tap()
        visible(app, "page-layout-save").tap()
        app.terminate()
        app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "page-layout-start").tap()
        XCTAssertLessThan(visible(app, "layout-select-actions").frame.minY,
                          visible(app, "layout-select-main").frame.minY)
        visible(app, "layout-select-actions").tap()
        visible(app, "layout-move-up").tap()
        visible(app, "layout-undo").tap()
        XCTAssertGreaterThan(visible(app, "layout-select-actions").frame.minY,
                             visible(app, "layout-select-context").frame.minY)
        visible(app, "page-layout-cancel").tap()
        app.terminate()

        app = open("/knowledge", fixture: fixture)
        visible(app, "page-layout-start").tap()
        XCTAssertGreaterThan(visible(app, "layout-select-actions").frame.minY,
                             visible(app, "layout-select-main").frame.minY)
        visible(app, "page-layout-cancel").tap()
    }

    @MainActor
    func testBusinessSaveAndTextFocusAreBlockedOnlyWhileComposing() {
        let fixture = UUID()
        let app = open(fixture: fixture)
        visible(app, "library").tap()
        visible(app, "tool-new").tap()
        let editor = app.textViews["note-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        editor.tap()
        editor.typeText("SL-layout-uncommitted")
        let businessSave = app.buttons["save-tool"].firstMatch
        XCTAssertTrue(businessSave.waitForExistence(timeout: 8))
        XCTAssertTrue(businessSave.isEnabled)
        let hadSoftwareKeyboard = app.keyboards.firstMatch.exists
        visible(app, "page-layout-start").tap()
        visible(app, "page-layout-cancel")
        let noSave = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                object: businessSave)
        XCTAssertEqual(XCTWaiter.wait(for: [noSave], timeout: 8), .completed,
                       "Editing layout must remove the real save command")
        if hadSoftwareKeyboard {
            let keyboardGone = NSPredicate(format: "exists == false")
            expectation(for: keyboardGone, evaluatedWith: app.keyboards.firstMatch)
            waitForExpectations(timeout: 5)
        }
        visible(app, "page-layout-cancel").tap()
        XCTAssertTrue(businessSave.waitForExistence(timeout: 8))
        XCTAssertTrue(businessSave.isEnabled)
        XCTAssertTrue((editor.value as? String)?.contains("SL-layout-uncommitted") == true)
        businessSave.tap()
        XCTAssertTrue(visible(app, "resume").exists)
    }

    @MainActor
    func testFocusPersistsInAppAndCanStopEvenWithoutLiveActivityAppearance() {
        let fixture = UUID()
        var app = open("/plan", fixture: fixture)
        visible(app, "focus-start").tap()
        visible(app, "focus-countdown")
        app.terminate()
        app = open("/plan", fixture: fixture)
        visible(app, "focus-countdown")
        visible(app, "focus-stop").tap()
        visible(app, "focus-start")
        XCTAssertFalse(app.descendants(matching: .any)["focus-countdown"].exists)
    }
}
