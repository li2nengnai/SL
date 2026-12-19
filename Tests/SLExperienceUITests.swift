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
    func testRemoteTileLivesOnDailyHomeWithoutMovingCoreActions() {
        continueAfterFailure = false
        let app = open(fixture: UUID())
        let study = visible(app, "pin-learn")
        let create = visible(app, "pin-make")
        let remote = app.buttons["pin-remote-desktop"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 8))
        XCTAssertTrue(remote.isHittable)
        XCTAssertTrue(remote.label.contains("远程电脑"))
        XCTAssertEqual(remote.frame.minX, study.frame.minX, accuracy: 3)
        XCTAssertGreaterThanOrEqual(remote.frame.minY, max(study.frame.maxY, create.frame.maxY))
        let note = visible(app, "main-action")
        XCTAssertGreaterThan(note.frame.minY, remote.frame.maxY)
        XCTAssertTrue(note.label.contains("随手记"))
        remote.tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        XCTAssertTrue(visible(app, "sl-remote-native-unavailable").exists)
        XCTAssertFalse(app.descendants(matching: .any)["sl-remote-preview-canvas"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testUnifiedRemoteEntryPreviewsBeforeAnyExplicitConnection() {
        continueAfterFailure = false
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        let remote = app.buttons["tool-remote-desktop"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 8))
        XCTAssertTrue(remote.isHittable)
        XCTAssertFalse(app.buttons["tool-remote-desktop-preview"].exists)
        remote.tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        let status = visible(app, "sl-remote-native-unavailable")
        XCTAssertTrue(status.label.contains("App 内暂不能连接"))
        XCTAssertFalse(app.buttons["sl-remote-preview-connect"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["sl-remote-preview-canvas"].exists)
        XCTAssertEqual(app.state, .runningForeground)

        let example = app.buttons["sl-remote-native-example"].firstMatch
        XCTAssertTrue(example.isHittable)
        example.tap()
        XCTAssertTrue(app.navigationBars["缩放示例"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["离线示例"].exists)
        XCTAssertTrue(app.staticTexts["这是离线示例。查看预览不会连接你的电脑。"].exists)
        let canvas = visible(app, "sl-remote-preview-canvas")
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-plus"].tap()
        XCTAssertEqual(canvas.value as? String, "130%")
        app.buttons["sl-remote-preview-fit"].tap()
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["sl-remote-preview-close"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["sl-remote-native-close"].tap()
        XCTAssertFalse(app.navigationBars["远程电脑"].exists)
    }

    @MainActor
    func testUnifiedRemoteLargeCanvasExpandsAndRestoresViewport() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = open(fixture: UUID())
        visible(app, "library").tap()
        visible(app, "tool-remote-desktop").tap()
        XCTAssertTrue(app.navigationBars["远程电脑"].waitForExistence(timeout: 8))
        app.buttons["sl-remote-native-example"].tap()
        XCTAssertTrue(app.navigationBars["缩放示例"].waitForExistence(timeout: 8))
        let canvas = visible(app, "sl-remote-preview-canvas")
        let normalFrame = canvas.frame
        XCTAssertGreaterThan(normalFrame.height, 100)
        app.buttons["sl-remote-preview-plus"].tap()
        XCTAssertEqual(canvas.value as? String, "130%")

        let mode = app.buttons["sl-remote-preview-large"]
        XCTAssertTrue(mode.isHittable)
        mode.tap()
        let expandedCanvas = visible(app, "sl-remote-preview-canvas")
        XCTAssertGreaterThan(expandedCanvas.frame.height, normalFrame.height + 60)
        XCTAssertGreaterThanOrEqual(expandedCanvas.frame.width, normalFrame.width)
        XCTAssertTrue(app.staticTexts["离线示例"].exists)
        XCTAssertTrue(app.buttons["sl-remote-preview-fit"].exists)
        XCTAssertFalse(app.buttons["sl-remote-preview-connect"].exists)
        app.buttons["sl-remote-preview-fit"].tap()
        XCTAssertEqual(expandedCanvas.value as? String, "100%")
        XCTAssertEqual(mode.label, "退出大画面")

        mode.tap()
        let restored = visible(app, "sl-remote-preview-canvas")
        XCTAssertEqual(restored.frame.height, normalFrame.height, accuracy: 3)
        XCTAssertEqual(restored.frame.width, normalFrame.width, accuracy: 3)
        XCTAssertEqual(restored.value as? String, "130%")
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
